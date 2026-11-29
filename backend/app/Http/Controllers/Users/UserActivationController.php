<?php

namespace App\Http\Controllers\Users;

use App\Actions\Users\SetUserActive;
use App\Http\Controllers\Controller;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;
use Inertia\Inertia;

class UserActivationController extends Controller
{
    public function __invoke(Request $request, User $user, SetUserActive $setActive): RedirectResponse
    {
        $active = $request->validate(['is_active' => ['required', 'boolean']])['is_active'];

        Gate::authorize($active ? 'update' : 'deactivate', $user);

        $setActive->handle($user, (bool) $active);

        Inertia::flash('toast', [
            'type' => 'success',
            'message' => $active ? __('User reactivated.') : __('User deactivated. They have been signed out.'),
        ]);

        return back();
    }
}
