<?php

namespace App\Services;

use App\Models\HomeModel;
use Illuminate\Contracts\Filesystem\Filesystem;
use Illuminate\Filesystem\LocalFilesystemAdapter;
use Illuminate\Http\UploadedFile;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;
use Symfony\Component\HttpFoundation\Response;
use Symfony\Component\HttpFoundation\ResponseHeaderBag;

/**
 * The one place that knows where model files live and how they are served.
 *
 * Files sit on a private disk and are never linked into public/. Moving to
 * S3-compatible storage means changing MODELS_DISK; callers do not change.
 */
class ModelFileStore
{
    public const string GLB_MIME = 'model/gltf-binary';

    public function disk(): Filesystem
    {
        return Storage::disk(config('uploads.disks.models'));
    }

    public function newGlbPath(HomeModel $model): string
    {
        return $model->id.'/'.Str::uuid().'.glb';
    }

    /**
     * Move an assembled local file into place without loading it into memory.
     */
    public function storeGlb(HomeModel $model, string $localPath): string
    {
        $path = $this->newGlbPath($model);
        $disk = $this->disk();

        if ($disk instanceof LocalFilesystemAdapter) {
            $disk->makeDirectory(dirname($path));

            // rename() is instant on one filesystem and copies across volumes.
            if (! rename($localPath, $disk->path($path))) {
                throw new \RuntimeException('The assembled file could not be moved into storage.');
            }

            return $path;
        }

        $stream = fopen($localPath, 'rb');

        if ($stream === false) {
            throw new \RuntimeException('The assembled file could not be opened.');
        }

        try {
            $disk->writeStream($path, $stream);
        } finally {
            if (is_resource($stream)) {
                fclose($stream);
            }
            @unlink($localPath);
        }

        return $path;
    }

    public function storeThumbnail(HomeModel $model, UploadedFile $file): string
    {
        $path = $model->id.'/thumb-'.Str::uuid().'.'.$file->extension();

        $this->disk()->putFileAs(dirname($path), $file, basename($path));

        return $path;
    }

    public function delete(?string $path): void
    {
        if ($path !== null && $this->disk()->exists($path)) {
            $this->disk()->delete($path);
        }
    }

    /**
     * Remove everything stored for a model.
     */
    public function deleteAll(HomeModel $model): void
    {
        $this->disk()->deleteDirectory((string) $model->id);
    }

    /**
     * Total bytes of stored GLB files, from the database rather than a disk scan.
     */
    public function storageUsed(): int
    {
        return (int) HomeModel::query()->sum('file_size');
    }

    /**
     * Serve a stored file without reading it into PHP memory.
     *
     * Behind nginx (production) the response is only an X-Accel-Redirect
     * header: nginx sends the bytes and handles Range requests itself.
     * Without it, BinaryFileResponse streams from disk and still honours
     * Range. On a non-local disk the client is redirected to a temporary URL.
     */
    public function response(string $path, string $filename, string $contentType, bool $download = false): Response
    {
        $disk = $this->disk();
        $disposition = $download ? ResponseHeaderBag::DISPOSITION_ATTACHMENT : ResponseHeaderBag::DISPOSITION_INLINE;

        if (! $disk instanceof LocalFilesystemAdapter) {
            return redirect()->away($disk->temporaryUrl($path, now()->addMinutes(30)));
        }

        if (config('uploads.accel_redirect.enabled')) {
            $headers = new ResponseHeaderBag;

            return response('', 200, [
                'X-Accel-Redirect' => rtrim((string) config('uploads.accel_redirect.prefix'), '/').'/'.$path,
                'Content-Type' => $contentType,
                'Content-Disposition' => $headers->makeDisposition($disposition, $filename, Str::ascii($filename)),
            ]);
        }

        return response()->file($disk->path($path), [
            'Content-Type' => $contentType,
            'Content-Disposition' => (new ResponseHeaderBag)->makeDisposition($disposition, $filename, Str::ascii($filename)),
        ]);
    }
}
