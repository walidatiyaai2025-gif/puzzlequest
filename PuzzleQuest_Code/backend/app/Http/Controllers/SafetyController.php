<?php
namespace App\Http\Controllers;
use App\Services\UgcModeration;
use App\Support\Json;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Str;

/** Report/block safety (Apple 1.2): report intake + blocked list. */
final class SafetyController extends Controller {
    private function uid(Request $r): int { return (int) $r->attributes->get('player')->id; }
    public function report(Request $r, int $id) {
        $uid = $this->uid($r);
        if ($uid === $id) Json::fail('invalid_report', 422);
        $d = $r->validate(['reason' => 'required|in:' . implode(',', UgcModeration::REASONS),
            'context' => 'sometimes|in:friend,club,challenge,leaderboard',
            'context_id' => 'sometimes|nullable|string|max:64',
            'details' => 'sometimes|nullable|string|max:1000',
            'block' => 'sometimes|boolean']);
        abort_unless(DB::table('users')->where('id',$id)->exists(), 404);
        $ctx = $d['context'] ?? 'friend'; $ctxId = $d['context_id'] ?? '';
        $existing = DB::table('user_reports')->where('reporter_id',$uid)
            ->where('reported_id',$id)->where('context',$ctx)
            ->where('context_id',$ctxId)->exists();
        if (!$existing) {
            DB::table('user_reports')->insert(['id'=>(string)Str::uuid(),
                'reporter_id'=>$uid,'reported_id'=>$id,'reason'=>$d['reason'],
                'context'=>$ctx,'context_id'=>$ctxId,'details'=>$d['details'] ?? null,
                'state'=>'open','created_at'=>now(),'updated_at'=>now()]);
            // Auto-hide a club after 3 distinct reporters, pending review.
            if ($ctx === 'club' && $ctxId !== '' &&
                DB::table('user_reports')->where('context','club')
                    ->where('context_id',$ctxId)->distinct()->count('reporter_id') >= 3)
                DB::table('clubs')->where('id',$ctxId)->whereNull('hidden_at')
                    ->update(['hidden_at'=>now()]);
        }
        if (!empty($d['block']))
            DB::table('friend_blocks')->insertOrIgnore(['blocker_id'=>$uid,
                'blocked_id'=>$id,'created_at'=>now(),'updated_at'=>now()]);
        return response()->json(['reported'=>true,'duplicate'=>$existing,
            'blocked'=>!empty($d['block'])])
            ->header('Cache-Control','private, no-store, max-age=0');
    }
    public function blocked(Request $r) {
        $rows = DB::table('friend_blocks')->join('users','users.id','=','friend_blocks.blocked_id')
            ->where('friend_blocks.blocker_id',$this->uid($r))
            ->get(['users.id','users.name','users.avatar']);
        return response()->json(['blocked'=>$rows])
            ->header('Cache-Control','private, no-store, max-age=0');
    }
}
