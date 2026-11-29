<?php

namespace App\Policies;

use App\Models\UploadSession;
use App\Models\User;

/**
 * Every chunk request is authorised here: an active admin who owns the session.
 */
class UploadSessionPolicy
{
    public function create(User $actor): bool
    {
        return $actor->canAccessDashboard();
    }

    public function view(User $actor, UploadSession $session): bool
    {
        return $this->owns($actor, $session);
    }

    public function update(User $actor, UploadSession $session): bool
    {
        return $this->owns($actor, $session);
    }

    public function delete(User $actor, UploadSession $session): bool
    {
        return $this->owns($actor, $session);
    }

    private function owns(User $actor, UploadSession $session): bool
    {
        return $actor->canAccessDashboard() && $session->user_id === $actor->id;
    }
}
