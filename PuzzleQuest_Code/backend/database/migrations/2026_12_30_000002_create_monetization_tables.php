<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Fair monetization (additive only): piggy bank, permanent entitlements,
 * sticky A/B assignments and armed comeback offers. No existing table,
 * wallet or ledger row is altered; dropping these tables rolls the
 * feature back (wallet credits already granted stay, as they should).
 * up() is retry-safe: MariaDB DDL implicitly commits, so a partial
 * failure must be resumable by re-running the migration.
 */
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('piggy_banks')) Schema::create('piggy_banks', function (Blueprint $t) {
            $t->foreignId('user_id')->primary()->constrained()->cascadeOnDelete();
            $t->unsignedInteger('cycle')->default(1);
            $t->unsignedBigInteger('stored_coins')->default(0);
            $t->unsignedBigInteger('lifetime_broken_coins')->default(0);
            $t->timestamp('last_broken_at')->nullable();
            $t->timestamps();
        });
        // One accrual per earning source (first:{level} / repeat:{attempt}):
        // the unique key makes completion retries unable to double-save.
        if (!Schema::hasTable('piggy_accruals')) Schema::create('piggy_accruals', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('source_reference', 160);
            $t->unsignedInteger('cycle');
            $t->unsignedBigInteger('coins');
            $t->timestamp('created_at');
            $t->unique(['user_id', 'source_reference']);
        });
        if (!Schema::hasTable('player_entitlements')) Schema::create('player_entitlements', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('entitlement', 64);
            $t->string('source', 120);
            $t->timestamp('granted_at');
            $t->unique(['user_id', 'entitlement']);
        });
        if (!Schema::hasTable('offer_assignments')) Schema::create('offer_assignments', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('experiment', 64);
            $t->string('variant', 32);
            $t->timestamp('assigned_at');
            $t->unique(['user_id', 'experiment']);
        });
        // One armed comeback per absence episode; episode_reference is the
        // last-activity timestamp that started the absence, so the same
        // absence can never arm or pay twice.
        if (!Schema::hasTable('comeback_offers')) Schema::create('comeback_offers', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('episode_reference', 64);
            $t->timestamp('armed_at');
            $t->timestamp('expires_at');
            $t->timestamp('claimed_at')->nullable();
            $t->unique(['user_id', 'episode_reference']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('comeback_offers');
        Schema::dropIfExists('offer_assignments');
        Schema::dropIfExists('player_entitlements');
        Schema::dropIfExists('piggy_accruals');
        Schema::dropIfExists('piggy_banks');
    }
};
