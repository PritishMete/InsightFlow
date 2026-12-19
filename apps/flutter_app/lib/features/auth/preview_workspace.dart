import 'dart:ui';
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/material.dart';

/// Read-only GitHub Pages UI preview. It deliberately has no auth state,
/// backend requests, mutation controls, or access to private dataset data.
class PreviewWorkspace extends StatefulWidget {
  const PreviewWorkspace({super.key});

  @override
  State<PreviewWorkspace> createState() => _PreviewWorkspaceState();
}

class _PreviewWorkspaceState extends State<PreviewWorkspace> {
  static const _background = Color(0xFF0B0D12);
  static const _surface = Color(0xFF151922);
  static const _border = Color(0xFF30384A);
  static const _muted = Color(0xFFABB5C7);
  static const _accent = Color(0xFF78DEAF);
  static const _sections = [
    ('Overview', Icons.dashboard_outlined),
    ('People', Icons.people_outline),
    ('Organization', Icons.apartment_outlined),
    ('Datasets & Access', Icons.table_chart_outlined),
    ('Invitations', Icons.mail_outline),
    ('Audit Activity', Icons.history),
    ('AI Analytics', Icons.auto_awesome_outlined),
  ];

  int _selected = 0;
  final GlobalKey _backdropKey = GlobalKey();
  final GlobalKey _heroKey = GlobalKey();
  final ScrollController _scroll = ScrollController();
  ui.Image? _backdropImage;
  ui.FragmentProgram? _glassProgram;
  Size? _captureSize;
  Offset _heroOrigin = Offset.zero;
  Size _heroSize = Size.zero;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_syncHeroPosition);
    ui.FragmentProgram.fromAsset('shaders/overview_refraction.frag').then((program) {
      if (mounted) setState(() => _glassProgram = program);
    });
  }

  void _syncHeroPosition() {
    final background = _backdropKey.currentContext?.findRenderObject();
    final hero = _heroKey.currentContext?.findRenderObject();
    if (background is! RenderBox || hero is! RenderBox || !mounted) return;
    final position = background.globalToLocal(hero.localToGlobal(Offset.zero));
    if ((position - _heroOrigin).distance > 0.5 || hero.size != _heroSize) {
      setState(() { _heroOrigin = position; _heroSize = hero.size; });
    }
  }

  void _scheduleCapture(Size size) {
    if (_captureSize == size || size.isEmpty) return;
    _captureSize = size;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _captureSize != size) return;
      final object = _backdropKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) return;
      try {
        final image = await object.toImage(pixelRatio: 1.5);
        final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (pixels != null) {
          final samples = <int>[285, 288, 291, 357, 360, 363, 429, 432, 435, 501, 504, 507]
              .map((y) => '$y:${pixels.getUint8((y * image.width + 150) * 4)}').join(',');
          debugPrint('[lens-capture] size=${image.width}x${image.height} logical=$size ratio=${image.width / size.width} red=$samples');
        }
        if (!mounted || _captureSize != size) {
          image.dispose();
          return;
        }
        final previous = _backdropImage;
        setState(() => _backdropImage = image);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          previous?.dispose();
          _syncHeroPosition();
        });
      } catch (error) {
        debugPrint('Overview backdrop capture unavailable: $error');
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    _backdropImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 760;
    final content = _content();
    return Scaffold(
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _surface,
        foregroundColor: Colors.white,
        title: const Text('◇ InsightFlow', style: TextStyle(fontWeight: FontWeight.w700)),
        actions: const [
          Center(child: Padding(
            padding: EdgeInsets.only(right: 20),
            child: Text('UI PREVIEW', style: TextStyle(color: _accent, fontSize: 12, fontWeight: FontWeight.w700)),
          )),
        ],
      ),
      drawer: compact ? Drawer(
        backgroundColor: _surface,
        child: SafeArea(child: _navigation(closeAfterSelection: true)),
      ) : null,
      body: Row(children: [
        if (!compact) SizedBox(
          width: 244,
          child: ColoredBox(color: _surface, child: _navigation()),
        ),
        Expanded(child: LayoutBuilder(builder: (context, bounds) {
          _scheduleCapture(bounds.biggest);
          return Stack(children: [
            Positioned.fill(child: RepaintBoundary(
              key: _backdropKey,
              child: IgnorePointer(child: ColoredBox(
                color: _background,
                child: CustomPaint(
                  painter: const _OverviewPatternPainter(),
                  child: const SizedBox.expand(),
                ),
              )),
            )),
            Positioned.fill(child: SingleChildScrollView(
              controller: _scroll,
              padding: EdgeInsets.all(compact ? 20 : 40),
              child: content,
            )),
            if (_selected == 0 && !_heroSize.isEmpty)
              Positioned(
                left: _heroOrigin.dx,
                top: _heroOrigin.dy,
                width: _heroSize.width,
                height: _heroSize.height,
                child: _OverviewHero(backdrop: _backdropImage, backdropSize: _captureSize, origin: _heroOrigin, program: _glassProgram),
              ),
          ]);
        })),
      ]),
    );
  }

  Widget _navigation({bool closeAfterSelection = false}) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 12, 12, 24),
        child: Text('PREVIEW WORKSPACE', style: TextStyle(color: _muted, fontSize: 12, letterSpacing: 1.2)),
      ),
      for (var i = 0; i < _sections.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 4),
          child: ListTile(
            leading: Icon(_sections[i].$2, color: i == _selected ? _accent : _muted),
            title: Text(_sections[i].$1),
            selected: i == _selected,
            selectedColor: _accent,
            textColor: _muted,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            tileColor: i == _selected ? _accent.withValues(alpha: 0.08) : null,
            onTap: () {
              setState(() { _selected = i; _captureSize = null; });
              if (closeAfterSelection) Navigator.pop(context);
            },
          ),
        ),
    ],
  );

  Widget _content() {
    final title = _sections[_selected].$1;
    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 1080),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 34, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          const Text('Explore the interface without signing in.', style: TextStyle(color: _muted, fontSize: 16)),
          const SizedBox(height: 28),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _accent.withValues(alpha: 0.08),
              border: Border.all(color: _accent.withValues(alpha: 0.3)),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'Preview mode • This GitHub Pages build shows UI only. Sign in on the production site to access real workspace data and actions.',
              style: TextStyle(color: Colors.white, fontSize: 16, height: 1.5),
            ),
          ),
          const SizedBox(height: 28),
          if (_selected == 0) ...[
            SizedBox(key: _heroKey, width: double.infinity, height: 218),
            const SizedBox(height: 24),
            Wrap(spacing: 16, runSpacing: 16, children: const [
              _PreviewCard(title: 'Datasets', value: '—', icon: Icons.table_chart_outlined),
              _PreviewCard(title: 'Team members', value: '—', icon: Icons.people_outline),
              _PreviewCard(title: 'Insights', value: '—', icon: Icons.auto_awesome_outlined),
            ]),
            const SizedBox(height: 24),
          ],
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(minHeight: 240),
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: _surface,
              border: Border.all(color: _border),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(_sections[_selected].$2, size: 36, color: _accent),
                const SizedBox(height: 16),
                Text('$title preview', style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                const Text(
                  'Connect a workspace on the production site to view live data here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: _muted, fontSize: 16, height: 1.5),
                ),
              ],
            ),
          ),
        ],
      ),
    ));
  }
}

