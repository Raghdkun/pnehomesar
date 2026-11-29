<?php

use App\Models\HomeModel;
use App\Models\User;
use App\Services\ModelFileStore;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');

    $this->user = User::factory()->create();
    $this->other = User::factory()->create();

    $this->mine = HomeModel::factory()->published()->withFile()->create(['name' => 'Cedar Villa', 'bedrooms' => 4, 'area_sqm' => 320]);
    $this->mine->users()->attach($this->user);
    $this->mine->refresh();

    $this->theirs = HomeModel::factory()->published()->withFile()->create(['name' => 'Someone Else']);
    $this->theirs->users()->attach($this->other);

    $this->draft = HomeModel::factory()->withFile()->create(['name' => 'Assigned Draft']);
    $this->draft->users()->attach($this->user);

    $this->unassigned = HomeModel::factory()->published()->withFile()->create(['name' => 'Unassigned']);

    Sanctum::actingAs($this->user);
});

it('lists only published models assigned to the signed-in user', function () {
    $this->getJson('/api/v1/models')
        ->assertOk()
        ->assertJsonCount(1, 'data')
        ->assertJsonPath('data.0.id', $this->mine->id)
        ->assertJsonPath('meta.total', 1)
        ->assertJsonStructure([
            'data' => [['id', 'name', 'description', 'bedrooms', 'area_sqm', 'scale_note', 'file_size', 'checksum_sha256', 'is_large_for_ar', 'thumbnail_url', 'published_at', 'updated_at']],
            'links' => ['first', 'last', 'prev', 'next'],
            'meta' => ['current_page', 'last_page', 'per_page', 'total'],
        ]);
});

it('never exposes storage paths or dashboard-only fields', function () {
    $model = $this->getJson('/api/v1/models/'.$this->mine->id)->assertOk()->json('data');

    expect($model)->not->toHaveKeys(['file_path', 'thumbnail_path', 'uploaded_by', 'status', 'failure_reason', 'original_filename', 'deleted_at'])
        ->and($model['area_sqm'])->toBe(320)
        ->and($model['checksum_sha256'])->toBe($this->mine->checksum_sha256);
});

it('paginates', function () {
    HomeModel::factory()->count(24)->published()->create()->each(fn ($m) => $m->users()->attach($this->user));

    $this->getJson('/api/v1/models')->assertJsonCount(20, 'data')->assertJsonPath('meta.total', 25)->assertJsonPath('meta.last_page', 2);
    $this->getJson('/api/v1/models?page=2')->assertJsonCount(5, 'data');
    $this->getJson('/api/v1/models?per_page=10')->assertJsonCount(10, 'data')->assertJsonPath('meta.per_page', 10);
    $this->getJson('/api/v1/models?per_page=500')->assertUnprocessable()->assertJsonPath('code', 'validation_failed');
});

it('lists models with a fixed number of queries', function () {
    HomeModel::factory()->count(15)->published()->create()->each(fn ($m) => $m->users()->attach($this->user));

    DB::enableQueryLog();
    $this->getJson('/api/v1/models')->assertOk();

    // Token lookup and update, count, page: no query per model.
    expect(count(DB::getQueryLog()))->toBeLessThanOrEqual(5);
});

it('shows an assigned published model', function () {
    $this->getJson('/api/v1/models/'.$this->mine->id)
        ->assertOk()
        ->assertJsonPath('data.name', 'Cedar Villa')
        ->assertJsonPath('data.bedrooms', 4);
});

it('answers 404 for every model the user may not see', function (string $which) {
    $id = match ($which) {
        'not assigned' => $this->theirs->id,
        'assigned but draft' => $this->draft->id,
        'published but unassigned' => $this->unassigned->id,
        'missing' => 999_999,
    };

    foreach (['', '/download', '/thumbnail'] as $suffix) {
        $this->getJson("/api/v1/models/{$id}{$suffix}")
            ->assertNotFound()
            ->assertExactJson(['message' => 'Not found.', 'code' => 'not_found']);
    }
})->with(['not assigned', 'assigned but draft', 'published but unassigned', 'missing']);

it('hides a model as soon as it is unpublished, unassigned or deleted', function (Closure $change) {
    $this->getJson('/api/v1/models/'.$this->mine->id)->assertOk();

    $change($this->mine, $this->user);

    $this->getJson('/api/v1/models/'.$this->mine->id)->assertNotFound();
    $this->getJson('/api/v1/models')->assertJsonCount(0, 'data');
})->with([
    'unpublished' => [fn (HomeModel $m) => $m->forceFill(['status' => 'draft'])->save()],
    'unassigned' => [fn (HomeModel $m, User $u) => $m->users()->detach($u)],
    'deleted' => [fn (HomeModel $m) => $m->delete()],
]);

it('returns a short-lived signed download URL with size and checksum', function () {
    config(['api.download_url_ttl' => 30]);
    $this->freezeTime();

    $data = $this->getJson('/api/v1/models/'.$this->mine->id.'/download')
        ->assertOk()
        ->assertJsonStructure(['data' => ['url', 'expires_at', 'filename', 'size', 'checksum_sha256', 'content_type']])
        ->json('data');

    expect($data['size'])->toBe($this->mine->file_size)
        ->and($data['checksum_sha256'])->toBe($this->mine->checksum_sha256)
        ->and($data['content_type'])->toBe('model/gltf-binary')
        ->and($data['expires_at'])->toBe(now()->addMinutes(30)->toIso8601String())
        ->and($data['url'])->toContain('/api/v1/models/'.$this->mine->id.'/file')
        ->toContain('signature=')
        ->toContain('expires=')
        // The storage path must never leak into the URL.
        ->not->toContain($this->mine->file_path);
});

it('serves a thumbnail only for a visible model', function () {
    $path = app(ModelFileStore::class)->storeThumbnail($this->mine, UploadedFile::fake()->image('t.jpg', 400, 300));
    $this->mine->forceFill(['thumbnail_path' => $path])->save();

    $url = $this->getJson('/api/v1/models/'.$this->mine->id)->json('data.thumbnail_url');

    expect($url)->toContain('/api/v1/models/'.$this->mine->id.'/thumbnail?v=');

    $this->get($url)->assertOk()->assertHeader('Content-Type', 'image/jpeg');

    Sanctum::actingAs($this->other);
    $this->getJson($url)->assertNotFound();
});

it('flags large models so the app can warn before AR', function () {
    config(['uploads.large_model_warning_size' => 10]);

    $this->getJson('/api/v1/models/'.$this->mine->id)->assertJsonPath('data.is_large_for_ar', true);
});
