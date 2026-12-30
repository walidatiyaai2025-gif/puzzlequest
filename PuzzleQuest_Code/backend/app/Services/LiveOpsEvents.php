<?php
namespace App\Services;
use App\Support\Json;
use Illuminate\Support\Facades\DB;
use Illuminate\Support\Facades\Schema;
/** Seasonal/live-ops events from published Studio documents only.
 * Read-only scheduling contract: unpublished/draft events never surface,
 * rewards are never minted here (claims stay in their owning services). */
final class LiveOpsEvents {
    public function active(): array {
        if(!Schema::hasTable('studio_documents'))return ['events'=>[]];
        $now=now('UTC');
        $rows=DB::table('studio_documents')->where('kind','event')->where('state','published')->get();
        $events=[];
        foreach($rows as $row){
            $record=Json::read($row->published_payload??null); $doc=is_array($record)?($record['payload']??null):null;
            if(!is_array($doc))continue;
            $starts=$doc['starts_at']??null;$ends=$doc['ends_at']??null;
            if($starts&&$now->lt($starts))continue;
            if($ends&&$now->gt($ends))continue;
            $events[]=['id'=>$doc['id']??(string)$row->id,'title'=>$record['title']??($doc['title']??null),
                'starts_at'=>$starts,'ends_at'=>$ends,'world_id'=>$doc['world_id']??null,
                'reward_preview'=>$doc['reward_preview']??null];
        }
        return ['events'=>$events,'server_time_utc'=>$now->toIso8601String()];
    }
}
