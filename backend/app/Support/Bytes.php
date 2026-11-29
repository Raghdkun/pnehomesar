<?php

namespace App\Support;

/**
 * Human-readable sizes without the intl extension (Number::fileSize needs it).
 */
final class Bytes
{
    public static function format(int $bytes, int $precision = 1): string
    {
        $units = ['B', 'KB', 'MB', 'GB', 'TB'];
        $value = (float) max($bytes, 0);
        $unit = 0;

        while ($value >= 1024 && $unit < count($units) - 1) {
            $value /= 1024;
            $unit++;
        }

        return ($unit === 0 ? (string) (int) $value : number_format($value, $precision)).' '.$units[$unit];
    }
}
