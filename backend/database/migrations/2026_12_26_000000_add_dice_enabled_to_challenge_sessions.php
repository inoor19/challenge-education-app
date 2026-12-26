<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::table('challenge_sessions', function (Blueprint $table) {
            $table->boolean('dice_enabled')->default(true)->after('timer_enabled');
        });
    }

    public function down(): void
    {
        Schema::table('challenge_sessions', function (Blueprint $table) {
            $table->dropColumn('dice_enabled');
        });
    }
};
