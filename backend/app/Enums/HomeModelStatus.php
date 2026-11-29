<?php

namespace App\Enums;

enum HomeModelStatus: string
{
    /** The file is still being uploaded or assembled by the queue. */
    case Processing = 'processing';
    case Draft = 'draft';
    case Published = 'published';
    case Failed = 'failed';

    public function label(): string
    {
        return match ($this) {
            self::Processing => 'Processing',
            self::Draft => 'Draft',
            self::Published => 'Published',
            self::Failed => 'Failed',
        };
    }
}
