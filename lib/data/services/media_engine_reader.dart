import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import '../../domain/models/resource_usage.dart';

typedef _P = Pointer<Void>;

/// How busy the Apple video decoder (AVD) has been, system-wide, read from
/// IOReport: the private framework behind `powermetrics`, which unlike it
/// needs no root.
///
/// What is read is not decoder power. On an M5 the `Energy Model` channels for
/// the media engine (`VDEC`, `AVE`) stay at zero while a 4K HEVC stream is
/// hardware-decoded; Ziraph's docs say the same of M5. What does move is the
/// `PMP` group's `SOC Floor` / `AVD` channel, residency in the voltage floor
/// the decoder asks the SoC for: idle it sits at the lowest state, decoding
/// pushes it to the highest (3.9% at the top idle, 31% decoding a 4K60 HEVC
/// file with ffmpeg + VideoToolbox, measured). The share of time above the
/// lowest state is therefore an activity signal, not a utilization: it has no
/// known ceiling to compare against, and it is the whole machine's.
///
/// The framework is undocumented, so every step may fail on a macOS or chip
/// that differs: [open] then returns null and the dialog shows no such figure.
final class MediaEngineReader {
  MediaEngineReader._(this._n, this._subscription, this._channels, this._key);

  final _Native _n;
  final _P _subscription;
  final _P _channels;
  final _P _key;

  static MediaEngineReader? open() {
    if (!Platform.isMacOS) return null;
    try {
      final n = _Native();
      final group = n.cfString('PMP');
      final subgroup = n.cfString('SOC Floor');
      final wanted = n.copyChannels(group, subgroup, 0, 0, 0);
      n.cfRelease(group);
      n.cfRelease(subgroup);
      if (wanted == nullptr) return null;

      final out = n.malloc(sizeOf<IntPtr>()).cast<_P>()..value = nullptr;
      final subscription = n.createSubscription(
        nullptr,
        wanted,
        out,
        0,
        nullptr,
      );
      final subscribed = out.value;
      n.free(out.cast());
      n.cfRelease(wanted);
      if (subscription == nullptr || subscribed == nullptr) {
        if (subscription != nullptr) n.cfRelease(subscription);
        if (subscribed != nullptr) n.cfRelease(subscribed);
        return null;
      }

      final reader = MediaEngineReader._(
        n,
        subscription,
        subscribed,
        n.cfString('IOReportChannels'),
      );
      // A chip without the channel must not look like a decoder that is idle.
      if (reader.read() == null) {
        n.cfRelease(subscription);
        n.cfRelease(subscribed);
        n.cfRelease(reader._key);
        return null;
      }
      return reader;
    } on Object {
      return null;
    }
  }

  /// Cumulative residency since boot, so two reads give a rate. Null if the
  /// channel is not there.
  MediaEngineCounters? read() {
    final n = _n;
    final sample = n.createSamples(_subscription, _channels, nullptr);
    if (sample == nullptr) return null;
    try {
      final items = n.dictGetValue(sample, _key);
      if (items == nullptr) return null;
      for (var i = 0; i < n.arrayCount(items); i++) {
        final item = n.arrayAt(items, i);
        if (n.stringOf(n.channelName(item)) != 'AVD') continue;
        var total = 0;
        var lowest = 0;
        for (var s = 0; s < n.stateCount(item); s++) {
          final ticks = n.residency(item, s);
          total += ticks;
          // VMIN is the floor with the decoder doing nothing; fall back to the
          // first state for a chip that names them otherwise.
          if (n.stringOf(n.stateName(item, s)) == 'VMIN' ||
              (s == 0 && lowest == 0)) {
            lowest = ticks;
          }
        }
        if (total <= 0) return null;
        return MediaEngineCounters(
          busyTicks: total - lowest,
          totalTicks: total,
        );
      }
      return null;
    } finally {
      n.cfRelease(sample);
    }
  }
}

