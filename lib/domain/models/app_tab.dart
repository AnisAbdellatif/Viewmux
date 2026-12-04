/// What a tab shows.
enum TabKind { player, settings, appLogs }

/// A tab in the strip.
///
/// The id is the key everything else hangs off: a player tab's video, player
/// and title all live in `.family` providers under it. Only [kind] has to be
/// carried here, because it decides which view the id even means.
final class AppTab {
  const AppTab({required this.id, required this.kind});

  const AppTab.player(this.id) : kind = TabKind.player;

  const AppTab.settings(this.id) : kind = TabKind.settings;

  const AppTab.appLogs(this.id) : kind = TabKind.appLogs;

  final int id;
  final TabKind kind;

  bool get isPlayer => kind == TabKind.player;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppTab && id == other.id && kind == other.kind;

  @override
  int get hashCode => Object.hash(id, kind);
}
