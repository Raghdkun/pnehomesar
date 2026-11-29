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
    Route::get('models/{id}/file', ModelFileController::class)
        ->whereNumber('id')
        ->middleware('signed')
        ->name('models.file');

    Route::middleware(['auth:sanctum', 'active'])->group(function () {
        Route::post('auth/logout', [AuthController::class, 'logout'])->name('auth.logout');
        Route::get('me', [AuthController::class, 'me'])->name('me');

        Route::get('models', [ModelController::class, 'index'])->name('models.index');
        Route::get('models/{id}', [ModelController::class, 'show'])->whereNumber('id')->name('models.show');
        Route::get('models/{id}/download', [ModelController::class, 'download'])->whereNumber('id')->name('models.download');
        Route::get('models/{id}/thumbnail', [ModelController::class, 'thumbnail'])->whereNumber('id')->name('models.thumbnail');
    });
});
