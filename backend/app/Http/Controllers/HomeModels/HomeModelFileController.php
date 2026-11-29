<?php

namespace App\Http\Controllers\HomeModels;

use App\Http\Controllers\Controller;
use App\Models\HomeModel;
use App\Services\ModelFileStore;
use Illuminate\Support\Facades\Gate;
use Symfony\Component\HttpFoundation\Response;

class HomeModelFileController extends Controller
{
    /**
     * The GLB for the dashboard's 3D preview. Admins only; app users get
     * their files through signed API URLs instead.
     */
    public function __invoke(HomeModel $model, ModelFileStore $files): Response
    {
        Gate::authorize('update', $model);

        abort_unless($model->hasFile(), 404);

        return $files->response(
            (string) $model->file_path,
            $model->original_filename ?? 'model.glb',
            ModelFileStore::GLB_MIME,
        );
    }
}
