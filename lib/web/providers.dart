/// Composition root of the web build. Hand-written providers, like the
/// desktop's `config/providers.dart` (no `@riverpod` codegen).
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/models/kick_emote.dart';
import 'data/web_kick_api.dart';

final webKickApiProvider = Provider<WebKickApi>((ref) => WebKickApi());

/// Resolved once per visit to a channel page.
final kickStreamProvider = FutureProvider.autoDispose
    .family<WebKickStream, String>(
      (ref, slug) => ref.watch(webKickApiProvider).resolve(slug),
    );

/// A past broadcast, resolved once per visit to its page.
final kickVodProvider = FutureProvider.autoDispose
    .family<WebKickStream, ({String channel, String uuid})>(
      (ref, key) =>
          ref.watch(webKickApiProvider).resolveVideo(key.channel, key.uuid),
    );

final kickEmotesProvider = FutureProvider.family<List<KickEmoteSet>, String>(
  (ref, slug) => ref.watch(webKickApiProvider).emoteSets(slug),
);
