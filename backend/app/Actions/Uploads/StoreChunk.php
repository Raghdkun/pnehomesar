<?php

namespace App\Actions\Uploads;

use App\Exceptions\UploadException;
use App\Models\UploadSession;
use App\Services\GlbInspector;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Storage;

class StoreChunk
{
    /**
     * Write one chunk to temporary storage. Nothing else happens here:
     * assembly, validation and hashing run later on the queue.
     *
     * @param  resource  $body  The raw request body stream.
     */
    public function handle(UploadSession $session, int $index, $body): UploadSession
    {
        if (! $session->status->isOpen()) {
            throw UploadException::conflict('This upload is no longer accepting chunks.');
        }

        if ($session->expires_at->isPast()) {
            throw UploadException::conflict('This upload session has expired. Start the upload again.');
        }

        if ($index < 0 || $index >= $session->chunk_count) {
            throw UploadException::invalid("Chunk {$index} is outside this upload ({$session->chunk_count} chunks).");
        }

        $expected = $session->expectedChunkSize($index);
        $buffer = tmpfile();

        if ($buffer === false) {
            throw new \RuntimeException('Could not create a temporary file for the chunk.');
        }

        try {
            // Read one byte more than allowed, so an oversized body is
            // detected without ever accepting it in full.
            $written = stream_copy_to_stream($body, $buffer, $expected + 1);

            if ($written > $expected) {
                throw UploadException::tooLarge("Chunk {$index} is larger than the declared {$expected} bytes.");
            }

            if ($written !== $expected) {
                throw UploadException::invalid("Chunk {$index} is incomplete: expected {$expected} bytes, received {$written}.");
            }

            rewind($buffer);

            if ($index === 0 && ! GlbInspector::startsWithMagic((string) fread($buffer, 4))) {
                throw UploadException::invalid('This is not a GLB file: the glTF header is missing.');
            }

            rewind($buffer);

            Storage::disk(config('uploads.disks.chunks'))->writeStream($session->chunkPath($index), $buffer);
        } finally {
            if (is_resource($buffer)) {
                fclose($buffer);
            }
        }

        return $this->markReceived($session, $index);
    }

    /**
     * Chunks arrive in parallel, so the list is updated under a row lock.
     */
    private function markReceived(UploadSession $session, int $index): UploadSession
    {
        return DB::transaction(function () use ($session, $index): UploadSession {
            $locked = UploadSession::query()->lockForUpdate()->find($session->id);

            // The upload was cancelled, finished or pruned while this chunk
            // was in flight. Remove what was just written so nothing is left
            // behind, and never overwrite a chunk during assembly.
            if (! $locked instanceof UploadSession || ! $locked->status->isOpen()) {
                Storage::disk(config('uploads.disks.chunks'))->delete($session->chunkPath($index));

                throw UploadException::conflict('This upload is no longer accepting chunks.');
            }

            $received = array_values(array_unique([...$locked->received_chunks, $index]));
            sort($received);

            $locked->update([
                'received_chunks' => $received,
                'expires_at' => now()->addHours(config('uploads.session_ttl_hours')),
            ]);

            return $locked;
        });
    }
}
