import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Guards the handful of things that are only wrong once the app is on a
/// stranger's phone, where nobody is watching a console.
void main() {
  final manifest = File('android/app/src/main/AndroidManifest.xml')
      .readAsStringSync();
  final pubspec = File('pubspec.yaml').readAsStringSync();
  final gradle = File('android/app/build.gradle.kts').readAsStringSync();

  test('the name under the icon is the product, not the project folder', () {
    expect(manifest, contains('android:label="Kitaza"'));
    expect(
      manifest,
      isNot(contains('kitaza_app')),
      reason: 'an owner should never see the Flutter template default',
    );
  });

  test('the version is a single line in pubspec, which a release bumps', () {
    final version = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)$',
      multiLine: true,
    ).firstMatch(pubspec);

    expect(version, isNotNull, reason: 'version: <name>+<build> in pubspec');
    expect(int.parse(version!.group(2)!), greaterThan(0));
    expect(gradle, contains('versionCode = flutter.versionCode'));
    expect(gradle, contains('versionName = flutter.versionName'));
  });

  test('a release cannot be signed with the debug key by accident', () {
    expect(gradle, contains('key.properties'));
    expect(gradle, contains('allowDebugSigning'));
  });

  test('no signing material is sitting in the repository', () {
    final loose = Directory('android')
        .listSync(recursive: true)
        .whereType<File>()
        .map((file) => file.path)
        .where(
          (path) =>
              path.endsWith('key.properties') ||
              path.endsWith('.jks') ||
              path.endsWith('.keystore') ||
              path.endsWith('.p12'),
        )
        .where((path) => !path.contains('build/'));

    // `key.properties` itself is git-ignored and may exist on a release
    // machine; a keystore file inside the project never should.
    expect(
      loose.where((path) => !path.endsWith('key.properties')),
      isEmpty,
      reason: 'keep the keystore outside the repository',
    );
  });

  test('no Windows program ships inside the Android app', () {
    // Pulled in by the printer plugin's Windows dependency. Harmless, but an
    // Android app carrying a .exe is what Play Protect flags as malware.
    expect(gradle, contains('include("**/BLEServer.exe")'));
    expect(
      gradle,
      isNot(contains('withType<Copy>')),
      reason:
          'Flutter 3.50 made copyFlutterAssets a custom task; a Copy type '
          'filter matches nothing and lets the .exe through',
    );
  });

  test('a built release APK carries no Windows program', () {
    final apks = [
      for (final dir in ['build/app/outputs/flutter-apk'])
        if (Directory(dir).existsSync())
          ...Directory(dir)
              .listSync()
              .whereType<File>()
              .where((f) => RegExp(r'release\.apk$').hasMatch(f.path)),
    ];
    if (apks.isEmpty) {
      markTestSkipped('no release APK built; run after flutter build apk');
      return;
    }
    for (final apk in apks) {
      // Zip entry names are stored uncompressed, so the bytes show them.
      final carriesExe = latin1
          .decode(apk.readAsBytesSync())
          .contains('BLEServer.exe');
      expect(carriesExe, isFalse, reason: '${apk.path} carries BLEServer.exe');
    }
  });

  test('the Android Gradle Plugin meets the Flutter SDK floor', () {
    // Flutter 3.50 refuses to build with anything older than AGP 9.1.1; the
    // release then fails 30 seconds in with no APK.
    final settings = File('android/settings.gradle.kts').readAsStringSync();
    final agp = RegExp(
      r'id\("com\.android\.application"\) version "(\d+)\.(\d+)\.(\d+)"',
    ).firstMatch(settings);

    expect(agp, isNotNull, reason: 'AGP pinned in settings.gradle.kts');
    final parts = [for (var i = 1; i <= 3; i++) int.parse(agp!.group(i)!)];
    final atLeast =
        parts[0] > 9 ||
        parts[0] == 9 && (parts[1] > 1 || parts[1] == 1 && parts[2] >= 1);
    expect(atLeast, isTrue, reason: 'found ${parts.join('.')}, need 9.1.1+');
  });

  test('the app describes itself, for the store listing and pub', () {
    expect(pubspec, isNot(contains('A new Flutter project')));
  });
}
