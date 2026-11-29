<?php

namespace App\Http\Controllers\Uploads;

use App\Actions\Uploads\StoreChunk;
use App\Exceptions\UploadException;
use App\Http\Controllers\Controller;
use App\Http\Resources\UploadSessionResource;
use App\Models\UploadSession;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;

class UploadChunkController extends Controller
{
    /**
     * Receive one chunk as a raw request body. Authorised on every call:
     * an active admin who owns the session.
     */
    public function __invoke(Request $request, UploadSession $upload, int $index, StoreChunk $store): UploadSessionResource
    {
        Gate::authorize('update', $upload);

        $declared = $request->headers->get('Content-Length');

        // Refuse a wrong-sized chunk from its header, before reading the body.
        if ($index >= 0 && $index < $upload->chunk_count
            && is_numeric($declared) && (int) $declared !== $upload->expectedChunkSize($index)) {
            throw (int) $declared > $upload->expectedChunkSize($index)
                ? UploadException::tooLarge("Chunk {$index} is larger than declared.")
                : UploadException::invalid("Chunk {$index} has the wrong size.");
        }

        /** @var resource $body */
        $body = $request->getContent(asResource: true);

        return UploadSessionResource::make($store->handle($upload, $index, $body));
    }
}
