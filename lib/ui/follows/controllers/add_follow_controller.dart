import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/kick_api_client.dart';
import '../../../domain/media_link.dart';
import 'kick_follows_controller.dart';

/// Following a channel by typing its name or pasting its link on Home.
///
/// The name is checked with Kick before it is added, so a typo is a sentence
/// under the field rather than a follow that reads "Status unknown" forever.
/// This also makes an offline channel followable, which the Follow pill
/// cannot: an offline channel never gets a watch page to put it on.
///
/// Data null is idle or done; loading is a check in flight; an error is the
/// reason the last attempt was refused. `autoDispose`, so a stale error does
/// not greet the viewer the next time Home opens.
final class AddFollowController extends AsyncNotifier<void> {
  /// Bumped by every [submit], so an answer to an earlier attempt cannot
  /// overwrite the state of a later one.
  int _attempt = 0;

  @override
  FutureOr<void> build() {}

  /// Follows the channel [input] names. True when it was followed, which is
  /// the view's cue to clear the field.
  Future<bool> submit(String input) async {
    final attempt = ++_attempt;
    final slug = KickLink.channelOrNameOf(input);
    if (slug == null) {
      state = AsyncError(
        const KickException(
          'That is not a Kick channel name or a kick.com/<channel> link.',
        ),
        StackTrace.current,
      );
      return false;
    }
    state = const AsyncLoading();
    final result = await AsyncValue.guard(
      () => ref.read(kickFollowsRepositoryProvider).lookup(slug),
    );
    if (!ref.mounted || attempt != _attempt) return false;
    if (result case AsyncData(value: final status)) {
      ref
          .read(kickFollowsProvider.notifier)
          .follow(status.slug, name: status.name, avatarUrl: status.avatarUrl);
      state = const AsyncData(null);
      return true;
    }
    // KickApiClient already words its failures; anything else is a shape
    // it did not expect, which is still "Kick did not answer usefully".
    final error = result.error;
    state = AsyncError(
      error is KickException
          ? error
          : const KickException('Could not reach Kick. Try again in a moment.'),
      result.stackTrace ?? StackTrace.current,
    );
    return false;
  }
}

final addFollowProvider =
    AsyncNotifierProvider.autoDispose<AddFollowController, void>(
      AddFollowController.new,
      // A refused name is an answer, not a transient failure to retry.
      retry: (_, _) => null,
    );
