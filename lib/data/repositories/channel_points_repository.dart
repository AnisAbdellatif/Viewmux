import '../../domain/models/channel_reward.dart';
import '../../ui/chat/controllers/channel_points_controller.dart';
import '../services/kick_api_client.dart';

/// The desktop's [ChannelPointsSource]: kicksdk with the stored session token.
final class ChannelPointsRepository implements ChannelPointsSource {
  const ChannelPointsRepository(this._api, this._sessionToken);

  final KickApiClient _api;
  final String _sessionToken;

  @override
  Future<List<ChannelReward>> rewards(String slug) async {
    try {
      return await _api.rewards(slug);
    } on KickException catch (e) {
      throw ChannelPointsException(e.message);
    }
  }

  @override
  Future<int> balance(String slug) async {
    try {
      return await _api.pointsBalance(slug, sessionToken: _sessionToken);
    } on KickException catch (e) {
      throw ChannelPointsException(e.message);
    }
  }

  @override
  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  }) async {
    try {
      await _api.redeemReward(
        slug,
        rewardId,
        sessionToken: _sessionToken,
        transactionId: transactionId,
        message: message,
      );
    } on KickException catch (e) {
      throw ChannelPointsException(e.message);
    }
  }
}
