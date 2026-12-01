<?php

namespace App\Jobs;

use App\Models\HomeModel;
use App\Services\ModelFileStore;
use App\Services\WalkMapBuilder;
use Illuminate\Contracts\Queue\ShouldBeUnique;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;
use Illuminate\Support\Facades\Log;
use Illuminate\Support\Str;
use Throwable;

/**
 * Makes the walk map for the file phones download. Optional by design: if
 * it fails, the model is unaffected and the app simply walks without
 * collisions.
 */
class BuildWalkMap implements ShouldBeUnique, ShouldQueue
{
    use Queueable;

    public int $tries = 1;

    public int $timeout = 660;

    public int $uniqueFor = 660;

    /**
     * @param  string  $forChecksum  The delivered file this map is for.
     */
    public function __construct(public int $modelId, public string $forChecksum) {}

    public function uniqueId(): string
    {
        return $this->modelId.':'.$this->forChecksum;
    }

    public function handle(WalkMapBuilder $builder, ModelFileStore $files): void
    {
        $model = HomeModel::query()->find($this->modelId);

        if (! config('optimizer.walk_map.enabled')
            || $model === null
            || $model->deliveryPath() === null
            || $model->deliveryChecksum() !== $this->forChecksum
            // Reading a very large file needs more memory than this is worth.
            || $model->deliverySize() > config('optimizer.walk_map.max_source_size')) {
            return;
        }

        $input = $files->localPath((string) $model->deliveryPath());
        $output = sys_get_temp_dir().'/walk-'.Str::uuid().'.pnec';

        try {
            $builder->build($input->path, $output);

            $size = (int) filesize($output);
            $previous = $model->walk_map_path;
            $path = $files->storeFile($model, $output, 'pnec');

            // The file may have been replaced or re-optimised meanwhile.
            if ($model->refresh()->deliveryChecksum() !== $this->forChecksum) {
                $files->delete($path);

                return;
            }

            $model->forceFill([
                'walk_map_path' => $path,
                'walk_map_size' => $size,
                'walk_map_for' => $this->forChecksum,
            ])->save();

            if ($previous !== null && $previous !== $path) {
                $files->delete($previous);
            }
        } catch (Throwable $exception) {
            Log::warning('Walk map failed', ['model' => $this->modelId, 'error' => $exception->getMessage()]);
        } finally {
            @unlink($output);
            $input->cleanup();
        }
    }
}
