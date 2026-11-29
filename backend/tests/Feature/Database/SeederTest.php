<?php

use App\Enums\HomeModelStatus;
use App\Models\HomeModel;
use App\Models\User;
use Database\Seeders\AdminSeeder;
use Database\Seeders\DatabaseSeeder;
use Database\Seeders\DemoSeeder;
use Illuminate\Support\Facades\Hash;
use Illuminate\Support\Facades\Storage;

it('creates the admin from configuration', function () {
    config(['pnehomes.admin.email' => 'admin@pnehomes.com', 'pnehomes.admin.password' => 'from-env-only']);

    $this->seed(AdminSeeder::class);

    $admin = User::query()->where('email', 'admin@pnehomes.com')->sole();

    expect($admin->canAccessDashboard())->toBeTrue()
        ->and($admin->hasVerifiedEmail())->toBeTrue()
        ->and(Hash::check('from-env-only', $admin->password))->toBeTrue();
});

it('refuses to create the admin without a password', function () {
    config(['pnehomes.admin.password' => null]);

    $this->seed(AdminSeeder::class);
})->throws(RuntimeException::class, 'ADMIN_PASSWORD');

it('can be run again without changing the admin password', function () {
    config(['pnehomes.admin.password' => 'first']);
    $this->seed(AdminSeeder::class);

    config(['pnehomes.admin.password' => 'second']);
    $this->seed(AdminSeeder::class);

    $admin = User::query()->sole();

    expect(Hash::check('first', $admin->password))->toBeTrue();
});

it('does not seed demo data outside local development', function () {
    $this->seed(DatabaseSeeder::class);

    expect(User::query()->count())->toBe(1)
        ->and(HomeModel::query()->count())->toBe(0);
});

it('seeds demo models with real GLB files', function () {
    Storage::fake('models');

    $this->seed([AdminSeeder::class, DemoSeeder::class]);

    $published = HomeModel::query()->where('status', HomeModelStatus::Published)->get();

    expect($published)->toHaveCount(2);

    $published->each(function (HomeModel $model) {
        $bytes = Storage::disk('models')->get($model->file_path);

        expect(substr($bytes, 0, 4))->toBe('glTF')
            ->and(strlen($bytes))->toBe($model->file_size)
            ->and(hash('sha256', $bytes))->toBe($model->checksum_sha256);
    });

    $demo = User::query()->where('email', 'demo1@pnehomes.test')->sole();

    // demo1 is assigned three models, one of them a draft.
    expect($demo->homeModels()->count())->toBe(3)
        ->and(HomeModel::query()->visibleTo($demo)->count())->toBe(2);
});
