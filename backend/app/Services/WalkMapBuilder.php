<?php

namespace App\Services;

use Illuminate\Support\Facades\Process;
use RuntimeException;

/**
 * Makes a model's "walk map": its walls, floors and stairs as a small set
 * of plain triangles (resources/node/collision.mjs). The app uses it so a
 * walk-through stops at walls and climbs stairs.
 */
class WalkMapBuilder
{
    /**
     * @return array{triangles: int, source_triangles: int}
     *
     * @throws RuntimeException
     */
    public function build(string $glbPath, string $outputPath): array
    {
        $result = Process::timeout((int) config('optimizer.walk_map.timeout'))
            ->run([
                (string) config('optimizer.walk_map.node'),
                '--max-old-space-size='.(int) config('optimizer.walk_map.memory_mb'),
                (string) config('optimizer.walk_map.script'),
                (string) config('optimizer.binary'),
                $glbPath,
                $outputPath,
                (string) (float) config('optimizer.walk_map.cell'),
                (string) config('optimizer.walk_map.skip'),
            ]);

        if ($result->failed() || ! is_file($outputPath) || filesize($outputPath) < 40) {
            $detail = trim($result->errorOutput()) ?: trim($result->output());

            throw new RuntimeException('The walk map could not be made'.($detail !== '' ? ': '.mb_substr($detail, -300) : '.'));
        }

        /** @var array{triangles?: int, source_triangles?: int}|null $summary */
        $summary = json_decode(trim($result->output()), true);

        return [
            'triangles' => (int) ($summary['triangles'] ?? 0),
            'source_triangles' => (int) ($summary['source_triangles'] ?? 0),
        ];
    }
}
