import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../config/providers.dart';
import '../../../data/services/kick_session_service.dart';
import '../../../domain/models/kick_account.dart';

class KickAuthController extends AsyncNotifier<KickAccount?> {
  @override
  Future<KickAccount?> build() async {
    final service = ref.watch(kickSessionServiceProvider);
    final token = await service.getStoredSession();
    if (token == null) return null;

    try {
      // Fetch profile alongside follows so startup auth finishes a round-trip sooner.
      final profileFuture = service.fetchProfile(token);
      final follows = await service.fetchFollowedChannels(token);
      await ref.read(preferencesProvider.notifier).mergeKickFollows(follows);
      final profile = await profileFuture;
      return KickAccount(
        sessionToken: token,
        username: profile.username,
        avatarUrl: profile.avatarUrl,
        channelSlug: profile.channelSlug,
        connectedAt: DateTime.now(),
      );
    } on KickAuthException {
      await service.clearSession();
      return null;
    } catch (_) {
      return KickAccount(sessionToken: token, connectedAt: DateTime.now());
    }
  }

  Future<KickAccount> connectWithBrowser() async {
    state = const AsyncLoading();
    try {
      final service = ref.read(kickSessionServiceProvider);
      final token = await service.extractSessionToken();
      if (token == null || token.isEmpty) {
        throw const KickAuthException(
          'No Kick session_token found in browser cookies. Ensure you are logged in on kick.com.',
        );
      }
      final follows = await service.fetchFollowedChannels(token);
      await service.saveSession(token);
      await ref.read(preferencesProvider.notifier).mergeKickFollows(follows);
      final profile = await service.fetchProfile(token);
      final account = KickAccount(
        sessionToken: token,
        username: profile.username,
        avatarUrl: profile.avatarUrl,
        channelSlug: profile.channelSlug,
        connectedAt: DateTime.now(),
      );
      state = AsyncData(account);
      return account;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<KickAccount> connectWithToken(String pasted) async {
    state = const AsyncLoading();
    try {
      final service = ref.read(kickSessionServiceProvider);
      final token = KickSessionService.normalizeToken(pasted);
      final follows = await service.fetchFollowedChannels(token);
      await service.saveSession(token);
      await ref.read(preferencesProvider.notifier).mergeKickFollows(follows);
      final profile = await service.fetchProfile(token);
      final account = KickAccount(
        sessionToken: token,
        username: profile.username,
        avatarUrl: profile.avatarUrl,
        channelSlug: profile.channelSlug,
        connectedAt: DateTime.now(),
      );
      state = AsyncData(account);
      return account;
    } catch (e, st) {
      state = AsyncError(e, st);
      rethrow;
    }
  }

  Future<void> syncFollows() async {
    if (state.value case final account?) {
      final service = ref.read(kickSessionServiceProvider);
      final remote = await service.fetchFollowedChannels(account.sessionToken);
      await ref.read(preferencesProvider.notifier).mergeKickFollows(remote);
    }
  }

  Future<void> signOut() async {
    final service = ref.read(kickSessionServiceProvider);
    await service.clearSession();
    state = const AsyncData(null);
  }
}
