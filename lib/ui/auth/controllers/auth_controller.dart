import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/auth_session.dart';

/// Who is signed in, if anyone.
///
/// Null data means signed out — an ordinary state, not an error, because the
/// paste-a-URL player works without an account. Errors here are real failures
/// worth showing.
final class AuthController extends AsyncNotifier<AccountProfile?> {
  @override
  Future<AccountProfile?> build() =>
      ref.watch(authRepositoryProvider).restore();

  Future<void> signIn() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(authRepositoryProvider).signIn(),
    );
  }

  Future<void> signOut() async {
    await ref.read(authRepositoryProvider).signOut();
    state = const AsyncValue.data(null);
  }
}

/// Not retried automatically: a failed restore is a token refresh plus a
/// `channels.list` call, and repeating it ten times over does not fix a
/// missing channel or a locked keyring.
final authProvider = AsyncNotifierProvider<AuthController, AccountProfile?>(
  AuthController.new,
  retry: (_, _) => null,
);

/// Whether an OAuth client has been configured at all. Distinct from being
/// signed out: without credentials there is nothing to sign in *to*, and the
/// fix is a file rather than a button.
final authConfiguredProvider = Provider<bool>(
  (ref) => ref.watch(authRepositoryProvider).isConfigured,
);

/// True once there is an account to make authorized requests with.
final isSignedInProvider = Provider<bool>(
  (ref) => ref.watch(authProvider).value != null,
);
