import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'overview_capture_lifecycle.dart';

/// Maps a moving panel into its captured backdrop's coordinate system.
Rect overviewLensBounds(RenderBox background, RenderBox panel) {
  final origin = background.globalToLocal(panel.localToGlobal(Offset.zero));
  return origin & panel.size;
}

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
  late final OverviewCaptureLifecycle<ui.Image> _captures;
  ui.FragmentProgram? _program;
  bool _syncQueued = false;
  bool _disposing = false;

  @override
  void initState() {
    super.initState();
    _captures = OverviewCaptureLifecycle<ui.Image>(
      capture: _captureBackdrop,
      release: _releaseImage,
      changed: () {
        if (mounted && !_disposing) setState(() {});
      },
    );
    if (kIsWeb) {
      ui.FragmentProgram.fromAsset('shaders/overview_refraction.frag').then((program) {
        if (mounted) setState(() => _program = program);
      }).catchError((Object error) {
        debugPrint('Overview refraction shader unavailable: ${error.runtimeType}');
      });
    }
  }

  Future<ui.Image> _captureBackdrop(OverviewCaptureKey key) async {
    final boundary = _backgroundKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary || !boundary.hasSize ||
        boundary.size != key.size) {
      throw StateError('Backdrop boundary is not ready for capture');
    }
    final image = await boundary.toImage(pixelRatio: key.pixelRatio);
    if (!mounted || !widget.enabled ||
        boundary.size != key.size ||
        MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0).toDouble() !=
            key.pixelRatio ||
        widget.backgroundRevision != key.revision) {
      image.dispose();
      throw StateError('Backdrop capture became outdated');
    }
    return image;
  }

  void _releaseImage(ui.Image image) {
    if (_disposing) {
      image.dispose();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
    }
  }

  @override
  void didUpdateWidget(covariant OverviewRefractionViewport oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.backgroundRevision != widget.backgroundRevision ||
        oldWidget.enabled != widget.enabled) {
      _captures.invalidate();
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
      final rect = overviewLensBounds(background, panel);
      if (_panelRect.value != rect) _panelRect.value = rect;
    });
  }

  void _scheduleCapture(OverviewCaptureKey key) {
    if (!kIsWeb || !widget.enabled || key.size.isEmpty ||
        !key.size.width.isFinite || !key.size.height.isFinite) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.enabled) _captures.request(key);
    });
  }

  @override
  void dispose() {
    _disposing = true;
    _captures.dispose();
    _panelRect.dispose();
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
      final key = OverviewCaptureKey(
          constraints.biggest, pixelRatio, widget.backgroundRevision);
      _scheduleCapture(key);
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
            final image = _captures.imageFor(key);
            if (rect == null || image == null || _program == null ||
                rect.isEmpty || !rect.overlaps(Offset.zero & constraints.biggest)) {
              return const SizedBox.shrink();
            }
            return Positioned.fromRect(
              rect: rect,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.radius),
                child: CustomPaint(
                  key: ValueKey(image),
                  painter: _OverviewLensPainter(
                    program: _program!,
                    image: image,
                    sourceSize: key.size,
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
    if (size.isEmpty) return;
    final bounds = Offset.zero & size;
    // Broad, non-repeating light fields give the lens real background pixels
    // to refract without the grid seams or concentric rings of the preview.
    canvas.drawRect(
      bounds,
      Paint()..shader = const LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color(0x151C354A), Color(0x001C354A), Color(0x11272F4B)],
        stops: [0, 0.55, 1],
      ).createShader(bounds),
    );
    canvas.drawRect(
      bounds,
      Paint()..shader = const RadialGradient(
        center: Alignment(-0.45, -0.55),
        radius: 0.9,
        colors: [Color(0x1E559CB1), Color(0x0C326479), Color(0x00326479)],
        stops: [0, 0.48, 1],
      ).createShader(bounds),
    );
    canvas.drawRect(
      bounds,
      Paint()..shader = const RadialGradient(
        center: Alignment(0.75, 0.3),
        radius: 1.05,
        colors: [Color(0x1848728E), Color(0x083B5C71), Color(0x003B5C71)],
        stops: [0, 0.5, 1],
      ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter old) => false;
}
