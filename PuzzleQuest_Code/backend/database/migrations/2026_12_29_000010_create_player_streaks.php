<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Unified player streak (additive only): one server-authoritative local-day
 * streak per player, distinct from the UTC wheel/daily-challenge streaks and
 * the 7-day reward calendar, which keep their existing economies.
 *
 * - player_streaks: stored IANA timezone (the day boundary authority),
 *   current/longest run and the freeze balance.
 * - player_streak_days: one row per covered local date; `active` = played,
 *   `frozen` = a freeze covered a missed day. Unique (user_id, local_date)
 *   makes recording a day idempotent.
 * - player_streak_operations: client operation ids for freeze use/grants;
 *   unique (user_id, operation_id) makes retries exactly-once.
 *
 * No existing table is altered; dropping these three tables rolls back.
 */
return new class extends Migration {
    public function up(): void {
        Schema::create('player_streaks', function (Blueprint $t) {
            $t->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $t->string('timezone', 64)->default('UTC');
            // Null until the player explicitly confirms a timezone; the
            // first explicit set is free, later changes are rate-limited.
            $t->timestamp('timezone_set_at')->nullable();
            $t->unsignedInteger('current_streak')->default(0);
            $t->unsignedInteger('longest_streak')->default(0);
            // Last covered local date (active or frozen), in `timezone`.
            $t->date('last_active_date')->nullable();
            $t->unsignedTinyInteger('freeze_balance')->default(0);
            $t->timestamps();
        });
        Schema::create('player_streak_days', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->date('local_date');
            $t->string('state', 16); // active | frozen
            $t->string('source', 40)->default('play');
            $t->timestamps();
            $t->unique(['user_id', 'local_date']);
            $t->index(['user_id', 'state', 'local_date']);
        });
        Schema::create('player_streak_operations', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('operation_id', 128);
            $t->string('kind', 24); // freeze | freeze_grant
            $t->date('local_date')->nullable();
            $t->integer('freeze_delta')->default(0);
            $t->unsignedTinyInteger('freeze_balance_after')->default(0);
            $t->timestamp('created_at');
            $t->unique(['user_id', 'operation_id']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('player_streak_operations');
        Schema::dropIfExists('player_streak_days');
        Schema::dropIfExists('player_streaks');
    }
};
