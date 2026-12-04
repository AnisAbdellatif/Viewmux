import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/config/providers.dart';
import 'package:viewmux/domain/models/app_tab.dart';
import 'package:viewmux/ui/shell/controllers/tabs_controller.dart';

void main() {
  test('App logs opens a singleton tab without a player', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final tabs = container.read(tabsProvider.notifier)..openAppLogs();
    final opened = container.read(tabsProvider).active;
    expect(opened.kind, TabKind.appLogs);
    tabs.openSettings();
    tabs.openAppLogs();
    expect(container.read(tabsProvider).active, opened);
    expect(container.read(tabsProvider).tabs, hasLength(3));
    tabs.close(opened.id);
    expect(container.read(fvpPlayerProvider(opened.id).exists), isFalse);
  });
}
