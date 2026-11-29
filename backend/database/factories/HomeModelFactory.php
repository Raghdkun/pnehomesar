<?php

namespace Database\Factories;

use App\Enums\HomeModelStatus;
use App\Models\HomeModel;
use App\Models\User;
use Database\Seeders\Support\MinimalGlb;
use Illuminate\Database\Eloquent\Factories\Factory;
use Illuminate\Support\Facades\Storage;
use Illuminate\Support\Str;

/**
 * @extends Factory<HomeModel>
 */
class HomeModelFactory extends Factory
{
    /**
     * A draft with plausible file metadata but no file on disk.
     * Use withFile() when a test or seeder needs real bytes.
     *
     * @return array<string, mixed>
     */
    public function definition(): array
    {
        return [
            'name' => fake()->unique()->streetName().' Residence',
            'description' => fake()->paragraph(),
            'status' => HomeModelStatus::Draft,
            'file_path' => 'factory/'.Str::uuid().'.glb',
            'original_filename' => 'model.glb',
            'file_size' => fake()->numberBetween(1_000_000, 80_000_000),
            'checksum_sha256' => hash('sha256', Str::random()),
            'bedrooms' => fake()->numberBetween(1, 6),
            'area_sqm' => fake()->randomFloat(2, 60, 450),
            'scale_note' => '1 unit = 1 metre',
            'uploaded_by' => User::factory()->admin(),
        ];
    }

    public function published(): static
    {
        return $this->state(fn (array $attributes) => [
            'status' => HomeModelStatus::Published,
            'published_at' => now(),
        ]);
    }

    /**
     * Still uploading or being assembled: no file yet.
     */
    public function processing(): static
    {
        return $this->state(fn (array $attributes) => [
            'status' => HomeModelStatus::Processing,
            'file_path' => null,
            'file_size' => null,
            'checksum_sha256' => null,
        ]);
    }

    public function failed(string $reason = 'The file is not a valid GLB.'): static
    {
        return $this->processing()->state(fn (array $attributes) => [
            'status' => HomeModelStatus::Failed,
            'failure_reason' => $reason,
        ]);
    }

    /**
     * Store a real, valid GLB on the models disk and record its size and checksum.
     */
    public function withFile(float $width = 10.0, float $height = 3.0, float $depth = 8.0): static
    {
        return $this->afterCreating(function (HomeModel $model) use ($width, $height, $depth): void {
            $glb = MinimalGlb::box($width, $height, $depth);
            $path = $model->id.'/'.Str::uuid().'.glb';

            Storage::disk(config('uploads.disks.models'))->put($path, $glb);

            $model->forceFill([
                'file_path' => $path,
                'file_size' => strlen($glb),
                'checksum_sha256' => hash('sha256', $glb),
            ])->save();
        });
    }
}
