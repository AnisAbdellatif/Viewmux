import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Holds the overlaid controls open regardless of the pointer.
///
/// A menu opened from the control bar renders in the app's overlay, which is
/// outside the video's hover region — so opening one reads as "pointer left"
/// and would fade the controls out from under the menu the viewer is using.
/// The menu pins them for as long as it is showing.
final class ControlsPin extends Notifier<bool> {
  /// Riverpod hands a family notifier its argument through the constructor.
  ControlsPin(this.tabId);

  final int tabId;

  @override
  bool build() => false;

  void pin(bool value) => state = value;
}

final controlsPinnedProvider = NotifierProvider.family<ControlsPin, bool, int>(
  ControlsPin.new,
);
