/// Kick account menu popover and contents: profile card, level progress,
/// streaks, navigation links, drops badge, and sign out.
/// Shared by desktop and web builds; web-safe (no dart:io/ffi/services).
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/kick_gamification.dart';
import 'kick_theme.dart';

/// Account pages Viewmux has no screen for; they open on kick.com.
enum KickAccountLink {
  creatorDashboard(
    'Creator dashboard',
    Icons.space_dashboard_outlined,
    'https://dashboard.kick.com',
  ),
  subscriptions(
    'Subscriptions',
    Icons.star_border,
    'https://kick.com/transactions/subscriptions',
  ),
  collectibles(
    'Collectibles',
    Icons.style_outlined,
    'https://kick.com/collectibles',
  ),
  displayLanguage(
    'Display language',
    Icons.translate,
    'https://kick.com/settings/preferences',
  );

  const KickAccountLink(this.label, this.icon, this._url);
  final String label;
  final IconData icon;
  final String _url;

  Uri get url => Uri.parse(_url);
}

/// Where "Drops & rewards" goes until a native rewards screen exists.
final kickDropsUrl = Uri.parse('https://kick.com/drops/rewards');

/// The Kick account menu panel.
class KickAccountMenu extends StatelessWidget {
  const KickAccountMenu({
    super.key,
    required this.username,
    this.avatarUrl,
    required this.level,
    required this.streak,
    required this.onDismiss,
    this.onViewChannel,
    required this.onOpenLink,
    required this.onDrops,
    this.dropsCount,
    this.onSettings,
    this.extraAction,
    required this.onSignOut,
  });

