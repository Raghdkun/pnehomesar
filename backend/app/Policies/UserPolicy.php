<?php

namespace App\Policies;

use App\Models\User;

/**
 * Managing accounts is an admin-only dashboard concern.
 */
class UserPolicy
{
    public function viewAny(User $actor): bool
    {
        return $actor->canAccessDashboard();
    }

    public function view(User $actor, User $user): bool
    {
        return $actor->canAccessDashboard();
    }

    public function create(User $actor): bool
    {
        return $actor->canAccessDashboard();
    }

    public function update(User $actor, User $user): bool
    {
        return $actor->canAccessDashboard();
    }

    /**
     * Admins cannot deactivate themselves, so the dashboard can never be
     * left without anyone able to sign in by a slip of the mouse.
     */
    public function deactivate(User $actor, User $user): bool
    {
        return $actor->canAccessDashboard() && $actor->isNot($user);
    }

    public function resetPassword(User $actor, User $user): bool
    {
        return $actor->canAccessDashboard();
    }

    public function assignModels(User $actor, User $user): bool
    {
        return $actor->canAccessDashboard();
    }
}
