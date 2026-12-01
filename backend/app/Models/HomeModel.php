<?php

namespace App\Models;

use App\Enums\HomeModelStatus;
use App\Enums\OptimizationStatus;
use Database\Factories\HomeModelFactory;
use Illuminate\Database\Eloquent\Attributes\Fillable;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Database\Eloquent\Relations\BelongsToMany;
use Illuminate\Database\Eloquent\Relations\HasMany;
use Illuminate\Database\Eloquent\SoftDeletes;
use Illuminate\Support\Carbon;

/**
 * @property int $id
 * @property string $name
 * @property string|null $description
 * @property HomeModelStatus $status
 * @property string|null $failure_reason
 * @property string|null $file_path
 * @property string|null $original_filename
 * @property int|null $file_size
 * @property string|null $checksum_sha256
 * @property OptimizationStatus|null $optimization_status
 * @property string|null $optimization_error
 * @property string|null $optimized_path
 * @property int|null $optimized_size
 * @property string|null $optimized_checksum_sha256
 * @property string|null $thumbnail_path
 * @property int|null $bedrooms
 * @property string|null $area_sqm
 * @property string|null $scale_note
 * @property int|null $uploaded_by
 * @property Carbon|null $published_at
 * @property Carbon|null $created_at
 * @property Carbon|null $updated_at
 * @property Carbon|null $deleted_at
 */
#[Fillable(['name', 'description', 'bedrooms', 'area_sqm', 'scale_note'])]
class HomeModel extends Model
{
    /** @use HasFactory<HomeModelFactory> */
    use HasFactory, SoftDeletes;

    /**
     * Status, file fields and uploader are set by actions and jobs only,
     * never from request input.
     *
     * @var array<string, mixed>
     */
    protected $attributes = [
        'status' => HomeModelStatus::Processing->value,
    ];

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'status' => HomeModelStatus::class,
            'file_size' => 'integer',
            'optimization_status' => OptimizationStatus::class,
            'optimized_size' => 'integer',
            'walk_map_size' => 'integer',
            'hd_size' => 'integer',
            'bedrooms' => 'integer',
            'area_sqm' => 'decimal:2',
            'published_at' => 'datetime',
        ];
    }

    /**
     * @return BelongsTo<User, $this>
     */
    public function uploader(): BelongsTo
    {
        return $this->belongsTo(User::class, 'uploaded_by');
    }

    /**
     * Users this model is assigned to.
     *
     * @return BelongsToMany<User, $this, HomeModelAssignment, 'assignment'>
     */
    public function users(): BelongsToMany
    {
        return $this->belongsToMany(User::class)
            ->using(HomeModelAssignment::class)
            ->as('assignment')
            ->withPivot(['assigned_at', 'assigned_by']);
    }

    /**
     * @return HasMany<UploadSession, $this>
     */
    public function uploadSessions(): HasMany
    {
        return $this->hasMany(UploadSession::class);
    }

    public function isPublished(): bool
    {
        return $this->status === HomeModelStatus::Published;
    }

    public function hasFile(): bool
    {
        return $this->file_path !== null;
    }

    public function hasOptimizedFile(): bool
    {
        return $this->optimization_status === OptimizationStatus::Done && $this->optimized_path !== null;
    }

    /**
     * The file phones download and the dashboard previews: the optimised
     * copy when there is one, otherwise the original.
     */
    public function deliveryPath(): ?string
    {
        return $this->hasOptimizedFile() ? $this->optimized_path : $this->file_path;
    }

    public function deliverySize(): ?int
    {
        return $this->hasOptimizedFile() ? $this->optimized_size : $this->file_size;
    }

    public function deliveryChecksum(): ?string
    {
        return $this->hasOptimizedFile() ? $this->optimized_checksum_sha256 : $this->checksum_sha256;
    }

    /**
     * Whether there is an HD copy of the current upload. One made from an
     * earlier file does not count.
     */
    public function hasHdCopy(): bool
    {
        return $this->hd_path !== null
            && $this->hd_for !== null
            && $this->hd_for === $this->checksum_sha256;
    }

    /**
     * Whether there is a walk map for the file phones currently receive. One
     * made for an earlier file does not count.
     */
    public function hasWalkMap(): bool
    {
        return $this->walk_map_path !== null
            && $this->walk_map_for !== null
            && $this->walk_map_for === $this->deliveryChecksum();
    }

    /**
     * Whether the file phones receive is large enough that they may fail to
     * show it in AR.
     */
    public function isLargeForAr(): bool
    {
        $size = $this->deliverySize();

        return $size !== null && $size > config('uploads.large_model_warning_size');
    }

    /**
     * @param  Builder<HomeModel>  $query
     */
    public function scopePublished(Builder $query): void
    {
        $query->where('status', HomeModelStatus::Published);
    }

    /**
     * The only models an app user may ever see: published and assigned to them.
     * Every mobile API query must go through this scope.
     *
     * @param  Builder<HomeModel>  $query
     */
    public function scopeVisibleTo(Builder $query, User $user): void
    {
        $query->where('status', HomeModelStatus::Published)
            ->whereHas('users', fn (Builder $users) => $users->whereKey($user->getKey()));
    }
}
