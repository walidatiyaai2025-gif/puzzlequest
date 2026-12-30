import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'models.dart';

/// Account-specific pointers prevent one player from replacing another's
/// saved attempt. Legacy pointers may only be adopted after a server lookup.
class AttemptStorage {
  static const activePrefix='pq.active_attempt.';
  /// The creation key remains durable until both the offline snapshot and
  /// the attempt pointer are saved. Never orphan a successful server create.
  static Future<void> saveAttempt(SharedPreferences prefs,{required String pointerKey,
      required String id,required Map<String,dynamic> snapshot,String? creationKey})async{
    if(snapshot['offline']==true){
      if(!await prefs.setString('pq.attempt_snapshot.$id',jsonEncode(snapshot)))throw StateError('Unable to persist attempt snapshot');
    }
    if(!await prefs.setString(pointerKey,id))throw StateError('Unable to persist attempt pointer');
    if(creationKey!=null)await prefs.remove(creationKey);
  }
  static String ownerScope(Object? playerId) =>
      playerId==null?'device':Uri.encodeComponent('$playerId');
  static String scoped(String legacyKey,String scope) {
    final separator=legacyKey.lastIndexOf('.');
    return '${legacyKey.substring(0,separator+1)}owner:$scope.${legacyKey.substring(separator+1)}';
  }
  static bool visibleActiveKey(String key,String scope) {
    if(!key.startsWith(activePrefix))return false;
    final suffix=key.substring(activePrefix.length);
    return !suffix.startsWith('owner:')||suffix.startsWith('owner:$scope.');
  }
}

/// What reconciliation with the server says to do with a local journal.
///
/// The journal is a *placement* log only. It can resume play and replay
/// placements with their original event IDs; it can never mint, claim or
/// re-claim a reward. Coins/hints/stars/unlocks remain server-authoritative
/// and are granted exactly once by the server when it confirms completion,
/// however many times this journal is replayed.
enum OfflineReconcileAction {
  /// No server state yet (still offline / guest practice): resume locally.
  resumeLocal,

  /// Server attempt is playing/paused and unacknowledged events remain:
  /// replay [OfflineReconciliation.pendingEvents] with the same event IDs
  /// and [OfflineReconciliation.operationKey] as the idempotency key.
  replayPending,

  /// Server already completed the attempt: discard the journal. Any reward
  /// was already decided by the server; claiming again would duplicate it.
  discardServerCompleted,

  /// Server state is terminal-but-not-completed (timed out / expired /
  /// unknown): keep the journal untouched for review, replay nothing and
  /// claim nothing.
  keepForReview,
}

/// Reward truth as far as the client may state it. There is deliberately
/// no path from local completion to [serverConfirmed].
enum OfflineRewardState {
  /// Puzzle not finished, or finished only locally with no server ticket.
  notEarned,

  /// Locally complete; waiting for the server to confirm and grant once.
  pendingServerConfirmation,

  /// The server itself reported the attempt completed.
  serverConfirmed,
}

/// Result of reconciling a journal against server state. Pure data:
/// applying it ([PlacementJournal.applyReconciliation]) is idempotent —
/// reconciling twice yields the same pending event IDs and no new
/// operation, so a crash/retry between replay and acknowledgement cannot
/// duplicate placements or rewards.
class OfflineReconciliation {
  const OfflineReconciliation({
    required this.action,
    required this.placedIds,
    required this.pendingEvents,
    required this.acknowledgedPieceIds,
    required this.duplicatePieceIds,
    required this.rewardState,
    required this.operationKey,
  });
  final OfflineReconcileAction action;

  /// Pieces to show as placed on resume: server-placed union still-valid
  /// pending placements. Stale local placements the server rejected (not
  /// in its set and with no pending event) are dropped, never resurrected.
  final Set<String> placedIds;

  /// Deduped (by event_id, then piece_id; first wins) unacknowledged
  /// events to replay, in original order, with original event IDs.
  final List<Map<String,dynamic>> pendingEvents;

