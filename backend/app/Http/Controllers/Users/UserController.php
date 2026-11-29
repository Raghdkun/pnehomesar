<?php

namespace App\Http\Controllers\Users;

use App\Enums\UserRole;
use App\Http\Controllers\Controller;
use App\Http\Requests\Users\StoreUserRequest;
use App\Http\Requests\Users\UpdateUserRequest;
use App\Http\Resources\Dashboard\HomeModelData;
use App\Http\Resources\Dashboard\UserData;
use App\Models\HomeModel;
use App\Models\User;
use Illuminate\Database\Eloquent\Builder;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Gate;
use Illuminate\Validation\Rules\Password;
use Inertia\Inertia;
use Inertia\Response;

class UserController extends Controller
{
    public function index(Request $request): Response
    {
        Gate::authorize('viewAny', User::class);

        $filters = $request->validate([
            'search' => ['nullable', 'string', 'max:100'],
            'role' => ['nullable', 'in:admin,user'],
            'status' => ['nullable', 'in:active,inactive'],
        ]);

        $users = User::query()
            ->withCount('homeModels')
            ->when($filters['search'] ?? null, function (Builder $query, string $search): void {
                $term = '%'.str_replace(['\\', '%', '_'], ['\\\\', '\\%', '\\_'], $search).'%';
                $query->where(fn (Builder $q) => $q->whereLike('name', $term)->orWhereLike('email', $term));
            })
            ->when($filters['role'] ?? null, fn (Builder $query, string $role) => $query->where('role', $role))
            ->when($filters['status'] ?? null, fn (Builder $query, string $status) => $query->where('is_active', $status === 'active'))
            ->orderBy('name')
            ->paginate(15)
            ->withQueryString();

        return Inertia::render('users/index', [
            'users' => UserData::collection($users),
            'filters' => [
                'search' => $filters['search'] ?? '',
                'role' => $filters['role'] ?? '',
                'status' => $filters['status'] ?? '',
            ],
        ]);
    }

    public function create(): Response
    {
        Gate::authorize('create', User::class);

        return Inertia::render('users/create', [
            'passwordRules' => Password::defaults()->toPasswordRulesString(),
        ]);
    }

    public function store(StoreUserRequest $request): RedirectResponse
    {
        $user = new User($request->safe()->only(['name', 'email', 'password']));

        // Admin-created accounts need no email verification step.
        $user->forceFill([
            'role' => $request->enum('role', UserRole::class),
            'is_active' => true,
            'email_verified_at' => now(),
        ])->save();

        Inertia::flash('toast', ['type' => 'success', 'message' => __('User created.')]);

        return to_route('users.edit', $user);
    }

    public function edit(User $user): Response
    {
        Gate::authorize('view', $user);

        return Inertia::render('users/edit', [
            'user' => UserData::make($user),
            'assignedModelIds' => $user->homeModels()->pluck('home_models.id'),
            'models' => HomeModelData::collection(
                HomeModel::query()->orderBy('name')->get(),
            ),
            'canDeactivate' => request()->user()->can('deactivate', $user),
            'isSelf' => request()->user()->is($user),
            'passwordRules' => Password::defaults()->toPasswordRulesString(),
        ]);
    }

    public function update(UpdateUserRequest $request, User $user): RedirectResponse
    {
        $user->fill($request->safe()->only(['name', 'email']));
        $user->forceFill(['role' => $request->enum('role', UserRole::class)])->save();

        Inertia::flash('toast', ['type' => 'success', 'message' => __('User updated.')]);

        return to_route('users.edit', $user);
    }
}