  final String username;
  final String? avatarUrl;
  final AsyncValue<KickLevel?> level;
  final AsyncValue<KickStreak?> streak;
  final VoidCallback onDismiss;
  final VoidCallback? onViewChannel;
  final ValueChanged<KickAccountLink> onOpenLink;
  final VoidCallback onDrops;
  final int? dropsCount;
  final VoidCallback? onSettings;
  final ({String label, IconData icon, VoidCallback onTap})? extraAction;
  final VoidCallback onSignOut;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 320,
      child: Material(
        color: kickPage,
        elevation: 8,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(12)),
          side: BorderSide(color: kickLine),
        ),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _ProfileCard(
                  username: username,
                  avatarUrl: avatarUrl,
                  level: level,
                ),
                if (streak.isLoading ||
                    (streak.hasValue && streak.value != null)) ...[
                  const SizedBox(height: 8),
                  _StreakCard(streak: streak),
                ],
                if (onViewChannel != null) ...[
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: () {
                      onDismiss();
                      onViewChannel!();
                    },
                    style: FilledButton.styleFrom(
                      backgroundColor: kickSurface,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(40),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text('View your channel'),
                  ),
                ],
                const SizedBox(height: 4),
                _MenuRow(
                  icon: KickAccountLink.creatorDashboard.icon,
                  label: KickAccountLink.creatorDashboard.label,
                  trailing: const Icon(
                    Icons.open_in_new,
                    size: 14,
                    color: kickMuted,
                  ),
                  onTap: () {
                    onDismiss();
                    onOpenLink(KickAccountLink.creatorDashboard);
                  },
                ),
                _MenuRow(
                  icon: KickAccountLink.subscriptions.icon,
                  label: KickAccountLink.subscriptions.label,
                  trailing: const Icon(
                    Icons.open_in_new,
                    size: 14,
                    color: kickMuted,
                  ),
                  onTap: () {
                    onDismiss();
                    onOpenLink(KickAccountLink.subscriptions);
                  },
                ),
                _MenuRow(
                  icon: Icons.redeem,
                  label: 'Drops & rewards',
                  onTap: () {
                    onDismiss();
                    onDrops();
                  },
                  labelSuffix: (dropsCount != null && dropsCount! > 0)
                      ? Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(color: kickGreen),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            '$dropsCount',
                            style: const TextStyle(
                              color: kickGreen,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        )
                      : null,
                ),
                _MenuRow(
                  icon: KickAccountLink.collectibles.icon,
                  label: KickAccountLink.collectibles.label,
                  trailing: const Icon(
                    Icons.open_in_new,
                    size: 14,
                    color: kickMuted,
                  ),
                  onTap: () {
                    onDismiss();
                    onOpenLink(KickAccountLink.collectibles);
                  },
                ),
                _MenuRow(
                  icon: KickAccountLink.displayLanguage.icon,
                  label: KickAccountLink.displayLanguage.label,
                  trailing: const Icon(
                    Icons.open_in_new,
                    size: 14,
                    color: kickMuted,
                  ),
                  onTap: () {
                    onDismiss();
                    onOpenLink(KickAccountLink.displayLanguage);
                  },
                ),
                if (onSettings != null)
                  _MenuRow(
                    icon: Icons.settings_outlined,
                    label: 'Settings',
                    onTap: () {
                      onDismiss();
                      onSettings!();
                    },
                  ),
                if (extraAction != null)
                  _MenuRow(
                    icon: extraAction!.icon,
                    label: extraAction!.label,
                    onTap: () {
                      onDismiss();
                      extraAction!.onTap();
                    },
                  ),
                const Divider(color: kickLine),
                _MenuRow(
                  icon: Icons.logout,
                  label: 'Sign out',
                  onTap: () {
                    onDismiss();
                    onSignOut();
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.username,
    this.avatarUrl,
    required this.level,
  });

  final String username;
  final String? avatarUrl;
  final AsyncValue<KickLevel?> level;

  @override
  Widget build(BuildContext context) {
    final lvl = level.value;
    final hasLevelData = lvl != null;
    final pct = hasLevelData ? (lvl.progress * 100).floor() : 0;

    // Badge takes priority over avatar for the profile card when present.
    final imageUrl =
        (hasLevelData && lvl.badgeUrl != null && lvl.badgeUrl!.isNotEmpty)
        ? lvl.badgeUrl
        : avatarUrl;
    final fallbackLetter = username.trim().isNotEmpty
        ? username.trim().substring(0, 1).toUpperCase()
        : '';

    final showRing = level.isLoading || hasLevelData;

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: DecoratedBox(
        decoration: const BoxDecoration(color: kickSurface),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              height: hasLevelData ? 136 : 130,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topCenter,
                children: [
                  // Banner (height 64)
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 64,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            kickGreen.withValues(alpha: 0.35),
                            kickSurface,
                          ],
                        ),
                      ),
                      child: Stack(
                        children: [
                          if (hasLevelData)
                            Positioned(
                              top: 4,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: kickPage,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: '$pct%',
                                        style: const TextStyle(
                                          color: kickGreen,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      TextSpan(
                                        text: ' towards Lvl ${lvl.level + 1}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),

                  // Portrait at top: 38, below the percent pill
                  Positioned(
                    top: 38,
                    child: SizedBox(
                      width: 88,
                      height: 88,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          if (showRing)
                            SizedBox(
                              width: 88,
                              height: 88,
                              child: CircularProgressIndicator(
                                strokeWidth: 5,
                                color: kickGreen,
                                backgroundColor: kickLine,
                                value: level.isLoading ? null : lvl?.progress,
                                semanticsLabel: 'Level progress',
                                semanticsValue:
                                    (!level.isLoading && lvl != null)
                                    ? '$pct%'
                                    : null,
                              ),
                            ),
                          CircleAvatar(
                            radius: 36,
                            backgroundColor: kickPage,
                            foregroundImage:
                                (imageUrl != null && imageUrl.isNotEmpty)
                                ? NetworkImage(imageUrl)
                                : null,
                            child: Text(
                              fallbackLetter,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Under the portrait when level data: small pill "Lvl ${level}"
                  if (hasLevelData)
                    Positioned(
                      top: 116,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: kickGreen,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Lvl ${lvl.level}',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                username,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: 4),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Text(
                'Level up by watching streams and showcase your global badge everywhere you chat on Kick.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kickMuted, fontSize: 13),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StreakCard extends StatelessWidget {
  const _StreakCard({required this.streak});

  final AsyncValue<KickStreak?> streak;

  @override
  Widget build(BuildContext context) {
    final stk = streak.value;
    if (!streak.isLoading && stk == null) {
      return const SizedBox.shrink();
    }

    return Container(
      decoration: BoxDecoration(
        color: kickSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text(
                'Streaks',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Spacer(),
              if (stk != null) ...[
                _StreakChip(
                  icon: Icons.local_fire_department,
                  text: 'x${stk.current}',
                  color: kickGreen,
                  tooltip: 'Days in a row',
                ),
                const SizedBox(width: 6),
                _StreakChip(
                  icon: Icons.bolt,
                  text: '${stk.recharges}',
                  color: const Color(0xff4fc3f7),
                  tooltip: 'Streak recharges',
                ),
              ],
            ],
          ),
          if (streak.isLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: LinearProgressIndicator(
                color: kickGreen,
                backgroundColor: kickLine,
              ),
            )
          else if (stk != null) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                for (final day in stk.days)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Semantics(
                        label: 'Day ${day.number}: ${day.status.name}',
                        excludeSemantics: true,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Transform(
                              transform: Matrix4.skewX(-0.35),
                              alignment: Alignment.center,
                              child: Container(
                                height: 18,
                                decoration: switch (day.status) {
                                  KickStreakDayStatus.claimed =>
                                    const BoxDecoration(color: kickGreen),
                                  KickStreakDayStatus.recharged =>
                                    BoxDecoration(
                                      color: kickGreen.withValues(alpha: 0.55),
                                    ),
                                  KickStreakDayStatus.pending => BoxDecoration(
                                    color: Colors.transparent,
                                    border: Border.all(
                                      color: kickGreen,
                                      width: 1.5,
                                    ),
                                  ),
                                  KickStreakDayStatus.future =>
                                    const BoxDecoration(color: kickLine),
                                },
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                '${day.number}',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const Divider(color: kickLine, height: 20),
          const Row(
            children: [
              Icon(Icons.info_outline, size: 16, color: kickMuted),
              SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Maintain your streak by claiming the daily reward',
                  style: TextStyle(color: kickMuted, fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StreakChip extends StatelessWidget {
  const _StreakChip({
    required this.icon,
    required this.text,
    required this.color,
    required this.tooltip,
  });

  final IconData icon;
  final String text;
  final Color color;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: kickPage,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              text,
              style: TextStyle(
                color: color,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.trailing,
    this.labelSuffix,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Widget? trailing;
  final Widget? labelSuffix;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: Colors.white),
            const SizedBox(width: 12),
            Expanded(
              child: labelSuffix == null
                  ? Text(
                      label,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 15),
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            label,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        labelSuffix!,
                      ],
                    ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

/// Anchors the Kick account menu panel under a button.
class KickAccountPopover extends StatefulWidget {
  const KickAccountPopover({
    super.key,
    required this.anchorBuilder,
    required this.menuBuilder,
  });

  /// The button; call `toggle` from its onPressed.
  final Widget Function(BuildContext context, VoidCallback toggle)
  anchorBuilder;

  /// The panel; call `close` to dismiss (pass it as KickAccountMenu.onDismiss).
  final Widget Function(BuildContext context, VoidCallback close) menuBuilder;

  @override
  State<KickAccountPopover> createState() => _KickAccountPopoverState();
}

class _KickAccountPopoverState extends State<KickAccountPopover> {
  final _controller = OverlayPortalController();
  final _link = LayerLink();
  final _group = Object();

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _controller,
        overlayChildBuilder: (overlayContext) {
          // Room left under the anchor, so the panel scrolls instead of running off the window.
          final anchor = context.findRenderObject() as RenderBox?;
          final anchorBottom = anchor != null && anchor.hasSize
              ? anchor.localToGlobal(Offset(0, anchor.size.height)).dy
              : 0.0;
          final maxHeight = math.max(
            0.0,
            MediaQuery.sizeOf(overlayContext).height - anchorBottom - 16,
          );
          return CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.bottomRight,
            followerAnchor: Alignment.topRight,
            offset: const Offset(0, 8),
            child: Align(
              alignment: Alignment.topRight, // pins the panel's top-right corner under the anchor's bottom-right
              child: TapRegion(
                groupId: _group,
                onTapOutside: (_) => _controller.hide(),
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.escape):
                        _controller.hide,
                  },
                  child: FocusScope(
                    autofocus: true,
                    child: Semantics(
                      container: true,
                      label: 'Account menu',
                      explicitChildNodes: true,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: maxHeight),
                        child: widget.menuBuilder(
                          overlayContext,
                          _controller.hide,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
        child: TapRegion(
          groupId: _group,
          child: widget.anchorBuilder(context, _controller.toggle),
        ),
      ),
    );
  }
}
