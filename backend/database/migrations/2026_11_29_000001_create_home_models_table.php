<?php

use App\Enums\HomeModelStatus;
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('home_models', function (Blueprint $table) {
            $table->id();
            $table->string('name');
            $table->text('description')->nullable();
            $table->string('status', 20)->default(HomeModelStatus::Processing->value);
            $table->string('failure_reason', 500)->nullable();

            // The GLB lives on the private "models" disk. These stay null until
            // the queued assembly job has validated and stored the file.
            $table->string('file_path')->nullable();
            $table->string('original_filename')->nullable();
            $table->unsignedBigInteger('file_size')->nullable();
            $table->char('checksum_sha256', 64)->nullable();
            $table->string('thumbnail_path')->nullable();

            $table->unsignedSmallInteger('bedrooms')->nullable();
            $table->decimal('area_sqm', 10, 2)->nullable();
            $table->string('scale_note')->nullable();

            $table->foreignId('uploaded_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamp('published_at')->nullable();
            $table->timestamps();
            $table->softDeletes();

            $table->index('status');
            $table->index('name');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('home_models');
    }
};
