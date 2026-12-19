import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../providers/navigation_provider.dart';
import '../../services/sculta_scene_exporter.dart';
import '../theme/app_theme.dart';

enum _ScultaViewMode {
  iso('Isometric', 'assets/3d/hypermaps_city_layout_iso.png', Icons.view_in_ar_rounded),
  quad('4-View Quad', 'assets/3d/hypermaps_city_layout_quad.png', Icons.grid_view_rounded),
  top('Top-Down', 'assets/3d/hypermaps_city_layout_top.png', Icons.map_rounded);

  final String label;
  final String assetPath;
  final IconData icon;

  const _ScultaViewMode(this.label, this.assetPath, this.icon);
}

/// Interactive Studio Viewer for the watertight Sculta 3D City & Heritage Layout
/// generated from `assets/3d/hypermaps_city_layout.sculta` (GLB + SVG blueprint included).
class Sculta3DPreviewSheet extends StatefulWidget {
  const Sculta3DPreviewSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      builder: (_) => const Sculta3DPreviewSheet(),
    );
  }

  @override
  State<Sculta3DPreviewSheet> createState() => _Sculta3DPreviewSheetState();
}

class _Sculta3DPreviewSheetState extends State<Sculta3DPreviewSheet> {
  _ScultaViewMode _view = _ScultaViewMode.iso;

  static const _legendItems = <({String label, Color color})>[
    (label: 'India Gate · Red Fort · Purana Qila', color: Color(0xFFB45309)),
    (label: 'Taj Mahal · Qutub Minar · Jama Masjid', color: Color(0xFF9A3412)),
    (label: 'Akshardham · School Campus', color: Color(0xFF4F46E5)),
    (label: 'Metro/RRTS Viaduct & Rail Bridge', color: Color(0xFF0284C7)),
    (label: 'Yamuna River · Flyover · Signals', color: Color(0xFF059669)),
    (label: 'Corporate Towers · Mall · Apartments', color: Color(0xFF1D4ED8)),
  ];

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final dialogWidth = (size.width * 0.92).clamp(320.0, 760.0);
    final previewHeight = (size.height * 0.50).clamp(220.0, 460.0);
    final ink = AppTheme.inkPrimary(context);
    final muted = AppTheme.inkMuted(context);
    final isLight = AppTheme.isLight(context);
    final cardBg = isLight ? AppTheme.lightCard : AppTheme.surfaceDark;
    final border = AppTheme.dividerColor(context);

    return Dialog(
      backgroundColor: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: border),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: dialogWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppTheme.logoAzure.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: const Icon(
                      Icons.architecture_rounded,
                      color: AppTheme.logoAzure,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sculta 3D City Layout',
                          style: TextStyle(
                            color: ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'Sculta 0.4.7 · 52 Watertight Solids · 31 Instances · WT=ok NM=0',
                          style: TextStyle(
                            color: muted,
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded, color: muted, size: 20),
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final mode in _ScultaViewMode.values)
                    ChoiceChip(
                      selected: _view == mode,
                      label: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            mode.icon,
                            size: 15,
                            color: _view == mode ? Colors.white : muted,
                          ),
                          const SizedBox(width: 5),
                          Text(mode.label),
                        ],
                      ),
                      selectedColor: AppTheme.logoAzure,
                      backgroundColor: AppTheme.subtleFill(context, alpha: 0.06),
                      labelStyle: TextStyle(
                        color: _view == mode ? Colors.white : ink,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                        side: BorderSide(
                          color: _view == mode ? AppTheme.logoAzure : border,
                        ),
                      ),
                      onSelected: (_) => setState(() => _view = mode),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                height: previewHeight,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: isLight ? const Color(0xFFF1F5F9) : const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: InteractiveViewer(
                  minScale: 0.9,
                  maxScale: 4.5,
                  child: Center(
                    child: Image.asset(
                      _view.assetPath,
                      fit: BoxFit.contain,
                      key: ValueKey(_view),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in _legendItems)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: item.color.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: item.color.withValues(alpha: 0.30),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: item.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            item.label,
                            style: TextStyle(
                              color: ink,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      'Assets: assets/3d/hypermaps_city_layout.glb · .sculta · _blueprint.svg',
                      style: TextStyle(color: muted, fontSize: 10.2),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Builder(
                    builder: (btnCtx) {
                      NavigationProvider? nav;
                      try {
                        nav = Provider.of<NavigationProvider>(btnCtx, listen: false);
                      } catch (_) {
                        nav = null;
                      }
                      if (nav == null || nav.buildings3D.isEmpty) {
                        return const SizedBox.shrink();
                      }
                      final activeNav = nav;
                      return TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          minimumSize: Size.zero,
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        icon: const Icon(Icons.copy_rounded, size: 13),
                        label: const Text(
                          'Copy Live .sculta',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                        ),
                        onPressed: () {
                          final script = ScultaSceneExporter.exportViewportToSculta(
                            center: activeNav.mapCenter,
                            footprints: activeNav.buildings3D,
                          );
                          Clipboard.setData(ClipboardData(text: script));
                          ScaffoldMessenger.of(btnCtx).showSnackBar(
                            const SnackBar(
                              content: Text('Live viewport Sculta-Pipe script copied!'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
