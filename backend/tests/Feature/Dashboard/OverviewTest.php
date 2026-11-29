<?php

use App\Models\HomeModel;
use App\Models\User;
use Inertia\Testing\AssertableInertia as Assert;

it('shows counts of users, models, assignments and storage', function () {
    $admin = User::factory()->admin()->create();
    $users = User::factory()->count(3)->create();
    User::factory()->inactive()->create();

    $published = HomeModel::factory()->published()->create(['file_size' => 1000, 'uploaded_by' => $admin->id]);
    HomeModel::factory()->create(['file_size' => 500, 'uploaded_by' => $admin->id]);
    HomeModel::factory()->processing()->create(['uploaded_by' => $admin->id]);
    HomeModel::factory()->failed()->create(['uploaded_by' => $admin->id]);
    $deleted = HomeModel::factory()->create(['file_size' => 9999, 'uploaded_by' => $admin->id]);
    $deleted->users()->attach($users[0]);
    $deleted->delete();

    $published->users()->attach($users->pluck('id')->all());

    $this->actingAs($admin)->get(route('dashboard'))
        ->assertInertia(fn (Assert $page) => $page
            ->component('dashboard')
            ->where('stats.app_users', 4)
            ->where('stats.admins', 1)
            ->where('stats.inactive_users', 1)
            ->where('stats.models', 4)
            ->where('stats.published_models', 1)
            ->where('stats.draft_models', 1)
            ->where('stats.processing_models', 1)
            ->where('stats.failed_models', 1)
            ->where('stats.assignments', 3)
            ->where('stats.storage_used', 1500)
            ->has('recentModels.data', 4));
});

it('renders with no data at all', function () {
    $this->actingAs(User::factory()->admin()->create())->get(route('dashboard'))
        ->assertInertia(fn (Assert $page) => $page
            ->where('stats.models', 0)
            ->where('stats.storage_used', 0)
            ->has('recentModels.data', 0));
});
