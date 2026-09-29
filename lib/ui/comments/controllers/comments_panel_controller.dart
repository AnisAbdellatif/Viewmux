import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the comments column is open, per tab.
///
/// Per tab rather than app-wide for the same reason the stats overlay is:
/// tabs play in parallel, and opening comments on one video should not
/// rearrange every other tab behind it.
final class CommentsPanelVisibility extends Notifier<bool> {
  /// Riverpod hands a family notifier its argument through the constructor.
  CommentsPanelVisibility(this.tabId);

  final int tabId;

  /// Closed to begin with: the video gets the whole window until asked
  /// otherwise, and nothing is fetched until the column is opened.
  @override
  bool build() => false;

  void toggle() => state = !state;

  void close() => state = false;
}

final commentsPanelProvider =
    NotifierProvider.family<CommentsPanelVisibility, bool, int>(
      CommentsPanelVisibility.new,
    );
