<?php
namespace App\Services;

use Illuminate\Support\Facades\RateLimiter;

/** Opt-in staged limits for noncritical reads only. No writes or match
 * heartbeats are governed by this policy; the existing global limits remain. */
final class PerformancePolicy {
    public const MODES=['normal','high','critical','auto'];
    public const ENFORCEMENT=['observe','opt_in','all'];
    /** Hard resource budget for the largest supported puzzle (100 pieces).
     * Mirrored client-side by PuzzlePerformanceBudget in
     * Game/lib/core/mobile_performance_diagnostics.dart and pinned by
     * tools/contracts/test_pq_perf_ads_contract.py. Ceilings, not targets:
     * content that needs more must shrink. Nothing here gates play behind
     * payment or ads. */
    public const SUPPORTED_PIECE_COUNTS=[16,36,64,100];
    public const MAX_PIECE_COUNT=100;
    public const MASTER_EDGE_PX=960;
    public const FRAME_BUDGET_MICROS=16667;
    public const MAX_ASSET_BYTES=20*1024*1024;
    public const MAX_LEVEL_PACK_BYTES=12*1024*1024;
    public const MAX_CONTENT_CACHE_BYTES=256*1024*1024;
    public const MAX_CONCURRENT_DOWNLOADS=1;
    public const MAX_DECODED_PUZZLE_BYTES=16*1024*1024;
    public static function budget(): array {
        return [
            'supported_piece_counts'=>self::SUPPORTED_PIECE_COUNTS,
            'max_piece_count'=>self::MAX_PIECE_COUNT,
            'master_edge_px'=>self::MASTER_EDGE_PX,
            'frame_budget_micros'=>self::FRAME_BUDGET_MICROS,
            'max_asset_bytes'=>self::MAX_ASSET_BYTES,
            'max_level_pack_bytes'=>self::MAX_LEVEL_PACK_BYTES,
            'max_content_cache_bytes'=>self::MAX_CONTENT_CACHE_BYTES,
            'max_concurrent_downloads'=>self::MAX_CONCURRENT_DOWNLOADS,
            'max_decoded_puzzle_bytes'=>self::MAX_DECODED_PUZZLE_BYTES,
            // master + one PNG and one mask SVG per piece, fetched
            // sequentially: 201 assets at 100 pieces.
            'max_level_asset_count'=>2*self::MAX_PIECE_COUNT+1,
        ];
    }
    /** Estimated decoded RGBA bytes: 960x960 master plus each piece bitmap
     * with a third-of-a-cell tab allowance. 100 pieces = 10,240,000. */
    public static function decodedBytesEstimate(int $pieceCount): int {
        if(!in_array($pieceCount,self::SUPPORTED_PIECE_COUNTS,true))
            return self::MAX_DECODED_PUZZLE_BYTES+1;
        $grid=(int)round(sqrt($pieceCount));
        $cell=intdiv(self::MASTER_EDGE_PX,$grid);
        $pieceEdge=intdiv($cell*4+2,3);
        return self::MASTER_EDGE_PX*self::MASTER_EDGE_PX*4
            +$pieceCount*$pieceEdge*$pieceEdge*4;
    }
    public static function levelPackWithinBudget(int $pieceCount,int $totalBytes): bool {
        return in_array($pieceCount,self::SUPPORTED_PIECE_COUNTS,true)
            &&$totalBytes>=0&&$totalBytes<=self::MAX_LEVEL_PACK_BYTES
            &&self::decodedBytesEstimate($pieceCount)<=self::MAX_DECODED_PUZZLE_BYTES;
    }
    public static function cacheWithinBudget(int $totalBytes): bool {
        return $totalBytes>=0&&$totalBytes<=self::MAX_CONTENT_CACHE_BYTES;
    }
    public const READS=[
        'api/v1/missions'=>6,'api/v1/catalog'=>4,'api/v1/collections'=>6,
        'api/v1/village'=>10,'api/v1/shop'=>10,
        'api/v1/offline-downloads/{world}/status'=>12,
    ];
    public static function normalize(mixed $raw): array {
        $raw=is_array($raw)?$raw:[];
        $mode=$raw['mode']??'normal';$enforcement=$raw['enforcement']??'observe';
        return [
            'mode'=>in_array($mode,self::MODES,true)?$mode:'normal',
            'enforcement'=>in_array($enforcement,self::ENFORCEMENT,true)?$enforcement:'observe',
        ];
    }
    public static function current(): array {return self::normalize(config('puzzlequest.performance',[]));}
    public static function effective(?int $minute=null): string {
        $mode=self::current()['mode'];
        if($mode!=='auto')return $mode;
        $state=config('puzzlequest.performance_auto',[]);
        $minute??=intdiv(time(),60);
        if(!is_array($state)||!is_int($state['observed']??null)||
            $state['observed']>$minute||$minute-$state['observed']>5)return 'normal';
        return in_array($state['mode']??null,['normal','high','critical'],true)?$state['mode']:'normal';
    }

