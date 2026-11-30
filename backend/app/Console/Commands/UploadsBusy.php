<?php

namespace App\Console\Commands;

use App\Enums\OptimizationStatus;
use App\Enums\UploadSessionStatus;
use App\Models\HomeModel;
use App\Models\UploadSession;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('uploads:busy')]
#[Description('Exit with status 1 while the queue is assembling or optimising a model')]
class UploadsBusy extends Command
{
    /**
     * Used by deploy/deploy.sh: restarting the queue worker in the middle of
     * a long job would fail that upload.
     */
    public function handle(): int
    {
        $assembling = UploadSession::query()->where('status', UploadSessionStatus::Assembling)->count();
        $optimizing = HomeModel::query()->where('optimization_status', OptimizationStatus::Pending)->count();

        if ($assembling + $optimizing === 0) {
            $this->info('Nothing is being processed.');

            return self::SUCCESS;
        }

        $this->warn("Busy: {$assembling} upload(s) being assembled, {$optimizing} model(s) being optimised.");

        return self::FAILURE;
    }
}
