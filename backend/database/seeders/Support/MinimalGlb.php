<?php

namespace Database\Seeders\Support;

use InvalidArgumentException;

/**
 * Builds a small but fully valid binary glTF 2.0 file: a single box.
 *
 * Used for local demo data and tests, so nobody needs a real Unreal export
 * to try the dashboard, the API or the app's 3D view. Units are metres.
 */
final class MinimalGlb
{
    private const int CHUNK_JSON = 0x4E4F534A;

    private const int CHUNK_BIN = 0x004E4942;

    /**
     * A valid GLB of exactly $bytes bytes: the box, with its binary chunk
     * padded out. Lets tests exercise multi-chunk uploads with real files.
     */
    public static function ofSize(int $bytes): string
    {
        $base = strlen(self::box());

        if ($bytes < $base || $bytes % 4 !== 0) {
            throw new InvalidArgumentException("Size must be a multiple of 4 and at least {$base} bytes.");
        }

        return self::box(padding: $bytes - $base);
    }

    public static function box(float $width = 10.0, float $height = 3.0, float $depth = 8.0, int $padding = 0): string
    {
        $x = $width / 2;
        $z = $depth / 2;

        // Each face has its own four vertices so it can carry its own normal.
        // Without normals, viewers cannot light the model and it renders black.
        $faces = [
            [[0, 0, 1], [[-$x, 0, $z], [$x, 0, $z], [$x, $height, $z], [-$x, $height, $z]]],        // front
            [[0, 0, -1], [[$x, 0, -$z], [-$x, 0, -$z], [-$x, $height, -$z], [$x, $height, -$z]]],   // back
            [[-1, 0, 0], [[-$x, 0, -$z], [-$x, 0, $z], [-$x, $height, $z], [-$x, $height, -$z]]],   // left
            [[1, 0, 0], [[$x, 0, $z], [$x, 0, -$z], [$x, $height, -$z], [$x, $height, $z]]],        // right
            [[0, 1, 0], [[-$x, $height, $z], [$x, $height, $z], [$x, $height, -$z], [-$x, $height, -$z]]], // top
            [[0, -1, 0], [[-$x, 0, -$z], [$x, 0, -$z], [$x, 0, $z], [-$x, 0, $z]]],                  // bottom
        ];

        $positions = '';
        $normals = '';
        $indices = [];

        foreach ($faces as $face => [$normal, $corners]) {
            foreach ($corners as $corner) {
                $positions .= pack('g3', ...array_map(floatval(...), $corner));
                $normals .= pack('g3', ...array_map(floatval(...), $normal));
            }

            $base = $face * 4;
            array_push($indices, $base, $base + 1, $base + 2, $base, $base + 2, $base + 3);
        }

        $indexData = pack('v*', ...$indices);

        // Positions, then normals (both 4-byte aligned), then indices.
        $binary = self::pad($positions.$normals.$indexData, "\0").str_repeat("\0", $padding);

        $json = self::pad((string) json_encode([
            'asset' => ['version' => '2.0', 'generator' => 'PNEHOMES AR demo data'],
            'scene' => 0,
            'scenes' => [['nodes' => [0]]],
            'nodes' => [['mesh' => 0, 'name' => 'House']],
            'materials' => [[
                'name' => 'Walls',
                'pbrMetallicRoughness' => [
                    'baseColorFactor' => [0.82, 0.78, 0.72, 1.0],
                    'metallicFactor' => 0.0,
                    'roughnessFactor' => 0.9,
                ],
            ]],
            'meshes' => [[
                'name' => 'House',
                'primitives' => [[
                    'attributes' => ['POSITION' => 0, 'NORMAL' => 1],
                    'indices' => 2,
                    'material' => 0,
                ]],
            ]],
            'buffers' => [['byteLength' => strlen($positions) + strlen($normals) + strlen($indexData)]],
            'bufferViews' => [
                ['buffer' => 0, 'byteOffset' => 0, 'byteLength' => strlen($positions), 'target' => 34962],
                ['buffer' => 0, 'byteOffset' => strlen($positions), 'byteLength' => strlen($normals), 'target' => 34962],
                ['buffer' => 0, 'byteOffset' => strlen($positions) + strlen($normals), 'byteLength' => strlen($indexData), 'target' => 34963],
            ],
            'accessors' => [
                [
                    'bufferView' => 0, 'componentType' => 5126, 'count' => 24, 'type' => 'VEC3',
                    'min' => [-$x, 0.0, -$z], 'max' => [$x, $height, $z],
                ],
                ['bufferView' => 1, 'componentType' => 5126, 'count' => 24, 'type' => 'VEC3'],
                ['bufferView' => 2, 'componentType' => 5123, 'count' => 36, 'type' => 'SCALAR'],
            ],
        ], JSON_THROW_ON_ERROR | JSON_PRESERVE_ZERO_FRACTION), ' ');

        $length = 12 + 8 + strlen($json) + 8 + strlen($binary);

        return 'glTF'.pack('V2', 2, $length)
            .pack('V2', strlen($json), self::CHUNK_JSON).$json
            .pack('V2', strlen($binary), self::CHUNK_BIN).$binary;
    }

    /**
     * GLB chunks must be padded to a multiple of four bytes.
     */
    private static function pad(string $data, string $with): string
    {
        return str_pad($data, (int) (ceil(strlen($data) / 4) * 4), $with);
    }
}
