<?php
namespace App\Services;
use App\Support\Json;
use Carbon\CarbonImmutable;
use Illuminate\Support\Facades\DB;

/**
 * Unified player streak: one covered local day per calendar day, with
 * freeze protection and a calendar payload.
 *
 * Server-authoritative throughout:
 *  - The day boundary is the player's STORED IANA timezone
 *    (`player_streaks.timezone`, seeded once from `users.timezone`).
 *    The client never sends a date, a streak count or a freeze balance;
 *    "today" is always server time converted into the stored timezone.
 *    Timezone changes are explicit, validated, and rate-limited so the
 *    date line cannot be hopped to farm extra days.
 *  - Recording a day is idempotent: unique (user_id, local_date).
 *  - Freeze use/grants are idempotent by client operation id: unique
 *    (user_id, operation_id). A retry returns `duplicate: true` and
 *    never consumes or grants twice.
 *  - A freeze covers exactly one missed local date: yesterday, when the
 *    day before it was covered (so it bridges a one-day gap, including
 *    after today's activity already reset the visible streak). It
 *    cannot resurrect a streak broken by two or more missed days.
 *  - One freeze is earned each time the streak reaches a multiple of
 *    FREEZE_EVERY_DAYS, capped at FREEZE_CAP. Grants (shop/rewards)
 *    go through grantFreezes() with their own operation id.
 *
 * This streak is deliberately separate from the UTC wheel and
 * daily-challenge streaks and from the 7-day reward calendar: merging
 * them would silently reprice those economies. Callers wire activity
 * in (e.g. Game::finish) via recordActivity(); nothing here grants
 * coins/hints.
 */
final class PlayerStreak {
    public const FREEZE_CAP = 3;
    public const FREEZE_EVERY_DAYS = 7;
    public const TIMEZONE_CHANGE_COOLDOWN_DAYS = 30;

    public static function validTimezone(?string $zone): bool {
        return $zone !== null && $zone !== ''
            && in_array($zone, \DateTimeZone::listIdentifiers(), true);
    }

    /** Local calendar date of a server instant in a stored timezone. Pure. */
    public static function localDateFor(CarbonImmutable $instant, string $zone): string {
        return $instant->setTimezone($zone)->toDateString();
    }

    /** Length of the consecutive covered run ending on $endDate. Pure. */
    public static function contiguousEnding(array $dates, string $endDate): int {
        $set = array_flip($dates);
        $run = 0;
        $cursor = CarbonImmutable::parse($endDate, 'UTC');
        while (isset($set[$cursor->toDateString()])) {
            $run++;
            $cursor = $cursor->subDay();
        }
        return $run;
    }

    /** Longest consecutive covered run in a date list. Pure. */
    public static function longestRun(array $dates): int {
        $dates = array_values(array_unique($dates));
        sort($dates);
        $best = 0; $run = 0; $previous = null;
        foreach ($dates as $date) {
            $run = ($previous !== null
                && CarbonImmutable::parse($previous, 'UTC')->addDay()->toDateString() === $date)
                ? $run + 1 : 1;
            $best = max($best, $run);
            $previous = $date;
        }
        return $best;
    }

    /** Current streak payload including the current local month calendar. */
    public function state(int $uid): array {
        return DB::transaction(fn() => $this->payload($uid, $this->ensureRow($uid)), 3);
    }

