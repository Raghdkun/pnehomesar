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

    // Hours before an unfinished upload session and its chunks are deleted.
    'session_ttl_hours' => (int) env('UPLOAD_SESSION_TTL_HOURS', 24),

    // Above this size the dashboard warns that phones may not manage the model in AR.
    'large_model_warning_size' => (int) env('UPLOAD_LARGE_MODEL_WARNING_SIZE', 150 * 1024 * 1024),

    'disks' => [
        'models' => env('MODELS_DISK', 'models'),
        'chunks' => env('CHUNKS_DISK', 'chunks'),
    ],

];
