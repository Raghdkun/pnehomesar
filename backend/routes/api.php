<?php

use App\Http\Controllers\Api\V1\AuthController;
use App\Http\Controllers\Api\V1\ModelController;
use App\Http\Controllers\Api\V1\ModelFileController;
use Illuminate\Support\Facades\Route;

/*
| Mobile API. JSON only, versioned under /api/v1. See docs/API.md.
*/

Route::prefix('v1')->name('api.v1.')->group(function () {
    Route::post('auth/login', [AuthController::class, 'login'])
        ->middleware('throttle:api-login')
        ->name('auth.login');

    // Signed URL target: authorised by signature plus a fresh access check.
    // Not rate limited: a resumed download makes many Range requests, and
    // several users may share one address.
    Route::get('models/{id}/file', ModelFileController::class)
        ->where('id', '[0-9]{1,15}')
        ->middleware('signed')
        ->withoutMiddleware('throttle:api')
        ->name('models.file');

    Route::middleware(['auth:sanctum', 'active'])->group(function () {
        Route::post('auth/logout', [AuthController::class, 'logout'])->name('auth.logout');
        Route::get('me', [AuthController::class, 'me'])->name('me');

        Route::get('models', [ModelController::class, 'index'])->name('models.index');
        Route::get('models/{id}', [ModelController::class, 'show'])->where('id', '[0-9]{1,15}')->name('models.show');
        Route::get('models/{id}/download', [ModelController::class, 'download'])->where('id', '[0-9]{1,15}')->name('models.download');
        Route::get('models/{id}/thumbnail', [ModelController::class, 'thumbnail'])->where('id', '[0-9]{1,15}')->name('models.thumbnail');
        Route::get('models/{id}/walk-map', [ModelController::class, 'walkMap'])->where('id', '[0-9]{1,15}')->name('models.walk-map');
    });
});
