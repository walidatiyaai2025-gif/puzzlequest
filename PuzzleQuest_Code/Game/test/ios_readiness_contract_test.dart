import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural contract for the iOS Runner (wave-3 Apple slice).
/// These checks read the checked-in iOS project files only; they do not
/// prove an Xcode build, signing, or device behaviour. CI
/// (puzzlequest-ios-check.yml) and a real device remain the gates.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('Xcode project exists with consistent bundle id and signing', () {
    final pbx = read('ios/Runner.xcodeproj/project.pbxproj');
    expect(pbx, contains('PRODUCT_BUNDLE_IDENTIFIER = '
        'com.puzzlequest50sols.com;'));
    expect(pbx, contains('CODE_SIGN_STYLE = Automatic'));
    // No team id is committed; the owner selects their team in Xcode.
    expect(pbx, contains('DEVELOPMENT_TEAM = "";'));
    expect(pbx, contains('IPHONEOS_DEPLOYMENT_TARGET = 15.0'));
    expect(pbx, contains('TARGETED_DEVICE_FAMILY = "1,2"'));
    expect(pbx, contains('GoogleService-Info.plist in Resources'));
    expect(pbx, contains('PrivacyInfo.xcprivacy in Resources'));
    expect(pbx, contains('CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements'));
    expect(File('ios/Runner.xcworkspace/contents.xcworkspacedata')
        .existsSync(), isTrue);
    expect(File('ios/Flutter/Debug.xcconfig').existsSync(), isTrue);
    expect(File('ios/Flutter/Release.xcconfig').existsSync(), isTrue);
  });

  test('Info.plist declares ATT, push mode and portrait lock', () {
    final info = read('ios/Runner/Info.plist');
    expect(info, contains('NSUserTrackingUsageDescription'));
    expect(info, contains('NSMicrophoneUsageDescription'));
    expect(info, contains('NSPhotoLibraryUsageDescription'));
    // No camera capture anywhere (voice is audio-only, picker is gallery).
    expect(info, isNot(contains('NSCameraUsageDescription')));
    expect(info, contains('remote-notification'));
    expect(info, contains('UIRequiresFullScreen'));
    expect(info, contains('UILaunchStoryboardName'));
    expect(info, contains('LaunchScreen'));
    // Sample AdMob app id stays until the owner pastes the iOS one.
    expect(info, contains('ca-app-pub-3940256099942544~1458002511'));
    expect(info, contains('ITSAppUsesNonExemptEncryption'));
  });

  test('entitlements and privacy manifest are present and consistent', () {
    final entitlements = read('ios/Runner/Runner.entitlements');
    expect(entitlements, contains('aps-environment'));
    expect(entitlements, contains(r'$(APS_ENVIRONMENT)'));
    final privacy = read('ios/Runner/PrivacyInfo.xcprivacy');
    // ITMS-91064: app-level tracking=true with empty domains is invalid.
    // App code contacts no tracking domain; AdMob declares tracking in
    // its own SDK manifest + DeviceID type below.
    expect(privacy, contains('<key>NSPrivacyTracking</key>\n\t<false/>'));
    // Main (93be3d0) omits NSPrivacyTrackingDomains entirely with
    // tracking=false; do not re-add the empty array.
    expect(privacy, isNot(contains('NSPrivacyTrackingDomains')));
    expect(privacy, contains('NSPrivacyCollectedDataTypeDeviceID'));
    expect(privacy,
        contains('NSPrivacyCollectedDataTypePurposeThirdPartyAdvertising'));
    expect(privacy, contains('CA92.1'));
    final podfile = read('ios/Podfile');
    expect(podfile, contains("platform :ios, '15.0'"));
  });
}
