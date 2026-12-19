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
        Expanded(child: SingleChildScrollView(
          padding: EdgeInsets.all(compact ? 20 : 40),
          child: content,
        )),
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
              setState(() => _selected = i);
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
      color: _PreviewWorkspaceState._surface,
      border: Border.all(color: _PreviewWorkspaceState._border),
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