import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/resource_usage.dart';
import '../controllers/resource_monitor_controller.dart';
import '../format.dart';

OverlayEntry? _open;

/// Opens the monitor as a floating window over the app, or closes it if it is
/// already open. Not a dialog: a dialog would block the player, and the point
/// is to watch the figures move while a video plays. Being an overlay entry it
/// lives under the app's ProviderScope, and removing it unmounts the panel,
/// which is what stops the sampling.
void toggleResourceMonitor(BuildContext context) {
  final open = _open;
  if (open != null) {
    open.remove();
    open.dispose();
    _open = null;
    return;
  }
  final entry = OverlayEntry(
    builder: (context) => _FloatingMonitor(
      onClose: () {
        _open?.remove();
        _open?.dispose();
        _open = null;
      },
    ),
  );
  _open = entry;
  Overlay.of(context, rootOverlay: true).insert(entry);
}

class _FloatingMonitor extends StatefulWidget {
  const _FloatingMonitor({required this.onClose});

  final VoidCallback onClose;

  @override
  State<_FloatingMonitor> createState() => _FloatingMonitorState();
}

class _FloatingMonitorState extends State<_FloatingMonitor> {
  static const _width = 680.0;
  Offset _offset = const Offset(24, 64);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final screen = MediaQuery.sizeOf(context);
    return Positioned(
      left: _offset.dx,
      top: _offset.dy,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: _width,
          maxHeight: screen.height * 0.8,
        ),
        child: SizedBox(
          width: _width,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            color: theme.colorScheme.surfaceContainerHigh,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) => setState(() {
                    // Kept on screen, so the title bar can always be grabbed.
                    _offset = Offset(
                      (_offset.dx + d.delta.dx).clamp(
                        0,
                        math.max(0, screen.width - 120),
                      ),
                      (_offset.dy + d.delta.dy).clamp(
                        0,
                        math.max(0, screen.height - 48),
                      ),
                    );
                  }),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16, right: 4),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Resource monitor',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            iconSize: 18,
                            tooltip: 'Close',
                            icon: const Icon(Icons.close),
                            onPressed: widget.onClose,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const Flexible(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: ResourceMonitorPanel(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ResourceMonitorPanel extends ConsumerWidget {
  const ResourceMonitorPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final usage = ref.watch(resourceMonitorProvider);
    final theme = Theme.of(context);
    return switch (usage) {
      AsyncData(:final value) => _Content(usage: value),
      AsyncError(:final error) => Text(
        'Could not read resource usage: $error',
        style: TextStyle(color: theme.colorScheme.error),
      ),
      _ => const SizedBox(
        height: 120,
        child: Center(child: CircularProgressIndicator()),
      ),
    };
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.usage});

  final ResourceUsage usage;

  @override
  Widget build(BuildContext context) {
    // The first reading has nothing to subtract from; later, a null network
    // means the OS gave none.
    final measuring = usage.cpuPercent == null;
    final net = usage.network;
    final columns = 4 + (usage.hasGpu ? 1 : 0) + (usage.hasDecode ? 1 : 0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _Stat(
              label: 'CPU',
              value: usage.cpuPercent == null
                  ? 'Measuring…'
                  : formatPercent(usage.cpuPercent!),
              caption: '100% = one core',
            ),
            if (usage.hasGpu)
              _Stat(
                label: 'GPU',
                value: usage.gpuPercent == null
                    ? 'Measuring…'
                    : formatPercent(usage.gpuPercent!),
                caption: usage.gpuDevicePercent == null
                    ? null
                    : 'Whole GPU ${usage.gpuDevicePercent}%',
              ),
            if (usage.hasDecode)
              _Stat(
                label: 'Video decode',
                value: usage.decodePercent == null
                    ? 'Measuring…'
                    : formatPercent(usage.decodePercent!),
                caption: 'Hardware decoder',
              ),
            if (usage.hasMediaEngine)
              _Stat(
                label: 'Video decoder',
                value: usage.mediaEnginePercent == null
                    ? 'Measuring…'
                    : formatPercent(usage.mediaEnginePercent!),
                caption: 'Whole machine, activity estimate',
              ),
            _Stat(label: 'Memory', value: formatBytes(usage.rssBytes)),
            _Stat(
              label: 'Network',
              value: net != null
                  ? '↓ ${formatRate(net.downBytesPerSecond)}'
                  : (measuring ? 'Measuring…' : 'Unavailable'),
              second: net == null
                  ? null
                  : '↑ ${formatRate(net.upBytesPerSecond)}',
              caption: net?.systemWide == true
                  ? 'Whole machine: this OS gives no per-app figure'
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 16),
        Flexible(
          child: SingleChildScrollView(
            child: Table(
              columnWidths: {
                for (var i = 1; i < columns; i++)
                  i: FixedColumnWidth(i == columns - 1 ? 90 : 66),
              },
              children: [
                TableRow(
                  children: [
                    const _Cell('Process', header: true),
                    const _Cell('PID', header: true, end: true),
                    const _Cell('CPU', header: true, end: true),
                    if (usage.hasGpu)
                      const _Cell('GPU', header: true, end: true),
                    if (usage.hasDecode)
                      const _Cell('Decode', header: true, end: true),
                    const _Cell('Memory', header: true, end: true),
                  ],
                ),
                for (final p in usage.processes)
                  TableRow(
                    children: [
                      _Cell(p.isApp ? '${p.name} (this app)' : p.name),
                      _Cell('${p.pid}', end: true),
                      _Cell(
                        p.cpuPercent == null
                            ? '—'
                            : formatPercent(p.cpuPercent!),
                        end: true,
                      ),
                      if (usage.hasGpu)
                        _Cell(
                          p.gpuPercent == null
                              ? '—'
                              : formatPercent(p.gpuPercent!),
                          end: true,
                        ),
                      if (usage.hasDecode)
                        _Cell(
                          p.decodePercent == null
                              ? '—'
                              : formatPercent(p.decodePercent!),
                          end: true,
                        ),
                      _Cell(formatBytes(p.rssBytes), end: true),
                    ],
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'This app and the programs it started. Memory is physical footprint on macOS, resident size elsewhere. '
          '${usage.hasDecode ? 'GPU is graphics work; Decode is the video decoder, counted apart.' : 'GPU is graphics work. This OS reports no hardware decoder load.'}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({
    required this.label,
    required this.value,
    this.second,
    this.caption,
  });

  final String label;
  final String value;
  final String? second;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: theme.textTheme.labelMedium),
            Text(value, style: theme.textTheme.titleMedium),
            if (second != null)
              Text(second!, style: theme.textTheme.titleMedium),
            if (caption != null)
              Text(caption!, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _Cell extends StatelessWidget {
  const _Cell(this.text, {this.header = false, this.end = false});

  final String text;
  final bool header;
  final bool end;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text(
        text,
        overflow: TextOverflow.ellipsis,
        textAlign: end ? TextAlign.end : TextAlign.start,
        style: header
            ? theme.textTheme.labelMedium
            : theme.textTheme.bodyMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
      ),
    );
  }
}
