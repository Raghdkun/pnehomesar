<?php

use App\Enums\OptimizationStatus;
use App\Jobs\BuildWalkMap;
use App\Jobs\OptimizeModel;
use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Process\PendingProcess;
use Illuminate\Support\Facades\Process;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');

    config(['optimizer.hd.enabled' => false]);

    $this->map = 'PNEC'.str_repeat("\0", 60);
});

/**
 * Stand in for the Node script: write $output where it was asked to.
 */
function fakeWalkMapScript(?string $output, int $exitCode = 0): void
{
    Process::fake(function (PendingProcess $process) use ($output, $exitCode) {
        $command = (array) $process->command;

        // Only ever write where the script itself was told to write.
        if ($output !== null && str_ends_with((string) ($command[2] ?? ''), 'collision.mjs')) {
            file_put_contents($command[5], $output);
        }

        return Process::result(
            output: '{"source_triangles":1000,"triangles":120}',
            errorOutput: $exitCode === 0 ? '' : 'boom',
            exitCode: $exitCode,
        );
    });
}

function builtModel(): HomeModel
{
    $model = HomeModel::factory()->published()->withFile()->create();
    BuildWalkMap::dispatchSync($model->id, $model->deliveryChecksum());

    return $model->refresh();
}

it('makes a walk map from the file phones download', function () {
    fakeWalkMapScript($this->map);

    $model = builtModel();

    expect($model->hasWalkMap())->toBeTrue()
        ->and($model->walk_map_size)->toBe(strlen($this->map))
        ->and($model->walk_map_for)->toBe($model->deliveryChecksum())
        ->and(Storage::disk('models')->get($model->walk_map_path))->toBe($this->map)
        ->and($model->walk_map_path)->toStartWith($model->id.'/');

    Process::assertRan(function (PendingProcess $process) use ($model) {
        $command = (array) $process->command;

        return str_ends_with($command[2], 'resources/node/collision.mjs')
            && $command[4] === Storage::disk('models')->path($model->file_path)
            && $command[6] === '0.1'
            && $command[7] === 'door';
    });
});

it('uses the settings for detail and for what to leave out', function () {
    config(['optimizer.walk_map.cell' => 0.2, 'optimizer.walk_map.skip' => 'door|gate']);
    fakeWalkMapScript($this->map);

    builtModel();

    Process::assertRan(fn (PendingProcess $process) => array_slice((array) $process->command, 6, 2) === ['0.2', 'door|gate']);
});

it('leaves the model untouched when the map cannot be made', function () {
    fakeWalkMapScript(null, exitCode: 1);

    $model = builtModel();

    expect($model->hasWalkMap())->toBeFalse()
        ->and($model->walk_map_path)->toBeNull()
        ->and($model->isPublished())->toBeTrue();
});

it('does nothing when turned off, for a stale request, or for a huge file', function (Closure $arrange) {
    Process::fake();
    $model = HomeModel::factory()->withFile()->create();
    $checksum = $arrange($model) ?? $model->deliveryChecksum();

    BuildWalkMap::dispatchSync($model->id, $checksum);

    Process::assertNothingRan();
    expect($model->refresh()->walk_map_path)->toBeNull();
})->with([
    'turned off' => [fn () => config(['optimizer.walk_map.enabled' => false])],
    'file replaced since' => [fn () => str_repeat('0', 64)],
    'too large' => [fn () => config(['optimizer.walk_map.max_source_size' => 10])],
]);

it('replaces the previous map and removes its file', function () {
    fakeWalkMapScript($this->map);
    $model = builtModel();
    $first = $model->walk_map_path;

    fakeWalkMapScript($this->map.'more');
    BuildWalkMap::dispatchSync($model->id, $model->deliveryChecksum());
    $model->refresh();

    expect($model->walk_map_path)->not->toBe($first)
        ->and(Storage::disk('models')->exists($first))->toBeFalse()
        ->and($model->walk_map_size)->toBe(strlen($this->map) + 4);
});

