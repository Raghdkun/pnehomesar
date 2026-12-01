<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            // The model's surfaces as coarse triangles, so the app can stop
            // a walk-through at walls and follow floors and stairs.
            $table->string('walk_map_path')->nullable()->after('optimized_checksum_sha256');
            $table->unsignedBigInteger('walk_map_size')->nullable()->after('walk_map_path');
            // Checksum of the file phones download that this map was made
            // from. A map for an older file must never be served.
            $table->char('walk_map_for', 64)->nullable()->after('walk_map_size');
        });
    }

    public function down(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            $table->dropColumn(['walk_map_path', 'walk_map_size', 'walk_map_for']);
        });
    }
};
