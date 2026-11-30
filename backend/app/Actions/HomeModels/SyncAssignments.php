<?php

namespace App\Actions\HomeModels;

use App\Models\HomeModel;
use App\Models\User;

class SyncAssignments
{
    /**
     * Set exactly which users a model is assigned to. Existing assignments
     * keep their original assigned_at and assigned_by.
     *
     * @param  array<int, int>  $userIds
     */
    public function forModel(HomeModel $model, array $userIds, User $admin): void
    {
        $model->users()->sync($this->withAudit($userIds, $model->users()->pluck('users.id')->all(), $admin));
    }

    /**
     * Set exactly which models a user is assigned.
     *
     * @param  array<int, int>  $modelIds
     */
    public function forUser(User $user, array $modelIds, User $admin): void
    {
        $user->homeModels()->sync($this->withAudit($modelIds, $user->homeModels()->pluck('home_models.id')->all(), $admin));
    }

    /**
     * @param  array<int, int>  $ids
     * @param  array<int, int>  $existing
     * @return array<int, array<string, mixed>>
     */
    private function withAudit(array $ids, array $existing, User $admin): array
    {
        $sync = [];

        // Every entry is keyed by ID. Mixing plain values with ID keys would
        // let a new ID collide with a list index and drop an assignment.
        foreach (array_unique($ids) as $id) {
            if (in_array($id, $existing, true)) {
                $sync[$id] = [];
            } else {
                $sync[$id] = ['assigned_by' => $admin->id, 'assigned_at' => now()];
            }
        }

        return $sync;
    }
}
