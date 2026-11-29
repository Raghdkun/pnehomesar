<?php

namespace App\Actions\Fortify;

use App\Models\User;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;
use Laravel\Fortify\Fortify;

/**
 * Dashboard login: only active admins. App users and deactivated accounts get
 * the same "credentials do not match" answer as a wrong password, so the
 * login form does not reveal which accounts exist or what role they have.
 */
class AuthenticateDashboardUser
{
    public function __invoke(Request $request): ?User
    {
        $user = User::query()
            ->where(Fortify::username(), $request->string(Fortify::username())->toString())
            ->first();

        if ($user === null || ! Hash::check($request->string('password')->toString(), $user->password)) {
            return null;
        }

        return $user->canAccessDashboard() ? $user : null;
    }
}