    /**
     * Record today's activity (server date in the stored timezone).
     * Safe to call on every completion: same-day retries are duplicates
     * and never re-earn a milestone freeze.
     */
    public function recordActivity(int $uid, string $source = 'play'): array {
        $source = preg_match('/^[a-z0-9_]{1,40}$/D', $source) ? $source : 'play';
        return DB::transaction(function () use ($uid, $source) {
            $row = $this->ensureRow($uid);
            $today = self::localDateFor(now('UTC')->toImmutable(), $row->timezone);
            $existing = DB::table('player_streak_days')
                ->where('user_id', $uid)->where('local_date', $today)->first();
            if ($existing && $existing->state === 'active')
                return $this->payload($uid, $row) + ['recorded' => false, 'duplicate' => true,
                    'freeze_earned' => false];
            if ($existing) { // frozen earlier (e.g. timezone shift/merge): play upgrades it, no refund
                DB::table('player_streak_days')->where('id', $existing->id)
                    ->update(['state' => 'active', 'source' => $source, 'updated_at' => now()]);
            } else {
                DB::table('player_streak_days')->insert([
                    'user_id' => $uid, 'local_date' => $today, 'state' => 'active',
                    'source' => $source, 'created_at' => now(), 'updated_at' => now()]);
            }
            $dates = $this->coveredDates($uid);
            $streak = self::contiguousEnding($dates, $today);
            $freezeEarned = $streak % self::FREEZE_EVERY_DAYS === 0
                && (int) $row->freeze_balance < self::FREEZE_CAP;
            DB::table('player_streaks')->where('user_id', $uid)->update([
                'current_streak' => $streak,
                'longest_streak' => max((int) $row->longest_streak, $streak),
                'last_active_date' => max($today, $row->last_active_date ? substr((string) $row->last_active_date, 0, 10) : $today),
                'freeze_balance' => (int) $row->freeze_balance + ($freezeEarned ? 1 : 0),
                'updated_at' => now()]);
            return $this->payload($uid, $this->row($uid)) + ['recorded' => true,
                'duplicate' => false, 'freeze_earned' => $freezeEarned];
        }, 3);
    }

    /**
     * Spend one freeze on yesterday's missed day. Idempotent by
     * $operationId; also a no-op duplicate when yesterday is already
     * frozen under a different operation id.
     */
    public function applyFreeze(int $uid, string $operationId): array {
        $this->validateOperationId($operationId);
        return DB::transaction(function () use ($uid, $operationId) {
            $row = $this->ensureRow($uid);
            if ($replay = $this->replay($uid, $operationId, 'freeze'))
                return $this->payload($uid, $row) + ['duplicate' => true,
                    'frozen_date' => $replay->local_date];
            $today = self::localDateFor(now('UTC')->toImmutable(), $row->timezone);
            $yesterday = CarbonImmutable::parse($today, 'UTC')->subDay()->toDateString();
            $dayBefore = CarbonImmutable::parse($today, 'UTC')->subDays(2)->toDateString();
            $days = DB::table('player_streak_days')->where('user_id', $uid)
                ->whereIn('local_date', [$yesterday, $dayBefore])
                ->pluck('state', 'local_date');
            if (($days[$yesterday] ?? null) === 'frozen') {
                $this->recordOperation($uid, $operationId, 'freeze', $yesterday, 0,
                    (int) $row->freeze_balance);
                return $this->payload($uid, $row) + ['duplicate' => true,
                    'frozen_date' => $yesterday];
            }
            if (isset($days[$yesterday]))
                Json::fail('streak_freeze_not_needed', 409);
            if (!isset($days[$dayBefore]))
                Json::fail('streak_freeze_not_eligible', 409);
            if ((int) $row->freeze_balance < 1)
                Json::fail('streak_freeze_unavailable', 409);
            $balance = (int) $row->freeze_balance - 1;
            DB::table('player_streak_days')->insert([
                'user_id' => $uid, 'local_date' => $yesterday, 'state' => 'frozen',
                'source' => 'freeze', 'created_at' => now(), 'updated_at' => now()]);
            $dates = $this->coveredDates($uid);
            // If today is already active the bridge restores the full run;
            // otherwise the run ending yesterday is preserved for today.
            $end = in_array($today, $dates, true) ? $today : $yesterday;
            $streak = self::contiguousEnding($dates, $end);
            $freezeEarned = $streak % self::FREEZE_EVERY_DAYS === 0
                && $balance < self::FREEZE_CAP;
            if ($freezeEarned) $balance++;
            DB::table('player_streaks')->where('user_id', $uid)->update([
                'current_streak' => $streak,
                'longest_streak' => max((int) $row->longest_streak, $streak),
                'last_active_date' => max($end, $row->last_active_date ? substr((string) $row->last_active_date, 0, 10) : $end),
                'freeze_balance' => $balance, 'updated_at' => now()]);
            $this->recordOperation($uid, $operationId, 'freeze', $yesterday, $freezeEarned ? 0 : -1, $balance);
            return $this->payload($uid, $this->row($uid)) + ['duplicate' => false,
                'frozen_date' => $yesterday, 'freeze_earned' => $freezeEarned];
        }, 3);
    }

