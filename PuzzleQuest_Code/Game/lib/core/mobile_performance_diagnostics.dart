import 'dart:math' as math;

/// Hard performance/resource budget for the largest supported puzzle.
///
/// Mirrored server-side by `PerformancePolicy::budget()` and pinned by
/// `tools/contracts/test_pq_perf_ads_contract.py`. These are ceilings, not
/// targets: content or code that needs more must shrink, not raise them
/// silently. Nothing here gates gameplay behind payment or ads.
class PuzzlePerformanceBudget {
  const PuzzlePerformanceBudget._();

  /// Geometry contract shared with backend `Content::validate`.
  static const supportedPieceCounts=<int>[16,36,64,100];
  static const maxPieceCount=100;
  static const masterEdgePx=960;

  /// 60 Hz frame budget and the severe-jank line (two missed frames).
  static const frameBudgetMicros=16667;
  static const severeJankMicros=2*frameBudgetMicros;

  /// Per-asset download ceiling. Matches `ContentStore._maxAssetBytes`;
  /// a single asset may never exceed it, however the catalog describes it.
  static const maxAssetBytes=20*1024*1024;

  /// Whole encoded pack for one level (master + pieces + masks + manifest).
  /// A 960x960 master and its 100 piece partitions are the same pixels, so
  /// a healthy pack is a few MiB; 12 MiB leaves generous headroom while
  /// stopping a pathological pack from eating a player's data plan.
  static const maxLevelPackBytes=12*1024*1024;

  /// Total on-disk content cache ceiling across all downloaded levels.
  /// Eviction policy lives with the cache owner; this is the bound it
  /// must stay under.
  static const maxContentCacheBytes=256*1024*1024;

  /// Downloads are sequential by design (shared hosting + mobile data):
  /// one asset in flight, never a parallel fan-out per piece.
  static const maxConcurrentDownloads=1;

  /// Decoded RGBA ceiling for master + all pieces of the largest puzzle.
  static const maxDecodedPuzzleBytes=16*1024*1024;

  static bool isSupportedPieceCount(int pieceCount)=>
      supportedPieceCounts.contains(pieceCount);

  /// Downloadable assets for a level: master + one PNG and one mask SVG
  /// per piece. At 100 pieces that is 201 assets, fetched sequentially.
  static int assetCountFor(int pieceCount)=>2*pieceCount+1;

  /// Estimated decoded RGBA bytes: the 960x960 master plus each piece
  /// bitmap, allowing a third of a cell extra per edge for jigsaw tabs.
  /// 100 pieces: 3,686,400 + 100 * 128 * 128 * 4 = 10,240,000 bytes.
  static int decodedBytesEstimate(int pieceCount){
    if(!isSupportedPieceCount(pieceCount))return maxDecodedPuzzleBytes+1;
    final grid=math.sqrt(pieceCount).round();
    final cell=masterEdgePx~/grid;
    final pieceEdge=(cell*4+2)~/3;
    return masterEdgePx*masterEdgePx*4+pieceCount*pieceEdge*pieceEdge*4;
  }

  static bool levelPackWithinBudget(
      {required int pieceCount,required int totalBytes})=>
      isSupportedPieceCount(pieceCount)&&totalBytes>=0&&
      totalBytes<=maxLevelPackBytes&&
      decodedBytesEstimate(pieceCount)<=maxDecodedPuzzleBytes;

  static bool cacheWithinBudget(int totalBytes)=>
      totalBytes>=0&&totalBytes<=maxContentCacheBytes;
}

/// Bounded, local-only measurements. No identifiers, URLs, tokens, request
/// payloads, or player information. No invented CPU or battery percentages.
/// Counters saturate instead of overflowing on very long sessions, and a
/// single absurd sample (e.g. the app was backgrounded mid-frame) is
/// clamped so it cannot poison the mean.
class MobilePerformanceDiagnostics {
  static const _maxSampleMicros=5*1000*1000;
  static const _saturation=1<<30;
  int _frames=0,_over60HzBudget=0,_over2xBudget=0,_frameMicros=0,_maxFrameMicros=0;
  int _requests=0,_optional=0,_failed=0,_cancelled=0,_requestMicros=0,_maxRequestMicros=0,_bytes=0;
  static int _add(int total,int delta)=>
      math.min(_saturation,total+math.max(0,delta));
  void recordFrame(int microseconds){
    if(microseconds<0)return;
    final sample=math.min(microseconds,_maxSampleMicros);
    _frames=_add(_frames,1);_frameMicros=_add(_frameMicros,sample);
    _maxFrameMicros=math.max(_maxFrameMicros,sample);
    if(sample>PuzzlePerformanceBudget.frameBudgetMicros)_over60HzBudget=_add(_over60HzBudget,1);
    if(sample>PuzzlePerformanceBudget.severeJankMicros)_over2xBudget=_add(_over2xBudget,1);
  }
  void recordRequest({required int microseconds,required bool background,
      required bool success,required bool cancelled,required int responseBytes}){
    _requests=_add(_requests,1);if(background)_optional=_add(_optional,1);
    if(cancelled){_cancelled=_add(_cancelled,1);}
    else if(!success){_failed=_add(_failed,1);}
    final elapsed=math.min(math.max(0,microseconds),_maxSampleMicros);
    _requestMicros=_add(_requestMicros,elapsed);
    _maxRequestMicros=math.max(_maxRequestMicros,elapsed);
    _bytes=_add(_bytes,responseBytes);
  }
  Map<String,num> snapshotAndReset(){
    final result=<String,num>{
      'frame_count':_frames,'frames_over_60hz_budget':_over60HzBudget,
      'frames_over_2x_60hz_budget':_over2xBudget,
      if(_frames>0)'mean_frame_ms':_frameMicros/_frames/1000,
      if(_frames>0)'max_frame_ms':_maxFrameMicros/1000,
      if(_frames>0)'jank_ratio':_over60HzBudget/_frames,
      'request_count':_requests,'optional_requests':_optional,
      'failed_requests':_failed,'cancelled_requests':_cancelled,
      'response_bytes':_bytes,
      if(_requests>0)'mean_request_ms':_requestMicros/_requests/1000,
      if(_requests>0)'max_request_ms':_maxRequestMicros/1000,
    };
    _frames=0;_over60HzBudget=0;_over2xBudget=0;_frameMicros=0;_maxFrameMicros=0;
    _requests=0;_optional=0;_failed=0;_cancelled=0;
    _requestMicros=0;_maxRequestMicros=0;_bytes=0;
    return result;
  }
}
