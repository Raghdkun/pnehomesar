<?php

namespace App\Jobs;

use App\Models\HomeModel;
use App\Services\GlbInspector;
use App\Services\ModelFileStore;
use App\Services\ModelOptimizer;
use Illuminate\Contracts\Queue\ShouldBeUnique;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

/**
 * Makes the sharper "HD" copy for the app's 3D view: larger textures, kept
 * compressed in graphics memory (KTX2), and gentler simplification than the
 * light copy. Optional by design: if it fails, or the compression tool is
 * not installed, the model is unaffected and phones use the light copy.
 */
class BuildHdCopy implements ShouldBeUnique, ShouldQueue
{
    use Queueable;

    public int $tries = 1;

    public int $timeout = 2400;

    public bool $failOnTimeout = true;

    public int $uniqueFor = 2400;

    /**
     * @param  string  $forChecksum  The original upload this copy is for.
     */
    public function __construct(public int $modelId, public string $forChecksum) {}

    public function uniqueId(): string
    {
        return $this->modelId.':'.$this->forChecksum;
    }

    public function handle(ModelOptimizer $optimizer, ModelFileStore $files, GlbInspector $inspector): void
    {
        $model = HomeModel::query()->find($this->modelId);

        if (! config('optimizer.hd.enabled')
            || $model === null
            || ! $model->hasFile()
            || $model->checksum_sha256 !== $this->forChecksum
            // A small model is sent as it is; there is nothing to sharpen.
            || $model->file_size <= config('optimizer.min_size')) {
            return;
        }

        $input = $files->localPath((string) $model->file_path);
        $output = sys_get_temp_dir().'/hd-'.Str::uuid().'.glb';

        try {
            $optimizer->optimizeHd($input->path, $output);
            $inspector->assertValid($output);

            $size = (int) filesize($output);
            $checksum = (string) hash_file('sha256', $output);
            $previous = $model->hd_path;
            $path = $files->storeGlb($model, $output);

            // The file may have been replaced while this ran.
            if ($model->refresh()->checksum_sha256 !== $this->forChecksum) {
                $files->delete($path);

                return;
            }

            $model->forceFill([
                'hd_path' => $path,
                'hd_size' => $size,
                'hd_checksum_sha256' => $checksum,
                'hd_for' => $this->forChecksum,
            ])->save();

            if ($previous !== null && $previous !== $path) {
                $files->delete($previous);
            }
        } catch (Throwable $exception) {
            Log::warning('HD copy failed', ['model' => $this->modelId, 'error' => $exception->getMessage()]);
        } finally {
            @unlink($output);
            $input->cleanup();
        }
    }
}
