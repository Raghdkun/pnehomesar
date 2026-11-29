<?php

namespace App\Http\Resources\Api\V1;

use App\Models\HomeModel;
use Illuminate\Http\Request;
use Illuminate\Http\Resources\Json\JsonResource;

/**
 * A model as the mobile app sees it. Storage paths, the uploader and
 * dashboard-only state are deliberately left out.
 *
 * @mixin HomeModel
 */
class HomeModelResource extends JsonResource
{
    /**
     * @return array<string, mixed>
     */
    public function toArray(Request $request): array
    {
        return [
            'id' => $this->id,
            'name' => $this->name,
            'description' => $this->description,
            'bedrooms' => $this->bedrooms,
            'area_sqm' => $this->area_sqm !== null ? (float) $this->area_sqm : null,
            'scale_note' => $this->scale_note,
            'file_size' => $this->file_size,
            // The app re-downloads only when this changes.
            'checksum_sha256' => $this->checksum_sha256,
            'is_large_for_ar' => $this->isLargeForAr(),
            // Bearer-authenticated. The version changes when the image does.
            'thumbnail_url' => $this->thumbnail_path !== null
                ? route('api.v1.models.thumbnail', ['id' => $this->id, 'v' => substr(md5($this->thumbnail_path), 0, 8)])
                : null,
            'published_at' => $this->published_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
