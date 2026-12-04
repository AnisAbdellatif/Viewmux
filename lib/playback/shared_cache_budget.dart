/// Divides the size budget among tabs holding a recorded video, even paused.
final class SharedCacheBudget {
  final _tabs = <void Function(int)>{};

  void update(void Function(int) apply, {required bool holdsVideo}) {
    final changed = holdsVideo ? _tabs.add(apply) : _tabs.remove(apply);
    if (!changed) return;
    for (final tab in _tabs) {
      tab(_tabs.length);
    }
  }
}
