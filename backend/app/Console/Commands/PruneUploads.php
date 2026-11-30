<?php

namespace App\Console\Commands;

use App\Actions\Uploads\DiscardUpload;
use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use App\Enums\UploadSessionStatus;
use App\Models\HomeModel;
use App\Models\UploadSession;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;
use Illuminate\Support\Facades\Storage;

#[Signature('uploads:prune')]
#[Description('Delete abandoned uploads and their chunks, and recover models stuck in processing')]
class PruneUploads extends Command
{
    public function handle(DiscardUpload $discard): int
    {
        $abandoned = 0;

        UploadSession::query()->stale()->with('homeModel')->chunkById(100, function ($sessions) use ($discard, &$abandoned): void {
            foreach ($sessions as $session) {
                $discard->handle($session);
                $abandoned++;
            }
        });

        $old = UploadSession::query()
            ->whereIn('status', [UploadSessionStatus::Completed, UploadSessionStatus::Failed, UploadSessionStatus::Cancelled])
            ->where('updated_at', '<', now()->subDays(config('uploads.history_days')))
            ->delete();

        $stuck = $this->recoverStuckWork();
        $orphans = $this->sweepOrphanedChunks();

        $this->info("Removed {$abandoned} abandoned upload(s), {$old} old record(s) and {$orphans} orphaned chunk folder(s); recovered {$stuck} stuck item(s).");

        return self::SUCCESS;
    }

    /**
     * A worker that dies at the wrong moment (deploy, out of memory, power)
     * can leave an upload "assembling" or a model "optimising" with no job
     * left to finish it. Nothing could then be published, deleted or retried.
     * Anything older than its job could possibly have run is released.
     */
    private function recoverStuckWork(): int
    {
        $recovered = 0;

        UploadSession::query()
            ->where('status', UploadSessionStatus::Assembling)
            ->where('updated_at', '<', now()->subSeconds(2 * 3600))
            ->with('homeModel')
            ->get()
            ->each(function (UploadSession $session) use (&$recovered): void {
                $reason = 'Processing did not finish. Please upload the file again.';

                $session->update(['status' => UploadSessionStatus::Failed, 'failure_reason' => $reason]);
                Storage::disk(config('uploads.disks.chunks'))->deleteDirectory($session->chunkDirectory());

                $model = $session->homeModel;
                if ($model !== null && ! $model->hasFile()) {
                    $model->forceFill(['status' => HomeModelStatus::Failed, 'failure_reason' => $reason])->save();
                }

                $recovered++;
            });

        HomeModel::query()
            ->where('optimization_status', OptimizationStatus::Pending)
            ->where('updated_at', '<', now()->subSeconds((int) config('optimizer.timeout') + 1800))
            ->get()
            ->each(function (HomeModel $model) use (&$recovered): void {
                $model->forceFill([
                    'optimization_status' => OptimizationStatus::Failed,
                    'optimization_error' => 'Optimisation did not finish. Use "Optimise again" to retry.',
                    'status' => $model->status === HomeModelStatus::Processing ? HomeModelStatus::Draft : $model->status,
                ])->save();

                $recovered++;
            });

        return $recovered;
    }

    /**
     * Chunk folders with no upload that could still use them: left by a chunk
     * that landed just after a cancel, or by a deleted account.
     */
    private function sweepOrphanedChunks(): int
    {
        $disk = Storage::disk(config('uploads.disks.chunks'));

        $live = UploadSession::query()
            ->whereIn('status', [UploadSessionStatus::Uploading, UploadSessionStatus::Assembling])
            ->pluck('id')
            ->flip();

        $removed = 0;

        foreach ($disk->directories() as $directory) {
            if (! $live->has(basename($directory))) {
                $disk->deleteDirectory($directory);
                $removed++;
            }
        }

        return $removed;
    }
}
