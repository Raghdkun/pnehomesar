<?php

use App\Enums\UserRole;
use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Support\Facades\Hash;
use Inertia\Testing\AssertableInertia as Assert;

beforeEach(function () {
    $this->admin = User::factory()->admin()->create(['name' => 'Zed Admin']);
    $this->actingAs($this->admin);
});

it('lists users with search, filters and pagination', function () {
    User::factory()->count(20)->create();
    User::factory()->create(['name' => 'Layla Haddad', 'email' => 'layla@example.com']);
    User::factory()->inactive()->create(['name' => 'Gone Person']);

    $this->get(route('users.index'))
        ->assertInertia(fn (Assert $page) => $page
            ->component('users/index')
            ->has('users.data', 15)
            ->where('users.meta.total', 23));

    $this->get(route('users.index', ['search' => 'layla']))
        ->assertInertia(fn (Assert $page) => $page->has('users.data', 1)->where('users.data.0.email', 'layla@example.com'));

    $this->get(route('users.index', ['search' => 'LAYLA@EXAMPLE']))
        ->assertInertia(fn (Assert $page) => $page->has('users.data', 1));

    $this->get(route('users.index', ['status' => 'inactive']))
        ->assertInertia(fn (Assert $page) => $page->has('users.data', 1)->where('users.data.0.name', 'Gone Person'));

    $this->get(route('users.index', ['role' => 'admin']))
        ->assertInertia(fn (Assert $page) => $page->has('users.data', 1)->where('users.data.0.name', 'Zed Admin'));
});

it('treats search wildcards literally', function () {
    User::factory()->count(3)->create();

    $this->get(route('users.index', ['search' => '%']))
        ->assertInertia(fn (Assert $page) => $page->has('users.data', 0));
});

it('counts assigned models without a query per user', function () {
    $users = User::factory()->count(5)->create();
    $users->each(fn (User $user) => $user->homeModels()->attach(HomeModel::factory()->create()));

    DB::enableQueryLog();
    $this->get(route('users.index', ['role' => 'user']))
        ->assertInertia(fn (Assert $page) => $page->where('users.data.0.home_models_count', 1));

    $userQueries = collect(DB::getQueryLog())->filter(fn ($q) => str_contains($q['query'], 'home_model'));
    expect($userQueries->count())->toBeLessThanOrEqual(1);
});

it('creates an app user who is active and verified', function () {
    $this->post(route('users.store'), [
        'name' => 'New Client', 'email' => 'Client@Example.com', 'role' => 'user',
        'password' => 'a-good-password', 'password_confirmation' => 'a-good-password',
    ])->assertRedirect();

    $user = User::query()->where('email', 'client@example.com')->sole();

    expect($user->role)->toBe(UserRole::User)
        ->and($user->is_active)->toBeTrue()
        ->and($user->hasVerifiedEmail())->toBeTrue()
        ->and(Hash::check('a-good-password', $user->password))->toBeTrue();
});

it('validates new users', function () {
    $existing = User::factory()->create();

    $this->post(route('users.store'), [
        'name' => '', 'email' => $existing->email, 'role' => 'owner',
        'password' => 'x', 'password_confirmation' => 'y',
    ])->assertSessionHasErrors(['name', 'email', 'role', 'password']);
});

it('updates a user and their role', function () {
    $user = User::factory()->create();

    $this->put(route('users.update', $user), ['name' => 'Renamed', 'email' => 'renamed@example.com', 'role' => 'admin'])
        ->assertRedirect(route('users.edit', $user));

    expect($user->refresh()->name)->toBe('Renamed')
        ->and($user->isAdmin())->toBeTrue();
});

it('stops an admin removing their own admin role', function () {
    $this->put(route('users.update', $this->admin), ['name' => 'Me', 'email' => $this->admin->email, 'role' => 'user'])
        ->assertSessionHasErrors('role');

    expect($this->admin->refresh()->isAdmin())->toBeTrue();
});

it('deactivates and reactivates a user', function () {
    $user = User::factory()->create();

    $this->put(route('users.activation', $user), ['is_active' => false])->assertRedirect();
    expect($user->refresh()->is_active)->toBeFalse();

    $this->put(route('users.activation', $user), ['is_active' => true])->assertRedirect();
    expect($user->refresh()->is_active)->toBeTrue();
});

it('stops an admin deactivating themselves', function () {
    $this->put(route('users.activation', $this->admin), ['is_active' => false])->assertForbidden();

    expect($this->admin->refresh()->is_active)->toBeTrue();
});

it('resets a user password', function () {
    $user = User::factory()->create();

    $this->put(route('users.password', $user), ['password' => 'brand-new-secret', 'password_confirmation' => 'brand-new-secret'])
        ->assertRedirect();

    expect(Hash::check('brand-new-secret', $user->refresh()->password))->toBeTrue();
});

it('requires password confirmation to match when resetting', function () {
    $user = User::factory()->create();

    $this->put(route('users.password', $user), ['password' => 'brand-new-secret', 'password_confirmation' => 'different'])
        ->assertSessionHasErrors('password');
});

it('shows a user with their assigned models', function () {
    $user = User::factory()->create();
    $assigned = HomeModel::factory()->published()->create();
    HomeModel::factory()->create();
    $user->homeModels()->attach($assigned);

    $this->get(route('users.edit', $user))
        ->assertInertia(fn (Assert $page) => $page
            ->component('users/edit')
            ->where('user.email', $user->email)
            ->where('assignedModelIds', [$assigned->id])
            ->has('models.data', 2)
            ->where('canDeactivate', true)
            ->where('isSelf', false));
});

it('never exposes password hashes or 2FA secrets in page props', function () {
    $user = User::factory()->withTwoFactor()->create();

    $response = $this->get(route('users.edit', $user));

    expect($response->getContent())->not->toContain($user->password)
        ->not->toContain('two_factor_secret');
});

it('keeps app users out of user management', function (string $method, string $route) {
    $target = User::factory()->create();
    $this->actingAs(User::factory()->create());

    $this->json($method, route($route, in_array($route, ['users.index', 'users.create', 'users.store']) ? [] : $target))
        ->assertForbidden();
})->with([
    ['GET', 'users.index'], ['GET', 'users.create'], ['POST', 'users.store'], ['GET', 'users.edit'],
    ['PUT', 'users.update'], ['PUT', 'users.activation'], ['PUT', 'users.password'], ['PUT', 'users.models'],
]);
