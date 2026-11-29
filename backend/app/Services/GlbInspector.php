<?php

namespace App\Services;

use App\Exceptions\InvalidGlbException;

/**
 * Checks the fixed 12-byte binary glTF header and the first chunk header.
 *
 *   bytes 0-3   magic   "glTF"
 *   bytes 4-7   version uint32 LE, must be 2
 *   bytes 8-11  length  uint32 LE, total file length
 *   bytes 12-15 first chunk length, bytes 16-19 first chunk type "JSON"
 *
 * It reads 20 bytes, so it costs the same for a 2 GB file as for a tiny one.
 */
class GlbInspector
{
    public const string MAGIC = 'glTF';

    public const int HEADER_LENGTH = 20;

    public static function startsWithMagic(string $bytes): bool
    {
        return str_starts_with($bytes, self::MAGIC);
    }

    /**
     * @throws InvalidGlbException
     */
    public function assertValid(string $path): void
    {
        $size = filesize($path);
        $handle = fopen($path, 'rb');

        if ($size === false || $handle === false) {
            throw new InvalidGlbException('The uploaded file could not be read.');
        }

        try {
            $header = fread($handle, self::HEADER_LENGTH);
        } finally {
            fclose($handle);
        }

        if ($header === false || strlen($header) < self::HEADER_LENGTH) {
            throw new InvalidGlbException('The file is too small to be a GLB.');
        }

        /** @var array{magic: string, version: int, length: int, chunkLength: int, chunkType: string} $fields */
        $fields = unpack('a4magic/Vversion/Vlength/VchunkLength/a4chunkType', $header);

        if ($fields['magic'] !== self::MAGIC) {
            throw new InvalidGlbException('The file is not a GLB: the glTF header is missing.');
        }

        if ($fields['version'] !== 2) {
            throw new InvalidGlbException("Unsupported glTF version {$fields['version']}. Export as glTF 2.0 binary (.glb).");
        }

        if ($fields['length'] !== $size) {
            throw new InvalidGlbException('The GLB header declares a different length than the file. The export may be truncated.');
        }

        if ($fields['chunkType'] !== 'JSON' || $size < $fields['chunkLength'] + self::HEADER_LENGTH) {
            throw new InvalidGlbException('The GLB does not start with a valid JSON chunk.');
        }
    }
}
