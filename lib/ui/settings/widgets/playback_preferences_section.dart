import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../domain/models/preferences.dart';
import 'cookie_file_field.dart';
import 'managed_browser_panel.dart';
import 'settings_layout.dart';

/// The playback preferences.
///
/// Most take effect on the next video you open rather than reaching into tabs
/// that are already playing — pulling a running stream out from under someone
/// to apply a setting is worse than waiting for the next one. Cache is the
/// exception: it applies immediately, because it is the one knob you turn
/// *because* of what is happening on screen right now.
class PlaybackPreferencesSection extends ConsumerWidget {
  const PlaybackPreferencesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(preferencesProvider);
    final controller = ref.read(preferencesProvider.notifier);
    final theme = Theme.of(context);

    return SettingsSection(
      title: 'Playback preferences',
      children: [
        SettingsField(
          label: 'Maximum quality',
          hint:
              'Applied when a video opens. Higher tiers cost bandwidth as '
              'much as decode: 4K VP9 runs around 17 Mbps.',
          child: DropdownMenu<int?>(
            initialSelection: prefs.maxHeight,
            onSelected: controller.setMaxHeight,
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              const DropdownMenuEntry(value: null, label: 'Best available'),
              for (final height in Preferences.offeredHeights)
                DropdownMenuEntry(value: height, label: '${height}p'),
            ],
          ),
        ),
        SettingsField(
          label: 'Audio language',
          hint:
              'YouTube ships dubs as extra audio tracks and does not always '
              'default to the original. A video without the language you pick '
              'falls back to its original.',
          child: DropdownMenu<String?>(
            initialSelection: prefs.audioLanguage,
            onSelected: controller.setAudioLanguage,
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              const DropdownMenuEntry(value: null, label: 'Original audio'),
              for (final entry in Preferences.offeredLanguages.entries)
                DropdownMenuEntry(value: entry.key, label: entry.value),
            ],
          ),
        ),
        SettingsField(
          label: 'Browser cookies',
          hint:
              "Signs yt-dlp in, which is what unlocks member-only formats "
              "such as 1080p Premium. Leave on None to stay anonymous.",
          child: DropdownMenu<String?>(
            initialSelection: prefs.cookieSource,
            onSelected: controller.setCookieSource,
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: const [
              DropdownMenuEntry(value: null, label: 'None (anonymous)'),
              DropdownMenuEntry(
                value: Preferences.managedBrowser,
                label: 'Use LibreWolf (recommended)',
              ),
              DropdownMenuEntry(
                value: Preferences.cookieFileSource,
                label: 'Bring your own cookies',
              ),
            ],
          ),
        ),
        if (prefs.cookieSource == Preferences.managedBrowser)
          const ManagedBrowserPanel(),
        if (prefs.cookieSource == Preferences.cookieFileSource)
          const CookieFileField(),
        SettingsField(
          label: 'Cache',
          hint:
              'How much of a video to keep, centred on where you are — half '
              'read ahead, half kept behind — so seeking either way reuses '
              'what was already downloaded. Held in memory at the bitrate of '
              'the stream: a minute of 4K is around 210 MB, per tab, and '
              'Unlimited has no ceiling at all. Applies straight away. Live '
              'streams are not cached; they are kept at the edge instead.',
          child: DropdownMenu<Duration?>(
            initialSelection: prefs.cacheWindow,
            onSelected: controller.setCacheWindow,
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final window in Preferences.offeredCacheWindow)
                DropdownMenuEntry(
                  value: window,
                  label: Preferences.cacheWindowLabel(window),
                ),
            ],
          ),
        ),
        SettingsField(
          label: 'Buffer before playing',
          hint:
              'How much to hold before the picture starts, so a video opens '
              'with something in hand instead of decoding the first frame '
              'that arrives. The same threshold applies again if playback '
              'runs dry mid-video. Live streams ignore it — waiting would '
              'only put them further behind.',
          child: DropdownMenu<Duration>(
            initialSelection: prefs.startBuffer,
            onSelected: (value) {
              if (value != null) controller.setStartBuffer(value);
            },
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final ahead in Preferences.offeredStartBuffer)
                DropdownMenuEntry(
                  value: ahead,
                  label: Preferences.startBufferLabel(ahead),
                ),
            ],
          ),
        ),
        SettingsField(
          label: 'Low latency (Kick)',
          hint:
              'Plays Kick broadcasts a few seconds behind the streamer, as '
              "Kick's own player does, by reading segments while they are "
              'still being made. Off, a broadcast runs ten seconds or more '
              'behind but has more in hand when the connection hiccups. '
              'Applies to the next channel you open.',
          child: Switch(
            value: prefs.kickLowLatency,
            onChanged: controller.setKickLowLatency,
          ),
        ),
        SettingsField(
          label: 'Max bandwidth (Kick)',
          hint:
              'A hard ceiling on how fast Kick video is downloaded. '
              'Segments normally arrive in bursts far above the stream rate '
              '(about 8.4 Mbps), which shows as spikes of 100 Mbps; with a '
              'cap they are paced through a local proxy. Below the stream '
              'rate the picture will stall. Applies within a few seconds.',
          child: DropdownMenu<int?>(
            initialSelection: prefs.kickMaxMbps,
            onSelected: controller.setKickMaxMbps,
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final mbps in Preferences.offeredKickMaxMbps)
                DropdownMenuEntry(
                  value: mbps,
                  label: Preferences.kickMaxMbpsLabel(mbps),
                ),
            ],
          ),
        ),
        SettingsField(
          label: 'Default volume',
          hint:
              'Where a newly opened tab starts. Tabs already open keep '
              'whatever they are set to.',
          child: Row(
            children: [
              SizedBox(
                width: 220,
                child: Slider(
                  value: prefs.defaultVolume,
                  onChanged: controller.setDefaultVolume,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(prefs.defaultVolume * 100).round()}%',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
