<?php

namespace App\Services;

use Illuminate\Contracts\Process\ProcessResult;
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

        $this->assertProduced($result, $outputPath, 'The optimiser could not process this file');
    }

    /**
     * Make the HD copy: resize and simplify less aggressively, then compress
     * the textures to KTX2 so phones keep them compressed in graphics memory.
     *
     * @throws RuntimeException
     */
    public function optimizeHd(string $inputPath, string $outputPath): void
    {
        $resized = $outputPath.'.resized.glb';
        $env = ['NODE_OPTIONS' => '--max-old-space-size='.(int) config('optimizer.memory_mb')];

        try {
            $result = Process::timeout((int) config('optimizer.timeout'))->env($env)->run([
                (string) config('optimizer.binary'),
                'optimize',
                $inputPath,
                $resized,
                '--compress', 'false',
                '--instance', 'false',
                '--texture-compress', 'auto',
                '--texture-size', (string) (int) config('optimizer.hd.texture_size'),
                '--simplify', 'true',
                '--simplify-ratio', (string) (float) config('optimizer.hd.simplify_ratio'),
                '--simplify-error', (string) (float) config('optimizer.hd.simplify_error'),
            ]);

            $this->assertProduced($result, $resized, 'The HD copy could not be made');

            $result = Process::timeout((int) config('optimizer.timeout'))->env($env)->run([
                (string) config('optimizer.binary'),
                'etc1s',
                $resized,
                $outputPath,
                '--jobs', (string) (int) config('optimizer.hd.jobs'),
            ]);

            $this->assertProduced($result, $outputPath, 'The HD copy\'s textures could not be compressed');
        } finally {
            @unlink($resized);
        }
    }

    private function assertProduced(ProcessResult $result, string $path, string $message): void
    {
        if ($result->failed() || ! is_file($path) || filesize($path) === 0) {
            $detail = trim($result->errorOutput()) ?: trim($result->output());

            throw new RuntimeException($message.($detail !== '' ? ': '.mb_substr($detail, -300) : '.'));
        }
    }
}
