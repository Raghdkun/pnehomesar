<?php

use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Facades\URL;
use Laravel\Sanctum\Sanctum;

beforeEach(function () {
    Storage::fake('models');

    $this->user = User::factory()->create();
    $this->model = HomeModel::factory()->published()->withFile()->create();
    $this->model->users()->attach($this->user);
    $this->model->refresh();
    $this->bytes = Storage::disk('models')->get($this->model->file_path);
});

function signedUrlFor(User $user, HomeModel $model): string
{
    Sanctum::actingAs($user);
    $url = test()->getJson("/api/v1/models/{$model->id}/download")->assertOk()->json('data.url');

    // The download itself carries no token: forget the authenticated user.
    app('auth')->forgetGuards();

    return $url;
}

it('downloads the file through the signed URL without a token', function () {
    $response = $this->get(signedUrlFor($this->user, $this->model))
        ->assertOk()
        ->assertHeader('Content-Type', 'model/gltf-binary')
        ->assertHeader('Accept-Ranges', 'bytes')
        ->assertHeader('ETag', '"'.$this->model->checksum_sha256.'"');

    expect($response->headers->get('Content-Disposition'))->toContain('attachment')
        ->and($response->baseResponse->getFile()->getContent())->toBe($this->bytes)
        ->and($response->headers->get('Cache-Control'))->toContain('no-store');
});

it('supports Range requests so an interrupted download can resume', function () {
    $url = signedUrlFor($this->user, $this->model);
    $size = strlen($this->bytes);

    $this->get($url, ['Range' => 'bytes=100-'])
        ->assertStatus(206)
        ->assertHeader('Content-Range', 'bytes 100-'.($size - 1).'/'.$size)
        ->assertHeader('Content-Length', (string) ($size - 100));

    $this->get($url, ['Range' => 'bytes=0-11'])
        ->assertStatus(206)
        ->assertHeader('Content-Range', 'bytes 0-11/'.$size);
});

it('hands the transfer to nginx when X-Accel-Redirect is enabled', function () {
    config(['uploads.accel_redirect.enabled' => true]);

    $response = $this->get(signedUrlFor($this->user, $this->model))
        ->assertOk()
        ->assertHeader('X-Accel-Redirect', '/_protected/models/'.$this->model->file_path)
        ->assertHeader('Content-Type', 'model/gltf-binary');

    expect($response->getContent())->toBe('');
});

it('rejects a tampered URL', function (Closure $tamper) {
    $url = $tamper(signedUrlFor($this->user, $this->model), $this);

    $this->get($url)->assertForbidden()->assertJsonPath('code', 'invalid_signature');
})->with([
    'no signature' => [fn (string $url) => preg_replace('/&signature=[^&]+/', '', $url)],
    'wrong signature' => [fn (string $url) => preg_replace('/signature=[^&]+/', 'signature='.str_repeat('0', 64), $url)],
    'another user id' => [fn (string $url, $t) => preg_replace('/user=\d+/', 'user='.User::factory()->create()->id, $url)],
    'another model id' => [fn (string $url, $t) => str_replace('/models/'.$t->model->id.'/', '/models/'.HomeModel::factory()->published()->withFile()->create()->id.'/', $url)],
    'later expiry' => [fn (string $url) => preg_replace('/expires=\d+/', 'expires='.now()->addYear()->timestamp, $url)],
]);

it('rejects an expired URL', function () {
    config(['api.download_url_ttl' => 10]);
    $url = signedUrlFor($this->user, $this->model);

    $this->travel(9)->minutes();
    $this->get($url)->assertOk();

    $this->travel(2)->minutes();
    $this->get($url)->assertForbidden()->assertJsonPath('code', 'invalid_signature');
});

it('stops a still-valid URL working once access is taken away', function (Closure $revoke, int $status) {
    $url = signedUrlFor($this->user, $this->model);
    $this->get($url)->assertOk();

    $revoke($this);

    $this->get($url)->assertStatus($status);
})->with([
    'model unassigned' => [fn ($t) => $t->model->users()->detach($t->user), 404],
    'model unpublished' => [fn ($t) => $t->model->forceFill(['status' => 'draft'])->save(), 404],
    'model deleted' => [fn ($t) => $t->model->delete(), 404],
    'user deactivated' => [fn ($t) => $t->user->forceFill(['is_active' => false])->save(), 403],
    'user removed' => [fn ($t) => $t->user->delete(), 404],
]);

it('never lets a user obtain or forge a link for a model that is not theirs', function () {
    $stranger = User::factory()->create();

    Sanctum::actingAs($stranger);
    $this->getJson("/api/v1/models/{$this->model->id}/download")->assertNotFound();

    // Even a correctly signed URL naming the stranger is refused at use.
    $forged = URL::temporarySignedRoute('api.v1.models.file', now()->addHour(), ['id' => $this->model->id, 'user' => $stranger->id]);
    app('auth')->forgetGuards();

    $this->get($forged)->assertNotFound();
});

it('does not serve model files from any public path', function () {
    foreach (['/storage/'.$this->model->file_path, '/models/'.$this->model->file_path, '/'.$this->model->file_path] as $path) {
        expect($this->get($path)->status())->not->toBe(200);
    }

    expect(Storage::disk('models')->path($this->model->file_path))->not->toContain(public_path());
});
