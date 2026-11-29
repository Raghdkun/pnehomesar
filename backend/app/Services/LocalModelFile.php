<?php

namespace App\Services;

/**
 * A stored model file reachable as an ordinary path.
 */
final readonly class LocalModelFile
{
    public function __construct(public string $path, private bool $temporary) {}

    public function cleanup(): void
    {
        if ($this->temporary) {
            @unlink($this->path);
        }
    }
}
