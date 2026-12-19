import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../models/poi_marker.dart';
import '../../providers/navigation_provider.dart';
import '../theme/app_theme.dart';

/// Horizontally scrollable Google Maps-style Category Chips bar overlaying the map view.
class CategoryChipsOverlayBar extends StatelessWidget {
  const CategoryChipsOverlayBar({super.key});

  static const List<({PoiCategory category, String label, IconData icon, Color color})>
      _chips = [
    (
      category: PoiCategory.chargingStation,
      label: 'EV Charging',
      icon: Icons.ev_station_rounded,
      color: AppTheme.logoCyan,
    ),
    (
      category: PoiCategory.gasStation,
      label: 'Fuel',
      icon: Icons.local_gas_station_rounded,
      color: AppTheme.neonAmber,
    ),
    (
      category: PoiCategory.parking,
      label: 'Parking',
      icon: Icons.local_parking_rounded,
      color: AppTheme.neonGreen,
    ),
    (
      category: PoiCategory.restaurant,
      label: 'Restaurants',
      icon: Icons.restaurant_rounded,
      color: AppTheme.logoWarmOrange,
    ),
    (
      category: PoiCategory.hospital,
      label: 'Hospitals',
      icon: Icons.local_hospital_rounded,
      color: AppTheme.signalRed,
    ),
    (
      category: PoiCategory.attraction,
      label: 'Attractions',
      icon: Icons.attractions_rounded,
      color: AppTheme.logoCoral,
    ),
    (
      category: PoiCategory.transitHub,
      label: 'Metro & Trains',
      icon: Icons.directions_subway_rounded,
      color: AppTheme.logoRoyalBlue,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final selectedCategory = navProvider.selectedPoiCategory;

    return Container(
      height: 42,
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3.5),
      decoration: AppTheme.glassCardDecoration(
        context: context,
        borderRadius: 22,
        opacity: 0.94,
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (int i = 0; i < _chips.length; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              _CategoryChipPill(
                label: navProvider.tr(_chips[i].label),
                icon: _chips[i].icon,
                color: _chips[i].color,
                isSelected: selectedCategory == _chips[i].category,
                isLoading: navProvider.isLoadingCategoryPois &&
                    selectedCategory == _chips[i].category,
                onTap: () {
                  final next = selectedCategory == _chips[i].category
                      ? null
                      : _chips[i].category;
                  navProvider.selectPoiCategory(next);
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CategoryChipPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool isSelected;
  final bool isLoading;
  final VoidCallback onTap;

  const _CategoryChipPill({
    required this.label,
    required this.icon,
    required this.color,
    required this.isSelected,
    required this.isLoading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final light = AppTheme.isLight(context);
    final accent = AppTheme.crispAccent(context, color);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected
                ? accent.withValues(alpha: light ? 0.14 : 0.22)
                : AppTheme.subtleFill(context, alpha: 0.045),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected
                  ? accent
                  : AppTheme.subtleBorder(context, alpha: 0.13),
              width: isSelected ? 1.25 : 1.0,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: accent.withValues(alpha: light ? 0.14 : 0.24),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isLoading)
                SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent,
                  ),
                )
              else
                Icon(
                  icon,
                  size: 14,
                  color: accent,
                ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? accent : AppTheme.inkPrimary(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
