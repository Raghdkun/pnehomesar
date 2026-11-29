<?php

use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Database\UniqueConstraintViolationException;

beforeEach(function () {
    $this->user = User::factory()->create();
    $this->other = User::factory()->create();
    $this->admin = User::factory()->admin()->create();
});

function assignTo(HomeModel $model, User ...$users): HomeModel
{
    $model->users()->attach(collect($users)->pluck('id')->all());

    return $model;
}

it('shows a user only published models assigned to them', function () {
    $mine = assignTo(HomeModel::factory()->published()->create(), $this->user);
    assignTo(HomeModel::factory()->create(), $this->user);                       // assigned, draft
    assignTo(HomeModel::factory()->published()->create(), $this->other);         // someone else's
    HomeModel::factory()->published()->create();                                 // unassigned
    assignTo(HomeModel::factory()->published()->create(), $this->user)->delete(); // deleted

    expect(HomeModel::query()->visibleTo($this->user)->pluck('id')->all())->toBe([$mine->id]);
});

it('allows viewing and downloading an assigned published model', function () {
    $model = assignTo(HomeModel::factory()->published()->create(), $this->user);

    expect($this->user->can('view', $model))->toBeTrue()
        ->and($this->user->can('download', $model))->toBeTrue();
});

it('denies models that are not assigned', function () {
    $model = assignTo(HomeModel::factory()->published()->create(), $this->other);

    expect($this->user->can('view', $model))->toBeFalse()
        ->and($this->user->can('download', $model))->toBeFalse();
});

it('denies assigned models that are not published', function (string $state) {
    $model = assignTo(HomeModel::factory()->{$state}()->create(), $this->user);

    expect($this->user->can('view', $model))->toBeFalse()
        ->and($this->user->can('download', $model))->toBeFalse();
})->with(['processing', 'failed']);

it('denies assigned drafts', function () {
    $model = assignTo(HomeModel::factory()->create(), $this->user);

    expect($this->user->can('view', $model))->toBeFalse();
});

it('denies everything to a deactivated user', function () {
    $inactive = User::factory()->inactive()->create();
    $model = assignTo(HomeModel::factory()->published()->create(), $inactive);

    expect($inactive->can('view', $model))->toBeFalse()
        ->and($inactive->can('download', $model))->toBeFalse()
        ->and($inactive->can('viewAny', HomeModel::class))->toBeFalse();
});

it('lets admins manage models and stops app users', function (string $ability) {
    $model = assignTo(HomeModel::factory()->published()->create(), $this->user);

    expect($this->admin->can($ability, $model))->toBeTrue()
        ->and($this->user->can($ability, $model))->toBeFalse();
})->with(['update', 'publish', 'delete', 'assign']);

it('only lets admins create models and manage users', function () {
    expect($this->admin->can('create', HomeModel::class))->toBeTrue()
        ->and($this->user->can('create', HomeModel::class))->toBeFalse()
        ->and($this->admin->can('viewAny', User::class))->toBeTrue()
        ->and($this->user->can('viewAny', User::class))->toBeFalse()
        ->and($this->user->can('update', $this->other))->toBeFalse();
});

it('stops an admin deactivating themselves', function () {
    expect($this->admin->can('deactivate', $this->admin))->toBeFalse()
        ->and($this->admin->can('deactivate', $this->user))->toBeTrue();
});

it('records who assigned a model and when', function () {
    $model = HomeModel::factory()->published()->create();
    $model->users()->attach($this->user, ['assigned_by' => $this->admin->id]);

    $assignment = $this->user->homeModels()->first()->assignment;

    expect($assignment->assigned_by)->toBe($this->admin->id)
        ->and($assignment->assigned_at)->not->toBeNull()
        ->and($assignment->assigner->is($this->admin))->toBeTrue();
});

it('cannot assign the same model to a user twice', function () {
    $model = assignTo(HomeModel::factory()->create(), $this->user);

    $model->users()->attach($this->user);
})->throws(UniqueConstraintViolationException::class);

it('flags models too large for phones to show in AR', function () {
    config(['uploads.large_model_warning_size' => 1000]);

    expect(HomeModel::factory()->make(['file_size' => 1001])->isLargeForAr())->toBeTrue()
        ->and(HomeModel::factory()->make(['file_size' => 1000])->isLargeForAr())->toBeFalse()
        ->and(HomeModel::factory()->processing()->make()->isLargeForAr())->toBeFalse();
});
