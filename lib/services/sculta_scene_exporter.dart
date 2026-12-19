import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../models/building_3d.dart';

/// Converts real OSM / Satellite building, river, park, and bridge footprints
/// from the active map viewport into a valid `Sculta-Pipe` (`.sculta`) script
/// ready for `npx -y sculta-3d eval --strict --scene --out scene.glb`.
class ScultaSceneExporter {
  const ScultaSceneExporter._();

  static String exportViewportToSculta({
    required LatLng center,
    required List<Building3DFootprint> footprints,
    int maxSolids = 80,
  }) {
    final buf = StringBuffer()
      ..writeln('# HyperMaps Live Viewport -> Sculta-Pipe Export')
      ..writeln('# Center: ${center.latitude.toStringAsFixed(5)}, ${center.longitude.toStringAsFixed(5)}')
      ..writeln('# Run: npx -y sculta-3d eval --strict --scene --out viewport.glb --render viewport.png viewport.sculta')
      ..writeln()
      ..writeln('units("m")')
      ..writeln()
      ..writeln('terrain = box(600, 600, 2.0, at=(0, 0, -1.0))')
      ..writeln('  | mat("ground_base", color=(0.86, 0.88, 0.84), roughness=0.92)')
      ..writeln('  | group("terrain")')
      ..writeln();

    final metersPerLat = 111320.0;
    final metersPerLon = 111320.0 * math.cos(center.latitude * math.pi / 180.0);
    int emitted = 0;

    for (final b in footprints) {
      if (emitted >= maxSolids) break;
      if (b.polygon.length < 3) continue;

      final pts = <(double, double)>[];
      for (final p in b.polygon) {
        final x = (p.longitude - center.longitude) * metersPerLon;
        final y = (p.latitude - center.latitude) * metersPerLat;
        if (!x.isFinite || !y.isFinite) continue;
        // Skip near-duplicate consecutive vertices to keep extrude2d strictly manifold
        if (pts.isNotEmpty) {
          final dx = x - pts.last.$1;
          final dy = y - pts.last.$2;
          if (dx * dx + dy * dy < 0.25) continue;
        }
        pts.add((x, y));
      }
      if (pts.length >= 3) {
        final dx = pts.first.$1 - pts.last.$1;
        final dy = pts.first.$2 - pts.last.$2;
        if (dx * dx + dy * dy < 0.25) pts.removeLast();
      }
      if (pts.length < 3) continue;

      final safeId = b.id.replaceAll(RegExp(r'[^a-zA-Z0-9_]'), '_').toLowerCase();
      final kind = (b.kind ?? 'building').toLowerCase();
      final z0 = math.max(0.0, b.minHeightMeters);
      final z1 = math.max(z0 + 1.0, b.heightMeters);
      final matSpec = _materialForKind(kind);

      final coordList = pts
          .take(24)
          .map((pt) => '(${pt.$1.toStringAsFixed(2)}, ${pt.$2.toStringAsFixed(2)})')
          .join(', ');

      buf
        ..writeln('b_${emitted}_$safeId = extrude2d([$coordList], z0=${z0.toStringAsFixed(2)}, z1=${z1.toStringAsFixed(2)})')
        ..writeln('  | mat("${matSpec.name}", color=${matSpec.rgb}, roughness=${matSpec.roughness})')
        ..writeln('  | group("${matSpec.group}")');
      emitted++;
    }

    return buf.toString();
  }

  static ({String name, String rgb, double roughness, String group}) _materialForKind(String kind) {
    switch (kind) {
      case 'water_river':
        return (name: 'water_river', rgb: '(0.14, 0.56, 0.88)', roughness: 0.10, group: 'terrain/water');
      case 'park_terrain':
      case 'hill_terrain':
        return (name: 'park_green', rgb: '(0.28, 0.70, 0.36)', roughness: 0.88, group: 'nature/parks');
      case 'bridge_3d':
      case 'metro_bridge_3d':
      case 'rail_bridge_3d':
        return (name: 'bridge_concrete', rgb: '(0.72, 0.76, 0.82)', roughness: 0.72, group: 'bridges');
      case 'railway_track_3d':
        return (name: 'rail_ballast', rgb: '(0.46, 0.45, 0.43)', roughness: 0.94, group: 'transit/rail');
      case 'rrts_station':
        return (name: 'rrts_cyan', rgb: '(0.04, 0.65, 0.92)', roughness: 0.25, group: 'transit/stations');
      case 'metro_station':
        return (name: 'metro_blue', rgb: '(0.10, 0.45, 0.91)', roughness: 0.28, group: 'transit/stations');
      case 'train_station':
        return (name: 'rail_emerald', rgb: '(0.06, 0.58, 0.42)', roughness: 0.45, group: 'transit/stations');
      case 'historic_fort':
      case 'mosque_dome':
        return (name: 'red_sandstone', rgb: '(0.74, 0.27, 0.20)', roughness: 0.74, group: 'landmarks');
      case 'temple_heritage':
        return (name: 'temple_sandstone', rgb: '(0.90, 0.61, 0.45)', roughness: 0.66, group: 'landmarks');
      case 'arch_monument':
      case 'tower_minaret':
        return (name: 'warm_sandstone', rgb: '(0.86, 0.68, 0.44)', roughness: 0.66, group: 'landmarks');
      case 'taj_mausoleum':
        return (name: 'white_marble', rgb: '(0.98, 0.97, 0.95)', roughness: 0.24, group: 'landmarks');
      case 'corporate_tower':
        return (name: 'corp_glass', rgb: '(0.16, 0.48, 0.80)', roughness: 0.16, group: 'city/corporate');
      case 'school_campus':
        return (name: 'school_indigo', rgb: '(0.36, 0.34, 0.86)', roughness: 0.55, group: 'city/schools');
      case 'mall':
        return (name: 'mall_terracotta', rgb: '(0.94, 0.64, 0.44)', roughness: 0.48, group: 'city/commercial');
      default:
        return (name: 'urban_building', rgb: '(0.84, 0.82, 0.78)', roughness: 0.78, group: 'city/buildings');
    }
  }
}
