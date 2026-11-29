<?php

namespace App\Http\Controllers;

use App\Enums\HomeModelStatus;
use App\Enums\UserRole;
use App\Http\Resources\Dashboard\HomeModelData;
use App\Models\HomeModel;
use App\Models\User;
use App\Services\ModelFileStore;
use Illuminate\Support\Facades\DB;
use Inertia\Inertia;
use Inertia\Response;

class OverviewController extends Controller
{
    public function __invoke(ModelFileStore $files): Response
    {
        $users = User::query()
            ->selectRaw('count(*) filter (where role = ?) as app_users', [UserRole::User->value])
            ->selectRaw('count(*) filter (where role = ?) as admins', [UserRole::Admin->value])
            ->selectRaw('count(*) filter (where not is_active) as inactive')
            ->toBase()
            ->first();

        $models = HomeModel::query()
            ->toBase()
            ->selectRaw('status, count(*) as total')
            ->groupBy('status')
            ->pluck('total', 'status');

        return Inertia::render('dashboard', [
            'stats' => [
                'app_users' => (int) ($users->app_users ?? 0),
                'admins' => (int) ($users->admins ?? 0),
                'inactive_users' => (int) ($users->inactive ?? 0),
                'models' => (int) $models->sum(),
                'published_models' => (int) ($models[HomeModelStatus::Published->value] ?? 0),
                'draft_models' => (int) ($models[HomeModelStatus::Draft->value] ?? 0),
                'processing_models' => (int) ($models[HomeModelStatus::Processing->value] ?? 0),
                'failed_models' => (int) ($models[HomeModelStatus::Failed->value] ?? 0),
                'assignments' => DB::table('home_model_user')
                    ->join('home_models', 'home_models.id', '=', 'home_model_user.home_model_id')
                    ->whereNull('home_models.deleted_at')
                    ->count(),
                'storage_used' => $files->storageUsed(),
            ],
            'recentModels' => HomeModelData::collection(
                HomeModel::query()->withCount('users')->latest()->limit(5)->get(),
            ),
        ]);
    }
}
