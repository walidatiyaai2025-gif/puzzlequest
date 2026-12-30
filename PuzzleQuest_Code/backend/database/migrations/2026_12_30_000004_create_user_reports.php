<?php
use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\{DB, Schema};
return new class extends Migration {
    public function up(): void {
        if (!Schema::hasTable('user_reports')) Schema::create('user_reports', function (Blueprint $t) {
            $t->uuid('id')->primary();
            $t->unsignedBigInteger('reporter_id')->index();
            $t->unsignedBigInteger('reported_id')->index();
            $t->string('reason', 32);
            $t->string('context', 32)->default('friend'); // friend|club|challenge|leaderboard
            $t->string('context_id', 64)->nullable();
            $t->text('details')->nullable();
            $t->string('state', 16)->default('open')->index(); // open|reviewed|actioned|dismissed
            $t->timestamps();
            $t->unique(['reporter_id','reported_id','context','context_id'], 'user_reports_dedupe');
        });
        if (Schema::hasTable('clubs') && !Schema::hasColumn('clubs','hidden_at'))
            Schema::table('clubs', fn (Blueprint $t) => $t->timestamp('hidden_at')->nullable());
    }
    public function down(): void {
        Schema::dropIfExists('user_reports');
        if (Schema::hasTable('clubs') && Schema::hasColumn('clubs','hidden_at'))
            Schema::table('clubs', fn (Blueprint $t) => $t->dropColumn('hidden_at'));
    }
};
