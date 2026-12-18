import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../models/road_incident.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class IncidentReportSheet extends StatelessWidget {
  const IncidentReportSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final activeAlert = navProvider.activeIncidentAlert;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (activeAlert != null && !activeAlert.type.isDiversionOrClosure)
          Container(
            width: 310,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: AppTheme.glassCardDecoration(
              glowColor: activeAlert.type.color,
              showGlow: true,
            ),
            child: Row(
              children: [
                Icon(activeAlert.type.icon, color: activeAlert.type.color, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        activeAlert.type.label,
                        style: TextStyle(
                          color: activeAlert.type.color,
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        "${activeAlert.description} · ${activeAlert.confirmations} reports",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: () => navProvider.confirmIncident(activeAlert.id),
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.neonGreen,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: Size.zero,
                  ),
                  child: const Text(
                    "Confirm",
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
        if (navProvider.showIncidentPicker)
          Container(
            width: 310,
            padding: const EdgeInsets.all(12),
            decoration: AppTheme.glassCardDecoration(
              glowColor: AppTheme.neonAmber,
              showGlow: true,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.add_alert_rounded, color: AppTheme.neonAmber, size: 17),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        navProvider.tr("Report Hazard"),
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: navProvider.toggleIncidentPicker,
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 17),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  childAspectRatio: 0.96,
                  children: IncidentType.values.map((type) {
                    return InkWell(
                      onTap: () => navProvider.reportIncident(type),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: type.color.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: type.color.withValues(alpha: 0.55)),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(type.icon, color: type.color, size: 18),
                            const SizedBox(height: 3),
                            Text(
                              type.label.split(' ').last,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
