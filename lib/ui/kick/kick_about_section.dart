import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_channel_about.dart';
import 'kick_data.dart';
import 'kick_theme.dart';

/// What kick.com shows under the stream: name and follower total, the
/// streamer's socials, the bio, then their cards (Donate, Rules...).
///
/// [fallbackBio] is the one the player already resolved, shown while the rest
/// loads and kept if the About request fails. [onOpenLink] is the platform's
/// way of opening a URL outside the app.
class KickAboutSection extends ConsumerWidget {
  const KickAboutSection({
    required this.channel,
    required this.fallbackBio,
    required this.onOpenLink,
    super.key,
  });

  final String channel;
  final String? fallbackBio;
  final void Function(Uri url) onOpenLink;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final about = ref.watch(kickChannelAboutProvider(channel)).value;
    final bio = about?.bio ?? fallbackBio;
    final followers = about?.followers;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: kickSurface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SelectionArea(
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
                            text: compactCount(followers),
                            style: const TextStyle(
                              color: kickGreen,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const TextSpan(
                            text: ' Followers',
                            style: TextStyle(color: kickMuted),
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
                        onPressed: () => onOpenLink(s.url),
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
                    children: [
                      for (final card in about.cards)
                        _Card(card: card, onOpenLink: onOpenLink),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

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
  const _Card({required this.card, required this.onOpenLink});

  final KickChannelCard card;
  final void Function(Uri url) onOpenLink;

  @override
  Widget build(BuildContext context) {
    final link = card.link;
    return SizedBox(
      width: 320,
      child: InkWell(
        onTap: link == null ? null : () => onOpenLink(link),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (card.imageUrl case final image?)
              Image.network(
                '$image',
                width: 320,
                cacheWidth: (320 * MediaQuery.devicePixelRatioOf(context))
                    .ceil(),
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
