/// Composition root of the web build. Hand-written providers, like the
/// desktop's `config/providers.dart` (no `@riverpod` codegen).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/kick_channel_about.dart';
import '../domain/models/kick_emote.dart';
import '../domain/models/kick_follow.dart';
import 'data/web_kick_api.dart';

final webKickApiProvider = Provider<WebKickApi>((ref) => WebKickApi());

/// Resolved once per visit to a channel page.
final kickStreamProvider = FutureProvider.autoDispose
    .family<WebKickStream, String>(
      (ref, slug) => ref.watch(webKickApiProvider).resolve(slug),
    );

/// Viewer count, category and title, polled while something watches it. A
/// failed poll keeps the last value.
final kickLiveStatusProvider = StreamProvider.autoDispose
    .family<KickChannelStatus, String>((ref, slug) async* {
      final api = ref.watch(webKickApiProvider);
      while (true) {
        try {
          yield await api.channelStatus(slug);
        } catch (_) {}
        await Future<void>.delayed(const Duration(seconds: 20));
      }
    });

final featuredChannelsProvider = FutureProvider.autoDispose<
    List<KickChannelStatus>>((ref) => ref.watch(webKickApiProvider).featured());

final kickChannelAboutProvider = FutureProvider.autoDispose
    .family<KickChannelAbout, String>(
      (ref, slug) => ref.watch(webKickApiProvider).channelAbout(slug),
    );

final kickEmotesProvider = FutureProvider.family<List<KickEmoteSet>, String>(
  (ref, slug) => ref.watch(webKickApiProvider).emoteSets(slug),
);
