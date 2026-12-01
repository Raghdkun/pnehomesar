<?php

namespace App\Console\Commands;

use App\Jobs\BuildWalkMap;
use App\Models\HomeModel;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('models:walk-maps {--force : Rebuild maps that already exist}')]
#[Description('Queue walk maps (walls and floors for the app\'s walk-through) for models that lack one')]
class BuildWalkMaps extends Command
{
    public function handle(): int
    {
        $queued = 0;

        HomeModel::query()->whereNotNull('file_path')->chunkById(100, function ($models) use (&$queued): void {
            foreach ($models as $model) {
                if ($model->deliveryChecksum() === null || ($model->hasWalkMap() && ! $this->option('force'))) {
                    continue;
                }

                BuildWalkMap::dispatch($model->id, $model->deliveryChecksum());
                $queued++;
            }
        });

        $this->info("Queued {$queued} walk map(s). The queue worker builds them.");

        return self::SUCCESS;
    }
}
