import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/models/media_ref.dart';
import '../../domain/models/playback_event.dart';

final class PlaybackLog extends ChangeNotifier {
  PlaybackLog(this._store) {
    final stored = _store.getStringList(key) ?? const [];
    _lines = stored
        .skip(stored.length > capacity ? stored.length - capacity : 0)
        .toList();
  }

  static const key = 'diagnostics.playbackLog';
  static const capacity = 200;
  final SharedPreferencesWithCache _store;
  late final List<String> _lines;
  String get text => _lines.join('\n');
  bool get storageFailed => _storageFailed;
  bool _storageFailed = false;
  bool _disposed = false;
  bool _dirty = false;
  Future<void>? _pending;

  // Accept only structured values: native logs and error messages can include
  // signed URLs, cookie paths and account details.
  void record(
    int? tab,
    PlaybackEvent event, {
    MediaSite? site,
    bool? live,
    int? positionMs,
    int? bufferedMs,
    int? elapsedMs,
    int? targetMs,
    int? seekResult,
    int? attempt,
    bool? resumed,
  }) {
    if (_disposed) return;
    if (_lines.length == capacity) _lines.removeAt(0);
    _lines.add(
      jsonEncode({
        'time': DateTime.now().toUtc().toIso8601String(),
        'tab': ?tab,
        'event': event.name,
        'site': ?site?.name,
        'live': ?live,
        'positionMs': ?positionMs,
        'bufferedMs': ?bufferedMs,
        'elapsedMs': ?elapsedMs,
        'targetMs': ?targetMs,
        'seekResult': ?seekResult,
        'attempt': ?attempt,
        'resumed': ?resumed,
      }),
    );
    _save();
    notifyListeners();
  }

  Future<void> clear() {
    _lines.clear();
    final saved = _save();
    notifyListeners();
    return saved;
  }

  Future<void> _save() {
    _dirty = true;
    // Serialize writes so a slow append cannot bring back a cleared log.
    return _pending ??= Future<void>.microtask(() async {
      while (_dirty) {
        _dirty = false;
        var failed = false;
        try {
          if (_lines.isEmpty) {
            await _store.remove(key);
          } else {
            await _store.setStringList(key, List.of(_lines));
          }
        } on Object {
          failed = true;
        }
        if (_storageFailed != failed) {
          _storageFailed = failed;
          if (!_disposed) notifyListeners();
        }
      }
      _pending = null;
    });
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
