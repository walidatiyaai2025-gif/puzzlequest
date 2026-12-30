<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Retention + social hub (additive only): streak freeze/repair days,
 * per-player retention state, season claims, friend gifts, clubs and
 * share-card tokens. No existing table is altered; league/season/club
 * points are derived from attempts, so dropping these tables rolls the
 * feature back (wallet credits already granted stay, as they should).
 *
 * NOTE for integration: numbered 000003 after variety 000001 and
 * monetization 000002 on the cc55b9b base; renumber if another
 * convergence slice lands a 000003 first.
 */
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('player_retention')) Schema::create('player_retention', function (Blueprint $t) {
            $t->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $t->unsignedTinyInteger('streak_freezes')->default(0);
            $t->unsignedTinyInteger('league_tier')->default(0);
            // Monday (UTC) of the league week last settled/seen.
            $t->date('last_league_week')->nullable();
            // Season id (e.g. season_12) whose premium track is owned.
            $t->string('season_premium', 32)->nullable();
            $t->timestamps();
        });
        // Only freeze/repair days are stored; real play days are derived
        // from completed attempts. One row per covered day, ever.
        if (!Schema::hasTable('streak_days')) Schema::create('streak_days', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->date('day');
            $t->string('source', 16); // freeze|repair
            $t->timestamp('created_at');
            $t->unique(['user_id', 'day']);
        });
        if (!Schema::hasTable('season_claims')) Schema::create('season_claims', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('season', 32);
            $t->unsignedTinyInteger('tier'); // 1-based
            $t->string('track', 16); // free|premium
            $t->timestamp('created_at');
            $t->unique(['user_id', 'season', 'tier', 'track']);
        });
        if (!Schema::hasTable('friend_gifts')) Schema::create('friend_gifts', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->foreignId('sender_id')->constrained('users')->cascadeOnDelete();
            $t->foreignId('recipient_id')->constrained('users')->cascadeOnDelete();
            $t->string('kind', 16)->default('coins');
            $t->unsignedInteger('amount');
            $t->string('state', 16)->default('pending'); // pending|claimed
            $t->timestamp('expires_at')->index();
            $t->timestamp('claimed_at')->nullable();
            $t->timestamps();
            $t->index(['recipient_id', 'state']);
            $t->index(['sender_id', 'recipient_id', 'created_at']);
        });
        if (!Schema::hasTable('clubs')) Schema::create('clubs', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->string('name', 60);
            $t->string('emblem', 16)->default('🏰');
            $t->foreignId('owner_id')->constrained('users')->cascadeOnDelete();
            $t->timestamps();
        });
        if (!Schema::hasTable('club_members')) Schema::create('club_members', function (Blueprint $t) {
            $t->id();
            $t->uuid('club_id');
            $t->foreign('club_id')->references('id')->on('clubs')->cascadeOnDelete();
            // One club per player, enforced by the unique key.
            $t->foreignId('user_id')->unique()->constrained()->cascadeOnDelete();
            $t->string('role', 16)->default('member'); // owner|member
            $t->timestamps();
            $t->index('club_id');
        });
        if (!Schema::hasTable('club_goal_claims')) Schema::create('club_goal_claims', function (Blueprint $t) {
            $t->id();
            $t->uuid('club_id');
            $t->foreign('club_id')->references('id')->on('clubs')->cascadeOnDelete();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->date('week_start');
            $t->timestamp('created_at');
            $t->unique(['user_id', 'week_start']);
        });
        // A share token is the player's consent to publish this snapshot;
        // it carries display stats only, never email or friend data.
        if (!Schema::hasTable('share_card_tokens')) Schema::create('share_card_tokens', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->char('token_hash', 64)->unique();
            $t->json('payload');
            $t->timestamp('expires_at')->index();
            $t->timestamp('created_at');
        });
    }
    public function down(): void {
        Schema::dropIfExists('share_card_tokens');
        Schema::dropIfExists('club_goal_claims');
        Schema::dropIfExists('club_members');
        Schema::dropIfExists('clubs');
        Schema::dropIfExists('friend_gifts');
        Schema::dropIfExists('season_claims');
        Schema::dropIfExists('streak_days');
        Schema::dropIfExists('player_retention');
    }
};
