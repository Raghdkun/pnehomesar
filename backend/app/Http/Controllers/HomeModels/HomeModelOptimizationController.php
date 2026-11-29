<?php

namespace App\Http\Controllers\HomeModels;

use App\Enums\OptimizationStatus;
use App\Http\Controllers\Controller;
use App\Jobs\OptimizeModel;
use App\Models\HomeModel;
use Illuminate\Http\RedirectResponse;
use Illuminate\Support\Facades\Gate;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;

class HomeModelOptimizationController extends Controller
{
    /**
     * Make the phone-sized copy again, for example after the optimiser's
     * settings changed or an earlier run failed. A published model stays
     * published and keeps serving its current file until the new copy is ready.
     */
    public function __invoke(HomeModel $model): RedirectResponse
    {
        Gate::authorize('update', $model);

        if (! $model->hasFile() || $model->optimization_status === OptimizationStatus::Pending) {
            throw ValidationException::withMessages([
                'optimization' => __('This model has no file yet, or is already being optimised.'),
            ]);
        }

        $model->forceFill([
            'optimization_status' => $model->hasOptimizedFile() ? OptimizationStatus::Done : OptimizationStatus::Pending,
            'optimization_error' => null,
        ])->save();

        OptimizeModel::dispatch($model->id, (string) $model->checksum_sha256);

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Optimisation started. This can take a few minutes.')]);

        return back();
    }
}