    /** Grant freezes (shop/reward wiring). Idempotent by operation id, capped. */
    public function grantFreezes(int $uid, int $count, string $operationId): array {
        $this->validateOperationId($operationId);
        if ($count < 1 || $count > self::FREEZE_CAP)
            Json::fail('streak_freeze_grant_invalid', 422);
        return DB::transaction(function () use ($uid, $count, $operationId) {
            $row = $this->ensureRow($uid);
            if ($this->replay($uid, $operationId, 'freeze_grant'))
                return $this->payload($uid, $row) + ['duplicate' => true, 'granted' => 0];
            $balance = min(self::FREEZE_CAP, (int) $row->freeze_balance + $count);
            $granted = $balance - (int) $row->freeze_balance;
            DB::table('player_streaks')->where('user_id', $uid)
                ->update(['freeze_balance' => $balance, 'updated_at' => now()]);
            $this->recordOperation($uid, $operationId, 'freeze_grant', null, $granted, $balance);
            return $this->payload($uid, $this->row($uid)) + ['duplicate' => false,
                'granted' => $granted];
        }, 3);
    }

    /**
     * Explicit timezone set. First set is free; later changes wait out
     * the cooldown. Also syncs users.timezone (callers reschedule push).
     */
    public function setTimezone(int $uid, string $zone): array {
        if (!self::validTimezone($zone)) Json::fail('streak_timezone_invalid', 422);
        return DB::transaction(function () use ($uid, $zone) {
            $row = $this->ensureRow($uid);
            if ($row->timezone === $zone && $row->timezone_set_at !== null)
                return $this->payload($uid, $row) + ['duplicate' => true];
            if ($row->timezone_set_at !== null) {
                $retryAt = CarbonImmutable::parse($row->timezone_set_at, 'UTC')
                    ->addDays(self::TIMEZONE_CHANGE_COOLDOWN_DAYS);
                if (now('UTC')->lt($retryAt))
                    Json::fail('streak_timezone_change_too_soon', 409,
                        ['retry_after' => $retryAt->toIso8601String()]);
            }
            DB::table('player_streaks')->where('user_id', $uid)->update([
                'timezone' => $zone, 'timezone_set_at' => now(), 'updated_at' => now()]);
            DB::table('users')->where('id', $uid)
                ->update(['timezone' => $zone, 'updated_at' => now()]);
            return $this->payload($uid, $this->row($uid)) + ['duplicate' => false];
        }, 3);
    }

    /** Calendar for one local month (`YYYY-MM`, default current), ±12 months. */
    public function calendar(int $uid, ?string $month = null): array {
        return DB::transaction(function () use ($uid, $month) {
            $row = $this->ensureRow($uid);
            $today = self::localDateFor(now('UTC')->toImmutable(), $row->timezone);
            $month ??= substr($today, 0, 7);
            if (!preg_match('/^\d{4}-(0[1-9]|1[0-2])$/D', $month))
                Json::fail('streak_calendar_month_invalid', 422);
            $first = CarbonImmutable::createFromFormat('!Y-m-d', $month.'-01', 'UTC');
            $currentFirst = CarbonImmutable::createFromFormat('!Y-m-d', substr($today, 0, 7).'-01', 'UTC');
            if ($first->lt($currentFirst->subMonths(12)) || $first->gt($currentFirst->addMonths(12)))
                Json::fail('streak_calendar_month_out_of_range', 422);
            return $this->calendarPayload($uid, $row, $today, $first);
        }, 3);
    }

