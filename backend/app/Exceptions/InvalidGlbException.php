<?php

namespace App\Exceptions;

use RuntimeException;

/**
 * The assembled file is not a usable GLB. The message is shown to the admin.
 */
class InvalidGlbException extends RuntimeException {}
