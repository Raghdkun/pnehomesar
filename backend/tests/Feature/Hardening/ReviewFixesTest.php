<?php

/*
 * Regression tests for the problems found in the Phase 8 review.
 */

use App\Actions\Uploads\StoreChunk;
use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use App\Enums\UploadSessionStatus;
use App\Exceptions\UploadException;
use App\Jobs\OptimizeModel;
use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Models\User;
use Database\Seeders\Support\MinimalGlb;
use Illuminate\Auth\Notifications\ResetPassword;
use Illuminate\Process\PendingProcess;
use Illuminate\Support\Facades\Notification;
use Illuminate\Support\Facades\Process;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');

    $this->admin = User::factory()->admin()->create();
});

/**
 * @return resource
 */
function bodyStream(string $bytes)
{
    $stream = fopen('php://temp', 'r+');
    fwrite($stream, $bytes);
    rewind($stream);

    return $stream;
}

describe('assignments', function () {
    it('keeps existing assignments when a new model has a low ID', function () {
        $user = User::factory()->create();

        // Two existing assignments sit at list positions 0 and 1. A new model
        // whose ID is 1 used to overwrite the second of them.
        $existing = collect([500, 501])->map(fn (int $id) => HomeModel::factory()->published()->create(['id' => $id]));
        $user->homeModels()->attach($existing->pluck('id')->all());
        $new = HomeModel::factory()->published()->create(['id' => 1]);

        $ids = [...$existing->pluck('id')->all(), $new->id];

        $this->actingAs($this->admin)
            ->put(route('users.models', $user), ['home_model_ids' => $ids])
            ->assertRedirect();

        expect($user->homeModels()->pluck('home_models.id')->sort()->values()->all())
            ->toBe(collect($ids)->sort()->values()->all());
    });

    it('keeps every existing user when more are added to a model', function () {
        $model = HomeModel::factory()->published()->create();
        $existing = User::factory()->count(3)->create();
        $model->users()->attach($existing->pluck('id')->all());
        $added = User::factory()->count(2)->create();

        $ids = [...$existing->pluck('id')->all(), ...$added->pluck('id')->all()];

        $this->actingAs($this->admin)->put(route('models.users', $model), ['user_ids' => $ids])->assertRedirect();

        expect($model->users()->pluck('users.id')->sort()->values()->all())->toBe(collect($ids)->sort()->values()->all());
    });
});

describe('downloads', function () {
    it('serves a file whose name has characters a header cannot carry', function (string $filename) {
        $model = HomeModel::factory()->withFile()->create();
        $model->forceFill(['original_filename' => $filename])->save();

        $response = $this->actingAs($this->admin)->get(route('models.file', $model))->assertOk();

        expect($response->headers->get('Content-Disposition'))->not->toContain('%.')->not->toContain('/');
    })->with(['Villa 100%.glb', 'a/b\\c.glb', 'فيلا.glb']);

    it('does not rate limit the signed file URL', function () {
        config(['api.rate_limit' => 2]);

        $user = User::factory()->create();
        $model = HomeModel::factory()->published()->withFile()->create();
        $model->users()->attach($user);

        Sanctum::actingAs($user);
        $url = $this->getJson("/api/v1/models/{$model->id}/download")->assertOk()->json('data.url');
        app('auth')->forgetGuards();

        // A resumed download makes many Range requests.
        foreach (range(1, 6) as $ignored) {
            $this->get($url, ['Range' => 'bytes=0-9'])->assertStatus(206);
        }
    });

    it('answers 404, not a database error, for an absurdly long ID', function () {
        Sanctum::actingAs(User::factory()->create());

        $this->getJson('/api/v1/models/99999999999999999999999')->assertNotFound()->assertJsonPath('code', 'not_found');
        $this->getJson('/api/v1/models/999999999999999')->assertNotFound();
    });
});

