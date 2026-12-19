import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Captures a Flutter-painted backdrop and paints the optical lens in viewport
/// coordinates. The foreground may scroll; its [anchorKey] marks the panel.
class OverviewRefractionViewport extends StatefulWidget {
  const OverviewRefractionViewport({
    required this.background,
    required this.foreground,
    required this.anchorKey,
    this.enabled = true,
    this.backgroundRevision = 0,
    this.radius = 16,
    super.key,
  });

  final Widget background;
  final Widget foreground;
  final GlobalKey anchorKey;
  final bool enabled;
  final int backgroundRevision;
  final double radius;

  @override
  State<OverviewRefractionViewport> createState() => _OverviewRefractionViewportState();
}

class _OverviewRefractionViewportState extends State<OverviewRefractionViewport> {
  final GlobalKey _backgroundKey = GlobalKey();
  final ValueNotifier<Rect?> _panelRect = ValueNotifier(null);
  ui.Image? _image;
  ui.FragmentProgram? _program;
  Size? _capturedSize;
  double? _capturedPixelRatio;
  int? _capturedRevision;
  Size? _requestedSize;
  double? _requestedPixelRatio;
  int? _requestedRevision;
  (Size, double, int)? _failureKey;
  Timer? _retryTimer;
  int _captureFailures = 0;
  int _captureGeneration = 0;
  bool _syncQueued = false;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      ui.FragmentProgram.fromAsset('shaders/overview_refraction.frag').then((program) {
        if (mounted) setState(() => _program = program);
      }).catchError((Object error) {
        debugPrint('Overview refraction shader unavailable: ${error.runtimeType}');
      });
    }
  }

  @override
  void didUpdateWidget(covariant OverviewRefractionViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backgroundRevision != widget.backgroundRevision ||
        oldWidget.enabled != widget.enabled) {
      _capturedSize = null;
      _capturedPixelRatio = null;
      _capturedRevision = null;
      _requestedSize = null;
      _requestedPixelRatio = null;
      _requestedRevision = null;
      _retryTimer?.cancel();
      _failureKey = null;
      _captureFailures = 0;
      _captureGeneration++;
      if (!widget.enabled) {
        final old = _image;
        _image = null;
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      }
    }
    _queueSync();
  }

  void _queueSync() {
    if (_syncQueued || !mounted) return;
    _syncQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncQueued = false;
      if (!mounted) return;
      final background = _backgroundKey.currentContext?.findRenderObject();
      final panel = widget.anchorKey.currentContext?.findRenderObject();
      if (background is! RenderBox || panel is! RenderBox || !panel.hasSize) {
        if (_panelRect.value != null) _panelRect.value = null;
        return;
      }
      final origin = background.globalToLocal(panel.localToGlobal(Offset.zero));
      final rect = origin & panel.size;
      if (_panelRect.value != rect) _panelRect.value = rect;
    });
  }

  void _retryCapture(Size size, double pixelRatio, int revision) {
    _requestedSize = null;
    _requestedPixelRatio = null;
    _requestedRevision = null;
    if (!mounted || !widget.enabled || revision != widget.backgroundRevision ||
        _captureFailures >= 3) return;
    _captureFailures++;
    _retryTimer?.cancel();
    final delay = Duration(milliseconds: 250 * (1 << (_captureFailures - 1)));
    _retryTimer = Timer(delay, () {
      if (mounted && widget.enabled && revision == widget.backgroundRevision) {
        _scheduleCapture(size, pixelRatio);
      }
    });
  }

  void _scheduleCapture(Size size, double pixelRatio) {
    if (!kIsWeb || !widget.enabled || size.isEmpty ||
        !size.width.isFinite || !size.height.isFinite) return;
    final revision = widget.backgroundRevision;
    if (_capturedSize == size && _capturedPixelRatio == pixelRatio &&
        _capturedRevision == revision) return;
    if (_requestedSize == size && _requestedPixelRatio == pixelRatio &&
        _requestedRevision == revision) return;
    final key = (size, pixelRatio, revision);
    if (_failureKey != key) {
      _failureKey = key;
      _captureFailures = 0;
    } else if (_captureFailures >= 3) {
      return;
    }
    _retryTimer?.cancel();
    _requestedSize = size;
    _requestedPixelRatio = pixelRatio;
    _requestedRevision = revision;
    final generation = ++_captureGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _captureGeneration) return;
      final boundary = _backgroundKey.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary || !boundary.hasSize) {
        _retryCapture(size, pixelRatio, revision);
        return;
      }
      try {
        final image = await boundary.toImage(pixelRatio: pixelRatio);
        if (!mounted || generation != _captureGeneration) {
          image.dispose();
          return;
        }
        final currentPixelRatio =
            MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0).toDouble();
        if (boundary.size != size || currentPixelRatio != pixelRatio ||
            widget.backgroundRevision != revision) {
          image.dispose();
          if (generation == _captureGeneration) {
            _requestedSize = null;
            _requestedPixelRatio = null;
            _requestedRevision = null;
            _scheduleCapture(boundary.size, currentPixelRatio);
          }
          return;
        }
        final old = _image;
        _retryTimer?.cancel();
        _captureFailures = 0;
        setState(() {
          _image = image;
          _capturedSize = size;
          _capturedPixelRatio = pixelRatio;
          _capturedRevision = revision;
          _requestedSize = null;
          _requestedPixelRatio = null;
          _requestedRevision = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          old?.dispose();
          _queueSync();
        });
      } catch (error) {
        if (!mounted || generation != _captureGeneration) return;
        debugPrint('Overview backdrop capture unavailable: ${error.runtimeType}');
        _retryCapture(size, pixelRatio, revision);
      }
    });
  }

  @override
  void dispose() {
    _captureGeneration++;
    _retryTimer?.cancel();
    _panelRect.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!kIsWeb || !widget.enabled) {
      return Stack(children: [
        const SizedBox.expand(),
        Positioned.fill(child: widget.background),
        Positioned.fill(child: widget.foreground),
      ]);
    }
    final pixelRatio =
        MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0).toDouble();
    return LayoutBuilder(builder: (context, constraints) {
      _scheduleCapture(constraints.biggest, pixelRatio);
      _queueSync();
      return ClipRect(child: Stack(children: [
        const SizedBox.expand(),
        Positioned.fill(child: RepaintBoundary(
          key: _backgroundKey,
          child: widget.background,
        )),
        ValueListenableBuilder<Rect?>(
          valueListenable: _panelRect,
          builder: (context, rect, _) {
            if (rect == null || _image == null || _program == null ||
                _capturedSize != constraints.biggest ||
                _capturedPixelRatio != pixelRatio ||
                _capturedRevision != widget.backgroundRevision ||
                rect.isEmpty || !rect.overlaps(Offset.zero & constraints.biggest)) {
              return const SizedBox.shrink();
            }
            return Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: CustomPaint(
                  key: ValueKey(_image),
                  painter: _OverviewLensPainter(
                    program: _program!,
                    image: _image!,
                    sourceSize: _capturedSize!,
                    origin: rect.topLeft,
                    radius: widget.radius,
                  ),
                ),
              ),
            );
          },
        ),
        Positioned.fill(child: NotificationListener<ScrollNotification>(
          onNotification: (_) {
            _queueSync();
            return false;
          },
          child: widget.foreground,
        )),
      ]));
    });
  }
}

