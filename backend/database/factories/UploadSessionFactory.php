<?php

namespace Database\Factories;

use App\Enums\UploadSessionStatus;
use App\Models\HomeModel;
use App\Models\UploadSession;
use App\Models\User;
use Illuminate\Database\Eloquent\Factories\Factory;
use Illuminate\Support\Str;

/**
 * @extends Factory<UploadSession>
 */
class UploadSessionFactory extends Factory
{
    /**
     * @return array<string, mixed>
     */
    public function definition(): array
    {
        $chunkSize = 1024 * 1024;
        $chunkCount = 3;

        return [
            'user_id' => User::factory()->admin(),
            'home_model_id' => HomeModel::factory()->processing(),
            'filename' => 'model.glb',
            'total_size' => ($chunkSize * ($chunkCount - 1)) + 512,
            'chunk_size' => $chunkSize,
            'chunk_count' => $chunkCount,
            'checksum_sha256' => hash('sha256', Str::random()),
            'received_chunks' => [],
            'status' => UploadSessionStatus::Uploading,
            'expires_at' => now()->addHours(config('uploads.session_ttl_hours')),
        ];
    }

    public function expired(): static
    {
        return $this->state(fn (array $attributes) => [
            'expires_at' => now()->subHour(),
        ]);
    }
}
