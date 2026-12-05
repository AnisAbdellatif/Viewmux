import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/yt_dlp_service.dart';
import '../../../data/services/youtube_session_service.dart';

/// Whether Viewmux holds a YouTube sign-in, and what the last attempt to get
/// one did.
final class YoutubeAccount {
  const YoutubeAccount({this.signedIn = false, this.busy = false, this.error});

  final bool signedIn;
  final bool busy;
  final String? error;
}

/// Moves a YouTube session into the keychain, from the managed browser or from
/// a cookies.txt, and out again on disconnect.
class YoutubeAccountController extends AsyncNotifier<YoutubeAccount> {
  @override
  Future<YoutubeAccount> build() async => YoutubeAccount(
    signedIn: await ref.read(youtubeSessionServiceProvider).isSignedIn,
  );

  bool get _signedIn => state.value?.signedIn ?? false;

  /// Reads the session out of the managed browser's profile, after the window
  /// the viewer signed in with is closed, then deletes the profile's copy.
  Future<void> connectFromBrowser() => _attempt(() async {
    final browser = ref.read(managedBrowserServiceProvider);
    await browser.close();
    // Not ytDlpServiceProvider: that one depends on this controller's state,
    // and reading it from here while the state changes is a cycle. Exporting
    // needs no sign-in anyway.
    final jar = await YtDlpService(
      managedExecutable: ref.read(ytDlpUpdaterProvider).managedPath,
    ).exportCookies(browser.profileDirectory.path);
    await ref.read(youtubeSessionServiceProvider).save(jar);
    await browser.forgetCookies();
  });

  /// Imports a Netscape cookies.txt the viewer exported themselves.
  Future<void> connectFromFile(String path) => _attempt(() async {
    final file = File(path.trim());
    if (!file.existsSync()) {
      throw const YoutubeSessionException('No file at that path.');
    }
    await ref
        .read(youtubeSessionServiceProvider)
        .save(await file.readAsString());
  });

  Future<void> disconnect() async {
    await ref.read(youtubeSessionServiceProvider).clear();
    state = const AsyncData(YoutubeAccount());
  }

  /// A failed attempt leaves an existing session as it was.
  Future<void> _attempt(Future<void> Function() body) async {
    final before = _signedIn;
    state = AsyncData(YoutubeAccount(signedIn: before, busy: true));
    try {
      await body();
      state = const AsyncData(YoutubeAccount(signedIn: true));
    } on Object catch (error) {
      state = AsyncData(YoutubeAccount(signedIn: before, error: '$error'));
    }
  }
}
