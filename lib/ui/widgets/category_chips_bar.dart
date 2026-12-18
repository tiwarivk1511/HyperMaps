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
      color: AppTheme.cyberBlue,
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
      color: Color(0xFFFB923C),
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
      color: Color(0xFFA78BFA),
    ),
    (
      category: PoiCategory.transitHub,
      label: 'Metro & Trains',
      icon: Icons.directions_subway_rounded,
      color: Color(0xFF38BDF8),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final selectedCategory = navProvider.selectedPoiCategory;

    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        boxShadow: const [
          BoxShadow(color: Colors.black45, blurRadius: 10, offset: Offset(0, 3)),
        ],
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: isSelected ? color : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isSelected ? color : Colors.white.withValues(alpha: 0.14),
              width: 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: color.withValues(alpha: 0.35),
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
                    color: isSelected ? Colors.black : color,
                  ),
                )
              else
                Icon(
                  icon,
                  size: 14,
                  color: isSelected ? Colors.black : color,
                ),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? Colors.black : AppTheme.textPrimary,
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
