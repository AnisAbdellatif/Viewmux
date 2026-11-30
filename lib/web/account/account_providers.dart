import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_follow.dart';
import '../data/web_account_api.dart';

final webAccountApiProvider = Provider<WebAccountApi>((ref) => WebAccountApi());

/// Who is signed in. An error (server down) is treated as signed out by the
/// views: playback never depends on an account.
final accountProvider = AsyncNotifierProvider<AccountController, AccountStatus>(
  AccountController.new,
);

class AccountController extends AsyncNotifier<AccountStatus> {
  WebAccountApi get _api => ref.read(webAccountApiProvider);

  @override
  Future<AccountStatus> build() => _api.status();

  /// Throws with the server's words when it is refused, for the dialog.
  Future<void> signInWithToken(String token) async {
    await _api.signInWithToken(token);
    ref.invalidateSelf();
    await future;
  }

  Future<void> signOut() async {
    try {
      await _api.signOut();
    } finally {
      ref.invalidateSelf();
    }
  }
}

/// The channels the viewer follows; empty unless signed in with a session
/// token.
final followedProvider = FutureProvider.autoDispose<List<KickChannelStatus>>((
  ref,
) async {
  final status = await ref.watch(accountProvider.future);
  return status.canFollowed
      ? ref.watch(webAccountApiProvider).followed()
      : const [];
});
