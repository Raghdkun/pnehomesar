<?php

namespace App\Http\Controllers\Users;

use App\Actions\Users\SetUserActive;
use App\Http\Controllers\Controller;
use App\Http\Requests\Users\ResetUserPasswordRequest;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Inertia\Inertia;

class UserPasswordController extends Controller
{
    /**
     * Set a new password for a user and sign them out everywhere.
     */
    public function __invoke(ResetUserPasswordRequest $request, User $user, SetUserActive $access): RedirectResponse
    {
        $user->update(['password' => $request->validated('password')]);

        // Sign the account out of the app everywhere. An admin resetting
        // their own password keeps the dashboard session they are using.
        if ($request->user()->is($user)) {
            $user->tokens()->delete();
        } else {
            $access->revokeAccess($user);
        }

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Password reset.')]);

        return back();
    }
}
