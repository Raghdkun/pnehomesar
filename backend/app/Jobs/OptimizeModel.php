<?php

namespace App\Jobs;

use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use App\Exceptions\InvalidGlbException;
use App\Models\HomeModel;
use App\Services\GlbInspector;
use App\Services\ModelFileStore;
use App\Services\ModelOptimizer;
use Illuminate\Contracts\Queue\ShouldBeUnique;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Log;
use Throwable;

/**
 * Makes the phone-sized copy of a model's GLB. The model stays in
 * "processing" until this finishes, so nothing half-ready can be published.
 *
 * It never blocks a model for good: if optimisation fails, the model still
 * becomes a draft and phones are given the original file.
 */
class OptimizeModel implements ShouldBeUnique, ShouldQueue
{
    use Queueable;

    public int $tries = 1;

    public int $timeout = 2100;

    public bool $failOnTimeout = true;

    public int $uniqueFor = 2100;

    /**
     * @param  string  $forChecksum  The original file this run is for. If the
     *                               file has been replaced since, the result is discarded.
     */
    public function __construct(public int $modelId, public string $forChecksum) {}

    public function uniqueId(): string
    {
        return $this->modelId.':'.$this->forChecksum;
    }

    public function handle(ModelOptimizer $optimizer, ModelFileStore $files, GlbInspector $inspector): void
    {
        $model = HomeModel::query()->find($this->modelId);

        if ($model === null || ! $model->hasFile() || $model->checksum_sha256 !== $this->forChecksum) {
            return;
        }

        if (! config('optimizer.enabled') || $model->file_size <= config('optimizer.min_size')) {
            $this->finish($model, OptimizationStatus::Skipped);

            return;
        }

        $input = $files->localPath((string) $model->file_path);
        $base = (string) tempnam(sys_get_temp_dir(), 'opt-');
        $output = $base.'.glb';

        try {
            $optimizer->optimize($input->path, $output);
            $inspector->assertValid($output);

            $size = (int) filesize($output);

            // An "optimised" file that is not smaller helps nobody.
            if ($size >= $model->file_size) {
                @unlink($output);
                $this->finish($model, OptimizationStatus::Skipped);

                return;
            }

            $checksum = (string) hash_file('sha256', $output);
            $previous = $model->optimized_path;
            $path = $files->storeGlb($model, $output);

            // The file may have been replaced while this was running.
            if ($model->refresh()->checksum_sha256 !== $this->forChecksum) {
                $files->delete($path);

                return;
            }

            $this->finish($model, OptimizationStatus::Done, [
                'optimized_path' => $path,
                'optimized_size' => $size,
                'optimized_checksum_sha256' => $checksum,
            ]);

            if ($previous !== $path) {
                $files->delete($previous);
            }
        } catch (InvalidGlbException $exception) {
            @unlink($output);
            $this->finish($model, OptimizationStatus::Failed, error: 'The optimised file was not a valid GLB: '.$exception->getMessage());
        } catch (Throwable $exception) {
            @unlink($output);
            Log::warning('Model optimisation failed', ['model' => $model->id, 'error' => $exception->getMessage()]);
            $this->finish($model, OptimizationStatus::Failed, error: $exception->getMessage());
        } finally {
            @unlink($base);
            $input->cleanup();
        }
    }

    /**
     * The worker itself died (timeout, out of memory): do not leave the
     * model stuck in "processing".
     */
    public function failed(?Throwable $exception): void
    {
        $model = HomeModel::query()->find($this->modelId);

        if ($model !== null && $model->checksum_sha256 === $this->forChecksum
            && $model->optimization_status === OptimizationStatus::Pending) {
            $this->finish(
                $model,
                OptimizationStatus::Failed,
                error: 'The optimiser ran out of time or memory. Phones will receive the original file.',
            );
        }
    }

    /**
     * @param  array<string, mixed>  $attributes
     */
    private function finish(HomeModel $model, OptimizationStatus $status, array $attributes = [], ?string $error = null): void
    {
        // The file may have been replaced while this ran. The new file has
        // its own optimisation run; this one must not touch the model.
        if ($model->refresh()->checksum_sha256 !== $this->forChecksum) {
            return;
        }

        $model->forceFill([
            'optimization_status' => $status,
            'optimization_error' => $error === null ? null : mb_substr($error, 0, 500),
            ...$attributes,
        ]);

        // Processing is over either way: the admin can now check and publish.
        if ($model->status === HomeModelStatus::Processing) {
            $model->status = HomeModelStatus::Draft;
        }

        $model->save();

        // Whatever phones will now download gets its walk map.
        if ($model->deliveryChecksum() !== null) {
            BuildWalkMap::dispatch($model->id, $model->deliveryChecksum());
        }

        // And the sharper copy for the 3D view, last: it takes the longest
        // and nothing waits for it.
        if ($model->checksum_sha256 !== null) {
            BuildHdCopy::dispatch($model->id, $model->checksum_sha256);
        }
    }
}
