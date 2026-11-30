<?php

namespace App\Actions\Uploads;

use App\Enums\HomeModelStatus;
use App\Enums\UploadSessionStatus;
use App\Exceptions\UploadException;
use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Models\User;
use Illuminate\Support\Facades\DB;

class StartUpload
{
    /**
     * Open an upload session, or return the caller's unfinished session for
     * the same file. That makes starting idempotent: after a page reload the
     * dashboard simply starts again and continues with the missing chunks.
     *
     * @param  array{filename: string, total_size: int, chunk_size: int, chunk_count: int, checksum_sha256: string, name?: string|null}  $data
     */
    public function handle(User $admin, array $data, ?HomeModel $replacing = null): UploadSession
    {
        $existing = UploadSession::query()
            ->whereBelongsTo($admin)
            ->where('status', UploadSessionStatus::Uploading)
            ->where('expires_at', '>', now())
            ->where('checksum_sha256', $data['checksum_sha256'])
            ->where('total_size', $data['total_size'])
            ->where('chunk_size', $data['chunk_size'])
            ->when(
                $replacing,
                fn ($query) => $query->where('home_model_id', $replacing?->id),
                fn ($query) => $query->whereHas('homeModel', fn ($model) => $model->whereNull('file_path')),
            )
            ->latest()
            ->first();

        if ($existing !== null) {
            return $existing;
        }

        $open = UploadSession::query()
            ->whereBelongsTo($admin)
            ->where('status', UploadSessionStatus::Uploading)
            ->where('expires_at', '>', now())
            ->count();

        if ($open >= config('uploads.max_open_sessions')) {
            throw UploadException::conflict('You have too many unfinished uploads. Finish or cancel one, then try again.');
        }

        return DB::transaction(function () use ($admin, $data, $replacing): UploadSession {
            $model = $replacing ?? $this->createPlaceholder($admin, $data);

            return UploadSession::query()->create([
                'user_id' => $admin->id,
                'home_model_id' => $model->id,
                'filename' => $data['filename'],
                'total_size' => $data['total_size'],
                'chunk_size' => $data['chunk_size'],
                'chunk_count' => $data['chunk_count'],
                'checksum_sha256' => $data['checksum_sha256'],
                'expires_at' => now()->addHours(config('uploads.session_ttl_hours')),
            ]);
        });
    }

    /**
     * A new model exists from the first moment, in "processing", so the admin
     * sees it in the list while the file is still on its way.
     *
     * @param  array{filename: string, name?: string|null}  $data
     */
    private function createPlaceholder(User $admin, array $data): HomeModel
    {
        $name = trim((string) ($data['name'] ?? ''));

        $model = new HomeModel([
            'name' => $name !== '' ? $name : pathinfo($data['filename'], PATHINFO_FILENAME),
        ]);

        $model->forceFill([
            'status' => HomeModelStatus::Processing,
            'original_filename' => $data['filename'],
            'uploaded_by' => $admin->id,
        ])->save();

        return $model;
    }
}