  /// Pending pieces the server already has: acknowledge locally, do not
  /// resend as new work.
  final Set<String> acknowledgedPieceIds;

  /// Piece IDs that appeared more than once in the stored journal.
  final Set<String> duplicatePieceIds;
  final OfflineRewardState rewardState;

  /// Deterministic idempotency key for [pendingEvents]: the same batch
  /// always produces the same key, so retries reuse one server operation.
  /// Empty when there is nothing to replay.
  final String operationKey;

  /// The client never claims a reward from a journal. Always false; the
  /// field exists so call sites and contracts state it explicitly.
  bool get mayClaimRewardLocally => false;
}

/// Snapshot for resuming an interrupted (offline or killed) attempt.
class OfflineResumeState {
  const OfflineResumeState({
    required this.placedCount,
    required this.pendingCount,
    required this.elapsedMs,
    required this.isLocallyComplete,
    required this.rewardState,
  });
  final int placedCount;
  final int pendingCount;
  final int elapsedMs;

  /// Every piece is placed locally. This is a presentation fact only:
  /// [rewardState] stays pending until the server confirms completion.
  final bool isLocallyComplete;
  final OfflineRewardState rewardState;

  bool get canResume => !isLocallyComplete;
  bool get mayClaimRewardLocally => false;
}

/// Append-only local placement journal; never claims rewards locally.
class PlacementJournal {
  PlacementJournal(this.attemptId, {this.offlineTicket=false});
  final String attemptId;
  final bool offlineTicket;
  final List<Map<String,dynamic>> events = [];
  final Set<String> placed = {};
  static const _uuid = Uuid();
  int elapsedMs = 0;
  bool serverConfirmed = false;
  Future<void> _writes=Future<void>.value();

  /// Storage schema version written by [persist]. Version 1 journals
  /// (no `v` field) restore identically.
  static const int schemaVersion = 2;

  /// Events are persisted before submission; an uncertain request may be
  /// retried using the same IDs, never a second wallet/placement operation.
  Future<void> markAcknowledged() async {
    for(final event in events)placed.add('${event['piece_id']}');
    events.clear();
    await persist();
  }
  Future<void> acknowledgePieces(Set<String> pieceIds) async {
    placed.addAll(pieceIds);
    events.removeWhere((event)=>pieceIds.contains('${event['piece_id']}'));
    await persist();
  }
  Future<void> add(PuzzlePieceSpec p) async {
    if (serverConfirmed||!placed.add(p.id)) return;
    if(events.any((event)=>'${event['piece_id']}'==p.id))return;
    final event={'event_id':_uuid.v4(),'piece_id':p.id,'anchor':p.anchor};
    events.add(event);
    try{await persist();}catch(_){
      // A failed durable reservation must not remove the piece from the tray.
      events.remove(event);
      placed.remove(p.id);
      rethrow;
    }
  }

  /// Elapsed play time only ever moves forward, so a clock change or a
  /// stale restore cannot rewind a resumed attempt's timer.
  void recordElapsedMs(int value) {
    if(value>elapsedMs)elapsedMs=value;
  }

  /// Deduped copy of the next replay batch (original IDs, original
  /// order). Safe to call repeatedly: it mutates nothing.
  List<Map<String,dynamic>> pendingBatch({int limit=100}) {
    final seenEvents=<String>{},seenPieces=<String>{};
    final batch=<Map<String,dynamic>>[];
    for(final event in events){
      if(batch.length>=limit)break;
      final eventId='${event['event_id']}',pieceId='${event['piece_id']}';
      if(eventId.isEmpty||pieceId.isEmpty)continue;
      if(!seenEvents.add(eventId)||!seenPieces.add(pieceId))continue;
      batch.add(Map<String,dynamic>.of(event));
    }
    return batch;
  }

