<?php

use App\Models\User;
use Illuminate\Testing\TestResponse;
use Laravel\Sanctum\PersonalAccessToken;
use Laravel\Sanctum\Sanctum;

function apiLogin(array $overrides = []): TestResponse
{
    return test()->postJson('/api/v1/auth/login', [
        'email' => 'client@example.com', 'password' => 'password', 'device_name' => 'Pixel 9', ...$overrides,
    ]);
}

beforeEach(function () {
    $this->user = User::factory()->create(['email' => 'client@example.com']);
});

it('signs in and returns a token and the user', function () {
    $response = apiLogin()
        ->assertOk()
        ->assertJsonStructure(['token', 'token_type', 'user' => ['id', 'name', 'email', 'role']])
        ->assertJsonPath('user.email', 'client@example.com')
        ->assertJsonPath('token_type', 'Bearer');

    expect($response->json('user'))->not->toHaveKeys(['password', 'is_active', 'two_factor_secret'])
        ->and($this->user->tokens()->sole()->name)->toBe('Pixel 9');

    $this->withToken($response->json('token'))->getJson('/api/v1/me')
        ->assertOk()
        ->assertJsonPath('data.id', $this->user->id);
});

it('accepts the email in any letter case', function () {
    apiLogin(['email' => '  Client@Example.COM '])->assertOk();
});

it('lets admins use the app too', function () {
    User::factory()->admin()->create(['email' => 'boss@example.com']);

    apiLogin(['email' => 'boss@example.com'])->assertOk()->assertJsonPath('user.role', 'admin');
});

it('rejects a wrong password and an unknown email identically', function () {
    $wrongPassword = apiLogin(['password' => 'nope'])->assertUnauthorized();
    $unknownEmail = apiLogin(['email' => 'nobody@example.com'])->assertUnauthorized();

    expect($wrongPassword->json())->toBe($unknownEmail->json())
        ->and($wrongPassword->json('code'))->toBe('invalid_credentials')
        ->and(PersonalAccessToken::query()->count())->toBe(0);
});

it('refuses a deactivated account even with the right password', function () {
    $this->user->forceFill(['is_active' => false])->save();

    apiLogin()->assertForbidden()->assertJsonPath('code', 'account_inactive');

    expect(PersonalAccessToken::query()->count())->toBe(0);
});

it('validates login input in the standard error format', function () {
    $this->postJson('/api/v1/auth/login', ['email' => 'not-an-email'])
        ->assertUnprocessable()
        ->assertJsonPath('code', 'validation_failed')
        ->assertJsonStructure(['message', 'code', 'errors' => ['email', 'password', 'device_name']]);
});

it('rate limits login attempts per email and address', function () {
    config(['api.login_rate_limit' => 5]);

    foreach (range(1, 5) as $attempt) {
        apiLogin(['password' => 'wrong'])->assertUnauthorized();
    }

    apiLogin(['password' => 'wrong'])
        ->assertTooManyRequests()
        ->assertJsonPath('code', 'too_many_requests')
        ->assertHeader('Retry-After');

    // Even the right password is now refused until the window passes.
    apiLogin()->assertTooManyRequests();

    // A different account from the same address is not locked out.
    User::factory()->create(['email' => 'other@example.com']);
    apiLogin(['email' => 'other@example.com'])->assertOk();

    $this->travel(61)->seconds();
    apiLogin()->assertOk();
});

it('revokes only the current token on logout', function () {
    $phone = apiLogin(['device_name' => 'phone'])->json('token');
    $tablet = apiLogin(['device_name' => 'tablet'])->json('token');

    $this->withToken($phone)->postJson('/api/v1/auth/logout')->assertNoContent();

    expect($this->user->tokens()->pluck('name')->all())->toBe(['tablet']);

    app('auth')->forgetGuards();
    $this->withToken($phone)->getJson('/api/v1/me')->assertUnauthorized();

    app('auth')->forgetGuards();
    $this->withToken($tablet)->getJson('/api/v1/me')->assertOk();
});

it('requires a token for every protected endpoint', function (string $method, string $uri) {
    $this->json($method, $uri)
        ->assertUnauthorized()
        ->assertExactJson(['message' => 'Authentication is required.', 'code' => 'unauthenticated']);
})->with([
    ['GET', '/api/v1/me'], ['POST', '/api/v1/auth/logout'], ['GET', '/api/v1/models'],
    ['GET', '/api/v1/models/1'], ['GET', '/api/v1/models/1/download'], ['GET', '/api/v1/models/1/thumbnail'],
]);

it('rejects a made-up token', function () {
    $this->withToken('1|not-a-real-token')->getJson('/api/v1/me')->assertUnauthorized();
});

it('blocks a deactivated user on their next request and deletes the token', function () {
    $token = apiLogin()->json('token');

    $this->user->forceFill(['is_active' => false])->save();

    $this->withToken($token)->getJson('/api/v1/models')
        ->assertForbidden()
        ->assertJsonPath('code', 'account_inactive');

    expect($this->user->tokens()->count())->toBe(0);
});

it('revokes all tokens when an admin deactivates the user', function () {
    apiLogin(['device_name' => 'phone']);
    apiLogin(['device_name' => 'tablet']);

    $this->actingAs(User::factory()->admin()->create())
        ->put(route('users.activation', $this->user), ['is_active' => false]);

    expect($this->user->tokens()->count())->toBe(0);
});

it('revokes all tokens when an admin resets the password', function () {
    $token = apiLogin()->json('token');

    $this->actingAs(User::factory()->admin()->create())
        ->put(route('users.password', $this->user), ['password' => 'a-new-password', 'password_confirmation' => 'a-new-password']);

    expect($this->user->tokens()->count())->toBe(0);

    app('auth')->forgetGuards();
    $this->withToken($token)->getJson('/api/v1/me')->assertUnauthorized();
});

it('does not accept a dashboard session cookie as API authentication', function () {
    $this->actingAs($this->user, 'web')->getJson('/api/v1/me')->assertUnauthorized();
});

it('answers unknown API routes with JSON, not an HTML page', function () {
    Sanctum::actingAs($this->user);

    $this->get('/api/v1/nope')
        ->assertNotFound()
        ->assertExactJson(['message' => 'Not found.', 'code' => 'not_found']);
});

it('answers API requests with JSON even when the client asks for HTML', function () {
    $this->get('/api/v1/me', ['Accept' => 'text/html'])
        ->assertUnauthorized()
        ->assertJsonPath('code', 'unauthenticated');
});

it('does not let an API token open the dashboard', function () {
    $token = apiLogin()->json('token');

    $this->withToken($token)->get('/dashboard')->assertRedirect(route('login'));
    $this->withToken($token)->getJson('/users')->assertUnauthorized();
});

it('rate limits the API per user', function () {
    config(['api.rate_limit' => 3]);
    Sanctum::actingAs($this->user);

    foreach (range(1, 3) as $i) {
        $this->getJson('/api/v1/me')->assertOk();
    }

    $this->getJson('/api/v1/me')->assertTooManyRequests()->assertJsonPath('code', 'too_many_requests');
});
