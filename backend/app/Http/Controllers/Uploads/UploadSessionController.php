<?php

namespace App\Http\Controllers\Uploads;

use App\Actions\Uploads\DiscardUpload;
use App\Actions\Uploads\StartUpload;
use App\Enums\UploadSessionStatus;
use App\Exceptions\UploadException;
use App\Http\Controllers\Controller;
use App\Http\Requests\Uploads\StartUploadRequest;
use App\Http\Resources\UploadSessionResource;
use App\Models\UploadSession;
use Illuminate\Http\JsonResponse;
use Illuminate\Support\Facades\Gate;

class UploadSessionController extends Controller
{
    public function store(StartUploadRequest $request, StartUpload $start): JsonResponse
    {
        /** @var array{filename: string, total_size: int, chunk_size: int, chunk_count: int, checksum_sha256: string, name?: string|null} $data */
        $data = $request->safe()->except('home_model_id');

        $session = $start->handle($request->user(), $data, $request->replacing());

        return UploadSessionResource::make($session)
            ->response()
            ->setStatusCode($session->wasRecentlyCreated ? 201 : 200);
    }

    /**
     * Which chunks the server already has. The uploader calls this to resume.
     */
    public function show(UploadSession $upload): UploadSessionResource
    {
        Gate::authorize('view', $upload);

        return UploadSessionResource::make($upload);
    }

    public function destroy(UploadSession $upload, DiscardUpload $discard): JsonResponse
    {
        Gate::authorize('delete', $upload);

        if ($upload->status === UploadSessionStatus::Assembling) {
            throw UploadException::conflict('The file is already being processed and cannot be cancelled.');
        }

        if ($upload->status === UploadSessionStatus::Uploading) {
            $discard->handle($upload);
        }

        return response()->json(null, 204);
    }
}
