<?php
namespace App\Services;
use Carbon\CarbonImmutable;

/**
 * Recipient-local wall-clock scheduling.
 *
 * All instants are stored/compared in UTC; only the *intent* ("09:00 in
 * the player's own timezone", "quiet 22:00-08:00 local") is wall-clock.
 * Never use a fixed UTC offset: DST transitions must shift the UTC
 * instant, not the local time the player experiences.
 */
final class LocalSchedule {
    /** Quiet hours are recipient-local, [22:00, 08:00). See push contract PN02. */
    public const QUIET_START_HOUR = 22;
    public const QUIET_END_HOUR = 8;

    public static function isValidZone(?string $zone): bool {
        return $zone !== null && $zone !== ''
            && in_array($zone, \DateTimeZone::listIdentifiers(), true);
    }

    /** Ambiguous fall-back time: first UTC occurrence. Gap: first valid local minute after the requested wall time. */
    public static function utc(string $wall,string $zone): CarbonImmutable {
        if(!self::isValidZone($zone))throw new \InvalidArgumentException('IANA timezone required');
        $tz=new \DateTimeZone($zone);$naive=\DateTimeImmutable::createFromFormat('!Y-m-d H:i',$wall,new \DateTimeZone('UTC'));if(!$naive||$naive->format('Y-m-d H:i')!==$wall)throw new \InvalidArgumentException('Local time must use YYYY-MM-DD HH:MM');
        $offsets=array_unique(array_column($tz->getTransitions($naive->getTimestamp()-172800,$naive->getTimestamp()+172800),'offset'));
        for($minute=0;$minute<=1440;$minute++){$local=$naive->modify('+'.$minute.' minutes');$matches=[];foreach($offsets as $offset){$candidate=CarbonImmutable::createFromTimestampUTC($local->getTimestamp()-$offset);if($candidate->setTimezone($zone)->format('Y-m-d H:i')===$local->format('Y-m-d H:i'))$matches[]=$candidate;}if($matches){usort($matches,fn($a,$b)=>$a->getTimestamp()<=>$b->getTimestamp());return $matches[0];}}
        throw new \InvalidArgumentException('Unresolvable local wall time');
    }

    /** Is this UTC instant inside quiet hours in the recipient's zone? */
    public static function isQuietAt(CarbonImmutable $instant, string $zone): bool {
        if(!self::isValidZone($zone))throw new \InvalidArgumentException('IANA timezone required');
        $hour = $instant->setTimezone($zone)->hour;
        return $hour >= self::QUIET_START_HOUR || $hour < self::QUIET_END_HOUR;
    }

    /**
     * Earliest instant >= $instant that is outside quiet hours in $zone.
     * Returns $instant unchanged when it is already allowed.
     */
    public static function nextAllowed(CarbonImmutable $instant, string $zone): CarbonImmutable {
        if(!self::isQuietAt($instant, $zone))return $instant;
        $local = $instant->setTimezone($zone);
        $date = $local->hour >= self::QUIET_START_HOUR
            ? $local->addDay()->format('Y-m-d')
            : $local->format('Y-m-d');
        return self::utc($date.' '.sprintf('%02d:00', self::QUIET_END_HOUR), $zone);
    }

    /**
     * UTC instant of a local wall time on a local date, optionally shifted
     * by a deterministic per-player jitter so a whole timezone does not
     * receive (and open) the same push in the same minute.
     */
    public static function wallTimeOn(string $localDate, string $hhmm, string $zone, int $jitterMinutes = 0): CarbonImmutable {
        if(!preg_match('/^\d{4}-\d{2}-\d{2}$/D', $localDate)
            || !preg_match('/^([01]\d|2[0-3]):[0-5]\d$/D', $hhmm)
            || $jitterMinutes < 0 || $jitterMinutes > 720)
            throw new \InvalidArgumentException('Local date/time must use YYYY-MM-DD and HH:MM');
        $naive = \DateTimeImmutable::createFromFormat('!Y-m-d H:i', $localDate.' '.$hhmm, new \DateTimeZone('UTC'));
        if(!$naive || $naive->format('Y-m-d') !== $localDate)
            throw new \InvalidArgumentException('Invalid local date/time');
        $wall = $naive->modify('+'.$jitterMinutes.' minutes')->format('Y-m-d H:i');
        return self::utc($wall, $zone);
    }

    /** Next occurrence (strictly after $instant) of a local HH:MM in $zone. */
    public static function nextWallTime(CarbonImmutable $instant, string $hhmm, string $zone, int $jitterMinutes = 0): CarbonImmutable {
        $localDate = $instant->setTimezone($zone)->format('Y-m-d');
        $candidate = self::wallTimeOn($localDate, $hhmm, $zone, $jitterMinutes);
        if($candidate->gt($instant))return $candidate;
        $tomorrow = $instant->setTimezone($zone)->addDay()->format('Y-m-d');
        return self::wallTimeOn($tomorrow, $hhmm, $zone, $jitterMinutes);
    }
}
