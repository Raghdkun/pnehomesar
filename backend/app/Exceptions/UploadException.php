<?php

namespace App\Exceptions;

use Symfony\Component\HttpKernel\Exception\HttpException;

/**
 * A chunked-upload request the server refuses. Rendered as JSON with the
 * given status, so the uploader can show the message or decide to retry.
 */
class UploadException extends HttpException
{
    public static function conflict(string $message): self
    {
        return new self(409, $message);
    }

    public static function invalid(string $message): self
    {
        return new self(422, $message);
    }

    public static function tooLarge(string $message): self
    {
        return new self(413, $message);
    }
}
