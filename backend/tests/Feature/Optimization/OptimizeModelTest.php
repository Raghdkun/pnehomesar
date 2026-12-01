<?php

use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use App\Jobs\OptimizeModel;
use App\Models\HomeModel;
use App\Models\User;
use App\Services\ModelFileStore;
use Database\Seeders\Support\MinimalGlb;
use Illuminate\Process\PendingProcess;
use Illuminate\Support\Facades\Process;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');

    // Anything over 2000 bytes counts as "large" in these tests.
    config(['optimizer.enabled' => true, 'optimizer.min_size' => 2000]);

    // The walk map and HD copy that follow optimisation have their own tests.
    config(['optimizer.walk_map.enabled' => false, 'optimizer.hd.enabled' => false]);

    $this->original = MinimalGlb::ofSize(8000);
    $this->light = MinimalGlb::box();
});

/**
 * A model whose stored original is the 8000-byte GLB, waiting to be optimised.
 */
function modelAwaitingOptimization(string $bytes, array $attributes = []): HomeModel
{
    $model = HomeModel::factory()->processing()->create($attributes);
    $path = $model->id.'/'.Str::uuid().'.glb';
    Storage::disk('models')->put($path, $bytes);

    $model->forceFill([
        'file_path' => $path,
        'file_size' => strlen($bytes),
        'checksum_sha256' => hash('sha256', $bytes),
        'optimization_status' => OptimizationStatus::Pending,
    ])->save();

    return $model;
}

/**
 * Stand in for the glTF Transform CLI: write $output where it was asked to.
 */
function fakeOptimizer(?string $output, int $exitCode = 0, string $error = '', ?Closure $during = null): void
{
    Process::fake(function (PendingProcess $process) use ($output, $exitCode, $error, $during) {
        // Only ever write where the optimiser itself was told to write.
        if ($output !== null && ($process->command[1] ?? null) === 'optimize') {
            file_put_contents($process->command[3], $output);
        }

        $during?->__invoke();

        return Process::result(errorOutput: $error, exitCode: $exitCode);
    });
}

function runOptimization(HomeModel $model): HomeModel
{
    OptimizeModel::dispatchSync($model->id, $model->checksum_sha256);

    return $model->refresh();
}

it('makes a phone-sized copy and keeps the original', function () {
    fakeOptimizer($this->light);
    $model = runOptimization(modelAwaitingOptimization($this->original));

    expect($model->optimization_status)->toBe(OptimizationStatus::Done)
        ->and($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->optimized_size)->toBe(strlen($this->light))
        ->and($model->optimized_checksum_sha256)->toBe(hash('sha256', $this->light))
        ->and(Storage::disk('models')->get($model->optimized_path))->toBe($this->light)
        // The original is untouched.
        ->and($model->file_size)->toBe(8000)
        ->and(Storage::disk('models')->get($model->file_path))->toBe($this->original)
        // Phones get the light copy.
        ->and($model->deliveryPath())->toBe($model->optimized_path)
        ->and($model->deliverySize())->toBe(strlen($this->light))
        ->and($model->deliveryChecksum())->toBe(hash('sha256', $this->light));
});

it('runs the optimiser with settings phones can read', function () {
    config(['optimizer.texture_size' => 512, 'optimizer.simplify_ratio' => 0.1, 'optimizer.memory_mb' => 4096]);
    fakeOptimizer($this->light);

    $model = runOptimization(modelAwaitingOptimization($this->original));

    Process::assertRan(function (PendingProcess $process) use ($model) {
        $command = $process->command;

        return $command[1] === 'optimize'
            && $command[2] === Storage::disk('models')->path($model->file_path)
            // No Draco, Meshopt or instancing: the iOS AR loader cannot read them.
            && array_slice($command, array_search('--compress', $command), 2) === ['--compress', 'false']
            && array_slice($command, array_search('--instance', $command), 2) === ['--instance', 'false']
            && array_slice($command, array_search('--texture-size', $command), 2) === ['--texture-size', '512']
            && array_slice($command, array_search('--simplify-ratio', $command), 2) === ['--simplify-ratio', '0.1']
            && $process->environment['NODE_OPTIONS'] === '--max-old-space-size=4096';
    });
});

it('skips files that are already small enough', function () {
    Process::fake();
    $model = runOptimization(modelAwaitingOptimization(MinimalGlb::ofSize(1600)));

    Process::assertNothingRan();

    expect($model->optimization_status)->toBe(OptimizationStatus::Skipped)
        ->and($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->deliveryPath())->toBe($model->file_path)
        ->and($model->deliverySize())->toBe(1600);
});

