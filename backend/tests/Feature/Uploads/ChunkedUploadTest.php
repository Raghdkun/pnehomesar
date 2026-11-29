<?php

use App\Enums\HomeModelStatus;
use App\Enums\UploadSessionStatus;
use App\Jobs\AssembleUpload;
use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Models\User;
use App\Services\GlbInspector;
use App\Services\ModelFileStore;
use Database\Seeders\Support\MinimalGlb;
use Illuminate\Support\Facades\Queue;
use Illuminate\Support\Facades\Storage;

beforeEach(function () {
    Storage::fake('models');
    Storage::fake('chunks');

    // Small chunks keep the tests fast; production defaults are megabytes.
    config(['uploads.min_chunk_size' => 64, 'uploads.max_chunk_size' => 4096]);

    $this->admin = User::factory()->admin()->create();
    $this->glb = MinimalGlb::ofSize(2000);
    $this->chunkSize = 512;
    $this->chunks = str_split($this->glb, $this->chunkSize); // 4 chunks, last one 464 bytes
});

function startUpload(string $bytes, int $chunkSize, array $overrides = []): UploadSession
{
    $id = test()->postJson(route('uploads.store'), uploadPayload($bytes, $chunkSize, $overrides))
        ->assertSuccessful()
        ->json('id');

    return UploadSession::query()->findOrFail($id);
}

it('uploads a file in chunks and processes it on the queue', function () {
    $this->actingAs($this->admin);

    $session = startUpload($this->glb, $this->chunkSize, ['name' => 'Cedar Villa']);
    $model = $session->homeModel;

    expect($model->status)->toBe(HomeModelStatus::Processing)
        ->and($model->name)->toBe('Cedar Villa')
        ->and($model->uploaded_by)->toBe($this->admin->id);

    foreach ($this->chunks as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }

    $this->getJson(route('uploads.show', $session))
        ->assertOk()
        ->assertJsonPath('received_chunks', [0, 1, 2, 3]);

    $this->postJson(route('uploads.finish', $session))
        ->assertAccepted();

    $model->refresh();

    expect($model->status)->toBe(HomeModelStatus::Draft)
        ->and($model->file_size)->toBe(2000)
        ->and($model->checksum_sha256)->toBe(hash('sha256', $this->glb))
        ->and($model->original_filename)->toBe('house.glb')
        ->and(Storage::disk('models')->get($model->file_path))->toBe($this->glb)
        ->and($session->refresh()->status)->toBe(UploadSessionStatus::Completed)
        ->and(Storage::disk('chunks')->allFiles())->toBeEmpty();
});

it('accepts chunks in any order', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    foreach ([3, 1, 0, 2] as $index) {
        putChunk($session->id, $index, $this->chunks[$index])->assertOk();
    }

    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    expect(Storage::disk('models')->get($session->homeModel->refresh()->file_path))->toBe($this->glb);
});

it('only writes the chunk in the web request and leaves assembly to the queue', function () {
    Queue::fake();
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    foreach ($this->chunks as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }

    $this->postJson(route('uploads.finish', $session))
        ->assertAccepted()
        ->assertJsonPath('status', 'assembling')
        ->assertJsonPath('model_status', 'processing');

    Queue::assertPushed(AssembleUpload::class, fn (AssembleUpload $job) => $job->sessionId === $session->id);

    expect(Storage::disk('models')->allFiles())->toBeEmpty()
        ->and($session->homeModel->refresh()->status)->toBe(HomeModelStatus::Processing);
});