it('never serves a map made for an earlier file', function () {
    fakeWalkMapScript($this->map);
    $model = builtModel();

    // The file was replaced; its map has not been rebuilt yet.
    $model->forceFill(['checksum_sha256' => str_repeat('b', 64)])->save();

    $user = User::factory()->create();
    $model->users()->attach($user);
    Sanctum::actingAs($user);

    expect($model->refresh()->hasWalkMap())->toBeFalse();
    $this->getJson("/api/v1/models/{$model->id}")->assertOk()->assertJsonPath('data.walk_map', null);
    $this->get("/api/v1/models/{$model->id}/walk-map")->assertNotFound();
});

it('is queued once optimisation has settled, whatever the outcome', function () {
    config(['optimizer.enabled' => true, 'optimizer.min_size' => 10_000_000]);
    Queue::fake([BuildWalkMap::class]);

    $model = HomeModel::factory()->processing()->withFile()->create();
    $model->forceFill(['optimization_status' => OptimizationStatus::Pending])->save();

    OptimizeModel::dispatchSync($model->id, $model->checksum_sha256);

    Queue::assertPushed(
        BuildWalkMap::class,
        fn (BuildWalkMap $job) => $job->modelId === $model->id && $job->forChecksum === $model->refresh()->deliveryChecksum(),
    );
});

describe('API', function () {
    beforeEach(function () {
        fakeWalkMapScript($this->map);
        $this->model = builtModel();
        $this->user = User::factory()->create();
        $this->model->users()->attach($this->user);
    });

    it('tells the app where the map is and how big', function () {
        Sanctum::actingAs($this->user);

        $data = $this->getJson("/api/v1/models/{$this->model->id}")->assertOk()->json('data.walk_map');

        expect($data['size'])->toBe(strlen($this->map))
            ->and($data['url'])->toContain("/api/v1/models/{$this->model->id}/walk-map?v=");

        $this->getJson('/api/v1/models')->assertOk()->assertJsonPath('data.0.walk_map.size', strlen($this->map));
    });

    it('serves the map to an assigned user', function () {
        Sanctum::actingAs($this->user);

        $response = $this->get("/api/v1/models/{$this->model->id}/walk-map")->assertOk();

        expect($response->baseResponse->getFile()->getContent())->toBe($this->map);
    });

    it('refuses everyone else', function () {
        $this->getJson("/api/v1/models/{$this->model->id}/walk-map")->assertUnauthorized();

        Sanctum::actingAs(User::factory()->create());
        $this->getJson("/api/v1/models/{$this->model->id}/walk-map")->assertNotFound();
    });

    it('is not available for an unpublished model', function () {
        $this->delete(route('models.unpublish', $this->model));
        $this->model->forceFill(['status' => 'draft', 'published_at' => null])->save();

        Sanctum::actingAs($this->user);
        $this->getJson("/api/v1/models/{$this->model->id}/walk-map")->assertNotFound();
    });
});

it('queues maps for models that lack one', function () {
    Queue::fake();
    fakeWalkMapScript($this->map);

    $missing = HomeModel::factory()->withFile()->create();
    HomeModel::factory()->processing()->create(['file_path' => null, 'checksum_sha256' => null]); // no file yet
    $has = HomeModel::factory()->withFile()->create();
    $has->forceFill(['walk_map_path' => 'x', 'walk_map_size' => 1, 'walk_map_for' => $has->deliveryChecksum()])->save();

    $this->artisan('models:walk-maps')->assertSuccessful();
    Queue::assertPushed(BuildWalkMap::class, 1);
    Queue::assertPushed(BuildWalkMap::class, fn (BuildWalkMap $job) => $job->modelId === $missing->id);

    $this->artisan('models:walk-maps --force')->assertSuccessful();
    // The one already waiting is not queued twice; the existing map is rebuilt.
    Queue::assertPushed(BuildWalkMap::class, fn (BuildWalkMap $job) => $job->modelId === $has->id);
});
