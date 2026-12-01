<?php

return [

    /*
    |--------------------------------------------------------------------------
    | Phone-sized copies of uploaded models
    |--------------------------------------------------------------------------
    |
    | Unreal exports are often far too heavy for a phone: a 1 GB file with
    | millions of triangles and hundreds of full-size textures cannot be held
    | in a phone's memory. After an upload is assembled, a queue job runs
    | glTF Transform to produce a lighter copy. The app downloads that copy;
    | the original is kept untouched.
    |
    | The defaults turned a 1.08 GB, 11 million triangle export into 145 MB
    | and 1.75 million triangles. Lower texture_size or simplify_ratio for
    | lighter files, raise them for more detail.
    |
    */

    'enabled' => (bool) env('OPTIMIZER_ENABLED', true),

    // The glTF Transform CLI. In Docker it is installed globally.
    'binary' => env('OPTIMIZER_BINARY', base_path('node_modules/.bin/gltf-transform')),

    // Files at or below this size are delivered as uploaded.
    'min_size' => (int) env('OPTIMIZER_MIN_SIZE', 20 * 1024 * 1024),

    // Longest side of any texture, in pixels.
    'texture_size' => (int) env('OPTIMIZER_TEXTURE_SIZE', 256),

    // Fraction of vertices to aim for, and how far geometry may move, as a
    // fraction of the model's size. The error bound usually stops first.
    'simplify_ratio' => (float) env('OPTIMIZER_SIMPLIFY_RATIO', 0.05),
    'simplify_error' => (float) env('OPTIMIZER_SIMPLIFY_ERROR', 0.01),

    // Node.js heap for the optimiser, in megabytes. A 1 GB input needed
    // about 3.2 GB of memory; the queue container must allow at least this.
    'memory_mb' => (int) env('OPTIMIZER_MEMORY_MB', 8192),

    // Seconds before the optimiser is stopped.
    'timeout' => (int) env('OPTIMIZER_TIMEOUT', 1800),

    /*
    | The HD copy: for the app's 3D view on phones. Larger textures, stored
    | GPU-compressed (KTX2 / Basis ETC1S) so they stay small in graphics
    | memory, and gentler simplification than the light copy. Needs
    | KTX-Software ("ktx" and "toktx") installed beside glTF Transform;
    | without it no HD copy is made and nothing else changes.
    */
    'hd' => [
        'enabled' => (bool) env('HD_COPY_ENABLED', true),
        'texture_size' => (int) env('HD_TEXTURE_SIZE', 512),
        'simplify_ratio' => (float) env('HD_SIMPLIFY_RATIO', 0.15),
        'simplify_error' => (float) env('HD_SIMPLIFY_ERROR', 0.005),
        // How many textures are compressed at once.
        'jobs' => (int) env('HD_COMPRESS_JOBS', 4),
    ],

    /*
    | The walk map: the model's walls, floors and stairs as coarse triangles,
    | used by the app's walk-through. Made from the file phones download.
    | "cell" is the grid, in metres, that detail is reduced to. Objects whose
    | name matches "skip" (a regular expression, case-insensitive) are left
    | out, so doors modelled shut do not block the way.
    */
    'walk_map' => [
        'enabled' => (bool) env('WALK_MAP_ENABLED', true),
        'node' => env('NODE_BINARY', 'node'),
        'script' => resource_path('node/collision.mjs'),
        'cell' => (float) env('WALK_MAP_CELL', 0.1),
        'skip' => env('WALK_MAP_SKIP', 'door'),
        'memory_mb' => (int) env('WALK_MAP_MEMORY_MB', 3072),
        'max_source_size' => (int) env('WALK_MAP_MAX_SOURCE_SIZE', 400 * 1024 * 1024),
        'timeout' => 600,
    ],

];
