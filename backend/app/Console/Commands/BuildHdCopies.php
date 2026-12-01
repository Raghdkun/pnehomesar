<?php

namespace App\Console\Commands;

use App\Jobs\BuildHdCopy;
use App\Models\HomeModel;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('models:hd-copies {--force : Rebuild copies that already exist}')]
#[Description('Queue HD copies (sharper, for the app\'s 3D view) for models that lack one')]
class BuildHdCopies extends Command
{
    public function handle(): int
    {
        $queued = 0;

        HomeModel::query()->whereNotNull('file_path')->chunkById(100, function ($models) use (&$queued): void {
            foreach ($models as $model) {
                if ($model->checksum_sha256 === null
                    || $model->file_size <= config('optimizer.min_size')
                    || ($model->hasHdCopy() && ! $this->option('force'))) {
                    continue;
                }

                BuildHdCopy::dispatch($model->id, $model->checksum_sha256);
                $queued++;
            }
        });

        $this->info("Queued {$queued} HD copy job(s). Each takes a few minutes on the queue worker.");

        return self::SUCCESS;
    }
}
