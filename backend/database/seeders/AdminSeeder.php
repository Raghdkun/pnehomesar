<?php

namespace Database\Seeders;

use App\Enums\UserRole;
use App\Models\User;
use Illuminate\Database\Seeder;
use RuntimeException;

/**
 * Creates the first admin. Safe to run in production and safe to run again:
 * an existing account keeps its password and is only made an active admin.
 */
class AdminSeeder extends Seeder
{
    public function run(): void
    {
        $email = (string) config('pnehomes.admin.email');
        $password = config('pnehomes.admin.password');

        $admin = User::query()->where('email', $email)->first();

        if ($admin === null) {
            if (! is_string($password) || $password === '') {
                throw new RuntimeException('Set ADMIN_PASSWORD in .env before creating the admin account.');
            }

            $admin = new User([
                'name' => (string) config('pnehomes.admin.name'),
                'email' => $email,
                'password' => $password,
            ]);
        }

        $admin->forceFill([
            'role' => UserRole::Admin,
            'is_active' => true,
            'email_verified_at' => $admin->email_verified_at ?? now(),
        ])->save();
    }
}
