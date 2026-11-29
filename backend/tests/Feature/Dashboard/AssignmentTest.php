<?php

use App\Models\HomeModel;
use App\Models\User;

beforeEach(function () {
    $this->admin = User::factory()->admin()->create();
    $this->actingAs($this->admin);
});

it('assigns one model to many users', function () {
    $model = HomeModel::factory()->published()->create();
    $users = User::factory()->count(3)->create();

    $this->put(route('models.users', $model), ['user_ids' => $users->pluck('id')->all()])->assertRedirect();

    expect($model->users()->count())->toBe(3);

    $users->each(fn (User $user) => expect(HomeModel::query()->visibleTo($user)->pluck('id')->all())->toBe([$model->id]));

    $assignment = $model->users()->first()->assignment;
    expect($assignment->assigned_by)->toBe($this->admin->id)
        ->and($assignment->assigned_at)->not->toBeNull();
});

it('assigns many models to one user', function () {
    $user = User::factory()->create();
    $models = HomeModel::factory()->count(3)->published()->create();

    $this->put(route('users.models', $user), ['home_model_ids' => $models->pluck('id')->all()])->assertRedirect();

    expect(HomeModel::query()->visibleTo($user)->count())->toBe(3)
        ->and($user->homeModels()->first()->assignment->assigned_by)->toBe($this->admin->id);
});

it('removes assignments that are left out, from either side', function () {
    $model = HomeModel::factory()->published()->create();
    [$keep, $drop] = User::factory()->count(2)->create()->all();
    $model->users()->attach([$keep->id, $drop->id]);

    $this->put(route('models.users', $model), ['user_ids' => [$keep->id]]);

    expect(HomeModel::query()->visibleTo($drop)->count())->toBe(0)
        ->and(HomeModel::query()->visibleTo($keep)->count())->toBe(1);

    $this->put(route('users.models', $keep), ['home_model_ids' => []]);

    expect(HomeModel::query()->visibleTo($keep)->count())->toBe(0);
});

it('keeps the original audit trail of an existing assignment', function () {
    $firstAdmin = User::factory()->admin()->create();
    $model = HomeModel::factory()->create();
    $user = User::factory()->create();
    $model->users()->attach($user, ['assigned_by' => $firstAdmin->id, 'assigned_at' => now()->subMonth()]);

    $this->put(route('models.users', $model), ['user_ids' => [$user->id, User::factory()->create()->id]]);

    $assignment = $model->users()->whereKey($user->id)->first()->assignment;

    expect($assignment->assigned_by)->toBe($firstAdmin->id)
        ->and($assignment->assigned_at->isLastMonth())->toBeTrue();
});

it('validates assignment input', function () {
    $model = HomeModel::factory()->create();
    $user = User::factory()->create();
    $deleted = HomeModel::factory()->create();
    $deleted->delete();

    $this->put(route('models.users', $model), ['user_ids' => [999999]])->assertSessionHasErrors('user_ids.0');
    $this->put(route('models.users', $model), [])->assertSessionHasErrors('user_ids');
    $this->put(route('users.models', $user), ['home_model_ids' => [$deleted->id]])->assertSessionHasErrors('home_model_ids.0');
    $this->put(route('users.models', $user), ['home_model_ids' => 'all'])->assertSessionHasErrors('home_model_ids');
});

it('assigning a draft does not make it visible in the app', function () {
    $model = HomeModel::factory()->create();
    $user = User::factory()->create();

    $this->put(route('models.users', $model), ['user_ids' => [$user->id]]);

    expect($user->homeModels()->count())->toBe(1)
        ->and(HomeModel::query()->visibleTo($user)->count())->toBe(0);
});
