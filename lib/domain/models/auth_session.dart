/// OAuth tokens for the signed-in Google account.
///
/// Only the refresh token is worth persisting; the access token is short-lived
/// and cheap to re-mint. Both are secrets and belong in the OS keychain, never
/// in preferences.
final class AuthSession {
  const AuthSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  /// Treated as expired a minute early, so a request never starts with a token
  /// that dies mid-flight.
  bool get isExpired =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(minutes: 1)));

  AuthSession withTokens({
    required String accessToken,
    required DateTime expiresAt,
    String? refreshToken,
  }) => AuthSession(
    accessToken: accessToken,
    refreshToken: refreshToken ?? this.refreshToken,
    expiresAt: expiresAt,
  );
}

/// The YouTube channel behind the signed-in account, used to show who is
/// signed in and — later — whose subscriptions to read.
final class AccountProfile {
  const AccountProfile({
    required this.channelId,
    required this.title,
    this.thumbnailUrl,
  });

  final String channelId;
  final String title;
  final String? thumbnailUrl;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccountProfile &&
          channelId == other.channelId &&
          title == other.title &&
          thumbnailUrl == other.thumbnailUrl;

  @override
  int get hashCode => Object.hash(channelId, title, thumbnailUrl);
}
