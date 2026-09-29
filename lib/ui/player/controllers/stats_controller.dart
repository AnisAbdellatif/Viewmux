import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the stats overlay is showing, per tab.
///
/// Per tab rather than app-wide because tabs stream in parallel: opening the
/// panel to look at one video should not put it over every other one.
final class StatsVisibility extends Notifier<bool> {
  /// Riverpod hands a family notifier its argument through the constructor.
  StatsVisibility(this.tabId);

  final int tabId;

  @override
  bool build() => false;

  void toggle() => state = !state;

  void hide() => state = false;
}

final statsVisibleProvider =
    NotifierProvider.family<StatsVisibility, bool, int>(StatsVisibility.new);
