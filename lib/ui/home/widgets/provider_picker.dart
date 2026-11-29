import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/media_ref.dart';
import '../../../domain/models/tab_route.dart';
import '../../shell/controllers/navigation_controller.dart';

/// Provider selection landing view shown when opening a new tab.
class ProviderPickerView extends ConsumerWidget {
  const ProviderPickerView({required this.tabId, super.key});

  final int tabId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Choose a platform',
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Select a provider to start watching, or paste a link in the field above.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 32),
              LayoutBuilder(
                builder: (context, constraints) {
                  final isNarrow = constraints.maxWidth < 560;

                  final youtubeCard = _ProviderCard(
                    title: 'YouTube',
                    subtitle: 'Videos, music and live streams',
                    badge: Container(
                      width: 52,
                      height: 38,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF0000),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.play_arrow_rounded,
                        color: Colors.white,
                        size: 32,
                      ),
                    ),
                    backgroundColor: theme.colorScheme.surfaceContainer,
                    borderColor: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.5,
                    ),
                    hoverColor: const Color(0xFFFF0000).withValues(alpha: 0.08),
                    focusColor: const Color(0xFFFF0000).withValues(alpha: 0.16),
                    onTap: () {
                      ref
                          .read(navigationProvider(tabId).notifier)
                          .go(const ProviderHomeRoute(MediaSite.youtube));
                    },
                  );

                  final kickCard = _ProviderCard(
                    title: 'Kick',
                    subtitle: 'Live streams and communities',
                    badge: Container(
                      width: 52,
                      height: 38,
                      decoration: BoxDecoration(
                        color: Colors.black,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: const Color(0xFF53FC18),
                          width: 1.5,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: const Text(
                        'K',
                        style: TextStyle(
                          color: Color(0xFF53FC18),
                          fontWeight: FontWeight.w900,
                          fontSize: 22,
                          letterSpacing: -1,
                        ),
                      ),
                    ),
                    backgroundColor: const Color(0xFF181B1F),
                    borderColor: const Color(0xFF24272C),
                    hoverColor: const Color(0xFF53FC18).withValues(alpha: 0.08),
                    focusColor: const Color(0xFF53FC18).withValues(alpha: 0.16),
                    onTap: () {
                      ref
                          .read(navigationProvider(tabId).notifier)
                          .go(const ProviderHomeRoute(MediaSite.kick));
                    },
                  );

                  if (isNarrow) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        youtubeCard,
                        const SizedBox(height: 16),
                        kickCard,
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: youtubeCard),
                      const SizedBox(width: 16),
                      Expanded(child: kickCard),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProviderCard extends StatelessWidget {
  const _ProviderCard({
    required this.title,
    required this.subtitle,
    required this.badge,
    required this.backgroundColor,
    required this.borderColor,
    required this.hoverColor,
    required this.focusColor,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final Widget badge;
  final Color backgroundColor;
  final Color borderColor;
  final Color hoverColor;
  final Color focusColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Material(
      color: backgroundColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        hoverColor: hoverColor,
        focusColor: focusColor,
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              badge,
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
