import 'dart:async';

import 'package:flutter/material.dart';

/// The capture is valid only for this viewport, pixel ratio, and backdrop.
@immutable
class OverviewCaptureKey {
  const OverviewCaptureKey(this.size, this.pixelRatio, this.revision);

  final Size size;
  final double pixelRatio;
  final int revision;

  @override
  bool operator ==(Object other) =>
      other is OverviewCaptureKey &&
      other.size == size &&
      other.pixelRatio == pixelRatio &&
      other.revision == revision;

  @override
  int get hashCode => Object.hash(size, pixelRatio, revision);
}

/// Owns captured images, including stale asynchronous results and retry timers.
/// [release] may defer GPU disposal until the old paint has left the frame.
class OverviewCaptureLifecycle<T> {
  OverviewCaptureLifecycle({
    required this.capture,
    required this.release,
    required this.changed,
    this.retryDelay = defaultRetryDelay,
  });

  final Future<T> Function(OverviewCaptureKey key) capture;
  final void Function(T image) release;
  final void Function() changed;
  final Duration Function(int failureNumber) retryDelay;

  static Duration defaultRetryDelay(int failureNumber) =>
      Duration(milliseconds: 250 * (1 << (failureNumber - 1)));

  OverviewCaptureKey? _wanted;
  OverviewCaptureKey? _displayed;
  T? _image;
  Timer? _retry;
  int _generation = 0;
  int _failures = 0;
  bool _pending = false;
  bool _disposed = false;

  T? imageFor(OverviewCaptureKey key) =>
      !_disposed && _displayed == key ? _image : null;

  void request(OverviewCaptureKey key) {
    if (_disposed) return;
    if (_wanted != key) {
      _generation++;
      _retry?.cancel();
      _retry = null;
      _wanted = key;
      _displayed = null;
      _pending = false;
      _failures = 0;
      final old = _image;
      _image = null;
      changed();
      if (old != null) release(old);
    }
    if (_pending || _retry != null || _image != null || _failures >= 3) return;
    _pending = true;
    final generation = ++_generation;
    Future<T>.sync(() => capture(key)).then((candidate) {
      if (_disposed || generation != _generation || _wanted != key) {
        release(candidate);
        return;
      }
      _pending = false;
      final old = _image;
      _image = candidate;
      _displayed = key;
      _failures = 0;
      changed();
      if (old != null) release(old);
    }).catchError((Object error) {
      if (_disposed || generation != _generation || _wanted != key) return;
      _pending = false;
      _failures++;
      changed();
      if (_failures < 3) {
        _retry = Timer(retryDelay(_failures), () {
          _retry = null;
          if (!_disposed && _wanted == key) request(key);
        });
      }
    });
  }

  void invalidate() {
    if (_disposed) return;
    _generation++;
    _retry?.cancel();
    _retry = null;
    _wanted = null;
    _displayed = null;
    _pending = false;
    _failures = 0;
    final old = _image;
    _image = null;
    changed();
    if (old != null) release(old);
  }

  void dispose() {
    if (_disposed) return;
    invalidate();
    _disposed = true;
  }
}