it('resumes after a missing chunk', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    putChunk($session->id, 0, $this->chunks[0])->assertOk();
    putChunk($session->id, 2, $this->chunks[2])->assertOk();

    // Finishing early is refused and says what is missing.
    $this->postJson(route('uploads.finish', $session))
        ->assertConflict()
        ->assertJsonPath('message', 'The upload is not complete: 2 chunk(s) are still missing.');

    // After a reload the dashboard starts again and gets the same session back.
    $resumed = $this->postJson(route('uploads.store'), uploadPayload($this->glb, $this->chunkSize))
        ->assertOk()
        ->assertJsonPath('id', $session->id)
        ->assertJsonPath('received_chunks', [0, 2])
        ->json();

    foreach (array_diff(range(0, 3), $resumed['received_chunks']) as $index) {
        putChunk($session->id, $index, $this->chunks[$index])->assertOk();
    }

    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    expect(Storage::disk('models')->get($session->homeModel->refresh()->file_path))->toBe($this->glb)
        ->and(HomeModel::query()->count())->toBe(1)
        ->and(UploadSession::query()->count())->toBe(1);
});

it('lets a chunk be sent again after a retry', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    putChunk($session->id, 1, $this->chunks[1])->assertOk();
    putChunk($session->id, 1, $this->chunks[1])->assertOk()->assertJsonPath('received_chunks', [1]);
});

it('rejects files that are not .glb', function (string $filename) {
    $this->actingAs($this->admin)
        ->postJson(route('uploads.store'), uploadPayload($this->glb, $this->chunkSize, ['filename' => $filename]))
        ->assertUnprocessable()
        ->assertJsonValidationErrors(['filename' => 'Only .glb files can be uploaded.']);

    expect(HomeModel::query()->count())->toBe(0);
})->with(['house.gltf', 'house.fbx', 'house.glb.exe', 'house', 'house.zip']);

it('rejects a .glb whose content is not a GLB at the first chunk', function () {
    $this->actingAs($this->admin);
    $fake = str_repeat('PK', 1000);
    $session = startUpload($fake, $this->chunkSize);

    putChunk($session->id, 0, substr($fake, 0, $this->chunkSize))
        ->assertUnprocessable()
        ->assertJsonPath('message', 'This is not a GLB file: the glTF header is missing.');

    expect(Storage::disk('chunks')->allFiles())->toBeEmpty();
});

it('marks the model failed when the assembled file is not a valid GLB', function () {
    $this->actingAs($this->admin);

    // Right magic bytes, but the header declares the wrong length.
    $broken = 'glTF'.pack('V2', 2, 999_999).substr($this->glb, 12);
    $session = startUpload($broken, $this->chunkSize);

    foreach (str_split($broken, $this->chunkSize) as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }

    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    $model = $session->homeModel->refresh();

    expect($model->status)->toBe(HomeModelStatus::Failed)
        ->and($model->failure_reason)->toContain('different length')
        ->and($model->hasFile())->toBeFalse()
        ->and($session->refresh()->status)->toBe(UploadSessionStatus::Failed)
        ->and(Storage::disk('models')->allFiles())->toBeEmpty()
        ->and(Storage::disk('chunks')->allFiles())->toBeEmpty();
});

it('fails the upload when the checksum does not match', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize, ['checksum_sha256' => str_repeat('a', 64)]);

    foreach ($this->chunks as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }

    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    expect($session->homeModel->refresh()->status)->toBe(HomeModelStatus::Failed)
        ->and($session->homeModel->failure_reason)->toContain('checksum');
});

it('rejects a file over the size limit', function () {
    config(['uploads.max_size' => 1500]);

    $this->actingAs($this->admin)
        ->postJson(route('uploads.store'), uploadPayload($this->glb, $this->chunkSize))
        ->assertUnprocessable()
        ->assertJsonValidationErrors('total_size');
});

it('uses the configured 2 GB limit by default', function () {
    expect(config('uploads.max_size'))->toBe(2 * 1024 ** 3);

    $payload = uploadPayload($this->glb, 4096, ['total_size' => 2 * 1024 ** 3 + 1]);
    $payload['chunk_count'] = (int) ceil($payload['total_size'] / 4096);

    $this->actingAs($this->admin)
        ->postJson(route('uploads.store'), $payload)
        ->assertJsonValidationErrors(['total_size' => 'The file is larger than the 2.0 GB limit.']);
});

