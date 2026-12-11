import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class DriveSimulationBar extends StatelessWidget {
  final double maxWidth;

  const DriveSimulationBar({super.key, this.maxWidth = 860});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);

    // Clean Explore Mode quick-action bar when no route is planned yet
    if (!navProvider.hasActiveRoute) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: AppTheme.glassCardDecoration(
            glowColor: AppTheme.cyberBlue,
            showGlow: false,
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.explore_rounded, color: AppTheme.cyberBlue, size: 18),
                const SizedBox(width: 8),
                Text(
                  navProvider.tr("Explore Map"),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.neonGreen.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.5)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.traffic_rounded, color: AppTheme.neonGreen, size: 14),
                      const SizedBox(width: 4),
                      Text(
                        "${navProvider.activeSignals.length} ${navProvider.tr("Signals")}",
                        style: const TextStyle(
                          color: AppTheme.neonGreen,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: navProvider.toggleDirectionsMode,
                  icon: const Icon(Icons.directions_rounded, color: AppTheme.cyberBlue, size: 17),
                  label: Text(
                    navProvider.tr("Directions"),
                    style: const TextStyle(
                      color: AppTheme.cyberBlue,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: navProvider.toggle3DView,
                  tooltip: "3D Perspective",
                  icon: Icon(
                    Icons.view_in_ar_rounded,
                    color: navProvider.is3DView ? AppTheme.neonGreen : Colors.white70,
                    size: 19,
                  ),
                ),
                IconButton(
                  onPressed: navProvider.toggleIncidentPicker,
                  tooltip: navProvider.tr("Report Hazard"),
                  icon: Icon(
                    Icons.add_alert_rounded,
                    color: navProvider.showIncidentPicker ? AppTheme.neonAmber : Colors.white70,
                    size: 19,
                  ),
                ),
                IconButton(
                  onPressed: navProvider.toggleAllSignalsBoard,
                  tooltip: navProvider.tr("All Signals"),
                  icon: Icon(
                    Icons.format_list_numbered_rounded,
                    color: navProvider.showAllSignalsBoard ? AppTheme.neonGreen : Colors.white70,
                    size: 19,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Active Route / Drive Mode Bar
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: AppTheme.glassCardDecoration(
          glowColor: navProvider.isSimulating ? AppTheme.neonGreen : AppTheme.cyberBlue,
          showGlow: navProvider.isSimulating,
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Live Digital Speedometer Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.cyberBlue.withValues(alpha: 0.5)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      "${navProvider.vehicleSpeedKmH}",
                      style: const TextStyle(
                        color: AppTheme.cyberBlue,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      "km/h",
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(width: 10),

              // Play / Pause Drive Mode
              IconButton.filled(
                onPressed: () {
                  if (navProvider.isSimulating) {
                    navProvider.pauseDriveSimulation();
                  } else {
                    navProvider.startDriveSimulation();
                  }
                },
                style: IconButton.styleFrom(
                  backgroundColor:
                      navProvider.isSimulating ? AppTheme.signalRed : AppTheme.neonGreen,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.all(10),
                ),
                icon: Icon(
                  navProvider.isSimulating ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  size: 22,
                ),
                tooltip: navProvider.tr(navProvider.isSimulating ? "Pause" : "Start Drive"),
              ),

              const SizedBox(width: 8),

              // Speed Multipliers (1x, 2x, 4x, 8x)
              ...[1.0, 2.0, 4.0, 8.0].map((speed) {
                final isSelected = navProvider.simSpeedMultiplier == speed;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    onTap: () => navProvider.setSimSpeedMultiplier(speed),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                      decoration: BoxDecoration(
                        color: isSelected ? AppTheme.cyberBlue : Colors.white10,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        "${speed.toStringAsFixed(0)}x",
                        style: TextStyle(
                          color: isSelected ? Colors.black : Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                );
              }),

              const SizedBox(width: 6),

              // Skip to Next Signal
              TextButton.icon(
                onPressed: navProvider.skipToNextSignal,
                icon: const Icon(Icons.skip_next_rounded, color: AppTheme.cyberBlue, size: 18),
                label: Text(
                  navProvider.tr("Next Signal"),
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              // Toggle All Route Signals Live Board
              IconButton(
                onPressed: navProvider.toggleAllSignalsBoard,
                tooltip: navProvider.tr("All Signals"),
                icon: Icon(
                  Icons.traffic_rounded,
                  color: navProvider.showAllSignalsBoard ? AppTheme.neonGreen : Colors.white70,
                  size: 20,
                ),
              ),

              // Turn-by-Turn Steps Sheet
              IconButton(
                onPressed: navProvider.toggleDirectionsStepsSheet,
                tooltip: navProvider.tr("Turn-by-Turn Steps"),
                icon: Icon(
                  Icons.list_alt_rounded,
                  color: navProvider.showDirectionsStepsSheet ? AppTheme.neonGreen : Colors.white70,
                  size: 20,
                ),
              ),

              // Report Road Hazard
              IconButton(
                onPressed: navProvider.toggleIncidentPicker,
                tooltip: navProvider.tr("Report Hazard"),
                icon: Icon(
                  Icons.add_alert_rounded,
                  color: navProvider.showIncidentPicker ? AppTheme.neonAmber : Colors.white70,
                  size: 20,
                ),
              ),

              // Share Live ETA
              IconButton(
                onPressed: () {
                  final summary = navProvider.buildShareEtaSummary();
                  Clipboard.setData(ClipboardData(text: summary));
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text("Live Trip ETA copied: $summary"),
                      duration: const Duration(seconds: 2),
                    ),
                  );
                },
                tooltip: navProvider.tr("Share ETA"),
                icon: const Icon(Icons.share_location_rounded, color: Colors.white70, size: 20),
              ),

              // Mute / Unmute Voice Guidance
              IconButton(
                onPressed: navProvider.audioService.toggleMute,
                tooltip: navProvider.tr("Voice Guidance"),
                icon: Icon(
                  navProvider.audioService.isMuted
                      ? Icons.volume_off_rounded
                      : Icons.volume_up_rounded,
                  color: navProvider.audioService.isMuted ? AppTheme.signalRed : Colors.white70,
                  size: 20,
                ),
              ),

              // HUD Windshield Mode
              TextButton.icon(
                onPressed: () => navProvider.setMapMode(MapDisplayMode.hudMode),
                icon: const Icon(Icons.edgesensor_high_rounded, color: AppTheme.neonAmber, size: 18),
                label: Text(
                  navProvider.tr("HUD Mode"),
                  style: const TextStyle(
                    color: AppTheme.neonAmber,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),

              // Exit Route back to Explore Mode
              IconButton(
                onPressed: navProvider.clearRouteToExplore,
                tooltip: "Exit Route",
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
