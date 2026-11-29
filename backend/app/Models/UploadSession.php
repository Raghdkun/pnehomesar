<?php

namespace App\Models;

use App\Enums\UploadSessionStatus;
use Database\Factories\UploadSessionFactory;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Database\Eloquent\Concerns\HasUuids;
use Illuminate\Database\Eloquent\Factories\HasFactory;
use Illuminate\Database\Eloquent\Model;
use Illuminate\Database\Eloquent\Relations\BelongsTo;
use Illuminate\Support\Carbon;

/**
 * @property string $id
 * @property int $user_id
 * @property int $home_model_id
 * @property string $filename
 * @property int $total_size
 * @property int $chunk_size
 * @property int $chunk_count
 * @property string $checksum_sha256
 * @property array<int, int> $received_chunks
 * @property UploadSessionStatus $status
 * @property string|null $failure_reason
 * @property Carbon $expires_at
 * @property Carbon|null $created_at
 * @property Carbon|null $updated_at
 */
class UploadSession extends Model
{
    /** @use HasFactory<UploadSessionFactory> */
    use HasFactory, HasUuids;

    /**
     * Sessions are only ever created by the StartUpload action from
     * validated data, so nothing here is filled from raw request input.
     *
     * @var list<string>
     */
    protected $guarded = ['id'];

    /**
     * @var array<string, mixed>
     */
    protected $attributes = [
        'status' => UploadSessionStatus::Uploading->value,
        'received_chunks' => '[]',
    ];

    /**
     * @return array<string, string>
     */
    protected function casts(): array
    {
        return [
            'total_size' => 'integer',
            'chunk_size' => 'integer',
            'chunk_count' => 'integer',
            'received_chunks' => 'array',
            'status' => UploadSessionStatus::class,
            'expires_at' => 'datetime',
        ];
    }

    /**
     * @return BelongsTo<User, $this>
     */
    public function user(): BelongsTo
    {
        return $this->belongsTo(User::class);
    }

    /**
     * @return BelongsTo<HomeModel, $this>
     */
    public function homeModel(): BelongsTo
    {
        return $this->belongsTo(HomeModel::class)->withTrashed();
    }

    /**
     * Exact byte length chunk $index must have. Every chunk is "chunk_size"
     * bytes except the last, which carries the remainder.
     */
    public function expectedChunkSize(int $index): int
    {
        if ($index < $this->chunk_count - 1) {
            return $this->chunk_size;
        }

        return $this->total_size - ($this->chunk_size * ($this->chunk_count - 1));
    }

    public function isComplete(): bool
    {
        return count($this->received_chunks) === $this->chunk_count;
    }

    /**
     * Directory on the chunks disk holding this session's parts.
     */
    public function chunkDirectory(): string
    {
        return $this->id;
    }

    public function chunkPath(int $index): string
    {
        return $this->chunkDirectory().'/'.$index.'.part';
    }

    /**
     * Unfinished sessions past their expiry, for uploads:prune.
     *
     * @param  Builder<UploadSession>  $query
     */
    public function scopeStale(Builder $query): void
    {
        $query->where('status', UploadSessionStatus::Uploading)
            ->where('expires_at', '<', now());
    }
}