    /** Pure transition over completed one-minute samples. No CPU inference.
     * Increase after sustained traffic AND latency; decrease more slowly.
     * Missing/low-confidence samples never trigger an escalation. */
    public static function nextAuto(array $state,array $rows,int $minute): array {
        if(($state['minute']??-1)>=$minute)return $state;
        $mode=in_array($state['mode']??null,['normal','high','critical'],true)?$state['mode']:'normal';
        $previous=(int)($state['minute']??-1);
        $observed=(int)($state['observed']??-1);
        if($minute-$observed>5||$observed>$minute){$mode='normal';$observed=-1;}
        $n=0;$rpm=0;$slow=0;
        foreach($rows as $name=>$row){
            // Ignore static asset delivery and policy probes; measure the
            // API routes for which optional-read pressure can be reduced.
            if(!isset(self::READS[$name])&&!in_array($name,['api/v1/activity/recent','api/v1/social/live'],true))continue;
            $n+=(int)($row['n']??0);$rpm+=(float)($row['rpm']??0);
            if((int)($row['n']??0)>=10){
                $p95=$row['p95']??0;
                $slow=max($slow,is_numeric($p95)?(int)$p95:($p95==='>30000'?30001:0));
            }
        }
        $target=$mode;$candidate=null;
        if($n>=20){
            $observed=$minute;
            if($rpm>=600&&$slow>=1000)$target='critical';
            elseif($rpm>=300&&$slow>=500)$target='high';
            elseif($rpm<220||($slow>0&&$slow<=250))$target='normal';
            // Do not oscillate in the gap between entry and exit thresholds.
            if($mode==='critical'&&$target==='high'&&$rpm>=480&&$slow>=750)$target='critical';
            if($target!==$mode)$candidate=$target;
        }
        $streak=$candidate!==null&&$previous===$minute-1&&($state['candidate']??null)===$candidate
            ?(int)($state['streak']??0)+1:($candidate!==null?1:0);
        $ranks=['normal'=>0,'high'=>1,'critical'=>2];
        if($candidate!==null){
            $needed=$ranks[$candidate]>$ranks[$mode]?($candidate==='critical'?2:3):5;
            if($streak>=$needed){$mode=$candidate;$candidate=null;$streak=0;}
        }
        return ['mode'=>$mode,'candidate'=>$candidate,'streak'=>$streak,'minute'=>$minute,
            'observed'=>$observed,'samples'=>$n,'rpm'=>round($rpm,1),'slow_bucket_ms'=>$slow];
    }

    public static function tick(Settings $settings,PerformanceMetrics $metrics): void {
        // Re-read the operator's choice; manual mode always wins.
        $configured=self::normalize($settings->get('performance_policy',[]));
        if($configured['mode']!=='auto')return;
        $old=$settings->get('performance_auto_state',[]);
        $old=is_array($old)?$old:[];
        $minute=intdiv(time(),60)-1;
        $next=self::nextAuto($old,$metrics->report(1),$minute);
        if($next!==$old)$settings->set('performance_auto_state',$next);
    }

    public static function client(): array {
        $mode=self::effective();
        // Additive budget block: older clients ignore unknown keys, newer
        // clients can bound cache/downloads without another round trip.
        return ['schema_version'=>1,'mode'=>$mode,'budget'=>self::budget()]+match($mode){
            'high'=>['visible_seconds'=>120,'activity_seconds'=>180,'catalog_seconds'=>900,'presence_seconds'=>60],
            'critical'=>['visible_seconds'=>300,'activity_seconds'=>300,'catalog_seconds'=>1800,'presence_seconds'=>60],
            default=>['visible_seconds'=>60,'activity_seconds'=>60,'catalog_seconds'=>600,'presence_seconds'=>30],
        };
    }
    public static function enforce($request,int $uid): ?int {
        $route=$request->route()?->uri();
        if(!$request->isMethod('GET')||!isset(self::READS[$route]))return null;
        $policy=self::current();
        if($policy['enforcement']==='observe')return null;
        $coordinated=$request->header('X-PQ-Read-Coordinator')==='1';
        // Coordinated foreground reads include manual refresh and live-board
        // preparation. Do not throttle those under the optional-read policy.
        if($coordinated&&$request->header('X-PQ-Background-Read')!=='1')return null;
        if(!$coordinated&&$policy['enforcement']==='opt_in')return null;
        $key='pq:optional-read:v1:'.$uid.':'.$route;
        try {
            if(RateLimiter::tooManyAttempts($key,self::READS[$route]))
                return max(1,RateLimiter::availableIn($key));
            RateLimiter::hit($key,60);
        }catch(\Throwable $e){/* Optional traffic optimization fails open. */}
        return null;
    }
}