it('skips everything when the optimiser is turned off', function () {
    config(['optimizer.enabled' => false]);
    Process::fake();

    $model = runOptimization(modelAwaitingOptimization($this->original));

    Process::assertNothingRan();
    expect($model->optimization_status)->toBe(OptimizationStatus::Skipped)
        ->and($model->status)->toBe(HomeModelStatus::Draft);
});

it('discards a result that is not smaller than the original', function () {
    fakeOptimizer(MinimalGlb::ofSize(8000));
    $model = runOptimization(modelAwaitingOptimization($this->original));

    expect($model->optimization_status)->toBe(OptimizationStatus::Skipped)
        ->and($model->optimized_path)->toBeNull()
        ->and(Storage::disk('models')->allFiles())->toHaveCount(1);
});

it('falls back to the original when the optimiser fails, and says why', function () {
    fakeOptimizer(null, exitCode: 1, error: 'JavaScript heap out of memory');
    $model = runOptimization(modelAwaitingOptimization($this->original));

    expect($model->optimization_status)->toBe(OptimizationStatus::Failed)
        ->and($model->optimization_error)->toContain('heap out of memory')
        // Not stuck: the admin can still review and publish.
        ->and($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->deliveryPath())->toBe($model->file_path)
        ->and($model->deliverySize())->toBe(8000);
});

it('rejects optimiser output that is not a valid GLB', function () {
    fakeOptimizer(str_repeat('not a glb ', 50));
    $model = runOptimization(modelAwaitingOptimization($this->original));

    expect($model->optimization_status)->toBe(OptimizationStatus::Failed)
        ->and($model->optimized_path)->toBeNull()
        ->and(Storage::disk('models')->allFiles())->toHaveCount(1);
});

it('does not leave a model stuck when the worker dies', function () {
    $model = modelAwaitingOptimization($this->original);

    (new OptimizeModel($model->id, $model->checksum_sha256))->failed(new RuntimeException('killed'));

    expect($model->refresh()->optimization_status)->toBe(OptimizationStatus::Failed)
        ->and($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->optimization_error)->toContain('time or memory');
});

it('discards the result if the file was replaced while it ran', function () {
    $model = modelAwaitingOptimization($this->original);

    fakeOptimizer($this->light, during: fn () => $model->forceFill(['checksum_sha256' => str_repeat('c', 64)])->save());

    OptimizeModel::dispatchSync($model->id, hash('sha256', $this->original));
    $model->refresh();

    expect($model->optimized_path)->toBeNull()
        ->and($model->optimization_status)->toBe(OptimizationStatus::Pending)
        ->and(Storage::disk('models')->allFiles())->toHaveCount(1);
});

it('ignores a run for a file that is no longer current', function () {
    Process::fake();
    $model = modelAwaitingOptimization($this->original);

    OptimizeModel::dispatchSync($model->id, str_repeat('0', 64));

    Process::assertNothingRan();
    expect($model->refresh()->optimization_status)->toBe(OptimizationStatus::Pending);
});

it('keeps a published model published when it is optimised again', function () {
    fakeOptimizer($this->light);
    $model = modelAwaitingOptimization($this->original);
    $model->forceFill(['status' => HomeModelStatus::Published, 'published_at' => now()])->save();

    expect(runOptimization($model)->status)->toBe(HomeModelStatus::Published);
});

