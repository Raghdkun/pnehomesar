<?php

namespace Tests;

use Illuminate\Foundation\Testing\TestCase as BaseTestCase;
use Illuminate\Support\Facades\Process;
use Laravel\Fortify\Features;

abstract class TestCase extends BaseTestCase
{
    protected function setUp(): void
    {
        parent::setUp();

        // Tests never run real programs: an un-faked call fails loudly.
        Process::preventStrayProcesses();

        // And they never hold the path of a real tool. A test stand-in that
        // writes "to the file named in the command" once overwrote the
        // optimiser in node_modules; with these it could only reach a
        // throwaway path.
        config([
            'optimizer.binary' => sys_get_temp_dir().'/pnehomes-tests/gltf-transform',
            'optimizer.walk_map.node' => sys_get_temp_dir().'/pnehomes-tests/node',
        ]);
    }

    protected function skipUnlessFortifyHas(string $feature, ?string $message = null): void
    {
        if (! Features::enabled($feature)) {
            $this->markTestSkipped($message ?? "Fortify feature [{$feature}] is not enabled.");
        }
    }
}
