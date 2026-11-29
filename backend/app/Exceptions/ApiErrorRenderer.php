<?php

namespace App\Exceptions;

use Illuminate\Auth\Access\AuthorizationException;
use Illuminate\Auth\AuthenticationException;
use Illuminate\Database\Eloquent\ModelNotFoundException;
use Illuminate\Http\Exceptions\ThrottleRequestsException;
use Illuminate\Http\JsonResponse;
use Illuminate\Routing\Exceptions\InvalidSignatureException;
use Illuminate\Validation\ValidationException;
use Symfony\Component\HttpKernel\Exception\HttpExceptionInterface;
use Throwable;

/**
 * Every /api error leaves in one shape:
 *
 *   { "message": "...", "code": "...", "errors": { field: [..] } }
 *
 * "errors" is present only for validation failures.
 */
class ApiErrorRenderer
{
    private const array CODES = [
        400 => 'bad_request',
        401 => 'unauthenticated',
        403 => 'forbidden',
        404 => 'not_found',
        405 => 'method_not_allowed',
        413 => 'payload_too_large',
        422 => 'validation_failed',
        429 => 'too_many_requests',
        503 => 'service_unavailable',
    ];

    public function render(Throwable $exception): JsonResponse
    {
        [$status, $code, $message, $headers] = match (true) {
            $exception instanceof ApiException => [$exception->getStatusCode(), $exception->errorCode, $exception->getMessage(), []],
            $exception instanceof ValidationException => [422, 'validation_failed', $exception->getMessage(), []],
            $exception instanceof AuthenticationException => [401, 'unauthenticated', 'Authentication is required.', []],
            $exception instanceof AuthorizationException => [403, 'forbidden', 'You are not allowed to do this.', []],
            $exception instanceof InvalidSignatureException => [403, 'invalid_signature', 'This download link is invalid or has expired. Request a new one.', []],
            // Never reveal which model or table was looked up.
            $exception instanceof ModelNotFoundException => [404, 'not_found', 'Not found.', []],
            $exception instanceof ThrottleRequestsException => [429, 'too_many_requests', 'Too many requests. Please wait and try again.', $exception->getHeaders()],
            $exception instanceof HttpExceptionInterface => [
                $exception->getStatusCode(),
                self::CODES[$exception->getStatusCode()] ?? ($exception->getStatusCode() >= 500 ? 'server_error' : 'error'),
                $exception->getStatusCode() === 404 ? 'Not found.' : ($exception->getMessage() ?: 'The request could not be completed.'),
                $exception->getHeaders(),
            ],
            default => [500, 'server_error', config('app.debug') ? $exception->getMessage() : 'Something went wrong on the server.', []],
        };

        $body = ['message' => $message, 'code' => $code];

        if ($exception instanceof ValidationException) {
            $body['errors'] = $exception->errors();
        }

        return response()->json($body, $status, $headers);
    }
}
