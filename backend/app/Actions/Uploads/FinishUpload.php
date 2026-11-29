<?php

namespace App\Actions\Uploads;

use App\Enums\HomeModelStatus;
use App\Enums\UploadSessionStatus;
use App\Exceptions\UploadException;
use App\Jobs\AssembleUpload;
use App\Models\UploadSession;
use Illuminate\Support\Facades\DB;

class FinishUpload
{
    /**
     * Hand a fully received upload to the queue. Calling it twice is harmless.
     */
    public function handle(UploadSession $session): UploadSession
    {
        $session = DB::transaction(function () use ($session): UploadSession {
            /** @var UploadSession $locked */
            $locked = UploadSession::query()->lockForUpdate()->findOrFail($session->id);

            if ($locked->status !== UploadSessionStatus::Uploading) {
                return $locked;
            }

            if (! $locked->isComplete()) {
                $missing = count(array_diff(range(0, $locked->chunk_count - 1), $locked->received_chunks));

                throw UploadException::conflict("The upload is not complete: {$missing} chunk(s) are still missing.");
            }

            $locked->update(['status' => UploadSessionStatus::Assembling]);

            // A model that already has a file keeps serving it until the
            // replacement has been validated.
            $model = $locked->homeModel;
            if ($model !== null && ! $model->hasFile()) {
                $model->forceFill(['status' => HomeModelStatus::Processing, 'failure_reason' => null])->save();
            }

            return $locked;
        });

        if ($session->status === UploadSessionStatus::Assembling) {
            AssembleUpload::dispatch($session->id);
        }

        return $session;
    }
}
