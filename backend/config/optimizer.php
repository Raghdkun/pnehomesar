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

];
