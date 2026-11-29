<?php

namespace App\Policies;

use App\Models\HomeModel;
use App\Models\User;

class HomeModelPolicy
{
    public function viewAny(User $actor): bool
    {
        return $actor->is_active;
    }

    /**
     * Admins see everything. App users see a model only when it is published
     * and assigned to them. Callers must answer a denial with 404, not 403,
     * so model IDs cannot be probed.
     */
    public function view(User $actor, HomeModel $model): bool
    {
        if (! $actor->is_active) {
            return false;
        }

        if ($actor->isAdmin()) {
            return true;
        }

        return $model->isPublished()
            && $model->users()->whereKey($actor->getKey())->exists();
    }

    /**
     * Downloading needs the same visibility plus a stored file.
     */
    public function download(User $actor, HomeModel $model): bool
    {
        return $model->hasFile() && $this->view($actor, $model);
    }

    public function create(User $actor): bool
    {
        return $actor->canAccessDashboard();
    }

    public function update(User $actor, HomeModel $model): bool
    {
        return $actor->canAccessDashboard();
    }

    public function publish(User $actor, HomeModel $model): bool
    {
        return $actor->canAccessDashboard();
    }

    public function delete(User $actor, HomeModel $model): bool
    {
        return $actor->canAccessDashboard();
    }

    public function assign(User $actor, HomeModel $model): bool
    {
        return $actor->canAccessDashboard();
    }
}
