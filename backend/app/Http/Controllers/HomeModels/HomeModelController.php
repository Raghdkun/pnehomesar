<?php

namespace App\Http\Controllers\HomeModels;

use App\Actions\HomeModels\DeleteHomeModel;
use App\Enums\HomeModelStatus;
use App\Enums\UploadSessionStatus;
use App\Http\Controllers\Controller;
use App\Http\Requests\HomeModels\UpdateHomeModelRequest;
use App\Http\Resources\Dashboard\HomeModelData;
use App\Http\Resources\Dashboard\UserData;
use App\Http\Resources\UploadSessionResource;
use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;
use Illuminate\Validation\Rule;
use Illuminate\Validation\ValidationException;
use Inertia\Inertia;
use Inertia\Response;

class HomeModelController extends Controller
{
    public function index(Request $request): Response
    {
        Gate::authorize('viewAny', HomeModel::class);

        $filters = $request->validate([
            'search' => ['nullable', 'string', 'max:100'],
            'status' => ['nullable', Rule::enum(HomeModelStatus::class)],
        ]);

        $models = HomeModel::query()
            ->withCount('users')
            ->when($filters['search'] ?? null, function (Builder $query, string $search): void {
                $term = '%'.str_replace(['\\', '%', '_'], ['\\\\', '\\%', '\\_'], $search).'%';
                $query->where(fn (Builder $q) => $q->whereLike('name', $term)->orWhereLike('description', $term));
            })
            ->when($filters['status'] ?? null, fn (Builder $query, string $status) => $query->where('status', $status))
            ->latest()
            ->paginate(12)
            ->withQueryString();

        return Inertia::render('models/index', [
            'models' => HomeModelData::collection($models),
            'filters' => [
                'search' => $filters['search'] ?? '',
                'status' => $filters['status'] ?? '',
            ],
        ]);
    }

    public function create(): Response
    {
        Gate::authorize('create', HomeModel::class);

        return Inertia::render('models/upload', [
            'uploadConfig' => self::uploadConfig(),
        ]);
    }

    public function show(HomeModel $model): Response
    {
        Gate::authorize('update', $model);

        $model->load('uploader')->loadCount('users');

        // A replacement upload in flight, so the page can resume or show progress.
        $activeUpload = $model->uploadSessions()
            ->whereIn('status', [UploadSessionStatus::Uploading, UploadSessionStatus::Assembling, UploadSessionStatus::Failed])
            ->latest()
            ->first();

        return Inertia::render('models/show', [
            'model' => HomeModelData::make($model),
            'fileUrl' => $model->hasFile() ? route('models.file', $model) : null,
            'assignedUserIds' => $model->users()->pluck('users.id'),
            'users' => UserData::collection(User::query()->orderBy('name')->get()),
            'activeUpload' => $activeUpload ? UploadSessionResource::make($activeUpload) : null,
            'uploadConfig' => self::uploadConfig(),
        ]);
    }

    public function update(UpdateHomeModelRequest $request, HomeModel $model): RedirectResponse
    {
        $model->update($request->validated());

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Model details saved.')]);

        return back();
    }

    public function destroy(HomeModel $model, DeleteHomeModel $delete): RedirectResponse
    {
        Gate::authorize('delete', $model);

        if ($model->uploadSessions()->where('status', UploadSessionStatus::Assembling)->exists()) {
            throw ValidationException::withMessages([
                'model' => __('This model is still being processed. Try again in a moment.'),
            ]);
        }

        $delete->handle($model);

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Model deleted.')]);

        return to_route('models.index');
    }

    /**
     * @return array<string, int>
     */
    public static function uploadConfig(): array
    {
        return [
            'maxSize' => (int) config('uploads.max_size'),
            'chunkSize' => (int) config('uploads.chunk_size'),
            'parallelChunks' => (int) config('uploads.parallel_chunks'),
            'maxRetries' => (int) config('uploads.max_retries'),
            'largeModelWarningSize' => (int) config('uploads.large_model_warning_size'),
            'optimizerMinSize' => config('optimizer.enabled') ? (int) config('optimizer.min_size') : PHP_INT_MAX,
        ];
    }
}
