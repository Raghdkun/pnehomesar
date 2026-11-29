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

        $vertices = [
            [-$x, 0.0, -$z], [$x, 0.0, -$z], [$x, $height, -$z], [-$x, $height, -$z],
            [-$x, 0.0, $z], [$x, 0.0, $z], [$x, $height, $z], [-$x, $height, $z],
        ];

        $indices = [
            4, 5, 6, 4, 6, 7, // front
            1, 0, 3, 1, 3, 2, // back
            0, 4, 7, 0, 7, 3, // left
            5, 1, 2, 5, 2, 6, // right
            3, 7, 6, 3, 6, 2, // top
            0, 1, 5, 0, 5, 4, // bottom
        ];

        $positions = '';
        foreach ($vertices as $vertex) {
            $positions .= pack('g3', ...$vertex);
        }

        $indexData = pack('v*', ...$indices);

        // Positions first (96 bytes, already 4-byte aligned), then indices.
        $binary = self::pad($positions.$indexData, "\0").str_repeat("\0", $padding);

        $json = self::pad((string) json_encode([
            'asset' => ['version' => '2.0', 'generator' => 'PNEHOMES AR demo data'],
            'scene' => 0,
            'scenes' => [['nodes' => [0]]],
            'nodes' => [['mesh' => 0, 'name' => 'House']],
            'materials' => [[
                'name' => 'Walls',
                'doubleSided' => true,
                'pbrMetallicRoughness' => [
                    'baseColorFactor' => [0.82, 0.78, 0.72, 1.0],
                    'metallicFactor' => 0.0,
                    'roughnessFactor' => 0.9,
                ],
            ]],
            'meshes' => [[
                'name' => 'House',
                'primitives' => [['attributes' => ['POSITION' => 0], 'indices' => 1, 'material' => 0]],
            ]],
            'buffers' => [['byteLength' => strlen($positions) + strlen($indexData)]],
            'bufferViews' => [
                ['buffer' => 0, 'byteOffset' => 0, 'byteLength' => strlen($positions), 'target' => 34962],
                ['buffer' => 0, 'byteOffset' => strlen($positions), 'byteLength' => strlen($indexData), 'target' => 34963],
            ],
            'accessors' => [
                [
                    'bufferView' => 0, 'componentType' => 5126, 'count' => 8, 'type' => 'VEC3',
                    'min' => [-$x, 0.0, -$z], 'max' => [$x, $height, $z],
                ],
                ['bufferView' => 1, 'componentType' => 5123, 'count' => 36, 'type' => 'SCALAR'],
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