it('rejects a chunk index beyond the declared count', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    putChunk($session->id, 4, $this->chunks[0])->assertUnprocessable();
    putChunk($session->id, 99, $this->chunks[0])->assertUnprocessable();
});

it('rejects a chunk larger than declared', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    putChunk($session->id, 1, $this->chunks[1].'extra')->assertStatus(413);
    // The last chunk is shorter; a full-sized body there goes beyond the declared total.
    putChunk($session->id, 3, str_repeat('x', $this->chunkSize))->assertStatus(413);

    expect(Storage::disk('chunks')->allFiles())->toBeEmpty();
});

it('rejects an oversized body even when Content-Length lies', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    $this->call('PUT', route('uploads.chunks.store', ['upload' => $session->id, 'index' => 1]), server: [
        'CONTENT_TYPE' => 'application/octet-stream',
        'CONTENT_LENGTH' => $this->chunkSize,
        'HTTP_ACCEPT' => 'application/json',
    ], content: $this->chunks[1].'extra')->assertStatus(413);
});

it('rejects a truncated chunk', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    putChunk($session->id, 1, substr($this->chunks[1], 0, 100))->assertUnprocessable();
});

it('rejects a chunk count that does not match the size', function () {
    $this->actingAs($this->admin)
        ->postJson(route('uploads.store'), uploadPayload($this->glb, $this->chunkSize, ['chunk_count' => 2]))
        ->assertJsonValidationErrors('chunk_count');
});

it('rejects chunk sizes outside the configured bounds', function () {
    $this->actingAs($this->admin);

    $this->postJson(route('uploads.store'), uploadPayload($this->glb, 8))->assertJsonValidationErrors('chunk_size');
    $this->postJson(route('uploads.store'), uploadPayload($this->glb, 8192))->assertJsonValidationErrors('chunk_size');
});

it('refuses every upload endpoint to app users', function () {
    $session = UploadSession::factory()->create();

    $this->actingAs(User::factory()->create());

    $this->postJson(route('uploads.store'), uploadPayload($this->glb, $this->chunkSize))->assertForbidden();

    // The admin middleware signs a non-admin out, so authenticate again for each call.
    foreach ([
        fn () => $this->getJson(route('uploads.show', $session)),
        fn () => putChunk($session->id, 0, 'glTF'),
        fn () => $this->postJson(route('uploads.finish', $session)),
        fn () => $this->deleteJson(route('uploads.destroy', $session)),
    ] as $request) {
        $this->actingAs(User::factory()->create());
        $request()->assertForbidden();
    }

    expect(HomeModel::query()->count())->toBe(1)
        ->and(Storage::disk('chunks')->allFiles())->toBeEmpty();
});

it('refuses upload endpoints to guests', function () {
    $session = UploadSession::factory()->create();

    $this->postJson(route('uploads.store'), [])->assertUnauthorized();
    putChunk($session->id, 0, 'glTF')->assertUnauthorized();
    $this->postJson(route('uploads.finish', $session))->assertUnauthorized();
});

it('refuses another admin\'s upload session', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    $this->actingAs(User::factory()->admin()->create());

    $this->getJson(route('uploads.show', $session))->assertForbidden();
    putChunk($session->id, 0, $this->chunks[0])->assertForbidden();
    $this->postJson(route('uploads.finish', $session))->assertForbidden();
    $this->deleteJson(route('uploads.destroy', $session))->assertForbidden();
});

it('stops accepting chunks once the admin is deactivated', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    $this->admin->forceFill(['is_active' => false])->save();

    putChunk($session->id, 0, $this->chunks[0])->assertForbidden();
});

it('cancels an upload and removes its chunks and placeholder model', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);
    putChunk($session->id, 0, $this->chunks[0])->assertOk();

    $this->deleteJson(route('uploads.destroy', $session))->assertNoContent();

    expect(Storage::disk('chunks')->allFiles())->toBeEmpty()
        ->and(HomeModel::withTrashed()->count())->toBe(0);

    putChunk($session->id, 1, $this->chunks[1])->assertNotFound();
});

