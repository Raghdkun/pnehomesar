<?php

namespace App\Http\Controllers\HomeModels;

use App\Enums\HomeModelStatus;
use App\Http\Controllers\Controller;
use App\Models\HomeModel;
use Illuminate\Http\RedirectResponse;
use Illuminate\Support\Facades\Gate;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;

class HomeModelPublicationController extends Controller
{
    public function store(HomeModel $model): RedirectResponse
    {
        Gate::authorize('publish', $model);

        if ($model->status !== HomeModelStatus::Draft || ! $model->hasFile()) {
            throw ValidationException::withMessages([
                'status' => __('Only a draft with a processed file can be published.'),
            ]);
        }

        $model->forceFill(['status' => HomeModelStatus::Published, 'published_at' => now()])->save();

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Model published. Assigned users can now see it.')]);

        return back();
    }

    public function destroy(HomeModel $model): RedirectResponse
    {
        Gate::authorize('publish', $model);

        if ($model->status === HomeModelStatus::Published) {
            $model->forceFill(['status' => HomeModelStatus::Draft, 'published_at' => null])->save();
        }

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Model unpublished. It is hidden from the app.')]);

        return back();
    }
}
