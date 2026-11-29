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

        if ($request->user()->isNot($user)) {
            $access->revokeAccess($user);
        }

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Password reset.')]);

        return back();
    }
}
