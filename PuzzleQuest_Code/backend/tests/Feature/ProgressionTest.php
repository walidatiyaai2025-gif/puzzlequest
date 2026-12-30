<?php
namespace Tests\Feature;
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{DB,Http};
use Illuminate\Support\Str;
use Tests\TestCase;

/**
 * Worlds/progression/replay contract (Programmer 13).
 *
 * Invariants: one star completes a level and unlocks its same-world
 * successor (three stars are never a gate); a completed level stays
 * replayable at 1/2/3 stars; worlds are independent chapters; a broken
 * predecessor link locks a not-yet-completed level.
 *
 * NOTE: test_completed_level_stays_replayable_after_predecessor_relink
 * currently FAILS against Game::unlocked()/catalog(), which never look at
 * the level's own progress row. Coordinator fix (shared Game.php): in
 * unlocked(), after the published/world/revision gate, return true when a
 * progress row exists for ($uid, $level->id) with best_stars >= 1; in
 * catalog(), OR $progress->has($l->id) into $unlocked. See
 * tools/contracts/test_pq_progression_contract.py.
 * Written but NOT run in the worker environment (no PHP); CI must run it.
 */
final class ProgressionTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {parent::setUp();$this->seed(DatabaseSeeder::class);Http::preventStrayRequests();}

    private function guest(): array {return $this->postJson('/api/v1/auth/guest',['device_name'=>'Test Android','device_id'=>(string)Str::uuid(),'platform'=>'android'])->assertCreated()->json();}
    private function headers(array $user): array {return ['Authorization'=>'Bearer '.$user['access_token'],'Idempotency-Key'=>(string)Str::uuid()];}
    private function start(array $u,string $level): array {return $this->postJson('/api/v1/attempts',['level_id'=>$level],$this->headers($u))->assertCreated()->json();}
    private function catalogById(array $u): \Illuminate\Support\Collection {
        $catalog=$this->getJson('/api/v1/catalog',$this->headers($u))->assertOk()->json('catalog');
        return collect($catalog['levels'])->keyBy('id');
    }
    private function progress(int $uid,string $level,int $stars): void {
        DB::table('progress')->insert(['user_id'=>$uid,'level_id'=>$level,'best_stars'=>$stars,
            'best_elapsed_ms'=>32000,'first_completed_at'=>now(),'created_at'=>now(),'updated_at'=>now()]);
    }
    /** Published snow_land chain prog_1 -> prog_2 -> prog_3 (own revisions). */
    private function chain(): void {
        $source=DB::table('content_revisions')->where('level_id','green_valley_house_001')->first();
        $this->assertNotNull($source);
        $previous=null;
        foreach([1,2,3] as $pos){
            $id='prog_snow_'.$pos;$revision=(string)Str::uuid();
            DB::table('levels')->insert(['id'=>$id,'world_id'=>'snow_land',
                'display_code'=>'9-'.$pos,'position'=>$pos,
                'title'=>Json::encode(['ar'=>'مرحلة تقدم','en'=>'Progression Stage']),
                'previous_level_id'=>$previous,'active_revision_id'=>$revision,
                'published'=>true,'created_at'=>now(),'updated_at'=>now()]);
            DB::table('content_revisions')->insert(['id'=>$revision,'level_id'=>$id,
                'revision'=>'test-'.Str::uuid(),'state'=>'published','payload'=>$source->payload,
                'validation'=>Json::encode(['test_fixture'=>true]),
                'published_at'=>now(),'created_at'=>now(),'updated_at'=>now()]);
            $previous=$id;
        }
        DB::table('worlds')->where('id','snow_land')->update(['published'=>true]);
    }

    public function test_first_stage_of_each_world_needs_no_earlier_progress(): void {
        $this->chain();$u=$this->guest();
        $byId=$this->catalogById($u);
        $this->assertTrue($byId['prog_snow_1']['unlocked']);
        $this->assertFalse($byId['prog_snow_2']['unlocked']);
        $this->assertFalse($byId['prog_snow_3']['unlocked']);
        $this->start($u,'prog_snow_1');
        $this->postJson('/api/v1/attempts',['level_id'=>'prog_snow_2'],$this->headers($u))->assertForbidden();
    }

    public function test_one_or_two_star_predecessor_unlocks_next_never_requires_three(): void {
        $this->chain();
        foreach([1,2] as $stars){
            $u=$this->guest();$uid=$u['player']['id'];
            $this->progress($uid,'prog_snow_1',$stars);
            $byId=$this->catalogById($u);
            $this->assertTrue($byId['prog_snow_2']['unlocked'],"predecessor {$stars} stars");
            $this->assertFalse($byId['prog_snow_3']['unlocked'],"no skipping at {$stars} stars");
            $this->start($u,'prog_snow_2');
            $this->postJson('/api/v1/attempts',['level_id'=>'prog_snow_3'],$this->headers($u))->assertForbidden();
        }
    }

    public function test_completed_level_is_replayable_at_one_star_repeatedly(): void {
        $this->chain();$u=$this->guest();$uid=$u['player']['id'];
        $this->progress($uid,'prog_snow_1',1);
        $this->progress($uid,'prog_snow_2',1);
        $byId=$this->catalogById($u);
        $this->assertTrue($byId['prog_snow_1']['unlocked']);
        $this->assertTrue($byId['prog_snow_2']['unlocked']);
        $this->assertTrue($byId['prog_snow_3']['unlocked']);
        // Replay the 1-star completion twice; stars never gate replay.
        $this->start($u,'prog_snow_2');
        $this->start($u,'prog_snow_2');
        $this->start($u,'prog_snow_1');
    }

    public function test_broken_predecessor_link_locks_uncompleted_level(): void {
        $this->chain();$u=$this->guest();
        DB::table('levels')->where('id','prog_snow_2')
            ->update(['previous_level_id'=>'prog_missing_level']);
        $byId=$this->catalogById($u);
        $this->assertFalse($byId['prog_snow_2']['unlocked']);
        $this->postJson('/api/v1/attempts',['level_id'=>'prog_snow_2'],$this->headers($u))->assertForbidden();
    }

    public function test_cross_world_predecessor_only_frees_first_stage(): void {
        $this->chain();$u=$this->guest();
        DB::table('levels')->where('id','prog_snow_1')
            ->update(['previous_level_id'=>'green_valley_house_001']);
        DB::table('levels')->where('id','prog_snow_2')
            ->update(['previous_level_id'=>'green_valley_house_001']);
        $byId=$this->catalogById($u);
        $this->assertTrue($byId['prog_snow_1']['unlocked']);
        $this->assertFalse($byId['prog_snow_2']['unlocked']);
        $this->start($u,'prog_snow_1');
    }

    public function test_unpublished_world_or_level_stays_locked(): void {
        $this->chain();$u=$this->guest();$uid=$u['player']['id'];
        $this->progress($uid,'prog_snow_1',3);
        DB::table('levels')->where('id','prog_snow_2')->update(['published'=>false]);
        $this->postJson('/api/v1/attempts',['level_id'=>'prog_snow_2'],$this->headers($u))->assertForbidden();
        DB::table('worlds')->where('id','snow_land')->update(['published'=>false]);
        $this->postJson('/api/v1/attempts',['level_id'=>'prog_snow_1'],$this->headers($u))->assertForbidden();
    }

    /** Regression: own completion must outrank a re-pointed predecessor. */
    public function test_completed_level_stays_replayable_after_predecessor_relink(): void {
        $this->chain();$u=$this->guest();$uid=$u['player']['id'];
        $this->progress($uid,'prog_snow_1',1);
        $this->progress($uid,'prog_snow_2',1);
        // CMS re-points stage 2 at a stage this player never completed
        // (or deletes the old predecessor): replay must not re-lock.
        DB::table('levels')->where('id','prog_snow_2')
            ->update(['previous_level_id'=>'prog_snow_3']);
        $byId=$this->catalogById($u);
        $this->assertTrue($byId['prog_snow_2']['unlocked'],
            'completed level must stay unlocked for replay after predecessor relink');
        $this->start($u,'prog_snow_2');
    }
}