describe('uploads', function () {
    it('removes a chunk that lands after the upload was closed', function (UploadSessionStatus $status) {
        $bytes = 'glTF'.str_repeat('x', 596);
        $session = UploadSession::factory()->create([
            'total_size' => 600, 'chunk_size' => 600, 'chunk_count' => 1,
        ]);

        // The request loaded the session while it was open; it closed before
        // the chunk finished writing.
        $stale = UploadSession::query()->findOrFail($session->id);
        $session->update(['status' => $status]);

        expect(fn () => app(StoreChunk::class)->handle($stale, 0, bodyStream($bytes)))
            ->toThrow(UploadException::class);

        expect(Storage::disk('chunks')->allFiles())->toBeEmpty()
            ->and($session->refresh()->received_chunks)->toBe([]);
    })->with([UploadSessionStatus::Cancelled, UploadSessionStatus::Assembling]);

    it('removes a chunk whose session was deleted while it was in flight', function () {
        $session = UploadSession::factory()->create(['total_size' => 600, 'chunk_size' => 600, 'chunk_count' => 1]);
        $stale = UploadSession::query()->findOrFail($session->id);
        $session->delete();

        expect(fn () => app(StoreChunk::class)->handle($stale, 0, bodyStream('glTF'.str_repeat('x', 596))))
            ->toThrow(UploadException::class);

        expect(Storage::disk('chunks')->allFiles())->toBeEmpty();
    });

    it('limits how many unfinished uploads one admin can hold', function () {
        config(['uploads.max_open_sessions' => 2, 'uploads.min_chunk_size' => 64]);
        $this->actingAs($this->admin);

        foreach ([1600, 2000] as $size) {
            $this->postJson(route('uploads.store'), uploadPayload(MinimalGlb::ofSize($size), 512))->assertSuccessful();
        }

        $this->postJson(route('uploads.store'), uploadPayload(MinimalGlb::ofSize(2400), 512))
            ->assertStatus(409);

        // Resuming one that is already open is still allowed.
        $this->postJson(route('uploads.store'), uploadPayload(MinimalGlb::ofSize(1600), 512))->assertSuccessful();

        // Another admin has their own allowance.
        $this->actingAs(User::factory()->admin()->create())
            ->postJson(route('uploads.store'), uploadPayload(MinimalGlb::ofSize(2400), 512))
            ->assertSuccessful();
    });
});

describe('optimisation', function () {
    it('leaves the model alone when the file was replaced before the run finished', function () {
        config(['optimizer.enabled' => true, 'optimizer.min_size' => 2000]);

        $bytes = MinimalGlb::ofSize(8000);
        $model = HomeModel::factory()->processing()->create();
        Storage::disk('models')->put($path = $model->id.'/original.glb', $bytes);
        $model->forceFill([
            'file_path' => $path,
            'file_size' => strlen($bytes),
            'checksum_sha256' => hash('sha256', $bytes),
            'optimization_status' => OptimizationStatus::Pending,
        ])->save();

        // The optimiser fails, and while it ran a new file was uploaded.
        Process::fake(function (PendingProcess $process) use ($model) {
            $model->newQuery()->whereKey($model->id)->update(['checksum_sha256' => str_repeat('a', 64)]);

            return Process::result(errorOutput: 'boom', exitCode: 1);
        });

        OptimizeModel::dispatchSync($model->id, hash('sha256', $bytes));

        $model->refresh();

        // Still waiting for the new file's own run; not marked failed or draft.
        expect($model->optimization_status)->toBe(OptimizationStatus::Pending)
            ->and($model->status)->toBe(HomeModelStatus::Processing)
            ->and($model->optimization_error)->toBeNull();
    });
});

describe('recovery', function () {
    it('releases an upload that has been assembling for hours', function () {
        $session = UploadSession::factory()->create(['status' => UploadSessionStatus::Assembling]);
        Storage::disk('chunks')->put($session->chunkPath(0), 'glTF....');
        UploadSession::query()->whereKey($session->id)->update(['updated_at' => now()->subHours(3)]);

        $running = UploadSession::factory()->create(['status' => UploadSessionStatus::Assembling]);
        Storage::disk('chunks')->put($running->chunkPath(0), 'glTF....');

        $this->artisan('uploads:prune')->assertSuccessful();

        expect($session->refresh()->status)->toBe(UploadSessionStatus::Failed)
            ->and($session->homeModel->status)->toBe(HomeModelStatus::Failed)
            ->and(Storage::disk('chunks')->exists($session->chunkPath(0)))->toBeFalse()
            // One that only just started is left to finish.
            ->and($running->refresh()->status)->toBe(UploadSessionStatus::Assembling)
            ->and(Storage::disk('chunks')->exists($running->chunkPath(0)))->toBeTrue();
    });

    it('keeps the current file when a stuck upload was a replacement', function () {
        $model = HomeModel::factory()->published()->withFile()->create();
        $session = UploadSession::factory()->create(['status' => UploadSessionStatus::Assembling, 'home_model_id' => $model->id]);
        UploadSession::query()->whereKey($session->id)->update(['updated_at' => now()->subHours(3)]);

        $this->artisan('uploads:prune');

        expect($model->refresh()->status)->toBe(HomeModelStatus::Published)
            ->and($model->hasFile())->toBeTrue();
    });

    it('releases a model whose optimisation never finished', function () {
        config(['optimizer.timeout' => 1800]);

        $stuck = HomeModel::factory()->processing()->withFile()->create();
        $stuck->forceFill(['optimization_status' => OptimizationStatus::Pending])->save();
        HomeModel::query()->whereKey($stuck->id)->update(['updated_at' => now()->subHours(2)]);

        $running = HomeModel::factory()->processing()->withFile()->create();
        $running->forceFill(['optimization_status' => OptimizationStatus::Pending])->save();

        $this->artisan('uploads:prune');

        expect($stuck->refresh()->optimization_status)->toBe(OptimizationStatus::Failed)
            ->and($stuck->status)->toBe(HomeModelStatus::Draft)
            ->and($running->refresh()->optimization_status)->toBe(OptimizationStatus::Pending)
            ->and($running->status)->toBe(HomeModelStatus::Processing);
    });

    it('sweeps chunk folders that no upload can still use', function () {
        $open = UploadSession::factory()->create();
        Storage::disk('chunks')->put($open->chunkPath(0), 'glTF....');
        Storage::disk('chunks')->put('00000000-0000-0000-0000-000000000000/0', 'left behind');

        $this->artisan('uploads:prune');

        expect(Storage::disk('chunks')->exists('00000000-0000-0000-0000-000000000000/0'))->toBeFalse()
            ->and(Storage::disk('chunks')->exists($open->chunkPath(0)))->toBeTrue();
    });
});

