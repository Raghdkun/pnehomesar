<?php

namespace App\Http\Controllers\Api\V1;

use App\Exceptions\ApiException;
use App\Http\Controllers\Controller;
use App\Models\HomeModel;
use App\Models\User;
use App\Services\ModelFileStore;
use Illuminate\Http\Request;
use Symfony\Component\HttpFoundation\Response;

class ModelFileController extends Controller
{
    /**
     * The target of a signed download URL. No bearer token is needed, so a
     * background downloader can fetch and resume with plain Range requests.
     *
     * A valid signature is not enough on its own: the user named in the URL
     * must still be active and the model still published and assigned to
     * them. Unassigning or deactivating therefore cuts off links already
     * handed out.
     */
    public function __invoke(Request $request, int $id, ModelFileStore $files): Response
    {
        $user = User::query()->find($request->integer('user'));

        if ($user === null) {
            abort(404);
        }

        if (! $user->is_active) {
            throw ApiException::accountInactive();
        }

        $model = HomeModel::query()->visibleTo($user)->findOrFail($id);

        abort_unless($model->hasFile(), 404);

        // The variant is part of the signed URL, so it cannot be changed.
        $hd = $request->query('variant') === 'hd';

        abort_if($hd && ! $model->hasHdCopy(), 404);

        $response = $files->response(
            (string) ($hd ? $model->hd_path : $model->deliveryPath()),
            $model->original_filename ?? 'model.glb',
            ModelFileStore::GLB_MIME,
            download: true,
        );

        // The checksum lets a client detect that the file changed mid-resume.
        $response->headers->set('ETag', '"'.($hd ? $model->hd_checksum_sha256 : $model->deliveryChecksum()).'"');
        $response->headers->set('Cache-Control', 'private, no-store');

        return $response;
    }
}
