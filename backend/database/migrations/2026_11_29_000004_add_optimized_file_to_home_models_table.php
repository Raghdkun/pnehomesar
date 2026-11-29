<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            // A lighter copy of the GLB that phones can actually display.
            // The original upload is always kept alongside it.
            $table->string('optimization_status', 20)->nullable()->after('checksum_sha256');
            $table->string('optimization_error', 500)->nullable()->after('optimization_status');
            $table->string('optimized_path')->nullable()->after('optimization_error');
            $table->unsignedBigInteger('optimized_size')->nullable()->after('optimized_path');
            $table->char('optimized_checksum_sha256', 64)->nullable()->after('optimized_size');
        });
    }

    public function down(): void
    {
        Schema::table('home_models', function (Blueprint $table) {
            $table->dropColumn([
                'optimization_status', 'optimization_error', 'optimized_path',
                'optimized_size', 'optimized_checksum_sha256',
            ]);
        });
    }
};
