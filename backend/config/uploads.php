<?php

return [

    /*
    |--------------------------------------------------------------------------
    | GLB upload limits
    |--------------------------------------------------------------------------
    |
    | Files are never sent in one request. The dashboard splits them into
    | chunks of "chunk_size" bytes, so PHP and nginx limits only need to be
    | comfortably above one chunk, not above "max_size".
    |
    */

    'max_size' => (int) env('UPLOAD_MAX_SIZE', 2 * 1024 * 1024 * 1024),

    'chunk_size' => (int) env('UPLOAD_CHUNK_SIZE', 8 * 1024 * 1024),

    // The client may pick a chunk size, but only inside these bounds.
    'min_chunk_size' => (int) env('UPLOAD_MIN_CHUNK_SIZE', 1024 * 1024),
    'max_chunk_size' => (int) env('UPLOAD_MAX_CHUNK_SIZE', 16 * 1024 * 1024),

    'parallel_chunks' => (int) env('UPLOAD_PARALLEL_CHUNKS', 3),

    'max_retries' => (int) env('UPLOAD_MAX_RETRIES', 5),

    // Unfinished uploads one admin may have at a time: each can hold up to
    // max_size of temporary chunks.
    'max_open_sessions' => (int) env('UPLOAD_MAX_OPEN_SESSIONS', 5),

    // Hours before an unfinished upload session and its chunks are deleted.
    'session_ttl_hours' => (int) env('UPLOAD_SESSION_TTL_HOURS', 24),

    // Above this size the dashboard warns that phones may not manage the model in AR.
    'large_model_warning_size' => (int) env('UPLOAD_LARGE_MODEL_WARNING_SIZE', 150 * 1024 * 1024),

    /*
    | When enabled, downloads are handed to nginx with X-Accel-Redirect instead
    | of being streamed by PHP. The prefix must match an "internal" location in
    | the container's nginx config that aliases the models directory.
    */
    'accel_redirect' => [
        'enabled' => (bool) env('UPLOAD_ACCEL_REDIRECT', false),
        'prefix' => env('UPLOAD_ACCEL_PREFIX', '/_protected/models'),
    ],

    // Days to keep finished, failed and cancelled session rows for reference.
    'history_days' => (int) env('UPLOAD_HISTORY_DAYS', 7),

    'disks' => [
        'models' => env('MODELS_DISK', 'models'),
        'chunks' => env('CHUNKS_DISK', 'chunks'),
    ],

];