class _OverviewLensPainter extends CustomPainter {
  const _OverviewLensPainter({
    required this.program,
    required this.image,
    required this.sourceSize,
    required this.origin,
    required this.radius,
  });

  final ui.FragmentProgram program;
  final ui.Image image;
  final Size sourceSize;
  final Offset origin;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, image.width.toDouble())
      ..setFloat(3, image.height.toDouble())
      ..setFloat(4, origin.dx)
      ..setFloat(5, origin.dy)
      ..setFloat(6, radius)
      ..setFloat(7, 25)
      ..setFloat(8, 1.32)
      ..setFloat(9, image.width / sourceSize.width)
      ..setFloat(10, image.height / sourceSize.height)
      ..setImageSampler(0, image);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)),
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _OverviewLensPainter old) =>
      old.program != program || old.image != image ||
      old.sourceSize != sourceSize || old.origin != origin ||
      old.radius != radius;
}

class OverviewBackdropPattern extends StatelessWidget {
  const OverviewBackdropPattern({required this.background, super.key});
  final Color background;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: background,
    child: CustomPaint(
      painter: const _OverviewBackdropPainter(),
      child: const SizedBox.expand(),
    ),
  );
}

class _OverviewBackdropPainter extends CustomPainter {
  const _OverviewBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xFF8CA6C8).withValues(alpha: 0.20)
      ..strokeWidth = 1;
    const step = 48.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
