import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/managed_browser_service.dart';

Future<int> permissions(Directory directory) async =>
    (await directory.stat()).mode & 0x1ff;

Future<void> makePublic(Directory directory) async {
  await directory.create(recursive: true);
  final chmod = await Process.run('/bin/chmod', ['755', directory.path]);
  expect(chmod.exitCode, 0);
  expect(await permissions(directory), 0x1ed); // 0755
}

void main() {
  group('Managed browser directory permissions', () {
    late Directory temporary;
    late Directory home;
    late Directory profile;
    late ManagedBrowserService browser;

    setUp(() async {
      temporary = await Directory.systemTemp.createTemp('viewmux-browser-test');
      home = Directory('${temporary.path}/Viewmux');
      profile = Directory('${home.path}/browser-profile');
      browser = ManagedBrowserService(homeDirectory: home);
    });

    tearDown(() async => temporary.delete(recursive: true));

    test('protects just the existing home and profile', () async {
      final child = Directory('${profile.path}/untouched');
      await makePublic(home);
      await makePublic(profile);
      await makePublic(child);

      await browser.protectExistingProfile();

      expect(await permissions(home), 0x1c0); // 0700
      expect(await permissions(profile), 0x1c0);
      expect(await permissions(child), 0x1ed);
    });

    test('startup leaves missing directories absent', () async {
      await browser.protectExistingProfile();
      expect(await home.exists(), isFalse);

      await home.create();
      await browser.protectExistingProfile();
      expect(await permissions(home), 0x1c0);
      expect(await profile.exists(), isFalse);
    });

    test('rejects a linked home before touching its profile', () async {
      final target = Directory('${temporary.path}/target');
      final targetProfile = Directory('${target.path}/browser-profile');
      await makePublic(target);
      await makePublic(targetProfile);
      await Link(home.path).create(target.path);

      await expectLater(
        browser.protectExistingProfile(),
        throwsA(isA<BrowserSetupException>()),
      );
      expect(await permissions(target), 0x1ed);
      expect(await permissions(targetProfile), 0x1ed);
    });

    test('rejects a linked profile even with a trailing slash', () async {
      final target = Directory('${temporary.path}/target');
      await makePublic(target);
      final override = Directory('${temporary.path}/override/');
      await Link('${temporary.path}/override').create(target.path);
      browser = ManagedBrowserService(
        homeDirectory: home,
        profileDirectory: override,
      );

      await expectLater(
        browser.protectExistingProfile(),
        throwsA(isA<BrowserSetupException>()),
      );
      expect(await permissions(target), 0x1ed);
      expect(await home.exists(), isFalse);
    });
  }, skip: !(Platform.isMacOS || Platform.isLinux));
}
