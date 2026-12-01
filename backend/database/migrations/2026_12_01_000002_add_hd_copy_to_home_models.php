<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            // A sharper copy for the app's 3D view, with GPU-compressed
            // textures. AR cannot read it and keeps the light copy.
            $table->string('hd_path')->nullable()->after('walk_map_for');
            $table->unsignedBigInteger('hd_size')->nullable()->after('hd_path');
            $table->char('hd_checksum_sha256', 64)->nullable()->after('hd_size');
            // Checksum of the original upload it was made from.
            $table->char('hd_for', 64)->nullable()->after('hd_checksum_sha256');
        });
    }

    public function down(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            $table->dropColumn(['hd_path', 'hd_size', 'hd_checksum_sha256', 'hd_for']);
        });
    }
};
