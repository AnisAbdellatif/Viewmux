import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web/web.dart' as web;

const _storageKey = 'viewmux.kickTrackerStats';

/// The browser's "Show KickTracker stats" (the desktop keeps it in
/// Preferences). localStorage, synchronous like the chat-server choice; on
/// unless turned off. `main` feeds it to `kickTrackerEnabledProvider`.
final webKickTrackerEnabledProvider =
    NotifierProvider<WebKickTrackerSetting, bool>(WebKickTrackerSetting.new);

final class WebKickTrackerSetting extends Notifier<bool> {
  @override
  bool build() => web.window.localStorage.getItem(_storageKey) != 'off';

  void set(bool on) {
    // Absent means the default, as the desktop's preferences remove theirs.
    if (on) {
      web.window.localStorage.removeItem(_storageKey);
    } else {
      web.window.localStorage.setItem(_storageKey, 'off');
    }
    state = on;
  }
}
