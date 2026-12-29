<?php
namespace Tests\Feature;
use App\Support\Json;
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\{DB,Http};
use Illuminate\Support\Str;
use Tests\TestCase;

/** Wave 2 piece-sync: retries of already-placed pieces are dedupe-acked. */
final class PieceSyncIdempotencyTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void {parent::setUp();$this->seed(DatabaseSeeder::class);Http::preventStrayRequests();}
    private function guest(): array {return $this->postJson('/api/v1/auth/guest',['device_name'=>'Test Android','device_id'=>(string)Str::uuid(),'platform'=>'android'])->assertCreated()->json();}
    private function headers(array $user): array {return ['Authorization'=>'Bearer '.$user['access_token'],'Idempotency-Key'=>(string)Str::uuid()];}
    private function start(array $u): array {return $this->postJson('/api/v1/attempts',['level_id'=>'green_valley_house_001'],$this->headers($u))->assertCreated()->json();}
    private function events(string $attempt,int $count): array {$a=DB::table('attempts')->where('id',$attempt)->first();return array_map(fn($p)=>['event_id'=>(string)Str::uuid(),'piece_id'=>$p['id'],'anchor'=>$p['snap_anchor_px']],array_slice(Json::read($a->snapshot)['manifest']['pieces'],0,$count));}

    public function test_retry_of_already_placed_pieces_after_pause_is_acked_not_conflict(): void {
        $u=$this->guest();$a=$this->start($u);
        $batch=$this->events($a['id'],3);
        $this->postJson('/api/v1/attempts/'.$a['id'].'/events',['events'=>$batch],$this->headers($u))->assertOk();
        $this->postJson('/api/v1/attempts/'.$a['id'].'/clock',['action'=>'pause'],$this->headers($u))->assertOk();
        // Same pieces, fresh event ids and a fresh operation key (the batch
        // composition changed after coalescing): still a pure dedupe-ack.
        $retry=array_map(fn($e)=>[...$e,'event_id'=>(string)Str::uuid()],$batch);
        $view=$this->postJson('/api/v1/attempts/'.$a['id'].'/events',['events'=>$retry],$this->headers($u))
            ->assertOk()->json();
        $this->assertCount(3,$view['placed_piece_ids']);
        $this->assertSame('paused',$view['state']);
        $this->assertDatabaseCount('game_events',3);
    }

    public function test_retry_after_completion_acks_without_double_reward(): void {
        $u=$this->guest();$a=$this->start($u);
        $all=$this->events($a['id'],100);
        $done=$this->postJson('/api/v1/attempts/'.$a['id'].'/events',['events'=>$all],$this->headers($u))
            ->assertOk()->json();
        $this->assertSame('completed',$done['state']);
        $coins=$done['wallet']['coins'];
        $ledger=DB::table('ledger')->count();
        // Lost completing response, retried as a smaller coalesced batch.
        $retry=array_map(fn($e)=>[...$e,'event_id'=>(string)Str::uuid()],array_slice($all,-2));
        $view=$this->postJson('/api/v1/attempts/'.$a['id'].'/events',['events'=>$retry],$this->headers($u))
            ->assertOk()->json();
        $this->assertSame('completed',$view['state']);
        $this->assertSame($coins,$view['wallet']['coins']);
        $this->assertSame($ledger,DB::table('ledger')->count());
    }

    public function test_new_pieces_while_paused_are_still_rejected(): void {
        $u=$this->guest();$a=$this->start($u);
        $this->postJson('/api/v1/attempts/'.$a['id'].'/clock',['action'=>'pause'],$this->headers($u))->assertOk();
        $this->postJson('/api/v1/attempts/'.$a['id'].'/events',['events'=>$this->events($a['id'],1)],$this->headers($u))
            ->assertConflict()->assertJsonPath('error','attempt_not_playing');
        $this->assertSame([],Json::read(DB::table('attempts')->where('id',$a['id'])->value('placed')));
    }
}
