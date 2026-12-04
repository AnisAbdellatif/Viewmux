/// Typed js_interop bindings for the subset of the Amazon IVS Player Web SDK
/// this app uses (API per the `amazon-ivs-player` typings). The SDK itself is
/// loaded at runtime by `ivs_loader.dart`; it is never bundled.
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

@JS('IVSPlayer')
external JSObject? get _ivsGlobal;

/// The `IVSPlayer` global: factory, support check and the enum objects.
extension type IvsApi._(JSObject _o) implements JSObject {
  /// Null until the SDK script has run.
  static IvsApi? get instance {
    final g = _ivsGlobal;
    return g == null ? null : IvsApi._(g);
  }

  bool get isSupported =>
      _o.getProperty<JSAny?>('isPlayerSupported'.toJS).dartify() == true;

  /// Enum values come from the SDK, never hardcoded strings.
  String state(String name) => _enum('PlayerState', name);
  String event(String name) => _enum('PlayerEventType', name);

  String _enum(String group, String name) => _o
      .getProperty<JSObject>(group.toJS)
      .getProperty<JSString>(name.toJS)
      .toDart;

  IvsPlayer create({required String wasmWorker, required String wasmBinary}) {
    final config = JSObject()
      ..['wasmWorker'] = wasmWorker.toJS
      ..['wasmBinary'] = wasmBinary.toJS;
    return _o.callMethod<IvsPlayer>('create'.toJS, config);
  }
}

extension type IvsQuality._(JSObject _o) implements JSObject {
  external String get name;
  external num get bitrate;
  external num get height;
  external num get width;
  external num get framerate;
  external String get codecs;
}

extension type IvsBufferRange._(JSObject _o) implements JSObject {
  external num get start;
  external num get end;
}

extension type IvsPlayer._(JSObject _o) implements JSObject {
  external void attachHTMLVideoElement(JSObject video);
  external void load(String url);
  external void play();
  external void pause();
  external void delete();

  external num getVolume();
  external void setVolume(num volume);
  external bool isMuted();
  external void setMuted(bool muted);

  external JSArray<IvsQuality> getQualities();
  external IvsQuality getQuality();
  // Manual choice; `adaptive` defaults to false, which leaves auto mode.
  external void setQuality(IvsQuality quality);
  external bool isAutoQualityMode();
  external void setAutoQualityMode(bool enable);

  external void setLiveLowLatencyEnabled(bool enable);
  external void setRebufferToLive(bool enable);
  external num getLiveLatency();
  external num getBufferDuration();
  external IvsBufferRange? getBuffered();
  external num getPosition();
  external num getDuration();
  external void seekTo(num time);
  external String getState();

  external String getVersion();
  external String getSessionId();
  external num getVideoWidth();
  external num getVideoHeight();
  external num getDisplayWidth();
  external num getDisplayHeight();
  external num getDroppedFrames();
  external num getDecodedFrames();
  external num getBandwidthEstimate();
  external num getAverageBitrate();
  external num getPlaybackRate();
  external void setPlaybackRate(num rate);

  external void addEventListener(String name, JSFunction fn);
  external void removeEventListener(String name, JSFunction fn);
}
