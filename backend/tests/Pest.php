<?php

use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Testing\TestResponse;
use Tests\TestCase;

/*
|--------------------------------------------------------------------------
| Test Case
|--------------------------------------------------------------------------
|
| The closure you provide to your test functions is always bound to a specific PHPUnit test
| case class. By default, that class is "PHPUnit\Framework\TestCase". Of course, you may
| need to change it using the "pest()" function to bind different classes or traits.
|
*/

pest()->extend(TestCase::class)
    ->use(RefreshDatabase::class)
    ->in('Feature');

/*
|--------------------------------------------------------------------------
| Upload helpers
|--------------------------------------------------------------------------
*/

/**
 * The JSON body that opens an upload session for the given file bytes.
 *
 * @param  array<string, mixed>  $overrides
 * @return array<string, mixed>
 */
function uploadPayload(string $bytes, int $chunkSize, array $overrides = []): array
{
    return [
        'filename' => 'house.glb',
        'total_size' => strlen($bytes),
        'chunk_size' => $chunkSize,
        'chunk_count' => (int) ceil(strlen($bytes) / $chunkSize),
        'checksum_sha256' => hash('sha256', $bytes),
        ...$overrides,
    ];
}

/**
 * PUT one chunk as a raw body, the way the dashboard uploader does.
 */
function putChunk(string $sessionId, int $index, string $body): TestResponse
{
    return test()->call(
        'PUT',
        route('uploads.chunks.store', ['upload' => $sessionId, 'index' => $index]),
        server: [
            'CONTENT_TYPE' => 'application/octet-stream',
            'CONTENT_LENGTH' => strlen($body),
            'HTTP_ACCEPT' => 'application/json',
        ],
        content: $body,
    );
}
