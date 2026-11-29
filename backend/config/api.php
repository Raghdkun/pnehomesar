<?php

return [

    // Minutes a signed model download URL stays valid.
    'download_url_ttl' => (int) env('API_DOWNLOAD_URL_TTL', 120),

    // Requests per minute per token (or IP for guests).
    'rate_limit' => (int) env('API_RATE_LIMIT', 120),

    // Login attempts per minute per email and IP.
    'login_rate_limit' => (int) env('API_LOGIN_RATE_LIMIT', 5),

    'default_per_page' => 20,
    'max_per_page' => 50,

];
