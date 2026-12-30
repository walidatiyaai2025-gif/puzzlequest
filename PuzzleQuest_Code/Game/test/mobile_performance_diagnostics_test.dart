import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/mobile_performance_diagnostics.dart';

void main(){
  test('diagnostics aggregate only counts, timing and bytes and reset',(){
    final d=MobilePerformanceDiagnostics();
    d.recordFrame(8000);d.recordFrame(20000);
    d.recordRequest(microseconds:100000,background:true,success:true,cancelled:false,responseBytes:100);
    d.recordRequest(microseconds:200000,background:false,success:false,cancelled:true,responseBytes:0);
    final data=d.snapshotAndReset();
    expect(data['frame_count'],2);
    expect(data['frames_over_60hz_budget'],1);
    expect(data['mean_frame_ms'],14);
    expect(data['request_count'],2);
    expect(data['optional_requests'],1);
    expect(data['cancelled_requests'],1);
    expect(data['failed_requests'],0);
    expect(data['mean_request_ms'],150);
    expect(data['response_bytes'],100);
    expect(d.snapshotAndReset()['request_count'],0);
  });

  test('100-piece budget bounds pack, cache, downloads and decoded bytes',(){
    expect(PuzzlePerformanceBudget.supportedPieceCounts,[16,36,64,100]);
    expect(PuzzlePerformanceBudget.maxPieceCount,100);
    expect(PuzzlePerformanceBudget.assetCountFor(100),201);
    expect(PuzzlePerformanceBudget.maxConcurrentDownloads,1);
    // 960x960 master + 100 pieces at 128x128 RGBA.
    expect(PuzzlePerformanceBudget.decodedBytesEstimate(100),10240000);
    expect(PuzzlePerformanceBudget.decodedBytesEstimate(100),
        lessThanOrEqualTo(PuzzlePerformanceBudget.maxDecodedPuzzleBytes));
    expect(PuzzlePerformanceBudget.levelPackWithinBudget(
        pieceCount:100,totalBytes:PuzzlePerformanceBudget.maxLevelPackBytes),isTrue);
    expect(PuzzlePerformanceBudget.levelPackWithinBudget(
        pieceCount:100,totalBytes:PuzzlePerformanceBudget.maxLevelPackBytes+1),isFalse);
    expect(PuzzlePerformanceBudget.levelPackWithinBudget(
        pieceCount:144,totalBytes:1),isFalse);
    expect(PuzzlePerformanceBudget.cacheWithinBudget(
        PuzzlePerformanceBudget.maxContentCacheBytes),isTrue);
    expect(PuzzlePerformanceBudget.cacheWithinBudget(
        PuzzlePerformanceBudget.maxContentCacheBytes+1),isFalse);
    expect(PuzzlePerformanceBudget.cacheWithinBudget(-1),isFalse);
  });

  test('severe jank is counted and absurd samples are clamped',(){
    final d=MobilePerformanceDiagnostics();
    d.recordFrame(8000);
    d.recordFrame(40000); // over 2x the 60 Hz budget
    d.recordFrame(60000000); // backgrounded: clamped, not mean-poisoning
    d.recordFrame(-5); // ignored
    final data=d.snapshotAndReset();
    expect(data['frame_count'],3);
    expect(data['frames_over_60hz_budget'],2);
    expect(data['frames_over_2x_60hz_budget'],2);
    expect(data['max_frame_ms'],5000);
    expect(data['jank_ratio'],closeTo(2/3,0.001));
  });
}
