<?php

use App\Models\UploadSession;
use App\Models\User;

it('expects full chunks except for the last one', function () {
    $session = UploadSession::factory()->make(['total_size' => 2500, 'chunk_size' => 1000, 'chunk_count' => 3]);

    expect($session->expectedChunkSize(0))->toBe(1000)
        ->and($session->expectedChunkSize(1))->toBe(1000)
        ->and($session->expectedChunkSize(2))->toBe(500);
});

it('expects a full last chunk when the size divides evenly', function () {
    $session = UploadSession::factory()->make(['total_size' => 3000, 'chunk_size' => 1000, 'chunk_count' => 3]);

    expect($session->expectedChunkSize(2))->toBe(1000);
});

it('knows when every chunk has arrived', function () {
    $session = UploadSession::factory()->make(['chunk_count' => 3, 'received_chunks' => [0, 2]]);
    expect($session->isComplete())->toBeFalse();

    $session->received_chunks = [0, 1, 2];
    expect($session->isComplete())->toBeTrue();
});

it('finds only unfinished sessions past their expiry', function () {
    $stale = UploadSession::factory()->expired()->create();
    UploadSession::factory()->create();
    UploadSession::factory()->expired()->create(['status' => 'completed']);

    expect(UploadSession::query()->stale()->pluck('id')->all())->toBe([$stale->id]);
});

it('lets only the owning admin touch a session', function () {
    $session = UploadSession::factory()->create();
    $otherAdmin = User::factory()->admin()->create();
    $appUser = User::factory()->create();

    expect($session->user->can('update', $session))->toBeTrue()
        ->and($otherAdmin->can('update', $session))->toBeFalse()
        ->and($otherAdmin->can('view', $session))->toBeFalse()
        ->and($appUser->can('create', UploadSession::class))->toBeFalse();

    $session->user->forceFill(['is_active' => false])->save();

    expect($session->user->refresh()->can('update', $session))->toBeFalse();
});