  /// Deterministic idempotency key for a replay batch. Same attempt +
  /// same event IDs => same key across crashes and retries, so the server
  /// sees one operation and grants any completion reward once.
  String replayOperationKey(List<Map<String,dynamic>> batch) {
    if(batch.isEmpty)return '';
    final ids=batch.map((event)=>'${event['event_id']}').join(',');
    return 'pq-events:$attemptId:$ids';
  }

  /// Reconcile against server truth without mutating the journal.
  ///
  /// [serverState] is the attempt `state` (`playing`/`paused`/`completed`/
  /// `timed_out`/…), or null when offline/unknown-yet. [serverPlacedIds]
  /// is the server's authoritative placed set. [validPieceIds], when
  /// given, drops events/placements for pieces the level does not contain.
  OfflineReconciliation reconcile({
    String? serverState,
    Set<String> serverPlacedIds=const {},
    Set<String>? validPieceIds,
    int? totalPieces,
  }) {
    bool valid(String id)=>validPieceIds==null||validPieceIds.contains(id);
    final seenEvents=<String>{},seenPieces=<String>{};
    final duplicates=<String>{},acknowledged=<String>{};
    final pending=<Map<String,dynamic>>[];
    for(final event in events){
      final eventId='${event['event_id']}',pieceId='${event['piece_id']}';
      if(eventId.isEmpty||pieceId.isEmpty||!valid(pieceId))continue;
      if(!seenEvents.add(eventId)||!seenPieces.add(pieceId)){
        duplicates.add(pieceId);
        continue;
      }
      if(serverPlacedIds.contains(pieceId)){
        acknowledged.add(pieceId);
      }else{
        pending.add(Map<String,dynamic>.of(event));
      }
    }
    final locallyComplete=totalPieces!=null&&totalPieces>0&&
        placed.where(valid).length>=totalPieces;
    if(serverState=='completed'){
      return OfflineReconciliation(
        action:OfflineReconcileAction.discardServerCompleted,
        placedIds:{...serverPlacedIds.where(valid)},
        pendingEvents:const [],
        acknowledgedPieceIds:acknowledged,
        duplicatePieceIds:duplicates,
        rewardState:OfflineRewardState.serverConfirmed,
        operationKey:'',
      );
    }
    if(serverState!=null&&serverState!='playing'&&serverState!='paused'){
      // Timed out / expired / unknown terminal state: preserve evidence,
      // replay nothing, claim nothing.
      return OfflineReconciliation(
        action:OfflineReconcileAction.keepForReview,
        placedIds:{...serverPlacedIds.where(valid),
          for(final event in pending)'${event['piece_id']}'},
        pendingEvents:const [],
        acknowledgedPieceIds:acknowledged,
        duplicatePieceIds:duplicates,
        rewardState:OfflineRewardState.notEarned,
        operationKey:'',
      );
    }
    final placedIds=<String>{
      ...serverPlacedIds.where(valid),
      for(final event in pending)'${event['piece_id']}',
      // Offline/guest resume has no server set to defer to: keep local
      // placements. Once a server set exists, stale local-only placements
      // (no pending event) are dropped above by omission.
      if(serverState==null)...placed.where(valid),
    };
    return OfflineReconciliation(
      action:serverState==null
          ?OfflineReconcileAction.resumeLocal
          :pending.isEmpty
              ?OfflineReconcileAction.resumeLocal
              :OfflineReconcileAction.replayPending,
      placedIds:placedIds,
      pendingEvents:pending,
      acknowledgedPieceIds:acknowledged,
      duplicatePieceIds:duplicates,
      // Local completion (ticket or not) is only ever *pending*: the
      // server grants the reward once when it confirms completion.
      rewardState:locallyComplete
          ?OfflineRewardState.pendingServerConfirmation
          :OfflineRewardState.notEarned,
      operationKey:replayOperationKey(pending),
    );
  }

