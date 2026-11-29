import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/kick_session_service.dart';

void main() {
  test('normalizeToken turns a browser cookie into a bearer token', () {
    const n = KickSessionService.normalizeToken;
    expect(n('123%7Cabc'), '123|abc');
    expect(n('  "123%7Cabc"\n'), '123|abc');
    expect(n('session_token=123%7Cabc'), '123|abc');
    expect(n('Bearer 123|abc'), '123|abc');
    expect(n('123|abc'), '123|abc');
    expect(n('50%off'), '50%off'); // not an escape: left alone
  });
}
