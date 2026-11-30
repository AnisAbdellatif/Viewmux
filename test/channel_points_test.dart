import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:viewmux/domain/models/channel_reward.dart';
import 'package:viewmux/domain/transaction_id.dart';
import 'package:viewmux/ui/chat/controllers/channel_points_controller.dart';
import 'package:viewmux/ui/chat/widgets/channel_points.dart';

class _FakeChannelPointsSource implements ChannelPointsSource {
  _FakeChannelPointsSource({
    this.rewardsList = const [],
    this.balanceValue = 100,
  });

  List<ChannelReward> rewardsList;
  int balanceValue;
  Future<void> Function(
    String slug,
    String rewardId,
    String transactionId,
    String? message,
  )? onRedeem;

  final redeems =
      <(String slug, String rewardId, String transactionId, String? message)>[];

  @override
  Future<List<ChannelReward>> rewards(String slug) async => rewardsList;

  @override
  Future<int> balance(String slug) async => balanceValue;

  @override
  Future<void> redeem(
    String slug,
    String rewardId, {
    required String transactionId,
    String? message,
  }) async {
    redeems.add((slug, rewardId, transactionId, message));
    if (onRedeem != null) {
      await onRedeem!(slug, rewardId, transactionId, message);
    }
  }
}

void main() {
  group('ChannelReward.fromJson', () {
    test('reads the recorded shape and handles edge cases', () {
      final json = <String, Object?>{
        'id': 'rew-1',
        'title': 'Hydrate',
        'cost': 100,
        'description': 'Take a sip of water',
        'background_color': '#53FC18',
        'is_enabled': true,
        'is_paused': false,
        'is_user_input_required': false,
        'prompt': '',
      };
      final reward = ChannelReward.fromJson(json);
      expect(reward, isNotNull);
      expect(reward!.id, 'rew-1');
      expect(reward.title, 'Hydrate');
      expect(reward.cost, 100);
      expect(reward.description, 'Take a sip of water');
      expect(reward.color, '#53FC18');
      expect(reward.isEnabled, isTrue);
      expect(reward.isPaused, isFalse);
      expect(reward.inputRequired, isFalse);
      expect(reward.prompt, isNull);

      // missing cost -> null result
      expect(
        ChannelReward.fromJson({'id': 'rew-2', 'title': 'No cost'}),
        isNull,
      );
      // missing id -> null result
      expect(
        ChannelReward.fromJson({'title': 'No id', 'cost': 50}),
        isNull,
      );
      // missing title -> null result
      expect(
        ChannelReward.fromJson({'id': 'rew-3', 'cost': 50}),
        isNull,
      );
    });
  });

  group('newTransactionId', () {
    test('encodes ULID-compatible transaction id', () {
      final id1 = newTransactionId(
        now: DateTime.fromMillisecondsSinceEpoch(0),
        random: Random(1),
      );
      expect(id1.startsWith('0000000000'), isTrue);
      expect(id1.length, 26);

      const alphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
      for (final char in id1.split('')) {
        expect(alphabet.contains(char), isTrue);
      }

      final idA = newTransactionId();
      final idB = newTransactionId();
      expect(idA, isNot(equals(idB)));

      final earlier = newTransactionId(
        now: DateTime.fromMillisecondsSinceEpoch(1000),
      );
      final later = newTransactionId(
        now: DateTime.fromMillisecondsSinceEpoch(2000),
      );
      expect(later.compareTo(earlier), greaterThan(0));
    });
  });

  group('compactPoints', () {
    test('formats compact points representation', () {
      expect(compactPoints(950), '950');
      expect(compactPoints(1000), '1K');
      expect(compactPoints(1234), '1.2K');
      expect(compactPoints(12345), '12K');
      expect(compactPoints(3400000), '3.4M');
    });
  });

  group('ChannelPointsController and channelRewardsProvider', () {
    test('signed out: balance future is null and rewards are empty', () async {
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(null),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      container.listen(channelRewardsProvider('a'), (_, _) {});

      final balance = await container.read(channelPointsProvider('a').future);
      expect(balance, isNull);

      final rewards = await container.read(channelRewardsProvider('a').future);
      expect(rewards, isEmpty);
    });

    test('rewards provider drops disabled rewards', () async {
      final fake = _FakeChannelPointsSource(
        rewardsList: const [
          ChannelReward(id: 'r1', title: 'R1', cost: 10, isEnabled: true),
          ChannelReward(id: 'r2', title: 'R2', cost: 20, isEnabled: false),
          ChannelReward(id: 'r3', title: 'R3', cost: 30, isEnabled: true),
        ],
      );
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelRewardsProvider('a'), (_, _) {});
      final rewards = await container.read(channelRewardsProvider('a').future);
      expect(rewards.map((r) => r.id).toList(), ['r1', 'r3']);
    });

    test('redeem with inputRequired and blank message returns prompt error', () async {
      final fake = _FakeChannelPointsSource();
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      await container.read(channelPointsProvider('a').future);

      const reward = ChannelReward(
        id: 'r1',
        title: 'Ask',
        cost: 50,
        inputRequired: true,
      );
      final controller = container.read(channelPointsProvider('a').notifier);
      final res1 = await controller.redeem(
        reward,
        message: '',
      );
      expect(res1, 'This reward needs a message.');

      final res2 = await controller.redeem(
        reward,
        message: '   ',
      );
      expect(res2, 'This reward needs a message.');
      expect(fake.redeems, isEmpty);
    });

    test('redeem success updates balance and passes parameters', () async {
      final fake = _FakeChannelPointsSource(balanceValue: 100);
      fake.onRedeem = (_, _, _, _) async {
        fake.balanceValue = 70;
      };
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      final initial = await container.read(channelPointsProvider('a').future);
      expect(initial, 100);

      const reward = ChannelReward(
        id: 'r1',
        title: 'Hydrate',
        cost: 30,
      );
      final controller = container.read(channelPointsProvider('a').notifier);
      final error = await controller.redeem(
        reward,
        message: '  please drink  ',
      );
      expect(error, isNull);
      expect(fake.redeems.length, 1);
      expect(fake.redeems.first.$1, 'a');
      expect(fake.redeems.first.$2, 'r1');
      expect(fake.redeems.first.$3.length, 26);
      expect(fake.redeems.first.$4, 'please drink');

      await pumpEventQueue();
      final current = container.read(channelPointsProvider('a')).value;
      expect(current, 70);
    });

    test('redeem failure returns exception message', () async {
      final fake = _FakeChannelPointsSource(balanceValue: 10);
      fake.onRedeem = (_, _, _, _) async {
        throw const ChannelPointsException('Not enough points');
      };
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      await container.read(channelPointsProvider('a').future);

      const reward = ChannelReward(
        id: 'r1',
        title: 'Costly',
        cost: 100,
      );
      final controller = container.read(channelPointsProvider('a').notifier);
      final error = await controller.redeem(
        reward,
      );
      expect(error, 'Not enough points');
      expect(fake.redeems.single.$3.length, 26);
    });

    test('a failed redeem keeps its transaction id; a success replaces it', () async {
      var callCount = 0;
      final fake = _FakeChannelPointsSource();
      fake.onRedeem = (_, _, _, _) async {
        callCount++;
        if (callCount == 1) {
          throw const ChannelPointsException('lost');
        }
      };
      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      await container.read(channelPointsProvider('a').future);

      const reward = ChannelReward(
        id: 'r1',
        title: 'Hydrate',
        cost: 10,
      );
      final controller = container.read(channelPointsProvider('a').notifier);
      final first = await controller.redeem(reward);
      expect(first, 'lost');

      final second = await controller.redeem(reward);
      expect(second, isNull);
      expect(fake.redeems[0].$3, fake.redeems[1].$3);

      final third = await controller.redeem(reward);
      expect(third, isNull);
      expect(fake.redeems[2].$3, isNot(equals(fake.redeems[1].$3)));
    });

    test('a second redeem while one is in flight is refused', () async {
      final completer = Completer<void>();
      final fake = _FakeChannelPointsSource();
      fake.onRedeem = (_, _, _, _) => completer.future;

      final container = ProviderContainer(
        overrides: [
          channelPointsSourceProvider.overrideWithValue(fake),
        ],
      );
      addTearDown(container.dispose);

      container.listen(channelPointsProvider('a'), (_, _) {});
      await container.read(channelPointsProvider('a').future);

      const reward = ChannelReward(
        id: 'r1',
        title: 'Hydrate',
        cost: 10,
      );
      final controller = container.read(channelPointsProvider('a').notifier);
      final first = controller.redeem(reward);
      expect(
        await controller.redeem(reward),
        'A redeem is already in progress.',
      );
      completer.complete();
      expect(await first, isNull);
      expect(fake.redeems.length, 1);
    });
  });
}
