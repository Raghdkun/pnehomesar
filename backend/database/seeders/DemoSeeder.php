<?php

namespace Database\Seeders;

use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Database\Seeder;

/**
 * Demo users and models for local development only. Each published model
 * gets a real (tiny) GLB so the preview, download and app viewer all work.
 */
class DemoSeeder extends Seeder
{
    public function run(): void
    {
        $admin = User::query()->where('email', config('pnehomes.admin.email'))->firstOrFail();

        $users = collect(['Layla Haddad', 'Omar Nasser', 'Sara Khalil', 'Yusuf Aziz'])
            ->map(fn (string $name, int $index) => User::factory()->create([
                'name' => $name,
                'email' => 'demo'.($index + 1).'@pnehomes.test',
            ]));

        User::factory()->inactive()->create([
            'name' => 'Deactivated Demo',
            'email' => 'inactive@pnehomes.test',
        ]);

        $villa = HomeModel::factory()->published()->withFile(14, 6, 11)->create([
            'name' => 'Cedar Villa', 'bedrooms' => 4, 'area_sqm' => 320, 'uploaded_by' => $admin->id,
        ]);
        $townhouse = HomeModel::factory()->published()->withFile(7, 9, 12)->create([
            'name' => 'Harbour Townhouse', 'bedrooms' => 3, 'area_sqm' => 185, 'uploaded_by' => $admin->id,
        ]);
        $studio = HomeModel::factory()->withFile(6, 3, 6)->create([
            'name' => 'Garden Studio (draft)', 'bedrooms' => 1, 'area_sqm' => 42, 'uploaded_by' => $admin->id,
        ]);

        $assignment = ['assigned_by' => $admin->id, 'assigned_at' => now()];

        $villa->users()->attach($users->take(3)->pluck('id')->all(), $assignment);
        $townhouse->users()->attach($users->take(2)->pluck('id')->all(), $assignment);
        // Assigned but still a draft: the app must not show it.
        $studio->users()->attach($users->firstOrFail()->getKey(), $assignment);
    }
}