describe('app tokens', function () {
    it('are revoked when the user resets a forgotten password', function () {
        Notification::fake();
        $this->admin->createToken('Pixel 9');

        $this->post(route('password.email'), ['email' => $this->admin->email]);

        Notification::assertSentTo($this->admin, ResetPassword::class, function ($notification) {
            $this->post(route('password.update'), [
                'token' => $notification->token,
                'email' => $this->admin->email,
                'password' => 'a-brand-new-secret',
                'password_confirmation' => 'a-brand-new-secret',
            ])->assertSessionHasNoErrors();

            return true;
        });

        expect($this->admin->tokens()->count())->toBe(0);
    });

    it('are revoked when the user changes their own password', function () {
        $this->admin->createToken('Pixel 9');

        $this->actingAs($this->admin)->put(route('user-password.update'), [
            'current_password' => 'password',
            'password' => 'a-brand-new-secret',
            'password_confirmation' => 'a-brand-new-secret',
        ])->assertSessionHasNoErrors();

        expect($this->admin->tokens()->count())->toBe(0);
    });

    it('are revoked when an admin resets their own password from user management', function () {
        $this->admin->createToken('Pixel 9');

        $this->actingAs($this->admin)->put(route('users.password', $this->admin), [
            'password' => 'a-brand-new-secret',
            'password_confirmation' => 'a-brand-new-secret',
        ])->assertRedirect();

        expect($this->admin->tokens()->count())->toBe(0);

        // The dashboard session that made the change keeps working.
        $this->get(route('dashboard'))->assertOk();
    });
});

describe('dashboard URLs', function () {
    it('answers 404 for an ID that is not an ID', function (string $url) {
        $this->actingAs($this->admin)->get($url)->assertNotFound();
    })->with([
        '/models/create',
        '/models/abc',
        '/models/99999999999999999999999',
        '/models/1%27',
        '/users/abc',
        '/users/abc/edit',
        '/uploads/not-a-uuid',
    ]);

    it('still opens real pages', function () {
        $model = HomeModel::factory()->withFile()->create();
        $session = UploadSession::factory()->create(['user_id' => $this->admin->id]);

        $this->actingAs($this->admin);
        $this->get(route('models.show', $model))->assertOk();
        $this->get(route('models.create'))->assertOk();
        $this->get(route('users.edit', $this->admin))->assertOk();
        $this->getJson(route('uploads.show', $session))->assertOk();
    });
});

describe('account settings', function () {
    it('has no way to delete your own account', function () {
        $this->actingAs($this->admin)->delete('/settings/profile', ['password' => 'password'])->assertStatus(405);

        expect($this->admin->fresh())->not->toBeNull();
    });
});

describe('uploads:busy', function () {
    it('succeeds when nothing is being processed', function () {
        UploadSession::factory()->create();
        HomeModel::factory()->published()->withFile()->create();

        $this->artisan('uploads:busy')->assertSuccessful();
    });

    it('fails while an upload is being assembled or a model optimised', function () {
        $session = UploadSession::factory()->create(['status' => UploadSessionStatus::Assembling]);

        $this->artisan('uploads:busy')->assertFailed();

        $session->update(['status' => UploadSessionStatus::Completed]);
        HomeModel::factory()->withFile()->create()
            ->forceFill(['optimization_status' => OptimizationStatus::Pending])->save();

        $this->artisan('uploads:busy')->assertFailed();
    });
});
