/// One of a channel's channel-points rewards.
final class ChannelReward {
  const ChannelReward({
    required this.id,
    required this.title,
    required this.cost,
    this.description,
    this.color,
    this.isEnabled = true,
    this.isPaused = false,
    this.inputRequired = false,
    this.prompt,
  });

  /// Reads a reward as Kick's `/api/v2/channels/<slug>/rewards` writes it,
  /// and as kicksdk's `parseRewards` passes it on (same keys). Null when a
  /// required field is missing.
  static ChannelReward? fromJson(Map<String, Object?> j) {
    final id = j['id'];
    final title = j['title'];
    final cost = j['cost'];
    if (id is! String || title is! String || cost is! num) return null;

    String? nonEmptyTrimmed(Object? value) {
      if (value is! String) return null;
      final trimmed = value.trim();
      return trimmed.isEmpty ? null : trimmed;
    }

    return ChannelReward(
      id: id,
      title: title,
      cost: cost.toInt(),
      description: nonEmptyTrimmed(j['description']),
      color: nonEmptyTrimmed(j['background_color']),
      isEnabled: j['is_enabled'] == null ? true : j['is_enabled'] == true,
      isPaused: j['is_paused'] == true,
      inputRequired: j['is_user_input_required'] == true,
      prompt: nonEmptyTrimmed(j['prompt']),
    );
  }

  final String id;
  final String title;
  final int cost;
  final String? description;

  /// `#RRGGBB` as Kick sends it.
  final String? color;
  final bool isEnabled;
  final bool isPaused;
  final bool inputRequired;
  final String? prompt;
}
