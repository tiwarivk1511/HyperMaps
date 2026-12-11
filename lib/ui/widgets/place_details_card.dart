import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

class PlaceDetailsCard extends StatelessWidget {
  const PlaceDetailsCard({super.key});

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final poi = navProvider.selectedPoi;
    if (poi == null) return const SizedBox.shrink();

    final isSaved = navProvider.isPoiSaved(poi.id);

    return Container(
      width: 335,
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassCardDecoration(
        glowColor: poi.color,
        showGlow: true,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: poi.color.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(poi.icon, color: poi.color, size: 22),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      poi.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(Icons.star_rounded, color: AppTheme.neonAmber, size: 14),
                        const SizedBox(width: 3),
                        Text(
                          "${poi.rating} (${poi.reviewCount})",
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                          decoration: BoxDecoration(
                            color: (poi.isOpenNow ? AppTheme.neonGreen : AppTheme.signalRed)
                                .withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            poi.openHours,
                            style: TextStyle(
                              color: poi.isOpenNow ? AppTheme.neonGreen : AppTheme.signalRed,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: () => navProvider.selectPoi(null),
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, color: Colors.white70, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            poi.address,
            style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 11),
          ),
          if (poi.amenities.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 5,
              runSpacing: 5,
              children: poi.amenities
                  .map(
                    (a) => Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        a,
                        style: const TextStyle(color: Colors.white70, fontSize: 10),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => navProvider.navigateToPoi(poi),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.neonGreen,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  icon: const Icon(Icons.directions_rounded, size: 16),
                  label: Text(
                    navProvider.tr("Navigate Here"),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              OutlinedButton.icon(
                onPressed: () => navProvider.addPitStopFromPoi(poi),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.cyberBlue,
                  side: const BorderSide(color: AppTheme.cyberBlue),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                icon: const Icon(Icons.add_location_alt_rounded, size: 15),
                label: Text(
                  navProvider.tr("Add Pit-Stop"),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 6),
              IconButton(
                onPressed: () => navProvider.toggleSavePoi(poi.id),
                tooltip: navProvider.tr(isSaved ? "Saved" : "Save Place"),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white10,
                ),
                icon: Icon(
                  isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                  color: isSaved ? AppTheme.neonAmber : Colors.white,
                  size: 18,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
