<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Gameplay variety (additive only): server-tracked album stickers,
 * per-attempt bonus records (combo/golden/mystery) and adaptive-assist
 * grants. No existing table, wallet, progress or published content is
 * altered; dropping these three tables fully rolls the feature back
 * (already-credited wallet ledger rows stay, as with every reward).
 * up() is retry-safe: MariaDB DDL implicitly commits, so a partial
 * failure must be resumable by re-running the migration.
 */
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('variety_stickers')) Schema::create('variety_stickers', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->string('world_id', 64);
            $t->string('level_id', 100);
            // 1 = earned (completed), 3 = golden (best 3 stars). Monotonic.
            $t->unsignedTinyInteger('tier')->default(1);
            $t->timestamps();
            $t->unique(['user_id', 'level_id']);
            $t->index(['user_id', 'world_id']);
        });
        if (!Schema::hasTable('variety_attempt_bonuses')) Schema::create('variety_attempt_bonuses', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->uuid('attempt_id');
            $t->string('kind', 16); // combo | golden | mystery
            $t->unsignedInteger('score_bonus')->default(0);
            $t->unsignedInteger('coins')->default(0);
            $t->json('detail')->nullable();
            $t->timestamp('created_at');
            $t->unique(['attempt_id', 'kind']);
            $t->index(['user_id', 'created_at']);
        });
        if (!Schema::hasTable('variety_assists')) Schema::create('variety_assists', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            $t->uuid('attempt_id');
            $t->string('kind', 16); // hint | tray
            $t->timestamp('created_at');
            $t->index(['attempt_id', 'created_at']);
        });
    }
    public function down(): void {
        Schema::dropIfExists('variety_assists');
        Schema::dropIfExists('variety_attempt_bonuses');
        Schema::dropIfExists('variety_stickers');
    }
};
