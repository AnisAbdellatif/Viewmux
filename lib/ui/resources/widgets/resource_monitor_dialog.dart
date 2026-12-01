import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../domain/models/resource_usage.dart';
import '../controllers/resource_monitor_controller.dart';
import '../format.dart';

Future<void> showResourceMonitorDialog(BuildContext context) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Resource monitor'),
        content: const SizedBox(width: 680, child: ResourceMonitorPanel()),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );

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
                    if (usage.hasGpu) const _Cell('GPU', header: true, end: true),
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
                        p.cpuPercent == null ? '—' : formatPercent(p.cpuPercent!),
                        end: true,
                      ),
                      if (usage.hasGpu)
                        _Cell(
                          p.gpuPercent == null ? '—' : formatPercent(p.gpuPercent!),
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
          'This app and the programs it started. Memory is resident size. '
          '${usage.hasDecode
              ? 'GPU is graphics work; Decode is the video decoder, counted apart.'
              : 'GPU is graphics work. This OS reports no hardware decoder load.'}',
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
            if (second != null) Text(second!, style: theme.textTheme.titleMedium),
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
