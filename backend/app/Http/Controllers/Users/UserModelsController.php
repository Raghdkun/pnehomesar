<?php

namespace App\Http\Controllers\Users;

use App\Actions\HomeModels\SyncAssignments;
use App\Http\Controllers\Controller;
use App\Http\Requests\Users\SyncUserModelsRequest;
use App\Models\User;
use Illuminate\Http\RedirectResponse;
use Inertia\Inertia;

class UserModelsController extends Controller
{
    public function __invoke(SyncUserModelsRequest $request, User $user, SyncAssignments $sync): RedirectResponse
    {
        /** @var array<int, int> $ids */
        $ids = array_map(intval(...), $request->validated('home_model_ids'));

        $sync->forUser($user, $ids, $request->user());

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Assigned models updated.')]);

        return back();
    }
}
