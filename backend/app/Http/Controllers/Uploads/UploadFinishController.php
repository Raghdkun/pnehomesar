<?php

namespace App\Http\Controllers\Uploads;

use App\Actions\Uploads\FinishUpload;
use App\Http\Controllers\Controller;
use App\Http\Resources\UploadSessionResource;
use App\Models\UploadSession;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Gate;

class UploadFinishController extends Controller
{
    /**
     * All chunks are in: queue the assembly. Returns at once with 202.
     */
    public function __invoke(UploadSession $upload, FinishUpload $finish): JsonResponse
    {
        Gate::authorize('update', $upload);

        return UploadSessionResource::make($finish->handle($upload))
            ->response()
            ->setStatusCode(202);
    }
}
