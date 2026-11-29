<?php

namespace App\Actions\Uploads;

use App\Enums\UploadSessionStatus;
use App\Models\UploadSession;
use Illuminate\Support\Facades\Storage;

class DiscardUpload
{
    /**
     * Stop an unfinished upload and delete its chunks. A placeholder model
     * that never received a file is removed with it.
     */
    public function handle(UploadSession $session, UploadSessionStatus $as = UploadSessionStatus::Cancelled, ?string $reason = null): void
    {
        Storage::disk(config('uploads.disks.chunks'))->deleteDirectory($session->chunkDirectory());

        $session->update(['status' => $as, 'failure_reason' => $reason]);

        $model = $session->homeModel;

        if ($model !== null && ! $model->hasFile() && $as === UploadSessionStatus::Cancelled) {
            $model->forceDelete();
        }
    }
}
