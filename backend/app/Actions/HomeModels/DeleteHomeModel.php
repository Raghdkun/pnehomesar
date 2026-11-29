<?php

namespace App\Actions\HomeModels;

use App\Actions\Uploads\DiscardUpload;
use App\Enums\UploadSessionStatus;
use App\Jobs\DeleteModelFiles;
use App\Models\HomeModel;

class DeleteHomeModel
{
    public function __construct(private DiscardUpload $discard) {}

    /**
     * Remove a model from the dashboard and from every phone straight away.
     * The (possibly multi-gigabyte) files are deleted on the queue.
     */
    public function handle(HomeModel $model): void
    {
        $model->uploadSessions()
            ->where('status', UploadSessionStatus::Uploading)
            ->get()
            ->each(fn ($session) => $this->discard->handle($session, UploadSessionStatus::Cancelled));

        if (HomeModel::query()->whereKey($model->id)->doesntExist()) {
            return; // A placeholder without a file was removed with its upload.
        }

        $model->users()->detach();
        $model->delete();

        DeleteModelFiles::dispatch($model->id);
    }
}
