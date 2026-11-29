<?php

namespace App\Console\Commands;

use App\Actions\Uploads\DiscardUpload;
use App\Enums\UploadSessionStatus;
use App\Models\UploadSession;
use Illuminate\Console\Attributes\Description;
use Illuminate\Console\Attributes\Signature;
use Illuminate\Console\Command;

#[Signature('uploads:prune')]
#[Description('Delete abandoned upload sessions and their temporary chunks')]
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

        $this->info("Removed {$abandoned} abandoned upload(s) and {$old} old session record(s).");

        return self::SUCCESS;
    }
}
