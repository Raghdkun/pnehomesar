<?php

use App\Http\Controllers\HomeModels\HomeModelController;
use App\Http\Controllers\HomeModels\HomeModelFileController;
use App\Http\Controllers\HomeModels\HomeModelOptimizationController;
use App\Http\Controllers\HomeModels\HomeModelPublicationController;
use App\Http\Controllers\HomeModels\HomeModelThumbnailController;
use App\Http\Controllers\HomeModels\HomeModelUsersController;
use App\Http\Controllers\OverviewController;
use App\Http\Controllers\Uploads\UploadChunkController;
use App\Http\Controllers\Uploads\UploadFinishController;
use App\Http\Controllers\Uploads\UploadSessionController;
use App\Http\Controllers\Users\UserActivationController;
use App\Http\Controllers\Users\UserController;
use App\Http\Controllers\Users\UserModelsController;
use App\Http\Controllers\Users\UserPasswordController;
use Illuminate\Support\Facades\Route;

Route::redirect('/', '/dashboard')->name('home');

// Every dashboard route requires an active admin. App users never get in.
Route::middleware(['auth', 'verified', 'admin'])->group(function () {
    Route::get('dashboard', OverviewController::class)->name('dashboard');

    Route::resource('users', UserController::class)->only(['index', 'create', 'store', 'edit', 'update']);
    Route::put('users/{user}/activation', UserActivationController::class)->name('users.activation');
    Route::put('users/{user}/password', UserPasswordController::class)->name('users.password');
    Route::put('users/{user}/models', UserModelsController::class)->name('users.models');

    Route::get('models/upload', [HomeModelController::class, 'create'])->name('models.create');
    Route::resource('models', HomeModelController::class)->only(['index', 'show', 'update', 'destroy']);
    Route::post('models/{model}/publication', [HomeModelPublicationController::class, 'store'])->name('models.publish');
    Route::delete('models/{model}/publication', [HomeModelPublicationController::class, 'destroy'])->name('models.unpublish');
    Route::get('models/{model}/thumbnail', [HomeModelThumbnailController::class, 'show'])->name('models.thumbnail.show');
    Route::post('models/{model}/thumbnail', [HomeModelThumbnailController::class, 'store'])->name('models.thumbnail.store');
    Route::delete('models/{model}/thumbnail', [HomeModelThumbnailController::class, 'destroy'])->name('models.thumbnail.destroy');
    Route::get('models/{model}/file', HomeModelFileController::class)->name('models.file');
    Route::post('models/{model}/optimization', HomeModelOptimizationController::class)->name('models.optimize');
    Route::put('models/{model}/users', HomeModelUsersController::class)->name('models.users');

    // Chunked GLB upload. Each call is authorised again: admin and session owner.
    Route::post('uploads', [UploadSessionController::class, 'store'])->name('uploads.store');
    Route::get('uploads/{upload}', [UploadSessionController::class, 'show'])->name('uploads.show');
    Route::delete('uploads/{upload}', [UploadSessionController::class, 'destroy'])->name('uploads.destroy');
    Route::put('uploads/{upload}/chunks/{index}', UploadChunkController::class)
        ->whereNumber('index')
        ->name('uploads.chunks.store');
    Route::post('uploads/{upload}/finish', UploadFinishController::class)->name('uploads.finish');
});

require __DIR__.'/settings.php';
