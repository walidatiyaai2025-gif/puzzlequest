<?php
namespace App\Services;
use App\Support\Json;

/**
 * UGC safety gate (Apple Guideline 1.2): objectionable-content filter for
 * user-chosen text (club names, display names) plus report intake rules.
 * Deliberately conservative: blocks slurs/profanity/contact-info patterns,
 * never silently rewrites. Moderation queue = user_reports table; repeat
 * reports auto-hide the reported club pending human review.
 */
final class UgcModeration {
    // Json::fail lives in App\Support.
    public const REASONS = ['harassment','hate','sexual','spam','cheating','impersonation','other'];
    private const BLOCKED = ['fuck','shit','bitch','nigger','faggot','porn','xxx',
        'كس','زبي','شرموط','قحبة','منيوك','خول'];
    public static function checkText(string $text): ?string {
        $norm = mb_strtolower(preg_replace('/[\s\-_.]+/u','',$text) ?? '');
        foreach (self::BLOCKED as $w) if (str_contains($norm,$w)) return 'ugc_blocked_content';
        if (preg_match('/(https?:|www\.|@\w+\.\w+|\+?\d[\d\s\-]{7,}\d)/iu',$text))
            return 'ugc_contact_info';
        return null;
    }
    public static function assertClean(string $text): void {
        if ($e = self::checkText($text)) Json::fail($e, 422);
    }
}
