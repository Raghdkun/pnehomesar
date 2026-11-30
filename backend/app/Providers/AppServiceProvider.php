<?php

namespace App\Providers;

use App\Models\HomeModel;
use App\Models\UploadSession;
use Carbon\CarbonImmutable;
use Illuminate\Cache\RateLimiting\Limit;
use Illuminate\Http\Middleware\TrustProxies;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Date;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\RateLimiter;
use Illuminate\Support\Facades\Route;
use Illuminate\Support\ServiceProvider;
use Illuminate\Support\Str;
use Illuminate\Validation\Rules\Password;

class AppServiceProvider extends ServiceProvider
{
    /**
     * Register any application services.
     */
    public function register(): void
    {
        //
    }

    /**
     * Bootstrap any application services.
     */
    public function boot(): void
    {
        $this->configureDefaults();

        RateLimiter::for('api', fn (Request $request) => Limit::perMinute(config('api.rate_limit'))
            ->by($request->user()?->id ?: $request->ip()));

        RateLimiter::for('api-login', fn (Request $request) => Limit::perMinute(config('api.login_rate_limit'))
            ->by(Str::lower((string) $request->input('email')).'|'.$request->ip()));

        Route::model('model', HomeModel::class);
        Route::model('upload', UploadSession::class);

        // PostgreSQL raises an error, not "no rows", when asked for the row
        // whose bigint ID is "abc". Anything that is not a plausible ID is
        // turned away as 404 before a query is made.
        Route::pattern('model', '[0-9]{1,15}');
        Route::pattern('user', '[0-9]{1,15}');
        Route::pattern('index', '[0-9]{1,9}');
        Route::pattern('upload', '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}');
    }

    /**
     * Configure default behaviors for production-ready applications.
     */
    protected function configureDefaults(): void
    {
        Date::use(CarbonImmutable::class);

        TrustProxies::at(config('pnehomes.trusted_proxies'));

        DB::prohibitDestructiveCommands(
            app()->isProduction(),
        );

        Password::defaults(fn (): ?Password => app()->isProduction()
            ? Password::min(12)
                ->mixedCase()
                ->letters()
                ->numbers()
                ->symbols()
                ->uncompromised()
            : null,
        );
    }
}
