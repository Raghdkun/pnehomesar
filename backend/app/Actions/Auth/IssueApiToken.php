<?php

namespace App\Actions\Auth;

use App\Exceptions\ApiException;
use App\Models\User;
use Illuminate\Support\Facades\Hash;

class IssueApiToken
{
    /**
     * Check credentials and create a personal access token for one device.
     *
     * @return array{0: User, 1: string}
     */
    public function handle(string $email, string $password, string $deviceName): array
    {
        $user = User::query()->where('email', $email)->first();

        // Hash even when the email is unknown, so timing does not reveal accounts.
        if ($user === null) {
            Hash::check($password, '$2y$12$'.str_repeat('a', 53));

            throw ApiException::invalidCredentials();
        }

        if (! Hash::check($password, $user->password)) {
            throw ApiException::invalidCredentials();
        }

        if (! $user->is_active) {
            throw ApiException::accountInactive();
        }

        return [$user, $user->createToken($deviceName)->plainTextToken];
    }
}
