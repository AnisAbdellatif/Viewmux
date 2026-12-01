import 'dart:async';
import 'dart:io' show pid;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/providers.dart';
import '../../../domain/models/resource_usage.dart';

/// How often the panel re-reads the OS. CPU is a difference between reads, so
/// a shorter gap would make it noisier, and each Windows reading is a WMI
/// query of the whole process table.
const resourceSampleInterval = Duration(seconds: 2);

/// CPU, memory and network of this app and its child processes. Watched only
/// by the open panel, so autoDispose is what stops the polling: closing it
/// drops the last watcher. No automatic retry, so a missing OS tool is
/// reported once instead of spawning a process every backoff.
final resourceMonitorProvider =
    AsyncNotifierProvider.autoDispose<ResourceMonitorController, ResourceUsage>(
      ResourceMonitorController.new,
      retry: (_, _) => null,
    );

final class ResourceMonitorController extends AsyncNotifier<ResourceUsage> {
  ResourceSample? _previous;
  bool _busy = false;

  @override
  Future<ResourceUsage> build() {
    final timer = Timer.periodic(resourceSampleInterval, (_) => _tick());
    final sampler = ref.read(processSamplerProvider);
    ref.onDispose(() {
      timer.cancel();
      sampler.close();
    });
    return _measure();
  }

  Future<ResourceUsage> _measure() async {
    _busy = true;
    try {
      final sample = await ref.read(processSamplerProvider).sample(pid);
      final usage = ResourceUsage.between(_previous, sample, appPid: pid);
      _previous = sample;
      return usage;
    } finally {
      _busy = false;
    }
  }

  /// A slow read is skipped over, not queued behind; a failed one keeps the
  /// last good figures on screen.
  Future<void> _tick() async {
    if (_busy) return;
    try {
      final usage = await _measure();
      if (ref.mounted) state = AsyncData(usage);
    } on Object {
      // The next tick tries again.
    }
  }
}
