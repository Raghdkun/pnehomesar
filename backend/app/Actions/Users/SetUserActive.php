<?php

namespace App\Actions\Users;

use App\Models\User;
use Illuminate\Support\Facades\DB;

class SetUserActive
{
    /**
     * Activate or deactivate an account. Deactivation takes effect at once:
     * API tokens and web sessions are dropped here, and every dashboard and
     * API request re-checks is_active anyway.
     */
    public function handle(User $user, bool $active): void
    {
        $user->forceFill(['is_active' => $active])->save();

        if (! $active) {
            $this->revokeAccess($user);
        }
    }

    public function revokeAccess(User $user): void
    {
        // Signs the mobile app out on every device.
        $user->tokens()->delete();

        if (config('session.driver') === 'database') {
            DB::table(config('session.table', 'sessions'))->where('user_id', $user->id)->delete();
        }

        // Changing the remember token invalidates "remember me" cookies.
        $user->forceFill(['remember_token' => null])->save();
    }
}
