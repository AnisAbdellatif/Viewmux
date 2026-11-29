/// An active Kick account session.
final class KickAccount {
  const KickAccount({
    required this.sessionToken,
    this.username,
    this.avatarUrl,
    required this.connectedAt,
  });

  final String sessionToken;
  final String? username;
  final String? avatarUrl;
  final DateTime connectedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is KickAccount &&
          sessionToken == other.sessionToken &&
          username == other.username;

  @override
  int get hashCode => Object.hash(sessionToken, username);
}