/// The C functions, bound once. Names and signatures are from libIOReport as
/// macmon and others call it; Apple publishes no header.
final class _Native {
  _Native() {
    final cf = DynamicLibrary.open(
      '/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation',
    );
    // In the dyld shared cache, so there is no file to find; dlopen knows it.
    final io = DynamicLibrary.open('/usr/lib/libIOReport.dylib');
    final libc = DynamicLibrary.process();

    malloc = libc.lookupFunction<_P Function(IntPtr), _P Function(int)>(
      'malloc',
    );
    free = libc.lookupFunction<Void Function(_P), void Function(_P)>('free');
    _create = cf
        .lookupFunction<_P Function(_P, _P, Uint32), _P Function(_P, _P, int)>(
          'CFStringCreateWithCString',
        );
    _getC = cf
        .lookupFunction<
          Uint8 Function(_P, _P, Int64, Uint32),
          int Function(_P, _P, int, int)
        >('CFStringGetCString');
    cfRelease = cf.lookupFunction<Void Function(_P), void Function(_P)>(
      'CFRelease',
    );
    dictGetValue = cf.lookupFunction<_P Function(_P, _P), _P Function(_P, _P)>(
      'CFDictionaryGetValue',
    );
    arrayCount = cf.lookupFunction<Int64 Function(_P), int Function(_P)>(
      'CFArrayGetCount',
    );
    arrayAt = cf.lookupFunction<_P Function(_P, Int64), _P Function(_P, int)>(
      'CFArrayGetValueAtIndex',
    );

    copyChannels = io
        .lookupFunction<
          _P Function(_P, _P, Uint64, Uint64, Uint64),
          _P Function(_P, _P, int, int, int)
        >('IOReportCopyChannelsInGroup');
    createSubscription = io
        .lookupFunction<
          _P Function(_P, _P, Pointer<_P>, Uint64, _P),
          _P Function(_P, _P, Pointer<_P>, int, _P)
        >('IOReportCreateSubscription');
    createSamples = io
        .lookupFunction<_P Function(_P, _P, _P), _P Function(_P, _P, _P)>(
          'IOReportCreateSamples',
        );
    channelName = io.lookupFunction<_P Function(_P), _P Function(_P)>(
      'IOReportChannelGetChannelName',
    );
    stateCount = io.lookupFunction<Int32 Function(_P), int Function(_P)>(
      'IOReportStateGetCount',
    );
    residency = io
        .lookupFunction<Int64 Function(_P, Int32), int Function(_P, int)>(
          'IOReportStateGetResidency',
        );
    stateName = io.lookupFunction<_P Function(_P, Int32), _P Function(_P, int)>(
      'IOReportStateGetNameForIndex',
    );
  }

  static const _utf8 = 0x08000100;

  late final _P Function(int) malloc;
  late final void Function(_P) free;
  late final _P Function(_P, _P, int) _create;
  late final int Function(_P, _P, int, int) _getC;
  late final void Function(_P) cfRelease;
  late final _P Function(_P, _P) dictGetValue;
  late final int Function(_P) arrayCount;
  late final _P Function(_P, int) arrayAt;
  late final _P Function(_P, _P, int, int, int) copyChannels;
  late final _P Function(_P, _P, Pointer<_P>, int, _P) createSubscription;
  late final _P Function(_P, _P, _P) createSamples;
  late final _P Function(_P) channelName;
  late final int Function(_P) stateCount;
  late final int Function(_P, int) residency;
  late final _P Function(_P, int) stateName;

  /// A retained CFString the caller releases.
  _P cfString(String s) {
    final bytes = utf8.encode(s);
    final buffer = malloc(bytes.length + 1).cast<Uint8>();
    buffer.asTypedList(bytes.length + 1)
      ..setAll(0, bytes)
      ..[bytes.length] = 0;
    final string = _create(nullptr, buffer.cast(), _utf8);
    free(buffer.cast());
    return string;
  }

  String stringOf(_P cfString) {
    if (cfString == nullptr) return '';
    const size = 256;
    final buffer = malloc(size).cast<Uint8>();
    try {
      if (_getC(cfString, buffer.cast(), size, _utf8) == 0) return '';
      final bytes = buffer.asTypedList(size);
      final end = bytes.indexOf(0);
      return utf8.decode(bytes.sublist(0, end < 0 ? size : end));
    } finally {
      free(buffer.cast());
    }
  }
}
