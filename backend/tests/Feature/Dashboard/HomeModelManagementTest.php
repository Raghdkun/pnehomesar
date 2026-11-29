<?php

use App\Enums\HomeModelStatus;
use App\Jobs\DeleteModelFiles;
use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Models\User;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;
use Inertia\Testing\AssertableInertia as Assert;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');
    $this->admin = User::factory()->admin()->create();
    $this->actingAs($this->admin);
});

it('lists models with search and status filter', function () {
    HomeModel::factory()->count(13)->create();
    HomeModel::factory()->published()->create(['name' => 'Cedar Villa']);
    HomeModel::factory()->failed()->create(['name' => 'Broken Upload']);

    $this->get(route('models.index'))
        ->assertInertia(fn (Assert $page) => $page->component('models/index')->has('models.data', 12)->where('models.meta.total', 15));

    $this->get(route('models.index', ['search' => 'cedar']))
        ->assertInertia(fn (Assert $page) => $page->has('models.data', 1)->where('models.data.0.name', 'Cedar Villa'));

    $this->get(route('models.index', ['status' => 'failed']))
        ->assertInertia(fn (Assert $page) => $page->has('models.data', 1)->where('models.data.0.failure_reason', 'The file is not a valid GLB.'));

    $this->get(route('models.index', ['status' => 'nonsense']))->assertSessionHasErrors('status');
});

it('shows the upload page with limits from configuration', function () {
    config(['uploads.chunk_size' => 5 * 1024 * 1024, 'uploads.parallel_chunks' => 2]);

    $this->get(route('models.create'))
        ->assertInertia(fn (Assert $page) => $page
            ->component('models/upload')
            ->where('uploadConfig.chunkSize', 5 * 1024 * 1024)
            ->where('uploadConfig.parallelChunks', 2)
            ->where('uploadConfig.maxSize', 2 * 1024 ** 3));
});

it('shows a model with its assigned users and file link', function () {
    $model = HomeModel::factory()->withFile()->create();
    $user = User::factory()->create();
    $model->users()->attach($user);

    $this->get(route('models.show', $model))
        ->assertInertia(fn (Assert $page) => $page
            ->component('models/show')
            ->where('model.id', $model->id)
            ->where('model.has_file', true)
            ->where('model.users_count', 1)
            ->where('fileUrl', route('models.file', $model))
            ->where('assignedUserIds', [$user->id])
            ->where('activeUpload', null));
});

it('flags very large models', function () {
    config(['uploads.large_model_warning_size' => 1000]);
    $model = HomeModel::factory()->create(['file_size' => 5000]);

    $this->get(route('models.show', $model))
        ->assertInertia(fn (Assert $page) => $page->where('model.is_large_for_ar', true));
});

it('updates model details but never status or file fields', function () {
    $model = HomeModel::factory()->create();
    $path = $model->file_path;

    $this->put(route('models.update', $model), [
        'name' => 'Renamed', 'description' => 'Two floors', 'bedrooms' => 5, 'area_sqm' => 210.5, 'scale_note' => '1:1',
        'status' => 'published', 'file_path' => '../../etc/passwd', 'file_size' => 1,
    ])->assertRedirect();

    $model->refresh();

    expect($model->name)->toBe('Renamed')
        ->and($model->bedrooms)->toBe(5)
        ->and($model->area_sqm)->toBe('210.50')
        ->and($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->file_path)->toBe($path);
});

it('validates model details', function () {
    $model = HomeModel::factory()->create();

    $this->put(route('models.update', $model), ['name' => '', 'bedrooms' => -1, 'area_sqm' => 'big'])
        ->assertSessionHasErrors(['name', 'bedrooms', 'area_sqm']);
});

it('publishes and unpublishes a draft', function () {
    $model = HomeModel::factory()->withFile()->create();

    $this->post(route('models.publish', $model))->assertRedirect();
    expect($model->refresh()->status)->toBe(HomeModelStatus::Published)
        ->and($model->published_at)->not->toBeNull();

    $this->delete(route('models.unpublish', $model))->assertRedirect();
    expect($model->refresh()->status)->toBe(HomeModelStatus::Draft)
        ->and($model->published_at)->toBeNull();
});

it('refuses to publish a model that is not a processed draft', function (string $state) {
    $model = HomeModel::factory()->{$state}()->create();

    $this->post(route('models.publish', $model))->assertSessionHasErrors('status');

    expect($model->refresh()->isPublished())->toBeFalse();
})->with(['processing', 'failed']);

it('uploads, replaces and removes a thumbnail', function () {
    $model = HomeModel::factory()->create();

    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->image('a.jpg', 800, 600)])
        ->assertRedirect();
    $first = $model->refresh()->thumbnail_path;
    Storage::disk('models')->assertExists($first);

    $this->get(route('models.thumbnail.show', $model))->assertOk()->assertHeader('Content-Type', 'image/jpeg');

    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->image('b.png', 800, 600)]);
    $second = $model->refresh()->thumbnail_path;

    Storage::disk('models')->assertMissing($first);
    Storage::disk('models')->assertExists($second);

    $this->delete(route('models.thumbnail.destroy', $model))->assertRedirect();

    Storage::disk('models')->assertMissing($second);
    expect($model->refresh()->thumbnail_path)->toBeNull();
    $this->get(route('models.thumbnail.show', $model))->assertNotFound();
});