it('refuses chunks for an expired session', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);

    $this->travel(config('uploads.session_ttl_hours') + 1)->hours();

    putChunk($session->id, 0, $this->chunks[0])->assertConflict();
});

it('replaces the file of an existing model and keeps the old one until processing succeeds', function () {
    Queue::fake();
    $this->actingAs($this->admin);

    $model = HomeModel::factory()->published()->withFile()->create();
    $oldPath = $model->refresh()->file_path;

    $session = startUpload($this->glb, $this->chunkSize, ['home_model_id' => $model->id]);
    foreach ($this->chunks as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }
    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    // Still published and still serving the old file while the job is queued.
    expect($model->refresh()->status)->toBe(HomeModelStatus::Published)
        ->and($model->file_path)->toBe($oldPath);

    (new AssembleUpload($session->id))->handle(app(GlbInspector::class), app(ModelFileStore::class));

    $model->refresh();

    // Verified and swapped in; it becomes a draft once the phone-sized copy
    // has been made (the optimiser job is queued and faked here).
    expect($model->status)->toBe(HomeModelStatus::Processing)
        ->and($model->checksum_sha256)->toBe(hash('sha256', $this->glb))
        ->and(Storage::disk('models')->exists($oldPath))->toBeFalse()
        ->and(Storage::disk('models')->get($model->file_path))->toBe($this->glb)
        ->and(HomeModel::query()->count())->toBe(1);
});

it('leaves a model untouched when its replacement file is invalid', function () {
    $this->actingAs($this->admin);

    $model = HomeModel::factory()->published()->withFile()->create();
    $before = $model->refresh()->only(['file_path', 'checksum_sha256', 'status']);

    $session = startUpload($this->glb, $this->chunkSize, ['home_model_id' => $model->id, 'checksum_sha256' => str_repeat('b', 64)]);
    foreach ($this->chunks as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }
    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    expect($model->refresh()->only(['file_path', 'checksum_sha256', 'status']))->toEqual($before)
        ->and(Storage::disk('models')->exists($before['file_path']))->toBeTrue()
        ->and($session->refresh()->status)->toBe(UploadSessionStatus::Failed);
});

it('marks the model failed if the job itself dies', function () {
    $this->actingAs($this->admin);
    $session = startUpload($this->glb, $this->chunkSize);
    $session->update(['status' => UploadSessionStatus::Assembling]);

    (new AssembleUpload($session->id))->failed(new RuntimeException('worker lost'));

    expect($session->homeModel->refresh()->status)->toBe(HomeModelStatus::Failed)
        ->and($session->homeModel->failure_reason)->toContain('upload the file again');
});

it('assembles a multi-megabyte file without loading it into memory', function () {
    config(['uploads.max_chunk_size' => 1024 * 1024]);
    $this->actingAs($this->admin);

    $glb = MinimalGlb::ofSize(12 * 1024 * 1024);
    $chunkSize = 1024 * 1024;
    $session = startUpload($glb, $chunkSize);

    foreach (str_split($glb, $chunkSize) as $index => $chunk) {
        putChunk($session->id, $index, $chunk)->assertOk();
    }
    unset($glb);

    Queue::fake();
    $this->postJson(route('uploads.finish', $session))->assertAccepted();

    gc_collect_cycles();
    memory_reset_peak_usage();
    $before = memory_get_usage();

    (new AssembleUpload($session->id))->handle(app(GlbInspector::class), app(ModelFileStore::class));

    // 12 MB assembled with a 1 MB buffer: the job must stay far below the file size.
    expect(memory_get_peak_usage() - $before)->toBeLessThan(4 * 1024 * 1024)
        ->and($session->homeModel->refresh()->file_size)->toBe(12 * 1024 * 1024);
});
