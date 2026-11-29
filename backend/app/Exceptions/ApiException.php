<?php

namespace App\Exceptions;

use Symfony\Component\HttpKernel\Exception\HttpException;

/**
 * An API refusal with a stable machine-readable code the app can switch on.
 */
class ApiException extends HttpException
{
    public function __construct(int $status, public readonly string $errorCode, string $message)
    {
        parent::__construct($status, $message);
    }

    public static function invalidCredentials(): self
    {
        return new self(401, 'invalid_credentials', 'These credentials do not match our records.');
    }

    public static function accountInactive(): self
    {
        return new self(403, 'account_inactive', 'This account has been deactivated. Contact your administrator.');
    }
}
