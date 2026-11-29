<?php

namespace App\Http\Resources;

use App\Models\UploadSession;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * @mixin UploadSession
 */
class UploadSessionResource extends JsonResource
{
    public static $wrap = null;

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'home_model_id' => $this->home_model_id,
            'filename' => $this->filename,
            'status' => $this->status->value,
            'failure_reason' => $this->failure_reason,
            'total_size' => $this->total_size,
            'chunk_size' => $this->chunk_size,
            'chunk_count' => $this->chunk_count,
            'received_chunks' => $this->received_chunks,
            'expires_at' => $this->expires_at->toIso8601String(),
            'model_status' => $this->homeModel?->status->value,
        ];
    }
}
