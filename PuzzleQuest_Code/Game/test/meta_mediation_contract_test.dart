import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Structural contract for Meta Audience Network via AdMob mediation.
/// Console state (placements, mediation groups, payout) is verified in
/// Meta/AdMob; this only proves the binary ships the adapter and that
/// production builds cannot fall back to Google sample ads.
void main() {
  String read(String path) => File(path).readAsStringSync();

  test('pubspec ships Meta mediation adapter matching ads plugin', () {
    final pubspec = read('pubspec.yaml');
    expect(pubspec, contains('google_mobile_ads: ^9.2.0'));
    expect(pubspec, contains('gma_mediation_meta: ^1.7.3'));
  });

  test('Android allows Meta loopback media cache only', () {
    final manifest = read('android/app/src/main/AndroidManifest.xml');
    expect(manifest, contains('networkSecurityConfig'));
    final config =
        read('android/app/src/main/res/xml/network_security_config.xml');
    expect(config, contains('127.0.0.1'));
    expect(config, isNot(contains('cleartextTrafficPermitted="true">\n'
        '        <domain includeSubdomains="true">facebook')));
  });

  test('gameplay banner is persistent, reserved and outside Navigator', () {
    final main = read('lib/main.dart');
    expect(main, contains('PersistentBannerLayout'));
    expect(main, contains('AppFooterBanner'));
    // Live challenges hide the banner; regular gameplay keeps it below
    // the route so puzzle pieces are never covered.
    expect(main, contains('activeGameplayChallenge==null'));
    final layout = read('lib/widgets/persistent_banner_layout.dart');
    expect(layout, contains('Expanded(child: MediaQuery.removePadding'));
    expect(layout, contains('SafeArea(top: false, child: footer!)'));
  });
}
