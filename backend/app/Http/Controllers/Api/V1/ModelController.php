<?php

namespace App\Http\Controllers\Api\V1;

use App\Http\Controllers\Controller;
use App\Http\Resources\Api\V1\HomeModelResource;
use App\Models\HomeModel;
use App\Services\ModelFileStore;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\AnonymousResourceCollection;
use Illuminate\Support\Facades\URL;
use Symfony\Component\HttpFoundation\Response;

/**
 * Everything here goes through HomeModel::visibleTo(): published AND assigned
 * to the caller. Anything else is a 404, never a 403, so IDs cannot be probed.
 */
class ModelController extends Controller
{
    public function index(Request $request): AnonymousResourceCollection
    {
        $validated = $request->validate([
            'per_page' => ['nullable', 'integer', 'min:1', 'max:'.config('api.max_per_page')],
            'page' => ['nullable', 'integer', 'min:1'],
        ]);

        $perPage = (int) ($validated['per_page'] ?? config('api.default_per_page'));

        return HomeModelResource::collection(
            HomeModel::query()
                ->visibleTo($request->user())
                ->orderBy('name')
                ->orderBy('id')
                ->paginate($perPage),
        );
    }

    public function show(Request $request, int $id): HomeModelResource
    {
        return HomeModelResource::make($this->find($request, $id));
    }

    /**
     * A short-lived signed URL for the GLB. It is bound to this user and is
     * re-checked against their access when it is used.
     */
    public function download(Request $request, int $id): JsonResponse
    {
        $model = $this->find($request, $id);

        abort_unless($model->hasFile(), 404);

        $expiresAt = now()->addMinutes(config('api.download_url_ttl'));

        return response()->json([
            'data' => [
                'url' => URL::temporarySignedRoute('api.v1.models.file', $expiresAt, [
                    'id' => $model->id,
                    'user' => $request->user()->id,
                ]),
                'expires_at' => $expiresAt->toIso8601String(),
                'filename' => $model->original_filename ?? 'model.glb',
                // The phone-sized copy when there is one, otherwise the original.
                'size' => $model->deliverySize(),
                'checksum_sha256' => $model->deliveryChecksum(),
                'content_type' => ModelFileStore::GLB_MIME,
            ],
        ]);
    }

    public function thumbnail(Request $request, int $id, ModelFileStore $files): Response
    {
        $model = $this->find($request, $id);

        abort_if($model->thumbnail_path === null, 404);

        $response = $files->response(
            $model->thumbnail_path,
            'thumbnail.'.pathinfo($model->thumbnail_path, PATHINFO_EXTENSION),
            $files->disk()->mimeType($model->thumbnail_path) ?: 'application/octet-stream',
        );

        $response->headers->set('Cache-Control', 'private, max-age=86400');

        return $response;
    }

    public function walkMap(Request $request, int $id, ModelFileStore $files): Response
    {
        $model = $this->find($request, $id);

        abort_unless($model->hasWalkMap(), 404);

        $response = $files->response((string) $model->walk_map_path, 'walk-map.pnec', 'application/octet-stream', download: true);

        // The URL carries the model file's version, so it never goes stale.
        $response->headers->set('Cache-Control', 'private, max-age=86400');

        return $response;
    }

    private function find(Request $request, int $id): HomeModel
    {
        return HomeModel::query()->visibleTo($request->user())->findOrFail($id);
    }
}
