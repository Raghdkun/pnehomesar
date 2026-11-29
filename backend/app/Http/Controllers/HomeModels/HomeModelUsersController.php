<?php

namespace App\Http\Controllers\HomeModels;

use App\Actions\HomeModels\SyncAssignments;
use App\Http\Controllers\Controller;
use App\Http\Requests\HomeModels\SyncModelUsersRequest;
use App\Models\HomeModel;
use Illuminate\Http\RedirectResponse;
use Inertia\Inertia;

class HomeModelUsersController extends Controller
{
    public function __invoke(SyncModelUsersRequest $request, HomeModel $model, SyncAssignments $sync): RedirectResponse
    {
        /** @var array<int, int> $ids */
        $ids = array_map(intval(...), $request->validated('user_ids'));

        $sync->forModel($model, $ids, $request->user());

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Assigned users updated.')]);

        return back();
    }
}
