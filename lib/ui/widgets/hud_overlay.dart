import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/road_incident.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class HudOverlay extends StatelessWidget {
  const HudOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final signal = navProvider.nextTrafficSignal;
    final dist = navProvider.distanceToNextSignalMeters;
    final step = navProvider.currentStep;
    final speedLimit = navProvider.currentRoadSpeedLimitKmH;
    final isOverSpeed = navProvider.isOverSpeedLimit;
    final activeCam = navProvider.activeSpeedCameraAlert;
    final activeDiversion = navProvider.activeDiversionAlert;

    final Color sigColor = signal == null
        ? AppTheme.cyberBlue
        : (signal.currentState == SignalLightState.red
            ? AppTheme.signalRed
            : (signal.currentState == SignalLightState.yellow
                ? AppTheme.neonAmber
                : AppTheme.neonGreen));

    final Widget hudContent = Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            // Windshield Mirror Toggle
            Positioned(
              top: 16,
              right: 16,
              child: TextButton.icon(
                onPressed: navProvider.toggleHudFlipped,
                icon: Icon(
                  Icons.flip_rounded,
                  color: navProvider.isHudFlipped ? AppTheme.neonGreen : Colors.white70,
                ),
                label: Text(
                  navProvider.tr("Windshield Mirror"),
                  style: TextStyle(
                    color: navProvider.isHudFlipped ? AppTheme.neonGreen : Colors.white70,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),

            // Exit HUD
            Positioned(
              top: 16,
              left: 16,
              child: TextButton.icon(
                onPressed: () => navProvider.setMapMode(MapDisplayMode.drive3DPerspective),
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                label: Text(
                  navProvider.tr("Exit HUD"),
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                ),
              ),
            ),

            // Center High-Contrast OLED Telemetry
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (step != null)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(step.icon, color: AppTheme.neonGreen, size: 42),
                          const SizedBox(width: 12),
                          Text(
                            "${navProvider.distanceToNextManeuverMeters} m",
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              "${navProvider.vehicleSpeedKmH}",
                              style: TextStyle(
                                color: isOverSpeed ? AppTheme.signalRed : AppTheme.cyberBlue,
                                fontSize: 112,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -2,
                                height: 1.0,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              "KM/H",
                              style: TextStyle(
                                color: isOverSpeed ? AppTheme.signalRed : AppTheme.cyberBlue,
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 24),
                        Container(
                          width: 68,
                          height: 68,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppTheme.signalRed, width: 6),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            "$speedLimit",
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (activeCam != null) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.signalRed.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppTheme.signalRed, width: 2),
                        ),
                        child: Text(
                          "RADAR AHEAD · ${activeCam.speedLimitKmH} KM/H · ${navProvider.distanceToCameraMeters} M",
                          style: const TextStyle(
                            color: AppTheme.signalRed,
                            fontSize: 16,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ],
                    if (activeDiversion != null) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                        decoration: BoxDecoration(
                          color: AppTheme.neonAmber.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: AppTheme.neonAmber, width: 2),
                        ),
                        child: Text(
                          "${activeDiversion.incident.type.label.toUpperCase()} · ${activeDiversion.distanceMeters} M",
                          style: const TextStyle(
                            color: AppTheme.neonAmber,
                            fontSize: 15,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    if (signal != null)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(color: sigColor, width: 3),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.traffic_rounded, size: 40, color: sigColor),
                            const SizedBox(width: 16),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "${navProvider.tr(signal.junctionName)} · ${dist}m",
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.78),
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                Text(
                                  "${signal.remainingSeconds} SEC",
                                  style: TextStyle(
                                    color: sigColor,
                                    fontSize: 36,
                                    fontWeight: FontWeight.w900,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 18),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                      decoration: BoxDecoration(
                        color: AppTheme.neonGreen.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Text(
                        "${navProvider.tr("GREEN WAVE")}: ${navProvider.greenWaveAdvisory.minSpeedKmH}–${navProvider.greenWaveAdvisory.maxSpeedKmH} KM/H",
                        style: const TextStyle(
                          color: AppTheme.neonGreen,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          letterSpacing: 1.0,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );

    if (navProvider.isHudFlipped) {
      return Transform(
        alignment: Alignment.center,
        transform: Matrix4.rotationY(3.14159265),
        child: hudContent,
      );
    }

    return hudContent;
  }
}
