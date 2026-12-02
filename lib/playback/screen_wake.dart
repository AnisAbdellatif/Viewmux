import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Keeps the display and the machine awake while any player is playing.
///
/// Without it the OS idles out mid-video, since a viewer who only watches
/// never touches the mouse. Holders are counted, because several tabs can play
/// at once and the first to pause must not release the others' hold.
///
/// Every step may fail on a host that differs from the one it was written
/// on (no `systemd-inhibit`, a locked-down Windows): that is logged and the
/// hold is simply absent, never an error for the player.
final class ScreenWake {
  ScreenWake._();

  static final instance = ScreenWake._();

  final _holders = <Object>{};
  Process? _helper;
  bool _starting = false;

  // Windows: SetThreadExecutionState is per thread, and the Dart isolate
  // stays on one.
  static const _esContinuous = 0x80000000;
  static const _esSystemRequired = 0x1;
  static const _esDisplayRequired = 0x2;
  static final int Function(int)? _setExecutionState = _bindWindows();

  static int Function(int)? _bindWindows() {
    if (!Platform.isWindows) return null;
    try {
      return DynamicLibrary.open('kernel32.dll')
          .lookupFunction<Uint32 Function(Uint32), int Function(int)>(
            'SetThreadExecutionState',
          );
    } on Object catch (e) {
      debugPrint('ScreenWake: kernel32 unavailable: $e');
      return null;
    }
  }

  /// [owner] wants the screen awake until it calls [release].
  void acquire(Object owner) {
    if (_holders.add(owner) && _holders.length == 1) _engage();
  }

  void release(Object owner) {
    if (_holders.remove(owner) && _holders.isEmpty) _disengage();
  }

  void _engage() {
    if (Platform.isWindows) {
      _setExecutionState?.call(
        _esContinuous | _esSystemRequired | _esDisplayRequired,
      );
    } else if (Platform.isMacOS) {
      // -w ties its life to ours, so a crash cannot leave the Mac awake.
      unawaited(_spawn('caffeinate', ['-d', '-i', '-w', '$pid']));
    } else if (Platform.isLinux) {
      // The inhibitor lives while the child blocks on stdin; closing stdin
      // (release, or this process dying) ends the child and so the inhibitor.
      unawaited(
        _spawn('systemd-inhibit', [
          '--what=idle:sleep',
          '--who=Viewmux',
          '--why=Playing video',
          '--mode=block',
          'sh',
          '-c',
          'read _',
        ]),
      );
    }
  }

  Future<void> _spawn(String exe, List<String> args) async {
    if (_helper != null || _starting) return;
    _starting = true;
    try {
      final p = await Process.start(exe, args);
      // Drain, or a full pipe would block the helper.
      unawaited(p.stdout.drain<void>());
      unawaited(p.stderr.drain<void>());
      if (_holders.isEmpty) {
        _stop(p); // released while it was starting
      } else {
        _helper = p;
      }
    } on Object catch (e) {
      debugPrint('ScreenWake: $exe failed: $e');
    } finally {
      _starting = false;
    }
  }

  void _disengage() {
    if (Platform.isWindows) {
      _setExecutionState?.call(_esContinuous);
    }
    final p = _helper;
    _helper = null;
    if (p != null) _stop(p);
  }

  void _stop(Process p) {
    // closing stdin ends the Linux helper; the signal ends caffeinate.
    p.stdin.close().ignore();
    p.kill();
  }
}
