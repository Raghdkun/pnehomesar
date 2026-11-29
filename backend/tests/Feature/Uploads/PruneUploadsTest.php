<?php

use App\Enums\UploadSessionStatus;
use App\Models\HomeModel;
use App\Models\UploadSession;
use Illuminate\Console\Scheduling\Schedule;
use Illuminate\Support\Facades\Storage;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');
});

it('deletes abandoned sessions, their chunks and placeholder models', function () {
    $stale = UploadSession::factory()->expired()->create();
    Storage::disk('chunks')->put($stale->chunkPath(0), 'glTF....');

    $active = UploadSession::factory()->create();
    Storage::disk('chunks')->put($active->chunkPath(0), 'glTF....');

    $this->artisan('uploads:prune')->assertSuccessful();

    // The placeholder model is removed, and its session row goes with it.
    expect(UploadSession::query()->find($stale->id))->toBeNull()
        ->and(Storage::disk('chunks')->exists($stale->chunkPath(0)))->toBeFalse()
        ->and(HomeModel::withTrashed()->whereKey($stale->home_model_id)->exists())->toBeFalse()
        ->and($active->refresh()->status)->toBe(UploadSessionStatus::Uploading)
        ->and(Storage::disk('chunks')->exists($active->chunkPath(0)))->toBeTrue()
        ->and(HomeModel::query()->whereKey($active->home_model_id)->exists())->toBeTrue();
});

it('keeps the model when an abandoned upload was a file replacement', function () {
    $model = HomeModel::factory()->published()->withFile()->create();
    $stale = UploadSession::factory()->expired()->create(['home_model_id' => $model->id]);

    $this->artisan('uploads:prune')->assertSuccessful();

    expect($model->refresh()->hasFile())->toBeTrue()
        ->and(Storage::disk('models')->exists($model->file_path))->toBeTrue()
        ->and($stale->refresh()->status)->toBe(UploadSessionStatus::Cancelled);
});

it('uses the configured lifetime', function () {
    config(['uploads.session_ttl_hours' => 2]);
    $session = UploadSession::factory()->create();

    $this->travel(1)->hours();
    $this->artisan('uploads:prune');
    expect($session->refresh()->status)->toBe(UploadSessionStatus::Uploading);

    $this->travel(2)->hours();
    $this->artisan('uploads:prune');
    expect(UploadSession::query()->find($session->id))->toBeNull();
});

it('removes old finished session records', function () {
    $old = UploadSession::factory()->create(['status' => UploadSessionStatus::Completed]);
    UploadSession::query()->whereKey($old->id)->update(['updated_at' => now()->subDays(30)]);
    $recent = UploadSession::factory()->create(['status' => UploadSessionStatus::Failed]);

    $this->artisan('uploads:prune');

    expect(UploadSession::query()->pluck('id')->all())->toBe([$recent->id]);
});

it('is scheduled hourly', function () {
    $events = collect(app(Schedule::class)->events())
        ->filter(fn ($event) => str_contains($event->command, 'uploads:prune'));

    expect($events)->toHaveCount(1)
        ->and($events->first()->expression)->toBe('0 * * * *');
});
