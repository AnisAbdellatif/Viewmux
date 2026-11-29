import 'package:test/test.dart';
import 'package:viewmux_relay/relay_server.dart';

void main() {
  group('originAllowed', () {
    test('default allows only localhost dev origins', () {
      for (final o in [
        'http://localhost:8080',
        'http://127.0.0.1:5000',
        'http://localhost',
      ]) {
        expect(originAllowed(o, null), isTrue, reason: o);
      }
      for (final o in [
        'https://localhost:8080',
        'http://localhost.evil.com',
        'http://evil.com/localhost:1',
        'http://127.0.0.1.evil.com',
      ]) {
        expect(originAllowed(o, null), isFalse, reason: o);
      }
      expect(originAllowed(null, null), isFalse);
    });

    test('a list means exact matches only', () {
      const list = ['https://viewmux.example'];
      expect(originAllowed('https://viewmux.example', list), isTrue);
      expect(originAllowed('https://viewmux.example:8443', list), isFalse);
      expect(originAllowed('http://localhost:1', list), isFalse);
    });
  });

  test('parseFeedQuery', () {
    expect(parseFeedQuery({'chatroom': '668', 'channel': '4'}), (
      chatroomId: 668,
      channelId: 4,
    ));
    expect(
      parseFeedQuery({'chatroom': '668', 'channel': 'x'})?.channelId,
      isNull,
    );
    for (final bad in <Map<String, String>>[
      {},
      {'chatroom': '0'},
      {'chatroom': 'a'},
      {'chatroom': '-3'},
    ]) {
      expect(parseFeedQuery(bad), isNull);
    }
  });

  test('ClientLimiter enforces per-IP and global caps and releases', () {
    final l = ClientLimiter(perIp: 2, total: 3);
    expect(l.tryAdmit('a'), AdmitResult.ok);
    expect(l.tryAdmit('a'), AdmitResult.ok);
    expect(l.tryAdmit('a'), AdmitResult.perIp);
    expect(l.tryAdmit('b'), AdmitResult.ok);
    expect(l.tryAdmit('c'), AdmitResult.full);
    l.release('a');
    expect(l.tryAdmit('c'), AdmitResult.ok);
    l.release('zzz'); // unknown: no effect
  });

  test('clientIp honours X-Forwarded-For only when trusted', () {
    expect(clientIp('10.0.0.1', '1.2.3.4', trustProxy: false), '10.0.0.1');
    expect(
      clientIp('10.0.0.1', '9.9.9.9, 1.2.3.4', trustProxy: true),
      '1.2.3.4',
    );
    expect(clientIp('10.0.0.1', null, trustProxy: true), '10.0.0.1');
  });

  group('resolveStatic', () {
    bool isFile(String r) =>
        {'index.html', 'main.dart.js', 'a/b.css'}.contains(r);
    test('serves files and the root', () {
      expect(resolveStatic('/', isFile), 'index.html');
      expect(resolveStatic('/main.dart.js', isFile), 'main.dart.js');
      expect(resolveStatic('/a/b.css', isFile), 'a/b.css');
    });
    test('SPA fallback only for extensionless paths', () {
      expect(resolveStatic('/xqc', isFile), 'index.html');
      expect(resolveStatic('/missing.js', isFile), isNull);
    });
    test('traversal is refused', () {
      for (final p in [
        '/../etc/passwd',
        '/a/../../x',
        '/%2e%2e/secret',
        '/%2e%2e%2fsecret',
        r'/..\x',
        '/a%00',
        '/%zz',
      ]) {
        expect(resolveStatic(p, (_) => true), isNull, reason: p);
      }
    });
  });

  test('content type and cache headers', () {
    expect(contentTypeFor('x/y.wasm'), 'application/wasm');
    expect(contentTypeFor('a.MJS'), startsWith('text/javascript'));
    expect(contentTypeFor('noext'), 'application/octet-stream');
    expect(cacheControlFor('index.html'), 'no-cache');
    expect(cacheControlFor('flutter_service_worker.js'), 'no-cache');
    expect(cacheControlFor('main.dart.js'), 'public, max-age=3600');
  });
}
