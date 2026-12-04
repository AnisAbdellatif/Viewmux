/// Debounces delivery pressure so one late HLS segment doesn't flash a warning.
final class LiveDelivery {
  bool warning = false;
  DateTime? _since;

  bool update(DateTime now, {required bool active, required bool struggling}) {
    final old = warning;
    if (!active) {
      warning = false;
      _since = null;
    } else if (struggling == warning) {
      _since = null;
    } else {
      _since ??= now;
      if (now.difference(_since!) >= const Duration(seconds: 5)) {
        warning = struggling;
        _since = null;
      }
    }
    return old != warning;
  }
}
