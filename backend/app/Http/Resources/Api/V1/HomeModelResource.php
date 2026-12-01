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
            // Size and checksum of the file the app will download: the
            // phone-sized copy when there is one. The app re-downloads only
            // when the checksum changes.
            'file_size' => $this->deliverySize(),
            'checksum_sha256' => $this->deliveryChecksum(),
            'is_large_for_ar' => $this->isLargeForAr(),
            // Bearer-authenticated. The version changes when the image does.
            'thumbnail_url' => $this->thumbnail_path !== null
                ? route('api.v1.models.thumbnail', ['id' => $this->id, 'v' => substr(md5($this->thumbnail_path), 0, 8)])
                : null,
            // A sharper copy for the 3D view only. Its textures are KTX2:
            // the AR loaders cannot read it. Download with ?variant=hd.
            'hd' => $this->hasHdCopy() ? [
                'size' => $this->hd_size,
                'checksum_sha256' => $this->hd_checksum_sha256,
            ] : null,
            // Walls and floors for the walk-through, when there are any.
            // Bearer-authenticated; the version changes with the model file.
            'walk_map' => $this->hasWalkMap() ? [
                'url' => route('api.v1.models.walk-map', ['id' => $this->id, 'v' => substr((string) $this->walk_map_for, 0, 12)]),
                'size' => $this->walk_map_size,
            ] : null,
            'published_at' => $this->published_at?->toIso8601String(),
            'updated_at' => $this->updated_at?->toIso8601String(),
        ];
    }
}
