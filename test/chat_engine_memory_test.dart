import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/data/services/chat_engine/chat_engine.dart';

import 'support/fjs_library.dart';

/// Resident set size of this test process, in KiB.
int rssKiB() {
  final line = File('/proc/self/status')
      .readAsLinesSync()
      .firstWhere((l) => l.startsWith('VmRSS:'));
  return int.parse(RegExp(r'\d+').firstMatch(line)!.group(0)!);
}

/// About [bytes] of script shaped loosely like chat code: many small
/// functions building objects and strings, all of them called once.
String syntheticScript(int bytes) {
  final out = StringBuffer('var registry = {};\n');
  var i = 0;
  while (out.length < bytes) {
    out.writeln('''
function handler$i(input) {
  const message = { id: 'm$i-' + input, user: { name: 'user$i', badges: ['sub', 'vip'] },
    text: 'message number $i says ' + String(input).repeat(3), at: Date.now() };
  registry['k$i'] = message;
  return JSON.stringify(message).length + message.text.split(' ').length;
}''');
    i++;
  }
  out.writeln(
    'var total = 0; for (var n = 0; n < $i; n++) '
    'total += globalThis["handler" + n](n);',
  );
  out.writeln(
    'globalThis.BetterChatCore = { createChatSession(o) { return {'
    ' start() { o.onOps([total]); } }; } };',
  );
  return out.toString();
}

void main() {
  test(
    'RSS cost of a chat engine running ~100 KB of script',
    skip: fjsUnavailable ?? (Platform.isLinux ? null : 'reads /proc'),
    () async {
      final script = syntheticScript(100 * 1024);
      final base = rssKiB();
      await loadFjs();
      final loaded = rssKiB();

      final first = await ChatEngine.create(scripts: [script]);
      final ops = <Object?>[];
      first.ops.listen(ops.addAll);
      await first.start({});
      while (ops.isEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      final one = rssKiB();

      final more = [
        for (var n = 0; n < 4; n++) await ChatEngine.create(scripts: [script]),
      ];
      final five = rssKiB();

      for (final engine in [first, ...more]) {
        await engine.dispose();
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final after = rssKiB();

      // Freed memory mostly stays with the allocator rather than going back
      // to the OS, so "after" alone cannot tell a leak from reuse. Twenty
      // more sessions opened and closed in turn can: a leak grows with them.
      for (var n = 0; n < 20; n++) {
        final engine = await ChatEngine.create(scripts: [script]);
        await engine.dispose();
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final churned = rssKiB();

      debugPrint(
        'script ${script.length ~/ 1024} KiB | '
        'library load +${loaded - base} KiB | '
        'first engine +${one - loaded} KiB | '
        'each further engine +${(five - one) ~/ 4} KiB | '
        'after disposing all five ${after - base} KiB over baseline | '
        'after 20 more open/close cycles ${churned - after} KiB more',
      );
      // Loose bounds: this is a measurement, not a benchmark. The webview it
      // replaces cost 200-300 MB.
      expect(one - base, lessThan(40 * 1024));
      expect((five - one) ~/ 4, lessThan(15 * 1024));
      // A leaked session would hold its ~1.3 MB: twenty of them, ~26 MB.
      // Measured: about 4 MB, and flat (14-19 MB) out to 150 cycles.
      expect(churned - after, lessThan(12 * 1024), reason: 'sessions leak');
    },
  );
}
