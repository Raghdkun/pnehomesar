<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('home_model_user', function (Blueprint $table) {
            $table->foreignId('home_model_id')->constrained()->cascadeOnDelete();
            $table->foreignId('user_id')->constrained()->cascadeOnDelete();
            $table->timestamp('assigned_at')->useCurrent();
            $table->foreignId('assigned_by')->nullable()->constrained('users')->nullOnDelete();

            $table->primary(['home_model_id', 'user_id']);
            // The primary key covers lookups by model; this covers "models of a user".
            $table->index('user_id');
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('home_model_user');
    }
};
