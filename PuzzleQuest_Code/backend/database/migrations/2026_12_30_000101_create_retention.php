<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Retention loops (wave 4, additive only): per-player retention state,
 * recorded active days (check-in / freeze / repair), weekly league
 * membership and puzzle-rush runs. Rewards themselves live in the
 * existing wallet ledger + claims tables with idempotent references.
 * No existing table is altered; dropping these four tables fully rolls
 * the feature back.
 */
return new class extends Migration {
    public function up(): void {
        Schema::create('retention_state', function (Blueprint $t) {
            $t->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $t->unsignedTinyInteger('division')->default(0);
            $t->unsignedTinyInteger('freezes')->default(0);
            $t->string('freeze_grant_week', 10)->nullable();
            $t->date('last_seen_date')->nullable();
            // Pending comeback episode, pinned on first return so playing
            // today cannot erase the absence that earned it.
            $t->date('comeback_episode_date')->nullable();
            $t->unsignedSmallInteger('comeback_tier_days')->nullable();
            $t->string('settled_week', 10)->nullable();
            $t->timestamps();
        });
        Schema::create('retention_days', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->date('date_utc');
            // checkin | freeze | repair
            $t->string('source', 16);
            $t->timestamp('created_at');
            $t->unique(['user_id', 'date_utc']);
        });
        Schema::create('retention_league_members', function (Blueprint $t) {
            $t->id();
            $t->string('week_key', 10);
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->unsignedTinyInteger('division');
            $t->unsignedInteger('bucket')->default(0);
            $t->unsignedInteger('final_points')->nullable();
            $t->unsignedInteger('final_rank')->nullable();
            $t->timestamp('settled_at')->nullable();
            $t->timestamps();
            $t->unique(['week_key', 'user_id']);
            $t->index(['week_key', 'division', 'bucket']);
        });
        Schema::create('retention_rush_runs', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->timestamp('started_at');
            $t->timestamp('expires_at');
            $t->unsignedInteger('final_completions')->nullable();
            $t->timestamp('claimed_at')->nullable();
            $t->timestamps();
            $t->index(['user_id', 'started_at']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('retention_rush_runs');
        Schema::dropIfExists('retention_league_members');
        Schema::dropIfExists('retention_days');
        Schema::dropIfExists('retention_state');
    }
};
