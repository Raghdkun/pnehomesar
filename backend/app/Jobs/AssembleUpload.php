<?php

namespace App\Jobs;

use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use App\Enums\UploadSessionStatus;
use App\Exceptions\InvalidGlbException;
use App\Models\UploadSession;
use App\Services\GlbInspector;
use App\Services\ModelFileStore;
use Illuminate\Contracts\Filesystem\Filesystem;
use Illuminate\Contracts\Queue\ShouldBeUnique;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Facades\Storage;
use Throwable;

/**
 * Joins the chunks of a finished upload into one GLB, validates it and
 * computes its SHA-256, all by streaming. Memory use stays at one read
 * buffer no matter how large the file is.
 */
class AssembleUpload implements ShouldBeUnique, ShouldQueue
{
    use Queueable;

    private const int BUFFER_BYTES = 1024 * 1024;

    public int $tries = 1;

    public int $timeout = 3600;

    public bool $failOnTimeout = true;

    public int $uniqueFor = 3600;

    public function __construct(public string $sessionId) {}

    public function uniqueId(): string
    {
        return $this->sessionId;
    }

    public function handle(GlbInspector $inspector, ModelFileStore $files): void
    {
        $session = UploadSession::query()->with('homeModel')->find($this->sessionId);

        if ($session === null || $session->status !== UploadSessionStatus::Assembling || $session->homeModel === null) {
            return;
        }

        $assembled = tempnam(sys_get_temp_dir(), 'glb-');

        if ($assembled === false) {
            throw new \RuntimeException('Could not create a temporary file for assembly.');
        }

        try {
            $checksum = $this->assemble($session, $assembled);

            if (filesize($assembled) !== $session->total_size) {
                throw new InvalidGlbException('The assembled file size does not match the declared size.');
            }

            if (! hash_equals($session->checksum_sha256, $checksum)) {
                throw new InvalidGlbException('The file was damaged in transit: its checksum does not match. Please upload it again.');
            }

            $inspector->assertValid($assembled);
        } catch (InvalidGlbException $exception) {
            @unlink($assembled);
            $this->reject($session, $exception->getMessage());

            return;
        } catch (Throwable $exception) {
            @unlink($assembled);

            throw $exception;
        }

        $model = $session->homeModel;
        $previousPath = $model->file_path;
        try {
            $newPath = $files->storeGlb($model, $assembled);
        } catch (Throwable $exception) {
            @unlink($assembled);

            throw $exception;
        }

        $previousOptimized = $model->optimized_path;

        DB::transaction(function () use ($session, $model, $newPath, $checksum): void {
            // The model stays in "processing" while a phone-sized copy is
            // made. It then lands as a draft, so an admin checks the preview
            // before it reaches anyone's phone.
            $model->forceFill([
                'file_path' => $newPath,
                'original_filename' => $session->filename,
                'file_size' => $session->total_size,
                'checksum_sha256' => $checksum,
                'status' => HomeModelStatus::Processing,
                'failure_reason' => null,
                'published_at' => null,
                'optimization_status' => OptimizationStatus::Pending,
                'optimization_error' => null,
                'optimized_path' => null,
                'optimized_size' => null,
                'optimized_checksum_sha256' => null,
            ])->save();

            $session->update(['status' => UploadSessionStatus::Completed]);
        });

        $files->delete($previousOptimized);
        OptimizeModel::dispatch($model->id, $checksum);

        $files->delete($previousPath);
        $this->chunks()->deleteDirectory($session->chunkDirectory());
    }

    /**
     * If the job itself dies (timeout, lost worker, full disk), say so on the
     * model instead of leaving it in "processing" forever.
     */
    public function failed(?Throwable $exception): void
    {
        Log::error('GLB assembly failed', ['session' => $this->sessionId, 'error' => $exception?->getMessage()]);

        $session = UploadSession::query()->with('homeModel')->find($this->sessionId);

        if ($session !== null && $session->status === UploadSessionStatus::Assembling) {
            $this->reject($session, 'Processing failed on the server. Please upload the file again.');
        }
    }

    /**
     * Append every chunk in order and return the SHA-256 of the result.
     */
    private function assemble(UploadSession $session, string $target): string
    {
        $output = fopen($target, 'wb');

        if ($output === false) {
            throw new \RuntimeException('Could not open the assembly target for writing.');
        }

        $hash = hash_init('sha256');

        try {
            for ($index = 0; $index < $session->chunk_count; $index++) {
                $input = $this->chunks()->readStream($session->chunkPath($index));

                if (! is_resource($input)) {
                    throw new \RuntimeException("Chunk {$index} is missing from temporary storage.");
                }

                try {
                    while (! feof($input)) {
                        $buffer = fread($input, self::BUFFER_BYTES);

                        if ($buffer === false) {
                            throw new \RuntimeException("Chunk {$index} could not be read.");
                        }

                        if ($buffer === '') {
                            continue;
                        }

                        hash_update($hash, $buffer);

                        if (fwrite($output, $buffer) !== strlen($buffer)) {
                            throw new \RuntimeException('Could not write the assembled file. The disk may be full.');
                        }
                    }
                } finally {
                    fclose($input);
                }
            }
        } finally {
            fclose($output);
        }

        return hash_final($hash);
    }

    private function reject(UploadSession $session, string $reason): void
    {
        $session->update(['status' => UploadSessionStatus::Failed, 'failure_reason' => $reason]);

        $model = $session->homeModel;

        // A failed replacement leaves the existing, working file untouched.
        if ($model !== null && ! $model->hasFile()) {
            $model->forceFill(['status' => HomeModelStatus::Failed, 'failure_reason' => $reason])->save();
        }

        $this->chunks()->deleteDirectory($session->chunkDirectory());
    }

    private function chunks(): Filesystem
    {
        return Storage::disk(config('uploads.disks.chunks'));
    }
}