    /**
     * Guest → registered merge: union of covered days (active beats
     * frozen; a day frozen on both sides refunds one freeze), balances
     * summed under the cap, target timezone kept. Idempotent: a repeat
     * call finds no guest rows and changes nothing. Safe to call inside
     * Identity::merge()'s transaction (nested savepoint).
     */
    public function mergeGuest(int $guestId, int $targetId): array {
        if ($guestId === $targetId) Json::fail('invalid_merge');
        return DB::transaction(function () use ($guestId, $targetId) {
            $users = DB::table('users')->whereIn('id', [$guestId, $targetId])
                ->orderBy('id')->lockForUpdate()->pluck('id');
            if ($users->count() !== 2) Json::fail('streak_user_not_found', 404);
            $guest = DB::table('player_streaks')->where('user_id', $guestId)
                ->lockForUpdate()->first();
            $target = $this->ensureRow($targetId);
            if (!$guest)
                return $this->payload($targetId, $target) + ['merged_days' => 0, 'duplicate' => true];
            $refund = 0; $merged = 0;
            $targetDays = DB::table('player_streak_days')->where('user_id', $targetId)
                ->pluck('state', 'local_date');
            foreach (DB::table('player_streak_days')->where('user_id', $guestId)
                         ->orderBy('local_date')->get() as $day) {
                $existing = $targetDays[$day->local_date] ?? null;
                if ($existing === null) {
                    DB::table('player_streak_days')->insert([
                        'user_id' => $targetId, 'local_date' => $day->local_date,
                        'state' => $day->state, 'source' => $day->source,
                        'created_at' => $day->created_at, 'updated_at' => now()]);
                    $merged++;
                } elseif ($existing === 'frozen' && $day->state === 'active') {
                    DB::table('player_streak_days')->where('user_id', $targetId)
                        ->where('local_date', $day->local_date)
                        ->update(['state' => 'active', 'source' => $day->source,
                            'updated_at' => now()]);
                    $refund++;
                } elseif ($existing === 'frozen' && $day->state === 'frozen') {
                    $refund++; // both sides paid a freeze for the same day
                }
            }
            foreach (DB::table('player_streak_operations')->where('user_id', $guestId)->get() as $op)
                DB::table('player_streak_operations')->insertOrIgnore([
                    'user_id' => $targetId, 'operation_id' => $op->operation_id,
                    'kind' => $op->kind, 'local_date' => $op->local_date,
                    'freeze_delta' => $op->freeze_delta,
                    'freeze_balance_after' => $op->freeze_balance_after,
                    'created_at' => $op->created_at]);
            $dates = $this->coveredDates($targetId);
            $last = $dates ? max($dates) : null;
            DB::table('player_streaks')->where('user_id', $targetId)->update([
                'current_streak' => $last ? self::contiguousEnding($dates, $last) : 0,
                'longest_streak' => max((int) $target->longest_streak,
                    (int) $guest->longest_streak, self::longestRun($dates)),
                'last_active_date' => $last,
                'freeze_balance' => min(self::FREEZE_CAP,
                    (int) $target->freeze_balance + (int) $guest->freeze_balance + $refund),
                'updated_at' => now()]);
            DB::table('player_streak_operations')->where('user_id', $guestId)->delete();
            DB::table('player_streak_days')->where('user_id', $guestId)->delete();
            DB::table('player_streaks')->where('user_id', $guestId)->delete();
            return $this->payload($targetId, $this->row($targetId))
                + ['merged_days' => $merged, 'duplicate' => false];
        }, 3);
    }

    // ---- internals -------------------------------------------------------

    private function validateOperationId(string $operationId): void {
        if (!preg_match('/^[A-Za-z0-9][A-Za-z0-9._:-]{0,127}$/D', $operationId))
            Json::fail('streak_operation_id_invalid', 422);
    }

    private function replay(int $uid, string $operationId, string $kind): ?object {
        $op = DB::table('player_streak_operations')->where('user_id', $uid)
            ->where('operation_id', $operationId)->lockForUpdate()->first();
        if ($op && $op->kind !== $kind) Json::fail('streak_operation_conflict', 409);
        return $op;
    }

    private function recordOperation(int $uid, string $operationId, string $kind,
                                     ?string $localDate, int $delta, int $balanceAfter): void {
        DB::table('player_streak_operations')->insert([
            'user_id' => $uid, 'operation_id' => $operationId, 'kind' => $kind,
            'local_date' => $localDate, 'freeze_delta' => $delta,
            'freeze_balance_after' => $balanceAfter, 'created_at' => now()]);
    }

    private function row(int $uid): object {
        return DB::table('player_streaks')->where('user_id', $uid)->first();
    }

    /** Lock the user row (serializes streak writes), then the streak row. */
    private function ensureRow(int $uid): object {
        $user = DB::table('users')->where('id', $uid)->lockForUpdate()->first();
        if (!$user) Json::fail('streak_user_not_found', 404);
        DB::table('player_streaks')->insertOrIgnore([
            'user_id' => $uid,
            'timezone' => self::validTimezone($user->timezone) ? $user->timezone : 'UTC',
            'created_at' => now(), 'updated_at' => now()]);
        return DB::table('player_streaks')->where('user_id', $uid)->lockForUpdate()->first();
    }

