<?php

namespace App\Enums;

enum UploadSessionStatus: string
{
    case Uploading = 'uploading';
    case Assembling = 'assembling';
    case Completed = 'completed';
    case Failed = 'failed';
    case Cancelled = 'cancelled';

    /**
     * Whether the session can still receive chunks.
     */
    public function isOpen(): bool
    {
        return $this === self::Uploading;
    }
}
