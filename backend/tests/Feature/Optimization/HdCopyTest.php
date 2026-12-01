<?php

use App\Enums\OptimizationStatus;
use App\Jobs\BuildHdCopy;
use App\Jobs\OptimizeModel;
use App\Models\HomeModel;
use App\Models\User;
use Database\Seeders\Support\MinimalGlb;
use Illuminate\Process\PendingProcess;
use Illuminate\Support\Facades\Process;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Illuminate\Support\Str;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');

    // Anything over 2000 bytes counts as "large" in these tests.
    config(['optimizer.min_size' => 2000, 'optimizer.walk_map.enabled' => false]);

    $this->original = MinimalGlb::ofSize(8000);
    $this->hd = MinimalGlb::ofSize(4000);
});

/**
 * Stand in for glTF Transform: "optimize" then "etc1s", each writing the
 * file it was asked to write.
 */
function fakeHdTools(?string $output, ?string $failAt = null): void
{
    Process::fake(function (PendingProcess $process) use ($output, $failAt) {
        $command = (array) $process->command;
        $step = $command[1] ?? null;

        if ($step === $failAt) {
            return Process::result(errorOutput: 'toktx: command not found', exitCode: 1);
        }

        if ($output !== null && in_array($step, ['optimize', 'etc1s'], true)) {
            file_put_contents($command[3], $output);
        }

        return Process::result();
    });
}

function largeModel(string $bytes): HomeModel
{
    $model = HomeModel::factory()->published()->create();
    $path = $model->id.'/'.Str::uuid().'.glb';
    Storage::disk('models')->put($path, $bytes);
    $model->forceFill([
        'file_path' => $path,
        'file_size' => strlen($bytes),
        'checksum_sha256' => hash('sha256', $bytes),
        'optimization_status' => OptimizationStatus::Skipped,
    ])->save();

    return $model;
}

function buildHd(HomeModel $model): HomeModel
{
    BuildHdCopy::dispatchSync($model->id, $model->checksum_sha256);

    return $model->refresh();
}

it('makes an HD copy from the original, with compressed textures', function () {
    config(['optimizer.hd.texture_size' => 1024, 'optimizer.hd.simplify_ratio' => 0.2]);
    fakeHdTools($this->hd);

    $model = buildHd(largeModel($this->original));

    expect($model->hasHdCopy())->toBeTrue()
        ->and($model->hd_size)->toBe(strlen($this->hd))
        ->and($model->hd_checksum_sha256)->toBe(hash('sha256', $this->hd))
        ->and(Storage::disk('models')->get($model->hd_path))->toBe($this->hd)
        // The original and what AR downloads are untouched.
        ->and(Storage::disk('models')->get($model->file_path))->toBe($this->original)
        ->and($model->deliveryChecksum())->toBe(hash('sha256', $this->original));

    Process::assertRan(function (PendingProcess $process) use ($model) {
        $command = (array) $process->command;

        return $command[1] === 'optimize'
            && $command[2] === Storage::disk('models')->path($model->file_path)
            && array_slice($command, array_search('--texture-size', $command), 2) === ['--texture-size', '1024']
            && array_slice($command, array_search('--simplify-ratio', $command), 2) === ['--simplify-ratio', '0.2']
            // Still nothing phones' loaders cannot read in the geometry.
            && array_slice($command, array_search('--compress', $command), 2) === ['--compress', 'false'];
    });
    Process::assertRan(fn (PendingProcess $process) => ((array) $process->command)[1] === 'etc1s');
});

it('leaves the model alone when the compression tool is missing or fails', function (string $failAt) {
    fakeHdTools($this->hd, failAt: $failAt);

    $model = buildHd(largeModel($this->original));

    expect($model->hasHdCopy())->toBeFalse()
        ->and($model->hd_path)->toBeNull()
        ->and($model->isPublished())->toBeTrue()
        // No half-made files left in the model's folder.
        ->and(Storage::disk('models')->allFiles((string) $model->id))->toHaveCount(1);
})->with(['etc1s', 'optimize']);

it('does nothing when turned off, for a small model, or for a replaced file', function (Closure $arrange) {
    Process::fake();
    $model = largeModel($this->original);
    $checksum = $arrange($model) ?? $model->checksum_sha256;

    BuildHdCopy::dispatchSync($model->id, $checksum);

    Process::assertNothingRan();
    expect($model->refresh()->hd_path)->toBeNull();
})->with([
    'turned off' => [fn () => config(['optimizer.hd.enabled' => false])],
    'small model' => [fn () => config(['optimizer.min_size' => 1_000_000])],
    'file replaced since' => [fn () => str_repeat('0', 64)],
]);

