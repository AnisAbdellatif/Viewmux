import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../data/services/external_url.dart';
import '../../../domain/models/kick_channel_about.dart';

const _surface = Color(0xff181b1f);
const _green = Color(0xff53fc18);
const _muted = Color(0xffa9adb5);

/// What kick.com shows under the stream: name and follower total, the
/// streamer's socials, the bio, then their cards (Donate, Rules...).
///
/// [fallbackBio] is the one the player already resolved, shown while the rest
/// loads and kept if the About request fails.
class KickAboutSection extends ConsumerWidget {
  const KickAboutSection({
    required this.channel,
    required this.fallbackBio,
    super.key,
  });

  final String channel;
  final String? fallbackBio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final about = ref.watch(kickChannelAboutProvider(channel)).value;
    final bio = about?.bio ?? fallbackBio;
    final followers = about?.followers;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'About $channel',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (followers != null)
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: _compact(followers),
                          style: const TextStyle(
                            color: _green,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const TextSpan(
                          text: ' Followers',
                          style: TextStyle(color: _muted),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            if (about != null && about.socials.isNotEmpty) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in about.socials)
                    TextButton.icon(
                      onPressed: () => openExternalUrl(s.url),
                      icon: Icon(_icon(s.network), size: 18),
                      label: Text(s.handle),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Text(
              bio == null || bio.trim().isEmpty
                  ? 'No channel description available.'
                  : bio,
            ),
            if (about != null && about.cards.isNotEmpty) ...[
              const SizedBox(height: 24),
              Align(
                child: Wrap(
                  spacing: 24,
                  runSpacing: 24,
                  children: [for (final card in about.cards) _Card(card: card)],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  static String _compact(int n) => switch (n) {
    >= 1000000 => '${(n / 1000000).toStringAsFixed(1)}M',
    >= 1000 => '${(n / 1000).toStringAsFixed(1)}K',
    _ => '$n',
  }.replaceFirst('.0', '');

  static IconData _icon(KickSocialNetwork n) => switch (n) {
    KickSocialNetwork.instagram => Icons.camera_alt_outlined,
    KickSocialNetwork.youtube => Icons.smart_display_outlined,
    KickSocialNetwork.discord => Icons.forum_outlined,
    KickSocialNetwork.tiktok => Icons.music_note_outlined,
    KickSocialNetwork.twitter => Icons.alternate_email,
    KickSocialNetwork.facebook => Icons.thumb_up_alt_outlined,
  };
}

class _Card extends StatelessWidget {
  const _Card({required this.card});

  final KickChannelCard card;

  @override
  Widget build(BuildContext context) {
    final link = card.link;
    return SizedBox(
      width: 320,
      child: InkWell(
        onTap: link == null ? null : () => openExternalUrl(link),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (card.imageUrl case final image?)
              Image.network(
                '$image',
                width: 320,
                fit: BoxFit.fitWidth,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            if (card.title case final title? when title.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            if (card.description case final text? when text.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(text),
              ),
          ],
        ),
      ),
    );
  }
}
