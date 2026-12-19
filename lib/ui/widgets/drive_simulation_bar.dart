import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/traffic_signal.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class DriveSimulationBar extends StatelessWidget {
  final double maxWidth;

  const DriveSimulationBar({super.key, this.maxWidth = 860});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final isCompact = maxWidth < 560 || MediaQuery.sizeOf(context).width < 680;

    // Clean Explore Mode quick-action bar when no route is planned yet
    if (!navProvider.hasActiveRoute) {
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 10 : 14,
            vertical: isCompact ? 6 : 8,
          ),
          decoration: AppTheme.glassCardDecoration(
            context: context,
            glowColor: AppTheme.logoAzure,
            showGlow: false,
          ),
          child: Wrap(
            spacing: isCompact ? 6 : 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.center,
            children: [
              // Live Real-Time Speedometer Pill (Explore Mode)
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: isCompact ? 8 : 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: AppTheme.subtleFill(context, alpha: 0.065),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: AppTheme.crispAccent(
                      context,
                      navProvider.isLiveGpsTracking
                          ? AppTheme.neonGreen
                          : AppTheme.logoRoyalBlue,
                    ).withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      "${navProvider.vehicleSpeedKmH}",
                      style: TextStyle(
                        color: AppTheme.crispAccent(
                          context,
                          navProvider.isLiveGpsTracking
                              ? AppTheme.neonGreen
                              : AppTheme.logoRoyalBlue,
                        ),
                        fontSize: isCompact ? 15 : 17,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(width: 3),
                    Text(
                      "km/h",
                      style: TextStyle(
                        color: AppTheme.inkSecondary(context),
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.explore_rounded,
                    color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                    size: 17,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    navProvider.tr("Explore Map"),
                    style: TextStyle(
                      color: AppTheme.inkPrimary(context),
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              Builder(
                builder: (context) {
                  final nextSig = navProvider.nextTrafficSignal;
                  final Color pillColor = AppTheme.crispAccent(
                    context,
                    nextSig == null
                        ? AppTheme.neonGreen
                        : (nextSig.currentState == SignalLightState.red
                            ? AppTheme.signalRed
                            : (nextSig.currentState == SignalLightState.yellow
                                ? AppTheme.neonAmber
                                : AppTheme.neonGreen)),
                  );
                  final String pillText = nextSig != null
                      ? "${nextSig.remainingSeconds}s · ${navProvider.activeSignals.length} ${navProvider.tr("Signals")}"
                      : "${navProvider.activeSignals.length} ${navProvider.tr("Signals")}";

                  return InkWell(
                    onTap: navProvider.toggleAllSignalsBoard,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: pillColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: pillColor.withValues(alpha: 0.55)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.traffic_rounded, color: pillColor, size: 13),
                          const SizedBox(width: 4),
                          Text(
                            pillText,
                            style: TextStyle(
                              color: pillColor,
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
              InkWell(
                onTap: navProvider.toggleDirectionsMode,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppTheme.logoRoyalBlue.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.logoRoyalBlue.withValues(alpha: 0.45)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.directions_rounded,
                        color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                        size: 15,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        navProvider.tr("Directions"),
                        style: TextStyle(
                          color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _BarIconButton(
                onPressed: navProvider.toggle3DView,
                tooltip: "3D Buildings",
                icon: Icons.view_in_ar_rounded,
                color: navProvider.is3DView
                    ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                    : AppTheme.inkSecondary(context),
              ),
              _BarIconButton(
                onPressed: navProvider.toggleHazardsBoard,
                tooltip: navProvider.tr("Radars & Diversions"),
                icon: Icons.radar_rounded,
                color: navProvider.showHazardsBoard
                    ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                    : (navProvider.upcomingDiversions.isNotEmpty
                        ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                        : AppTheme.crispAccent(context, AppTheme.logoRoyalBlue)),
              ),
              _BarIconButton(
                onPressed: navProvider.toggleIncidentPicker,
                tooltip: navProvider.tr("Report Hazard"),
                icon: Icons.add_alert_rounded,
                color: navProvider.showIncidentPicker
                    ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                    : AppTheme.inkSecondary(context),
              ),
              _BarIconButton(
                onPressed: navProvider.toggleAllSignalsBoard,
                tooltip: navProvider.tr("All Signals"),
                icon: Icons.format_list_numbered_rounded,
                color: navProvider.showAllSignalsBoard
                    ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                    : AppTheme.inkSecondary(context),
              ),
              Builder(
                builder: (context) {
                  final limitColor = AppTheme.crispAccent(
                    context,
                    navProvider.autoRefreshEnabled
                        ? AppTheme.neonGreen
                        : AppTheme.textMuted,
                  );
                  return Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3.5),
                    decoration: BoxDecoration(
                      color: limitColor.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: limitColor.withValues(alpha: 0.52),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: limitColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          "${navProvider.currentRoadSpeedLimitKmH}",
                          style: TextStyle(
                            color: AppTheme.inkPrimary(context),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      );
    }

    // Active Route / Drive Mode Bar (Live GPS + Sim Preview + Telemetry Tools)
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: isCompact ? 10 : 14,
          vertical: isCompact ? 6 : 8,
        ),
        decoration: AppTheme.glassCardDecoration(
          context: context,
          glowColor: (navProvider.isSimulating || navProvider.isLiveGpsTracking)
              ? AppTheme.neonGreen
              : AppTheme.logoAzure,
          showGlow: navProvider.isSimulating || navProvider.isLiveGpsTracking,
        ),
        child: Wrap(
          spacing: isCompact ? 6 : 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.center,
          children: [
            // Live Digital Speedometer Pill
            Container(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? 9 : 12,
                vertical: isCompact ? 4 : 5,
              ),
              decoration: BoxDecoration(
                color: AppTheme.subtleFill(context, alpha: 0.065),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue)
                      .withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    "${navProvider.vehicleSpeedKmH}",
                    style: TextStyle(
                      color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                      fontSize: isCompact ? 17 : 20,
                      fontWeight: FontWeight.w900,
                      height: 1.0,
                    ),
                  ),
                  const SizedBox(width: 3),
                  Text(
                    "km/h",
                    style: TextStyle(
                      color: AppTheme.inkSecondary(context),
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),

            // Real-Time Live GPS Drive Toggle Pill
            InkWell(
              onTap: () {
                if (navProvider.isLiveGpsTracking) {
                  navProvider.stopLiveGpsTracking();
                } else {
                  navProvider.enterLiveDriveMode();
                }
              },
              borderRadius: BorderRadius.circular(10),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: navProvider.isLiveGpsTracking
                      ? AppTheme.neonGreen.withValues(alpha: 0.16)
                      : AppTheme.subtleFill(context, alpha: 0.055),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: navProvider.isLiveGpsTracking
                        ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                        : AppTheme.subtleBorder(context, alpha: 0.15),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.gps_fixed_rounded,
                      color: navProvider.isLiveGpsTracking
                          ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                          : AppTheme.inkSecondary(context),
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      navProvider.tr("LIVE GPS"),
                      style: TextStyle(
                        color: navProvider.isLiveGpsTracking
                            ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                            : AppTheme.inkSecondary(context),
                        fontSize: 10.5,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Play / Pause Sim Preview
            InkWell(
              onTap: () {
                if (navProvider.isSimulating) {
                  navProvider.pauseDriveSimulation();
                } else {
                  navProvider.startDriveSimulation();
                }
              },
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                decoration: BoxDecoration(
                  color: navProvider.isSimulating ? AppTheme.signalRed : AppTheme.neonGreen,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      navProvider.isSimulating ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      color: Colors.black,
                      size: 16,
                    ),
                    if (!isCompact) ...[
                      const SizedBox(width: 3),
                      Text(
                        navProvider.tr(navProvider.isSimulating ? "Pause" : "Sim"),
                        style: const TextStyle(
                          color: Colors.black,
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Speed Multipliers (1x, 2x, 4x, 8x)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [1.0, 2.0, 4.0, 8.0].map((speed) {
                final isSelected = navProvider.simSpeedMultiplier == speed;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.5),
                  child: InkWell(
                    onTap: () => navProvider.setSimSpeedMultiplier(speed),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      padding: EdgeInsets.symmetric(
                        horizontal: isCompact ? 6 : 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? AppTheme.logoRoyalBlue
                            : AppTheme.subtleFill(context, alpha: 0.06),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(
                        "${speed.toStringAsFixed(0)}x",
                        style: TextStyle(
                          color: isSelected
                              ? Colors.white
                              : AppTheme.inkPrimary(context),
                          fontWeight: FontWeight.bold,
                          fontSize: 10.5,
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),

            // Skip to Next Signal
            InkWell(
              onTap: navProvider.skipToNextSignal,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.skip_next_rounded,
                      color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                      size: 17,
                    ),
                    if (!isCompact) ...[
                      const SizedBox(width: 2),
                      Text(
                        navProvider.tr("Next Signal"),
                        style: TextStyle(
                          color: AppTheme.crispAccent(context, AppTheme.logoRoyalBlue),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Toggle All Route Signals Live Board (with live next countdown badge)
            Builder(
              builder: (context) {
                final nextSig = navProvider.nextTrafficSignal;
                if (nextSig == null) {
                  return _BarIconButton(
                    onPressed: navProvider.toggleAllSignalsBoard,
                    tooltip: navProvider.tr("All Signals"),
                    icon: Icons.traffic_rounded,
                    color: navProvider.showAllSignalsBoard
                        ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                        : AppTheme.inkSecondary(context),
                  );
                }
                final sigColor = AppTheme.crispAccent(
                  context,
                  nextSig.currentState == SignalLightState.red
                      ? AppTheme.signalRed
                      : (nextSig.currentState == SignalLightState.yellow
                          ? AppTheme.neonAmber
                          : AppTheme.neonGreen),
                );
                return InkWell(
                  onTap: navProvider.toggleAllSignalsBoard,
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                    decoration: BoxDecoration(
                      color: sigColor.withValues(alpha: navProvider.showAllSignalsBoard ? 0.22 : 0.12),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: sigColor.withValues(alpha: 0.65)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.traffic_rounded, color: sigColor, size: 13),
                        const SizedBox(width: 3),
                        Text(
                          "${nextSig.remainingSeconds}s",
                          style: TextStyle(
                            color: sigColor,
                            fontSize: 11,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            // Toggle Speed Cameras, Speed Limits & Diversions Live Board
            _BarIconButton(
              onPressed: navProvider.toggleHazardsBoard,
              tooltip: navProvider.tr("Radars & Diversions"),
              icon: Icons.radar_rounded,
              color: navProvider.showHazardsBoard
                  ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                  : (navProvider.upcomingDiversions.isNotEmpty
                      ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                      : AppTheme.inkSecondary(context)),
            ),

            // Turn-by-Turn Steps Sheet
            _BarIconButton(
              onPressed: navProvider.toggleDirectionsStepsSheet,
              tooltip: navProvider.tr("Turn-by-Turn Steps"),
              icon: Icons.list_alt_rounded,
              color: navProvider.showDirectionsStepsSheet
                  ? AppTheme.crispAccent(context, AppTheme.neonGreen)
                  : AppTheme.inkSecondary(context),
            ),

            // Report Road Hazard
            _BarIconButton(
              onPressed: navProvider.toggleIncidentPicker,
              tooltip: navProvider.tr("Report Hazard"),
              icon: Icons.add_alert_rounded,
              color: navProvider.showIncidentPicker
                  ? AppTheme.crispAccent(context, AppTheme.neonAmber)
                  : AppTheme.inkSecondary(context),
            ),

            // Share Live ETA
            _BarIconButton(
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
              icon: Icons.share_location_rounded,
              color: AppTheme.inkSecondary(context),
            ),

            // Mute / Unmute Voice Guidance
            _BarIconButton(
              onPressed: navProvider.audioService.toggleMute,
              tooltip: navProvider.tr("Voice Guidance"),
              icon: navProvider.audioService.isMuted
                  ? Icons.volume_off_rounded
                  : Icons.volume_up_rounded,
              color: navProvider.audioService.isMuted
                  ? AppTheme.signalRed
                  : AppTheme.inkSecondary(context),
            ),

            // HUD Windshield Mode
            InkWell(
              onTap: () => navProvider.setMapMode(MapDisplayMode.hudMode),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                decoration: BoxDecoration(
                  color: AppTheme.neonAmber.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppTheme.crispAccent(context, AppTheme.neonAmber)
                        .withValues(alpha: 0.55),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.edgesensor_high_rounded,
                      color: AppTheme.crispAccent(context, AppTheme.neonAmber),
                      size: 15,
                    ),
                    if (!isCompact) ...[
                      const SizedBox(width: 4),
                      Text(
                        navProvider.tr("HUD Mode"),
                        style: TextStyle(
                          color: AppTheme.crispAccent(context, AppTheme.neonAmber),
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),

            // Exit Drive Mode or Clear Route
            _BarIconButton(
              onPressed: navProvider.isInDriveMode
                  ? navProvider.exitDriveModeToRoutePreview
                  : navProvider.clearRouteToExplore,
              tooltip: navProvider.isInDriveMode ? "Exit Drive Mode" : "Exit Route",
              icon: Icons.close_rounded,
              color: AppTheme.inkSecondary(context),
            ),
          ],
        ),
      ),
    );
  }
}

class _BarIconButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;
  final Color color;

  const _BarIconButton({
    required this.onPressed,
    required this.tooltip,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
      padding: const EdgeInsets.all(3),
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, color: color, size: 18),
    );
  }
}
