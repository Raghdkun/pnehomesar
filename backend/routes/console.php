<?php

use Illuminate\Support\Facades\Schedule;

// Abandoned uploads would otherwise leave gigabytes of chunks behind.
Schedule::command('uploads:prune')->hourly()->withoutOverlapping();
