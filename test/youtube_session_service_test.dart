import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/secure_storage_service.dart';
import 'package:viewmux/data/services/youtube_session_service.dart';

const _header = '# Netscape HTTP Cookie File\n';
String _line(String host, String name, [String value = 'v']) =>
    '$host\tTRUE\t/\tTRUE\t2000000000\t$name\t$value\n';

void main() {
  late YoutubeSessionService service;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    service = YoutubeSessionService(storage: SecureStorageService());
  });

  test('keeps only YouTube and Google lines', () {
    final kept = YoutubeSessionService.filter(
      _header +
          _line('.youtube.com', 'SAPISID') +
          _line('#HttpOnly_.google.com', 'SID') +
          _line('.example.org', 'tracker'),
    );
    expect(kept, contains('SAPISID'));
    expect(kept, contains('#HttpOnly_.google.com'));
    expect(kept, isNot(contains('tracker')));
  });

  test('refuses a jar with no sign-in and stores nothing', () async {
    await expectLater(
      service.save(_header + _line('.youtube.com', 'VISITOR_INFO1_LIVE')),
      throwsA(isA<YoutubeSessionException>()),
    );
    expect(await service.isSignedIn, isFalse);
  });

  test(
    'lends a private copy, writes back what yt-dlp changed, deletes it',
    () async {
      await service.save(_header + _line('.youtube.com', 'SAPISID', 'old'));
      late String path;
      await service.withJar((args) async {
        expect(args.first, '--cookies');
        path = args.last;
        final file = File(path);
        expect(file.readAsStringSync(), contains('old'));
        file.writeAsStringSync(
          file.readAsStringSync().replaceFirst('old', 'rotated'),
        );
      });
      expect(File(path).existsSync(), isFalse);
      String? stored;
      await service.withJar(
        (args) async => stored = File(args.last).readAsStringSync(),
      );
      expect(stored, contains('rotated'));
    },
  );

  test('a half-written jar is not trusted', () async {
    await service.save(_header + _line('.youtube.com', 'SAPISID', 'good'));
    await service.withJar((args) async {
      File(args.last).writeAsStringSync('.youtube.com\tTRUE\t/');
    });
    String? stored;
    await service.withJar(
      (args) async => stored = File(args.last).readAsStringSync(),
    );
    expect(stored, contains('good'));
  });

  test('signed out lends nothing; clear signs out', () async {
    expect(await service.withJar((args) async => args), isEmpty);
    await service.save(_header + _line('.youtube.com', 'SAPISID'));
    expect(await service.isSignedIn, isTrue);
    await service.clear();
    expect(await service.withJar((args) async => args), isEmpty);
  });

  test('summarize lists cookies without values, login ones first', () {
    final rows = YoutubeSessionService.summarize(
      '$_header${_line('.youtube.com', 'PREF', 'secret')}'
      '#HttpOnly_.google.com\tTRUE\t/\tTRUE\t0\tSID\tsecret\n',
    );
    expect(rows.map((r) => r.name), ['SID', 'PREF']);
    expect(rows.first.host, '.google.com');
    expect(rows.first.expires, isNull);
    expect(rows.first.login, isTrue);
    expect(rows.last.expires, isNotNull);
  });
}