    /** @return string[] covered local dates, ascending */
    private function coveredDates(int $uid): array {
        return DB::table('player_streak_days')->where('user_id', $uid)
            ->orderBy('local_date')->pluck('local_date')
            ->map(fn($d) => substr((string) $d, 0, 10))->all();
    }

    private function payload(int $uid, object $row): array {
        $nowUtc = now('UTC')->toImmutable();
        $today = self::localDateFor($nowUtc, $row->timezone);
        $yesterday = CarbonImmutable::parse($today, 'UTC')->subDay()->toDateString();
        $dayBefore = CarbonImmutable::parse($today, 'UTC')->subDays(2)->toDateString();
        $last = $row->last_active_date ? substr((string) $row->last_active_date, 0, 10) : null;
        $todayState = DB::table('player_streak_days')->where('user_id', $uid)
            ->where('local_date', $today)->value('state') ?? 'pending';
        // Stored current_streak is the run ending at last_active_date; it
        // is only alive while that date is today or yesterday.
        $alive = $last !== null && $last >= $yesterday;
        $current = $alive ? (int) $row->current_streak : 0;
        $freezeEligible = !DB::table('player_streak_days')->where('user_id', $uid)
                ->where('local_date', $yesterday)->exists()
            && DB::table('player_streak_days')->where('user_id', $uid)
                ->where('local_date', $dayBefore)->exists();
        $nextMilestone = (intdiv(max($current, 0), self::FREEZE_EVERY_DAYS) + 1)
            * self::FREEZE_EVERY_DAYS;
        return [
            'enabled' => true,
            'timezone' => $row->timezone,
            'timezone_confirmed' => $row->timezone_set_at !== null,
            'local_date' => $today,
            'server_now_utc' => $nowUtc->toIso8601String(),
            'next_reset_at' => CarbonImmutable::parse($today, $row->timezone)
                ->addDay()->setTimezone('UTC')->toIso8601String(),
            'current_streak' => $current,
            'longest_streak' => (int) $row->longest_streak,
            'last_active_date' => $last,
            'today_state' => $todayState, // active | frozen | pending
            'at_risk' => $todayState === 'pending' && $last === $yesterday,
            'freeze_balance' => (int) $row->freeze_balance,
            'freeze_cap' => self::FREEZE_CAP,
            'freeze_available' => $freezeEligible && (int) $row->freeze_balance > 0,
            'freeze_for_date' => $freezeEligible ? $yesterday : null,
            'next_milestone_days' => $nextMilestone,
            'days_to_next_milestone' => $nextMilestone - $current,
            'calendar' => $this->calendarPayload($uid, $row, $today,
                CarbonImmutable::createFromFormat('!Y-m-d', substr($today, 0, 7).'-01', 'UTC')),
        ];
    }

    private function calendarPayload(int $uid, object $row, string $today,
                                     CarbonImmutable $first): array {
        $daysInMonth = (int) $first->daysInMonth;
        $states = DB::table('player_streak_days')->where('user_id', $uid)
            ->whereBetween('local_date', [$first->toDateString(),
                $first->addDays($daysInMonth - 1)->toDateString()])
            ->pluck('state', 'local_date');
        $firstCovered = DB::table('player_streak_days')->where('user_id', $uid)
            ->min('local_date');
        $days = [];
        for ($i = 0; $i < $daysInMonth; $i++) {
            $date = $first->addDays($i);
            $key = $date->toDateString();
            $state = $states[$key] ?? match (true) {
                $key > $today => 'future',
                $key === $today => 'today_pending',
                $firstCovered !== null && $key >= substr((string) $firstCovered, 0, 10) => 'missed',
                default => 'empty',
            };
            $days[] = ['date' => $key, 'weekday' => (int) $date->isoWeekday(),
                'state' => $state, 'is_today' => $key === $today];
        }
        return ['month' => $first->format('Y-m'), 'timezone' => $row->timezone,
            'today' => $today, 'days' => $days];
    }
}
