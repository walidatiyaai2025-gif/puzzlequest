<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

/**
 * Gameplay analytics (additive only): one row per allowlisted client
 * event, stamped server-side with the existing player account id.
 * No existing table, wallet, progress or published content is altered;
 * dropping this table fully rolls the feature back. Rows are pruned
 * after the configured retention window (config/analytics.php).
 * up() is retry-safe: MariaDB DDL implicitly commits, so a partial
 * failure must be resumable by re-running the migration.
 */
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('gameplay_analytics_events')) Schema::create('gameplay_analytics_events', function (Blueprint $t) {
            $t->id();
            $t->foreignId('user_id')->constrained()->cascadeOnDelete();
            // Client-generated UUID; unique per player so offline queue
            // retries deduplicate instead of double-counting.
            $t->uuid('client_event_id');
            $t->string('event', 40);
            $t->string('level_id', 96)->nullable();
            $t->string('world_id', 64)->nullable();
            // Only allowlisted, non-identifying scalar properties.
            $t->json('properties')->nullable();
            $t->timestamp('occurred_at');
            $t->timestamp('created_at');
            $t->unique(['user_id', 'client_event_id']);
            $t->index(['event', 'occurred_at']);
            $t->index(['level_id', 'event', 'occurred_at']);
            $t->index('occurred_at');
        });
    }
    public function down(): void {
        Schema::dropIfExists('gameplay_analytics_events');
    }
};
