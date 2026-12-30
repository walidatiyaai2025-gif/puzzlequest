<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Wave 4 social (additive only): daily friend gifts, club lite with a
 * weekly goal claim, and async friend-challenge reward records. No
 * existing table is altered; dropping these tables rolls the feature back
 * (wallet ledger rows already credited stay as historical record).
 */
return new class extends Migration {
    public function up(): void {
        Schema::create('friend_gifts', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->foreignId('sender_id')->constrained('users')->cascadeOnDelete();
            $t->foreignId('recipient_id')->constrained('users')->cascadeOnDelete();
            $t->string('kind', 8); // coins|hints, amount snapshot below
            $t->unsignedInteger('coins')->default(0);
            $t->unsignedInteger('hints')->default(0);
            $t->date('gift_date');
            $t->timestamps();
            // Idempotency anchor: one gift per ordered pair per UTC day.
            $t->unique(['sender_id', 'recipient_id', 'gift_date']);
            $t->index(['sender_id', 'gift_date']);
            $t->index(['recipient_id', 'gift_date']);
        });
        Schema::create('clubs', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->string('name', 40);
            $t->char('code', 8)->unique();
            $t->foreignId('owner_id')->constrained('users')->cascadeOnDelete();
            $t->timestamps();
        });
        Schema::create('club_members', function (Blueprint $t) {
            $t->id();
            $t->uuid('club_id');
            $t->foreign('club_id')->references('id')->on('clubs')->cascadeOnDelete();
            // One club per player, enforced by the database.
            $t->foreignId('user_id')->unique()->constrained('users')->cascadeOnDelete();
            $t->string('role', 8)->default('member'); // owner|member
            $t->timestamp('joined_at');
            $t->timestamps();
            $t->index(['club_id', 'joined_at']);
        });
        Schema::create('club_weekly_claims', function (Blueprint $t) {
            $t->id();
            // Nullable + nullOnDelete: dissolving a club must not erase the
            // once-per-week claim record (anti club-hopping).
            $t->uuid('club_id')->nullable();
            $t->foreign('club_id')->references('id')->on('clubs')->nullOnDelete();
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->date('week_start');
            $t->unsignedInteger('coins')->default(0);
            $t->unsignedInteger('hints')->default(0);
            $t->timestamps();
            $t->unique(['user_id', 'week_start']);
            $t->index(['club_id', 'week_start']);
        });
        Schema::create('social_challenge_rewards', function (Blueprint $t) {
            $t->id();
            $t->uuid('challenge_id');
            $t->foreign('challenge_id')->references('id')
                ->on('friend_challenges')->cascadeOnDelete();
            $t->foreignId('user_id')->constrained('users')->cascadeOnDelete();
            $t->string('outcome', 8); // win|loss|draw
            $t->unsignedInteger('coins')->default(0);
            $t->date('reward_date');
            $t->timestamps();
            // Settled exactly once per participant, even at 0 coins (caps).
            $t->unique(['challenge_id', 'user_id']);
            $t->index(['user_id', 'reward_date']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('social_challenge_rewards');
        Schema::dropIfExists('club_weekly_claims');
        Schema::dropIfExists('club_members');
        Schema::dropIfExists('clubs');
        Schema::dropIfExists('friend_gifts');
    }
};