describe('through the upload flow', function () {
    beforeEach(function () {
        config(['uploads.min_chunk_size' => 64, 'uploads.max_chunk_size' => 4096]);
        $this->admin = User::factory()->admin()->create();
        $this->actingAs($this->admin);
    });

    function uploadAll(string $bytes, array $overrides = []): string
    {
        $id = test()->postJson(route('uploads.store'), uploadPayload($bytes, 1024, $overrides))->json('id');

        foreach (str_split($bytes, 1024) as $index => $chunk) {
            putChunk($id, $index, $chunk)->assertOk();
        }

        test()->postJson(route('uploads.finish', $id))->assertAccepted();

        return $id;
    }

    it('keeps the model in processing until the phone-sized copy is ready', function () {
        fakeOptimizer($this->light);
        Queue::fake([OptimizeModel::class]);

        $sessionId = uploadAll($this->original);
        $model = HomeModel::query()->sole();

        // Assembled and verified, but not yet publishable.
        expect($model->status)->toBe(HomeModelStatus::Processing)
            ->and($model->optimization_status)->toBe(OptimizationStatus::Pending);

        $this->getJson(route('uploads.show', $sessionId))
            ->assertJsonPath('status', 'completed')
            ->assertJsonPath('model_status', 'processing');

        $this->post(route('models.publish', $model))->assertSessionHasErrors('status');

        Queue::assertPushed(OptimizeModel::class, fn ($job) => $job->modelId === $model->id
            && $job->forChecksum === hash('sha256', $this->original));
    });

    it('optimises a large upload end to end', function () {
        fakeOptimizer($this->light);

        uploadAll($this->original);
        $model = HomeModel::query()->sole();

        expect($model->status)->toBe(HomeModelStatus::Draft)
            ->and($model->optimization_status)->toBe(OptimizationStatus::Done)
            ->and($model->file_size)->toBe(8000)
            ->and($model->deliverySize())->toBe(strlen($this->light));
    });

    it('replacing the file removes the old phone-sized copy', function () {
        fakeOptimizer($this->light);
        uploadAll($this->original);
        $model = HomeModel::query()->sole();
        $oldOptimized = $model->optimized_path;

        // A different, even lighter result for the replacement.
        $replacement = MinimalGlb::ofSize(12000);
        fakeOptimizer(MinimalGlb::box(4, 3, 4));
        uploadAll($replacement, ['home_model_id' => $model->id]);
        $model->refresh();

        expect(Storage::disk('models')->exists($oldOptimized))->toBeFalse()
            ->and($model->optimized_path)->not->toBe($oldOptimized)
            ->and($model->optimization_status)->toBe(OptimizationStatus::Done)
            ->and($model->file_size)->toBe(12000)
            ->and(Storage::disk('models')->allFiles())->toHaveCount(2);
    });
});

describe('what phones and the dashboard receive', function () {
    beforeEach(function () {
        fakeOptimizer($this->light);
        $this->model = runOptimization(modelAwaitingOptimization($this->original));
        $this->model->forceFill(['status' => HomeModelStatus::Published, 'published_at' => now()])->save();
        $this->user = User::factory()->create();
        $this->model->users()->attach($this->user);
    });

    it('the API describes and serves the phone-sized copy', function () {
        Sanctum::actingAs($this->user);

        $this->getJson('/api/v1/models/'.$this->model->id)
            ->assertJsonPath('data.file_size', strlen($this->light))
            ->assertJsonPath('data.checksum_sha256', hash('sha256', $this->light));

        $link = $this->getJson('/api/v1/models/'.$this->model->id.'/download')
            ->assertJsonPath('data.size', strlen($this->light))
            ->assertJsonPath('data.checksum_sha256', hash('sha256', $this->light))
            ->json('data.url');

        app('auth')->forgetGuards();

        $response = $this->get($link)->assertOk()
            ->assertHeader('ETag', '"'.hash('sha256', $this->light).'"');

        expect($response->baseResponse->getFile()->getContent())->toBe($this->light);
    });

    it('the dashboard previews the phone-sized copy and can still fetch the original', function () {
        $this->actingAs(User::factory()->admin()->create());

        $preview = $this->get(route('models.file', $this->model))->assertOk();
        $original = $this->get(route('models.file', ['model' => $this->model, 'original' => 1]))->assertOk();

        expect($preview->baseResponse->getFile()->getContent())->toBe($this->light)
            ->and($original->baseResponse->getFile()->getContent())->toBe($this->original);
    });

    it('counts both files in storage used', function () {
        expect(app(ModelFileStore::class)->storageUsed())->toBe(8000 + strlen($this->light));
    });

    it('an admin can run the optimisation again', function () {
        Queue::fake();
        $this->actingAs(User::factory()->admin()->create());

        $this->post(route('models.optimize', $this->model))->assertRedirect();

        Queue::assertPushed(OptimizeModel::class, fn ($job) => $job->modelId === $this->model->id);
        // Phones keep the current copy while the new one is made.
        expect($this->model->refresh()->hasOptimizedFile())->toBeTrue();
    });

    it('app users cannot trigger optimisation', function () {
        Queue::fake();

        $this->actingAs($this->user)->postJson(route('models.optimize', $this->model))->assertForbidden();

        Queue::assertNothingPushed();
    });
});

it('refuses to optimise again while a run is pending', function () {
    Queue::fake();
    $model = modelAwaitingOptimization($this->original);

    $this->actingAs(User::factory()->admin()->create())
        ->post(route('models.optimize', $model))
        ->assertSessionHasErrors('optimization');

    Queue::assertNothingPushed();
});
