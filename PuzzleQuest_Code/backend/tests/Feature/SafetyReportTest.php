<?php
namespace Tests\Feature;
use App\Services\{Identity, UgcModeration};
use Database\Seeders\DatabaseSeeder;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;
use Tests\TestCase;
final class SafetyReportTest extends TestCase {
    use RefreshDatabase;
    protected function setUp(): void { parent::setUp(); $this->seed(DatabaseSeeder::class); }
    private function player(string $n): array {
        $r = app(Identity::class)->guest(['device_name'=>'Safety QA','platform'=>'ios','device_id'=>(string)Str::uuid()]);
        DB::table('users')->where('id',$r['player']['id'])->update(['name'=>$n,'is_guest'=>false,'email_verified_at'=>now(),'status'=>'active']);
        return $r;
    }
    private function h(array $p): array { return ['Authorization'=>'Bearer '.$p['access_token'],'Idempotency-Key'=>(string)Str::uuid()]; }
    public function test_report_dedupes_and_blocks(): void {
        $a=$this->player('A'); $b=$this->player('B');
        $url='/api/v1/social/users/'.$b['player']['id'].'/report';
        $this->withHeaders($this->h($a))->postJson($url,['reason'=>'harassment','block'=>true])->assertOk()->assertJson(['reported'=>true,'duplicate'=>false]);
        $this->withHeaders($this->h($a))->postJson($url,['reason'=>'spam'])->assertOk()->assertJson(['duplicate'=>true]);
        $this->assertSame(1, DB::table('user_reports')->count());
        $this->assertTrue(DB::table('friend_blocks')->where('blocker_id',$a['player']['id'])->exists());
        $this->withHeaders($this->h($a))->getJson('/api/v1/social/blocked')->assertOk();
    }
    public function test_self_report_and_bad_reason_rejected(): void {
        $a=$this->player('A');
        $this->withHeaders($this->h($a))->postJson('/api/v1/social/users/'.$a['player']['id'].'/report',['reason'=>'spam'])->assertStatus(422);
        $b=$this->player('B');
        $this->withHeaders($this->h($a))->postJson('/api/v1/social/users/'.$b['player']['id'].'/report',['reason'=>'nope'])->assertStatus(422);
    }
    public function test_ugc_filter(): void {
        $this->assertNull(UgcModeration::checkText('نادي الأبطال'));
        $this->assertSame('ugc_blocked_content', UgcModeration::checkText('f u c k club'));
        $this->assertSame('ugc_contact_info', UgcModeration::checkText('visit www.example.com'));
    }
}
