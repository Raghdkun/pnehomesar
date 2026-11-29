<?php

namespace App\Services;

use Illuminate\Support\Facades\Process;
use RuntimeException;

/**
 * Runs glTF Transform to make a phone-sized copy of a GLB.
 *
 * Compression that phones' loaders cannot read is deliberately left off:
 * no Draco, no Meshopt, no GPU instancing. The savings come from simpler
 * geometry, smaller textures, and merging duplicate meshes and materials.
 */
class ModelOptimizer
{
    /**
     * @throws RuntimeException with a message safe to show an admin
     */
    public function optimize(string $inputPath, string $outputPath): void
    {
        $result = Process::timeout((int) config('optimizer.timeout'))
            ->env(['NODE_OPTIONS' => '--max-old-space-size='.(int) config('optimizer.memory_mb')])
            ->run([
                (string) config('optimizer.binary'),
                'optimize',
                $inputPath,
                $outputPath,
                '--compress', 'false',
                '--instance', 'false',
                '--texture-compress', 'auto',
                '--texture-size', (string) (int) config('optimizer.texture_size'),
                '--simplify', 'true',
                '--simplify-ratio', (string) (float) config('optimizer.simplify_ratio'),
                '--simplify-error', (string) (float) config('optimizer.simplify_error'),
            ]);

        if ($result->failed() || ! is_file($outputPath) || filesize($outputPath) === 0) {
            $detail = trim($result->errorOutput()) ?: trim($result->output());

            throw new RuntimeException(
                'The optimiser could not process this file'.($detail !== '' ? ': '.mb_substr($detail, -300) : '.'),
            );
        }
    }
}
