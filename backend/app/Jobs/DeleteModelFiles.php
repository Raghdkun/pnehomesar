<?php

namespace App\Jobs;

use App\Models\HomeModel;
use App\Services\ModelFileStore;
use Illuminate\Contracts\Queue\ShouldQueue;
use Illuminate\Foundation\Queue\Queueable;

class DeleteModelFiles implements ShouldQueue
{
    use Queueable;

    public function __construct(public int $modelId) {}

    public function handle(ModelFileStore $files): void
    {
        $model = HomeModel::onlyTrashed()->find($this->modelId);

        if ($model === null) {
            return; // Restored or already purged: leave the files alone.
        }

        $files->deleteAll($model);

        $model->forceFill([
            'file_path' => null, 'file_size' => null, 'checksum_sha256' => null, 'thumbnail_path' => null,
        ])->save();
    }
}
