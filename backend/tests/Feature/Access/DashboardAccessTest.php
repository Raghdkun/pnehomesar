<?php

use App\Models\User;

it('lets an active admin sign in to the dashboard', function () {
    $admin = User::factory()->admin()->create();

    $this->post(route('login.store'), ['email' => $admin->email, 'password' => 'password'])
        ->assertRedirect(route('dashboard', absolute: false));

    $this->assertAuthenticatedAs($admin);
});

it('refuses dashboard login for app users', function () {
    $user = User::factory()->create();

    $this->post(route('login.store'), ['email' => $user->email, 'password' => 'password'])
        ->assertSessionHasErrors('email');

    $this->assertGuest();
});

it('refuses dashboard login for deactivated admins', function () {
    $admin = User::factory()->admin()->inactive()->create();

    $this->post(route('login.store'), ['email' => $admin->email, 'password' => 'password'])
        ->assertSessionHasErrors('email');

    $this->assertGuest();
});

it('gives the same error for a wrong password and a disallowed role', function () {
    $user = User::factory()->create();
    $admin = User::factory()->admin()->create();

    $this->post(route('login.store'), ['email' => $user->email, 'password' => 'password'])
        ->assertSessionHasErrors(['email' => __('auth.failed')]);

    $this->post(route('login.store'), ['email' => $admin->email, 'password' => 'nope'])
        ->assertSessionHasErrors(['email' => __('auth.failed')]);
});

it('keeps app users out of dashboard pages even with a session', function (string $routeName) {
    $this->actingAs(User::factory()->create())
        ->get(route($routeName))
        ->assertRedirect(route('login'));

    $this->assertGuest();
})->with(['dashboard', 'profile.edit', 'appearance.edit']);

it('signs an admin out as soon as they are deactivated', function () {
    $admin = User::factory()->admin()->create();

    $this->actingAs($admin)->get(route('dashboard'))->assertOk();

    $admin->forceFill(['is_active' => false])->save();

    $this->get(route('dashboard'))->assertRedirect(route('login'));
    $this->assertGuest();
});

it('answers JSON requests from non-admins with 403', function () {
    $this->actingAs(User::factory()->create())
        ->getJson(route('dashboard'))
        ->assertForbidden();
});

it('has no public registration', function () {
    $this->get('/register')->assertNotFound();
    $this->post('/register', [
        'name' => 'Mallory', 'email' => 'mallory@example.com',
        'password' => 'password', 'password_confirmation' => 'password',
    ])->assertNotFound();

    expect(User::query()->count())->toBe(0);
});

it('never lets request input set role or active state', function () {
    $user = new User(['name' => 'A', 'email' => 'a@example.com', 'password' => 'x', 'role' => 'admin', 'is_active' => false]);

    expect($user->isAdmin())->toBeFalse()
        ->and($user->is_active)->toBeTrue();
});
