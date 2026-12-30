import 'package:flutter_test/flutter_test.dart';
import 'package:puzzlequest_game/core/ad_policy.dart';

void main(){
  test('QA monetization is test-only, with policy defaults',(){
    final policy=PuzzleAdPolicy.instance;
    expect(PuzzleAdPolicy.testMode,isTrue);
    expect(policy.productionLive,isFalse);
    expect(policy.minMinutes,8);
    expect(policy.minLevels,3);
    expect(policy.maxThirtyMinutes,3);
    // Headless Flutter test runners cannot request mobile ads.
    expect(policy.canServe && !PuzzleAdPolicy.testMode,isFalse);
  });

  test('interstitial caps can only tighten, never loosen',(){
    // A misconfigured/hostile server payload cannot create an ad wall.
    final loose=PuzzleAdPolicy.clampInterstitialPolicy(
        minMinutes:0,minLevels:0,maxThirtyMinutes:999);
    expect(loose.minMinutes,8);
    expect(loose.minLevels,3);
    expect(loose.maxThirtyMinutes,3);
    // Stricter admin settings are honoured.
    final strict=PuzzleAdPolicy.clampInterstitialPolicy(
        minMinutes:11,minLevels:4,maxThirtyMinutes:2);
    expect(strict.minMinutes,11);
    expect(strict.minLevels,4);
    expect(strict.maxThirtyMinutes,2);
    // Missing/invalid values fall back to protective defaults.
    final missing=PuzzleAdPolicy.clampInterstitialPolicy(
        minMinutes:double.nan);
    expect(missing.minMinutes,8);
    expect(missing.minLevels,3);
    expect(missing.maxThirtyMinutes,3);
  });

  test('rewarded ads are optional, SSV-only, hints never paywalled',(){
    expect(PuzzleAdPolicy.rewardedAdsOptional,isTrue);
    expect(PuzzleAdPolicy.rewardGrantRequiresSsv,isTrue);
    expect(PuzzleAdPolicy.hintsEarnableWithoutPayment,isTrue);
    expect(PuzzleAdPolicy.hintsPerRewardedAd,1);
    expect(PuzzleAdPolicy.maxRewardedHintsPerDay,20);
    expect(PuzzleAdPolicy.maxInterstitialsPerSessionCeiling,3);
    expect(PuzzleAdPolicy.maxInterstitialsPerDayCeiling,6);
  });
}