it('rejects thumbnails that are not reasonable images', function () {
    $model = HomeModel::factory()->create();

    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->create('a.pdf', 100, 'application/pdf')])
        ->assertSessionHasErrors('thumbnail');
    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->image('a.svg')])
        ->assertSessionHasErrors('thumbnail');
    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->image('big.jpg', 800, 600)->size(6000)])
        ->assertSessionHasErrors('thumbnail');
    $this->post(route('models.thumbnail.store', $model), ['thumbnail' => UploadedFile::fake()->image('tiny.jpg', 50, 50)])
        ->assertSessionHasErrors('thumbnail');
});

it('serves the GLB to admins for the 3D preview with range support', function () {
    $model = HomeModel::factory()->withFile()->create();
    $model->refresh();

    $this->get(route('models.file', $model))
        ->assertOk()
        ->assertHeader('Content-Type', 'model/gltf-binary')
        ->assertHeader('Accept-Ranges', 'bytes');

    $this->get(route('models.file', $model), ['Range' => 'bytes=0-3'])
        ->assertStatus(206)
        ->assertHeader('Content-Range', 'bytes 0-3/'.$model->file_size);
});

it('hands the file to nginx when X-Accel-Redirect is enabled', function () {
    config(['uploads.accel_redirect.enabled' => true]);
    $model = HomeModel::factory()->withFile()->create();
    $model->refresh();

    $response = $this->get(route('models.file', $model))
        ->assertOk()
        ->assertHeader('X-Accel-Redirect', '/_protected/models/'.$model->file_path)
        ->assertHeader('Content-Type', 'model/gltf-binary');

    expect($response->getContent())->toBe('');
});

it('returns 404 for the file of a model that has none', function () {
    $this->get(route('models.file', HomeModel::factory()->processing()->create()))->assertNotFound();
});

it('deletes a model, hides it at once and removes its files on the queue', function () {
    Queue::fake();
    $model = HomeModel::factory()->published()->withFile()->create();
    $user = User::factory()->create();
    $model->users()->attach($user);

    $this->delete(route('models.destroy', $model))->assertRedirect(route('models.index'));

    expect(HomeModel::query()->count())->toBe(0)
        ->and(HomeModel::query()->visibleTo($user)->count())->toBe(0)
        ->and($user->homeModels()->count())->toBe(0);

    Queue::assertPushed(DeleteModelFiles::class, fn ($job) => $job->modelId === $model->id);
});

it('removes the stored files when the delete job runs', function () {
    $model = HomeModel::factory()->withFile()->create();
    $model->refresh();
    Storage::disk('models')->put($model->id.'/thumb-x.jpg', 'img');

    $this->delete(route('models.destroy', $model));

    expect(Storage::disk('models')->allFiles())->toBeEmpty()
        ->and(HomeModel::onlyTrashed()->find($model->id)->file_path)->toBeNull();
});

it('refuses to delete a model while its file is being processed', function () {
    $model = HomeModel::factory()->processing()->create();
    UploadSession::factory()->create(['home_model_id' => $model->id, 'user_id' => $this->admin->id, 'status' => 'assembling']);

    $this->delete(route('models.destroy', $model))->assertSessionHasErrors('model');

    expect(HomeModel::query()->count())->toBe(1);
});

it('cancels an unfinished upload when its model is deleted', function () {
    $session = UploadSession::factory()->create(['user_id' => $this->admin->id]);
    Storage::disk('chunks')->put($session->chunkPath(0), 'glTF');

    $this->delete(route('models.destroy', $session->home_model_id))->assertRedirect();

    expect(Storage::disk('chunks')->allFiles())->toBeEmpty()
        ->and(HomeModel::withTrashed()->count())->toBe(0);
});

it('shows a replacement upload in progress on the model page', function () {
    $model = HomeModel::factory()->withFile()->create();
    $session = UploadSession::factory()->create(['home_model_id' => $model->id, 'user_id' => $this->admin->id, 'received_chunks' => [0]]);

    $this->get(route('models.show', $model))
        ->assertInertia(fn (Assert $page) => $page
            ->where('activeUpload.id', $session->id)
            ->where('activeUpload.received_chunks', [0]));
});

it('keeps app users out of model management', function (string $method, string $route) {
    $model = HomeModel::factory()->withFile()->create();
    $this->actingAs(User::factory()->create());

    $this->json($method, route($route, in_array($route, ['models.index', 'models.create']) ? [] : $model))
        ->assertForbidden();

    expect($model->refresh()->trashed())->toBeFalse();
})->with([
    ['GET', 'models.index'], ['GET', 'models.create'], ['GET', 'models.show'], ['PUT', 'models.update'],
    ['DELETE', 'models.destroy'], ['POST', 'models.publish'], ['DELETE', 'models.unpublish'],
    ['GET', 'models.file'], ['GET', 'models.thumbnail.show'], ['POST', 'models.thumbnail.store'], ['PUT', 'models.users'],
]);

it('never serves model files to guests', function () {
    $model = HomeModel::factory()->published()->withFile()->create();
    auth()->logout();

    $this->get(route('models.file', $model))->assertRedirect(route('login'));
    // Not reachable through the public storage path either.
    expect($this->get('/storage/'.$model->refresh()->file_path)->status())->toBeIn([403, 404]);
});
