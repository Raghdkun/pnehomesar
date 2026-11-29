<?php

namespace App\Enums;

/**
 * State of the phone-sized copy the server makes of each uploaded model.
 */
enum OptimizationStatus: string
{
    /** Queued or running. */
    case Pending = 'pending';

    /** A lighter copy exists; phones download it instead of the original. */
    case Done = 'done';

    /** The original is already small enough, or optimisation is turned off. */
    case Skipped = 'skipped';

    /** The optimiser failed; phones get the original file. */
    case Failed = 'failed';
}