it('replaces the previous HD copy and never serves one made from an older upload', function () {
    fakeHdTools($this->hd);
    $model = buildHd(largeModel($this->original));
    $first = $model->hd_path;

    fakeHdTools(MinimalGlb::ofSize(4400));
    $model = buildHd($model);

    expect($model->hd_path)->not->toBe($first)
        ->and(Storage::disk('models')->exists($first))->toBeFalse()
        ->and($model->hd_size)->toBe(4400);

    // A new file is uploaded; its HD copy has not been made yet.
    $model->forceFill(['checksum_sha256' => str_repeat('b', 64)])->save();

    expect($model->refresh()->hasHdCopy())->toBeFalse();
});

it('is queued after optimisation, with the walk map', function () {
    config(['optimizer.enabled' => true, 'optimizer.min_size' => 10_000_000]);
    Queue::fake([BuildHdCopy::class]);

    $model = HomeModel::factory()->processing()->withFile()->create();
    $model->forceFill(['optimization_status' => OptimizationStatus::Pending])->save();

    OptimizeModel::dispatchSync($model->id, $model->checksum_sha256);

    Queue::assertPushed(BuildHdCopy::class, fn (BuildHdCopy $job) => $job->modelId === $model->id
        && $job->forChecksum === $model->checksum_sha256);
});

it('queues HD copies for large models that lack one', function () {
    Queue::fake();
    $large = largeModel($this->original);
    HomeModel::factory()->withFile()->create(); // small demo model

    $this->artisan('models:hd-copies')->assertSuccessful();

    Queue::assertPushed(BuildHdCopy::class, 1);
    Queue::assertPushed(BuildHdCopy::class, fn (BuildHdCopy $job) => $job->modelId === $large->id);
});

describe('API', function () {
    beforeEach(function () {
        fakeHdTools($this->hd);
        $this->model = buildHd(largeModel($this->original));
        $this->user = User::factory()->create();
        $this->model->users()->attach($this->user);
    });

    it('describes the HD copy beside the light one', function () {
        Sanctum::actingAs($this->user);

        $this->getJson("/api/v1/models/{$this->model->id}")
            ->assertOk()
            ->assertJsonPath('data.hd.size', strlen($this->hd))
            ->assertJsonPath('data.hd.checksum_sha256', hash('sha256', $this->hd))
            // The main fields still describe the light copy.
            ->assertJsonPath('data.file_size', strlen($this->original))
            ->assertJsonPath('data.checksum_sha256', hash('sha256', $this->original));
    });

    it('hands out a link to the HD file only when asked for it', function () {
        Sanctum::actingAs($this->user);

        $light = $this->getJson("/api/v1/models/{$this->model->id}/download")->assertOk()->json('data');
        $hd = $this->getJson("/api/v1/models/{$this->model->id}/download?variant=hd")->assertOk()->json('data');

        expect($light['variant'])->toBe('light')
            ->and($light['size'])->toBe(strlen($this->original))
            ->and($hd['variant'])->toBe('hd')
            ->and($hd['size'])->toBe(strlen($this->hd))
            ->and($hd['checksum_sha256'])->toBe(hash('sha256', $this->hd));

        app('auth')->forgetGuards();

        $response = $this->get($hd['url'])->assertOk()
            ->assertHeader('ETag', '"'.hash('sha256', $this->hd).'"');
        expect($response->baseResponse->getFile()->getContent())->toBe($this->hd);

        expect($this->get($light['url'])->assertOk()->baseResponse->getFile()->getContent())->toBe($this->original);
    });

    it('does not let a light link be turned into an HD one', function () {
        Sanctum::actingAs($this->user);
        $light = $this->getJson("/api/v1/models/{$this->model->id}/download")->json('data.url');
        app('auth')->forgetGuards();

        $this->getJson($light.'&variant=hd')->assertForbidden()->assertJsonPath('code', 'invalid_signature');
    });

    it('answers 404 for the HD variant when there is no HD copy', function () {
        $this->model->forceFill(['hd_for' => str_repeat('c', 64)])->save();
        Sanctum::actingAs($this->user);

        $this->getJson("/api/v1/models/{$this->model->id}")->assertJsonPath('data.hd', null);
        $this->getJson("/api/v1/models/{$this->model->id}/download?variant=hd")->assertNotFound();

        $stale = URL::temporarySignedRoute('api.v1.models.file', now()->addHour(), [
            'id' => $this->model->id, 'user' => $this->user->id, 'variant' => 'hd',
        ]);
        app('auth')->forgetGuards();
        $this->getJson($stale)->assertNotFound();
    });
});
