import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/models/auth_session.dart';

/// Raised when the YouTube Data API refuses a request.
final class YoutubeApiException implements Exception {
  const YoutubeApiException(this.message, {this.isAuthFailure = false});

  final String message;

  /// True when the token was rejected, so the caller knows to refresh or ask
  /// the user to sign in again rather than showing a generic failure.
  final bool isAuthFailure;

  @override
  String toString() => message;
}

/// Thin authorized GET client for the YouTube Data API v3.
///
/// Kept deliberately small: it adds the bearer token, decodes JSON and turns
/// Google's error envelope into something showable. Which endpoints exist and
/// what their responses mean belongs to the repositories above it.
///
/// Quota is the thing to remember when adding calls here: reads cost 1 unit
/// against a daily 10,000, but `search.list` costs 100.
final class YoutubeApiClient {
  const YoutubeApiClient();

  static const _base = 'https://www.googleapis.com/youtube/v3/';

  /// Without these a stalled socket never returns, and the caller — the feed
  /// walk especially, which fans out over every subscribed channel — waits
  /// forever behind a spinner with nothing to say for itself.
  static const _connectTimeout = Duration(seconds: 10);
  static const _responseTimeout = Duration(seconds: 20);

  Future<Map<String, Object?>> get(
    String path, {
    required AuthSession session,
    Map<String, String> parameters = const {},
  }) async {
    final url = Uri.parse('$_base$path').replace(queryParameters: parameters);
    final client = HttpClient()..connectionTimeout = _connectTimeout;
    try {
      final request = await client.getUrl(url);
      request.headers.add(
        HttpHeaders.authorizationHeader,
        'Bearer ${session.accessToken}',
      );
      final response = await request.close().timeout(_responseTimeout);
      final text = await response
          .transform(utf8.decoder)
          .join()
          .timeout(_responseTimeout);

      if (response.statusCode == 401 || response.statusCode == 403) {
        final message = _message(text) ?? 'YouTube rejected the request.';
        // A token minted before a scope was added stays valid but too narrow,
        // and Google's wording gives no hint that signing in again fixes it.
        if (message.toLowerCase().contains('insufficient authentication')) {
          throw const YoutubeApiException(
            'This needs a permission your sign-in does not have yet. Open '
            'Settings, sign out, and sign in again to grant it.',
            isAuthFailure: true,
          );
        }
        throw YoutubeApiException(
          message,
          isAuthFailure: response.statusCode == 401,
        );
      }
      if (response.statusCode != 200) {
        throw YoutubeApiException(
          _message(text) ?? 'YouTube returned HTTP ${response.statusCode}.',
        );
      }
      return jsonDecode(text) as Map<String, Object?>;
    } on SocketException {
      throw const YoutubeApiException('No connection to YouTube.');
    } on TimeoutException {
      throw const YoutubeApiException('YouTube did not respond in time.');
    } finally {
      client.close(force: true);
    }
  }

  String? _message(String body) {
    try {
      final json = jsonDecode(body) as Map<String, Object?>;
      final error = json['error'];
      if (error is Map<String, Object?>) return error['message'] as String?;
    } on FormatException {
      // Fall through to the caller's default.
    }
    return null;
  }
}
