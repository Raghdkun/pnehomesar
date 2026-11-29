<?php

namespace App\Http\Controllers\HomeModels;

use App\Http\Controllers\Controller;
use App\Http\Requests\HomeModels\StoreThumbnailRequest;
use App\Models\HomeModel;
use App\Services\ModelFileStore;
use Illuminate\Http\RedirectResponse;
use Illuminate\Support\Facades\Gate;
use Inertia\Inertia;
use Symfony\Component\HttpFoundation\Response;

class HomeModelThumbnailController extends Controller
{
    public function show(HomeModel $model, ModelFileStore $files): Response
    {
        Gate::authorize('update', $model);

        abort_if($model->thumbnail_path === null, 404);

        $response = $files->response(
            $model->thumbnail_path,
            'thumbnail.'.pathinfo($model->thumbnail_path, PATHINFO_EXTENSION),
            $files->disk()->mimeType($model->thumbnail_path) ?: 'application/octet-stream',
        );

        // The URL carries a version, so the browser may cache privately.
        $response->headers->set('Cache-Control', 'private, max-age=86400');

        return $response;
    }

    public function store(StoreThumbnailRequest $request, HomeModel $model, ModelFileStore $files): RedirectResponse
    {
        $previous = $model->thumbnail_path;

        $model->forceFill(['thumbnail_path' => $files->storeThumbnail($model, $request->file('thumbnail'))])->save();
        $files->delete($previous);

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Thumbnail saved.')]);

        return back();
    }

    public function destroy(HomeModel $model, ModelFileStore $files): RedirectResponse
    {
        Gate::authorize('update', $model);

        $files->delete($model->thumbnail_path);
        $model->forceFill(['thumbnail_path' => null])->save();

        Inertia::flash('toast', ['type' => 'success', 'message' => __('Thumbnail removed.')]);

        return back();
    }
}
