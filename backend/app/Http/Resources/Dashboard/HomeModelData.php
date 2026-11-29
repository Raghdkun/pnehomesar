<?php

namespace App\Http\Resources\Dashboard;

use App\Models\HomeModel;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * A model as the dashboard shows it. Never used by the mobile API.
 *
 * @mixin HomeModel
 */
class HomeModelData extends JsonResource
{
    public static $wrap = null;

    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'name' => $this->name,
            'description' => $this->description,
            'status' => $this->status->value,
            'failure_reason' => $this->failure_reason,
            'has_file' => $this->hasFile(),
            'original_filename' => $this->original_filename,
            'file_size' => $this->file_size,
            'checksum_sha256' => $this->checksum_sha256,
            'is_large_for_ar' => $this->isLargeForAr(),
            'thumbnail_url' => $this->thumbnail_path !== null
                ? route('models.thumbnail.show', ['model' => $this->id, 'v' => substr(md5($this->thumbnail_path), 0, 8)])
                : null,
            'bedrooms' => $this->bedrooms,
            'area_sqm' => $this->area_sqm,
            'scale_note' => $this->scale_note,
            'users_count' => $this->whenCounted('users'),
            'uploader' => $this->whenLoaded('uploader', fn () => $this->uploader?->name),
            'published_at' => $this->published_at?->toIso8601String(),
            'created_at' => $this->created_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
