import 'dart:ffi';
import 'dart:io';

typedef _RusageC = Int32 Function(Int32, Int32, Pointer<Uint8>);
typedef _RusageDart = int Function(int, int, Pointer<Uint8>);
typedef _P = Pointer<Void>;

/// macOS's own memory figure for a process: `ri_phys_footprint`, what Activity
/// Monitor shows as "Memory". `ps`'s RSS counts shared pages, and omits
/// compressed and swapped ones, so on a Mac it is a poor stand-in.
///
/// `proc_pid_rusage(pid, RUSAGE_INFO_V0, buf)`: libproc, public, no privileges
/// for our own children. The footprint is the eighth u64 of `rusage_info_v0`
/// (after a 16-byte uuid, then user/system time, two wakeup counts, pageins,
/// wired and resident size), so offset 72. Null on any failure; the caller
/// keeps RSS.
final class PhysFootprintReader {
  PhysFootprintReader._(this._call, this._malloc, this._free);

  static const _flavorV0 = 0;
  static const _footprintOffset = 72;
  static const _size = 256; // rusage_info_v0 is 144 bytes; room for later ones.

  final _RusageDart _call;
  final _P Function(int) _malloc;
  final void Function(_P) _free;

  static PhysFootprintReader? open() {
    if (!Platform.isMacOS) return null;
    try {
      final libc = DynamicLibrary.process();
      return PhysFootprintReader._(
        libc.lookupFunction<_RusageC, _RusageDart>('proc_pid_rusage'),
        libc.lookupFunction<_P Function(IntPtr), _P Function(int)>('malloc'),
        libc.lookupFunction<Void Function(_P), void Function(_P)>('free'),
      );
    } on Object {
      return null;
    }
  }

  int? read(int pid) {
    final buffer = _malloc(_size).cast<Uint8>();
    try {
      if (_call(pid, _flavorV0, buffer) != 0) return null;
      final footprint = buffer.cast<Uint64>()[_footprintOffset ~/ 8];
      return footprint > 0 ? footprint : null;
    } finally {
      _free(buffer.cast());
    }
  }
}
