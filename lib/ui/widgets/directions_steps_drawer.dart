import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class DirectionsStepsDrawer extends StatelessWidget {
  const DirectionsStepsDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    if (!navProvider.showDirectionsStepsSheet || navProvider.activeRoute == null) {
      return const SizedBox.shrink();
    }

    final steps = navProvider.activeRoute!.steps;
    final progress = navProvider.routeProgress;

    return Container(
      width: 335,
      constraints: const BoxConstraints(maxHeight: 280),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassCardDecoration(
        glowColor: AppTheme.neonGreen,
        showGlow: true,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.turn_slight_right_rounded, color: AppTheme.neonGreen, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  "${navProvider.tr("Turn-by-Turn Steps")} (${steps.length})",
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
              ),
              Tooltip(
                message: "Copy GeoJSON",
                child: IconButton(
                  onPressed: () {
                    final geoJson = navProvider.exportActiveRouteGeoJson();
                    if (geoJson != null) {
                      Clipboard.setData(ClipboardData(text: geoJson));
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text("Route GeoJSON copied to clipboard"),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.data_object_rounded, color: AppTheme.cyberBlue, size: 18),
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleDirectionsStepsSheet,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
              ),
            ],
          ),
          const Divider(color: AppTheme.surfaceBorder, height: 10),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: steps.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final step = steps[index];
                final isPassed = step.routeProgress < progress - 0.01;
                return InkWell(
                  onTap: () => navProvider.jumpToStep(step),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: isPassed ? 0.2 : 0.42),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isPassed ? Colors.white10 : AppTheme.cyberBlue.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          step.icon,
                          color: isPassed ? Colors.white38 : AppTheme.neonGreen,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                navProvider.tr(step.instruction),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: isPassed ? Colors.white54 : Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              if (step.roadName.isNotEmpty)
                                Text(
                                  step.roadName,
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.55),
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          step.distanceText,
                          style: const TextStyle(
                            color: AppTheme.cyberBlue,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