  /// Apply a [reconcile] result and persist. Idempotent: applying the
  /// same result twice, or re-reconciling afterwards, keeps the same
  /// pending event IDs and never creates a new operation or reward.
  Future<OfflineReconciliation> applyReconciliation(
      OfflineReconciliation result) async {
    switch(result.action){
      case OfflineReconcileAction.discardServerCompleted:
        await discardAfterServerConfirmation();
      case OfflineReconcileAction.keepForReview:
        // Preserve the stored journal exactly as found.
        break;
      case OfflineReconcileAction.resumeLocal:
      case OfflineReconcileAction.replayPending:
        placed..clear()..addAll(result.placedIds);
        events..clear()..addAll(
            result.pendingEvents.map((e)=>Map<String,dynamic>.of(e)));
        await persist();
    }
    return result;
  }

  /// Resume snapshot after an offline session or process kill.
  OfflineResumeState resumeState({required int totalPieces}) {
    final complete=totalPieces>0&&placed.length>=totalPieces;
    return OfflineResumeState(
      placedCount:placed.length,
      pendingCount:pendingBatch(limit:1<<30).length,
      elapsedMs:elapsedMs<0?0:elapsedMs,
      isLocallyComplete:complete,
      rewardState:serverConfirmed
          ?OfflineRewardState.serverConfirmed
          :complete
              ?OfflineRewardState.pendingServerConfirmation
              :OfflineRewardState.notEarned,
    );
  }

  Future<void> persist() async {
    if(serverConfirmed)return;
    final snapshot=jsonEncode({
      'v':schemaVersion,
      'attempt_id':attemptId,'offline_ticket':offlineTicket,
      'events':events,'placed':placed.toList(),
      'elapsed_ms':elapsedMs<0?0:elapsedMs,
    });
    final next=_writes.catchError((Object _){}).then((_)async{
      final prefs=await SharedPreferences.getInstance();
      if(!await prefs.setString('pq.attempt.$attemptId',snapshot))throw StateError('Unable to persist placement journal');
    });
    _writes=next;
    await next;
  }
  static Future<PlacementJournal> restore(String attemptId) async {
    final prefs=await SharedPreferences.getInstance();
    final json=prefs.getString('pq.attempt.$attemptId');
    if (json==null) return PlacementJournal(attemptId);
    final Map<String,dynamic> data;
    try{
      data=obj(jsonDecode(json));
    }catch(_){
      // Corrupt storage must not crash resume or fabricate placements.
      // Quarantine the raw bytes for support, start from a clean journal,
      // and let server state (never this blob) decide placed/rewards.
      await prefs.setString('pq.attempt_corrupt.$attemptId',json);
      await prefs.remove('pq.attempt.$attemptId');
      return PlacementJournal(attemptId);
    }
    final journal=PlacementJournal(attemptId, offlineTicket:data['offline_ticket']==true);
    // Dedupe on restore (first event wins): a journal written by a crash
    // mid-append can contain repeats, and replaying them must not create
    // a second placement/reward operation.
    final seenEvents=<String>{},seenPieces=<String>{};
    for(final raw in arr(data['events'])){
      final event=obj(raw);
      final eventId='${event['event_id']}',pieceId='${event['piece_id']}';
      if(eventId.isEmpty||pieceId.isEmpty)continue;
      if(!seenEvents.add(eventId)||!seenPieces.add(pieceId))continue;
      journal.events.add(event);
      journal.placed.add(pieceId);
    }
    journal.placed.addAll(arr(data['placed']).map((x)=>'$x')
        .where((id)=>id.isNotEmpty));
    final elapsed=number(data['elapsed_ms']);
    journal.elapsedMs=elapsed<0?0:elapsed;
    return journal;
  }
  Future<void> discardAfterServerConfirmation() async {
    serverConfirmed=true;
    await _writes.catchError((Object _){});
    await (await SharedPreferences.getInstance()).remove('pq.attempt.$attemptId');
  }
}
