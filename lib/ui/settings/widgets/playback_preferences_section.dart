import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/preferences.dart';
import '../../../domain/models/cache_limit.dart';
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
          label: 'Cache time per video',
          hint:
              'How far ahead each recorded video can buffer. The shared '
              'size budget can shorten this. Live streams are unchanged.',
          child: DropdownMenu<Duration>(
            initialSelection: prefs.cacheLimit.window ?? Duration.zero,
            onSelected: (value) {
              if (value != null) {
                controller.setCacheTime(value == Duration.zero ? null : value);
              }
            },
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final window in {
                ...CacheLimit.offeredWindows,
                prefs.cacheLimit.window,
              })
                DropdownMenuEntry(
                  value: window ?? Duration.zero,
                  label: CacheLimit.timeLabel(window),
                ),
            ],
          ),
        ),
        SettingsField(
          label: 'Cache size across tabs',
          hint:
              'Estimated read-ahead budget shared by tabs with recorded '
              'videos, including paused tabs. This does not cap total app '
              'memory. Only when both limits are Unlimited can the cache '
              'retain video you already watched.',
          child: DropdownMenu<int>(
            initialSelection: prefs.cacheLimit.megabytes ?? 0,
            onSelected: (value) {
              if (value != null) {
                controller.setCacheSize(value == 0 ? null : value);
              }
            },
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final mb in {
                ...CacheLimit.offeredMegabytes,
                prefs.cacheLimit.megabytes,
              })
                DropdownMenuEntry(
                  value: mb ?? 0,
                  label: CacheLimit.sizeLabel(mb),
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
          label: 'Latency target (Kick)',
          hint:
              'How close to the live edge a Kick broadcast is kept. Playback '
              'speeds up a little (up to 1.5x) while it is further behind '
              'than this, then returns to normal. If catching up ever makes '
              'it stall, the target is raised for that stream so it settles '
              'at what the connection can hold.',
          child: DropdownMenu<Duration>(
            initialSelection: prefs.kickLatencyTarget,
            onSelected: (value) {
              if (value != null) controller.setKickLatencyTarget(value);
            },
            textStyle: theme.textTheme.bodySmall,
            dropdownMenuEntries: [
              for (final target in Preferences.offeredKickLatencyTargets)
                DropdownMenuEntry(
                  value: target,
                  label: '${target.inSeconds} s',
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
          label: 'Rewind (Kick)',
          hint:
              'Keeps the last minute of a Kick broadcast in memory (tens of '
              'MB) so you can step back up to 45 seconds from the speed '
              'menu. Needs no account. Applies to the next channel you open.',
          child: Switch(
            value: prefs.kickRewind,
            onChanged: controller.setKickRewind,
          ),
        ),
        SettingsField(
          label: 'Hardware acceleration',
          hint:
              'Decodes video on the GPU. Turn it off if the picture is '
              'corrupted, green or black; software decoding works everywhere '
              'but uses far more CPU, especially at 4K. Applies to the next '
              'video you open.',
          child: Switch(
            value: prefs.hardwareDecoding,
            onChanged: controller.setHardwareDecoding,
          ),
        ),
        SettingsField(
          label: 'Max bandwidth',
          hint:
              'A hard ceiling on how fast video is downloaded, for Kick and '
              'YouTube together. Streams normally arrive in bursts far above '
              'their own rate, which shows as spikes of 100 Mbps; with a cap '
              'they are paced through a local proxy. Below a stream\'s own '
              'rate the picture will stall. Applies to the next video you '
              'open (Kick channels already playing pick it up within a few '
              'seconds).',
          child: const _BandwidthField(),
        ),
        SettingsField(
          label: 'Show KickTracker stats',
          hint:
              'Viewer history, recent streams and an hour-by-hour heatmap '
              'under a Kick channel, from KickTracker (a separate site that '
              'records the channels it tracks). Nothing is asked of it until '
              'you open the section; off, it is never asked.',
          child: Switch(
            value: prefs.kickTrackerStats,
            onChanged: controller.setKickTrackerStats,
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

/// A preset list plus a free-form Mbps value. View-local state because
/// "Custom" is a mode of the field, not a value: typing 12 is the same
/// preference as picking 12.
class _BandwidthField extends ConsumerStatefulWidget {
  const _BandwidthField();

  @override
  ConsumerState<_BandwidthField> createState() => _BandwidthFieldState();
}

class _BandwidthFieldState extends ConsumerState<_BandwidthField> {
  static const _custom = -1;
  static const _fallbackMbps = 12;

  late bool _isCustom;
  late final TextEditingController _text;

  @override
  void initState() {
    super.initState();
    final mbps = ref.read(preferencesProvider).maxMbps;
    _isCustom = mbps != null && !Preferences.offeredMaxMbps.contains(mbps);
    _text = TextEditingController(text: mbps?.toString() ?? '');
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _select(int? value) {
    final controller = ref.read(preferencesProvider.notifier);
    if (value == _custom) {
      final current = ref.read(preferencesProvider).maxMbps;
      setState(() => _isCustom = true);
      _text.text = '${current ?? _fallbackMbps}';
      controller.setMaxMbps(current ?? _fallbackMbps);
    } else {
      setState(() => _isCustom = false);
      controller.setMaxMbps(value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mbps = ref.watch(preferencesProvider).maxMbps;
    final style = Theme.of(context).textTheme.bodySmall;
    return Row(
      children: [
        DropdownMenu<int?>(
          initialSelection: _isCustom ? _custom : mbps,
          onSelected: _select,
          textStyle: style,
          dropdownMenuEntries: [
            for (final preset in Preferences.offeredMaxMbps)
              DropdownMenuEntry(
                value: preset,
                label: Preferences.maxMbpsLabel(preset),
              ),
            const DropdownMenuEntry(value: _custom, label: 'Custom…'),
          ],
        ),
        if (_isCustom) ...[
          const SizedBox(width: 12),
          SizedBox(
            width: 80,
            child: TextField(
              controller: _text,
              style: style,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: const InputDecoration(isDense: true),
              // Zero or empty would be "no cap" by accident; ignore until
              // there is a real number.
              onChanged: (text) {
                final value = int.tryParse(text);
                if (value != null && value > 0) {
                  ref.read(preferencesProvider.notifier).setMaxMbps(value);
                }
              },
            ),
          ),
          const SizedBox(width: 8),
          Text('Mbps', style: style),
        ],
      ],
    );
  }
}
