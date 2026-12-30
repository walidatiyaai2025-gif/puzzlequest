<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Daily challenge (additive only): one pinned published level per UTC
 * day plus one entry per player per day, linked to the existing attempts
 * system. No existing table, wallet, progress or published content is
 * altered; dropping these two tables fully rolls the feature back.
 * up() is retry-safe: MariaDB DDL implicitly commits, so a partial
 * failure must be resumable by re-running the migration.
 */
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('daily_challenges')) Schema::create('daily_challenges', function (Blueprint $t) {
            $t->date('date_utc')->primary();
            $t->string('level_id');
            $t->uuid('revision_id');
            $t->timestamp('created_at');
            $t->foreign('level_id')->references('id')->on('levels');
            $t->foreign('revision_id')->references('id')->on('content_revisions');
        });
        if (!Schema::hasTable('daily_challenge_entries')) Schema::create('daily_challenge_entries', function (Blueprint $t) {
            $t->id();
            $t->date('date_utc');
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->uuid('attempt_id')->unique();
            $t->string('state', 16)->default('playing');
            $t->unsignedInteger('score')->default(0);
            $t->unsignedTinyInteger('rating')->default(0);
            $t->unsignedBigInteger('elapsed_ms')->default(0);
            $t->timestamp('completed_at')->nullable();
            $t->timestamp('claimed_at')->nullable();
            $t->timestamps();
            $t->unique(['user_id', 'date_utc']);
            $t->index(['date_utc', 'state', 'score']);
            $t->foreign('date_utc')->references('date_utc')->on('daily_challenges');
        });
    }
    public function down(): void {
        Schema::dropIfExists('daily_challenge_entries');
        Schema::dropIfExists('daily_challenges');
    }
};