class _OverviewHero extends StatelessWidget {
  const _OverviewHero({super.key, required this.backdrop, required this.backdropSize, required this.origin, required this.program});

  final ui.Image? backdrop;
  final Size? backdropSize;
  final Offset origin;
  final ui.FragmentProgram? program;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(28),
    child: Stack(children: [
      if (backdrop != null && backdropSize != null && program != null)
        Positioned.fill(child: CustomPaint(
          key: ValueKey(origin.dy.round()),
          painter: _OverviewRefractionPainter(
            program: program!, image: backdrop!,
            sourceSize: backdropSize!, origin: origin,
          ),
          child: const SizedBox.expand(),
        )),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0x223E6384), Color(0x113D3A70), Color(0x22315E63)],
            begin: Alignment.topLeft, end: Alignment.bottomRight,
          ),
          border: Border.all(color: const Color(0x99C6E6FF), width: 0.8),
          borderRadius: BorderRadius.circular(28),
          boxShadow: const [BoxShadow(color: Color(0x3048BBD2), blurRadius: 36, offset: Offset(0, 16))],
        ),
        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('WORKSPACE OVERVIEW', style: TextStyle(color: Color(0xFF9CEAD4), fontSize: 12, letterSpacing: 1.5, fontWeight: FontWeight.w700)),
          SizedBox(height: 20),
          Text('Find the signal.', style: TextStyle(color: Colors.white, fontSize: 32, height: 1.18, fontWeight: FontWeight.w700)),
          Text('Move forward.', style: TextStyle(color: Colors.white, fontSize: 32, height: 1.18, fontWeight: FontWeight.w700)),
          SizedBox(height: 16),
          Text('A clearer view of your data starts here.', style: TextStyle(color: Color(0xFFE0EAF4), fontSize: 16, height: 1.5)),
        ]),
      ),
    ]),
  );
}

class _OverviewRefractionPainter extends CustomPainter {
  const _OverviewRefractionPainter({required this.program, required this.image, required this.sourceSize, required this.origin});
  final ui.FragmentProgram program;
  final ui.Image image;
  final Size sourceSize;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final shader = program.fragmentShader()
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setFloat(2, image.width.toDouble())
      ..setFloat(3, image.height.toDouble())
      ..setFloat(4, origin.dx)
      ..setFloat(5, origin.dy)
      ..setFloat(6, 28)
      ..setFloat(7, 25)
      ..setFloat(8, 1.32)
      ..setFloat(9, image.width / sourceSize.width)
      ..setImageSampler(0, image);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(28)),
      Paint()..shader = shader,
    );
  }

  @override
  bool shouldRepaint(covariant _OverviewRefractionPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.sourceSize != sourceSize ||
      oldDelegate.origin != origin || oldDelegate.program != program;
}
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.title, required this.value, required this.icon});
  final String title;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
    width: 220,
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: const LinearGradient(colors: [Color(0xC9334053), Color(0xB8202939)], begin: Alignment.topLeft, end: Alignment.bottomRight),
      border: Border.all(color: const Color(0x887E9CAF), width: 0.8),
      boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 24, offset: Offset(0, 10))],
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Icon(icon, color: _PreviewWorkspaceState._accent),
      const SizedBox(height: 18),
      Text(value, style: const TextStyle(color: Colors.white, fontSize: 28)),
      const SizedBox(height: 4),
      Text(title, style: const TextStyle(color: _PreviewWorkspaceState._muted, fontSize: 15)),
    ]),
  );
}
class _OverviewPatternPainter extends CustomPainter {
  const _OverviewPatternPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.90)
      ..strokeWidth = 2;
    const step = 48.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final rings = Paint()
      ..color = const Color(0xFF79D9D3).withValues(alpha: 0.32)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final center = Offset(size.width * 0.76, size.height * 0.48);
    for (var radius = 90.0; radius <= 450; radius += 56) {
      canvas.drawCircle(center, radius, rings);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
