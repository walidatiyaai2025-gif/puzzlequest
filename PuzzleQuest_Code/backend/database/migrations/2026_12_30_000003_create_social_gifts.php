<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Friend gifts for the mega social hub (docs/33_SERVER_DATA_AR.md).
 * Additive only. The (sender, recipient, gift_day) unique key is the
 * one-gift-per-friend-per-UTC-day rule at the database level; claiming
 * credits through the idempotent wallet reference `gift:{id}`.
 * Dropping the table rolls the feature back (credited coins stay).
 */
return new class extends Migration {
    public function up(): void {
        Schema::create('social_gifts', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->foreignId('sender_id')->constrained('users')->cascadeOnDelete();
            $t->foreignId('recipient_id')->constrained('users')->cascadeOnDelete();
            $t->unsignedBigInteger('coins')->default(0);
            $t->date('gift_day');
            $t->timestamp('expires_at');
            $t->timestamp('claimed_at')->nullable();
            $t->timestamps();
            $t->unique(['sender_id', 'recipient_id', 'gift_day']);
            $t->index(['recipient_id', 'claimed_at']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('social_gifts');
    }
};
