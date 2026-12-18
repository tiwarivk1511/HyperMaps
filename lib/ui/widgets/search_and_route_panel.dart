import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/navigation_route.dart' hide RideHailingOption;
import '../../models/poi_marker.dart';
import '../../models/traffic_signal.dart';
import '../../models/transit_and_ride.dart';
import '../../providers/navigation_provider.dart';
import '../../services/routing_and_places_service.dart';
import '../../services/spatial_poi_pipeline_service.dart';
import '../../services/translation_service.dart';
import '../theme/app_theme.dart';
import 'category_chips_bar.dart';
import 'hyper_maps_logo.dart';

class SearchAndRoutePanel extends StatefulWidget {
  final double maxWidth;

  const SearchAndRoutePanel({super.key, this.maxWidth = 376});

  @override
  State<SearchAndRoutePanel> createState() => _SearchAndRoutePanelState();
}

class _SearchAndRoutePanelState extends State<SearchAndRoutePanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _pickingOrigin = false;
  bool _showSuggestions = false;
  bool _aiPromptMode = false;
  bool _editingDirections = true;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _formatDistanceFromCenter(NavigationProvider nav, PoiMarker poi) {
    final ref = (nav.selectedPoiCategory != null && nav.lastCategorySearchCenter != null)
        ? nav.lastCategorySearchCenter!
        : nav.mapCenter;
    final meters = SpatialPoiPipelineService.haversineDistanceMeters(ref, poi.location).round();
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '$meters m';
  }

  IconData _iconForPlaceSuggestion(PlaceSuggestion place) {
    final cat = place.categoryLabel.toLowerCase();
    final title = place.title.toLowerCase();
    if (cat.contains('metro') ||
        cat.contains('train') ||
        cat.contains('transit') ||
        cat.contains('subway') ||
        title.contains('metro')) {
      return Icons.directions_subway_rounded;
    }
    if (cat.contains('attraction') ||
        cat.contains('museum') ||
        cat.contains('landmark') ||
        cat.contains('park')) {
      return Icons.attractions_rounded;
    }
    if (cat.contains('cafe') || cat.contains('coffee') || title.contains('cafe')) {
      return Icons.local_cafe_rounded;
    }
    if (cat.contains('restaurant') || cat.contains('food') || cat.contains('bakery')) {
      return Icons.restaurant_rounded;
    }
    if (cat.contains('office') ||
        cat.contains('company') ||
        cat.contains('tech') ||
        cat.contains('corporate') ||
        cat.contains('industrial') ||
        cat.contains('commercial')) {
      return Icons.business_rounded;
    }
    if (cat.contains('hospital') || cat.contains('clinic') || cat.contains('pharmacy')) {
      return Icons.local_hospital_rounded;
    }
    if (cat.contains('hotel') || cat.contains('mall') || cat.contains('shop')) {
      return Icons.storefront_rounded;
    }
    if (cat.contains('road') ||
        cat.contains('street') ||
        cat.contains('house') ||
        cat.contains('address') ||
        cat.contains('sector') ||
        cat.contains('residential')) {
      return Icons.signpost_rounded;
    }
    return Icons.location_on_rounded;
  }

  String _categoryDisplayLabel(PoiCategory category) {
    switch (category) {
      case PoiCategory.chargingStation:
        return 'EV Charging';
      case PoiCategory.gasStation:
        return 'Fuel, CNG & EV Stations';
      case PoiCategory.parking:
        return 'Parking Spots';
      case PoiCategory.restaurant:
        return 'Restaurants & Cafes';
      case PoiCategory.hospital:
        return 'Hospitals & Clinics';
      case PoiCategory.attraction:
        return 'Attractions & Spots';
      case PoiCategory.transitHub:
        return 'Metro & Train Stations';
      default:
        return 'Nearby Places';
    }
  }

  Color _categoryColor(PoiCategory category) {
    switch (category) {
      case PoiCategory.chargingStation:
        return AppTheme.cyberBlue;
      case PoiCategory.gasStation:
        return AppTheme.neonAmber;
      case PoiCategory.parking:
        return AppTheme.neonGreen;
      case PoiCategory.restaurant:
        return const Color(0xFFFB923C);
      case PoiCategory.hospital:
        return AppTheme.signalRed;
      case PoiCategory.attraction:
        return const Color(0xFFA78BFA);
      case PoiCategory.transitHub:
        return const Color(0xFF38BDF8);
      default:
        return AppTheme.primaryBlue;
    }
  }

  IconData _categoryIcon(PoiCategory category) {
    switch (category) {
      case PoiCategory.chargingStation:
        return Icons.ev_station_rounded;
      case PoiCategory.gasStation:
        return Icons.local_gas_station_rounded;
      case PoiCategory.parking:
        return Icons.local_parking_rounded;
      case PoiCategory.restaurant:
        return Icons.restaurant_rounded;
      case PoiCategory.hospital:
        return Icons.local_hospital_rounded;
      case PoiCategory.attraction:
        return Icons.attractions_rounded;
      case PoiCategory.transitHub:
        return Icons.directions_subway_rounded;
      default:
        return Icons.place_rounded;
    }
  }

  void _applyPickedSuggestion(NavigationProvider navProvider, PlaceSuggestion place) {
    setState(() {
      _showSuggestions = false;
      _searchCtrl.clear();
    });
    if (_pickingOrigin) {
      _pickingOrigin = false;
      navProvider.setOriginPlace(place);
    } else if (navProvider.isDirectionsMode) {
      navProvider.setDestinationPlace(place);
    } else {
      navProvider.selectSearchedPlace(place);
    }
  }

  Future<void> _handleSearchSubmit(NavigationProvider navProvider, String val) async {
    final trimmed = val.trim();
    if (trimmed.isEmpty) return;
    if (_aiPromptMode) {
      _searchCtrl.clear();
      await navProvider.askAiCopilot(trimmed);
      return;
    }

    setState(() => _showSuggestions = true);
    final top = await navProvider.submitInstantSearch(trimmed);
    if (!mounted) return;
    if (top != null) {
      _applyPickedSuggestion(navProvider, top);
    }
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final isDrive = navProvider.isInDriveMode;
    final isCompact = widget.maxWidth < 360 || MediaQuery.sizeOf(context).width < 740;

    // Compact Turn-by-Turn Maneuver Card when collapsed
    if (!navProvider.isSearchPanelExpanded) {
      final step = navProvider.currentStep;
      final trafficColor = navProvider.aheadTrafficLevel.color;
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 11 : 14,
            vertical: isCompact ? 9 : 12,
          ),
          decoration: AppTheme.glassCardDecoration(
            glowColor: AppTheme.neonGreen,
            showGlow: isDrive,
          ),
          child: Row(
            children: [
              Container(
                width: isCompact ? 40 : 44,
                height: isCompact ? 40 : 44,
                decoration: BoxDecoration(
                  color: AppTheme.neonGreen.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.65)),
                ),
                child: Icon(
                  step?.icon ?? Icons.navigation_rounded,
                  color: AppTheme.neonGreen,
                  size: isCompact ? 22 : 25,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Text(
                          navProvider.hasActiveRoute
                              ? '${navProvider.distanceToNextManeuverMeters} m'
                              : 'HyperMaps',
                          style: TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: isCompact ? 15 : 17,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                        if (navProvider.hasActiveRoute) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: trafficColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              navProvider.isLiveGpsTracking ? 'LIVE GPS' : 'DRIVE',
                              style: TextStyle(
                                color: trafficColor,
                                fontSize: 9,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      navProvider.tr(
                        step?.instruction ?? navProvider.activeRoute?.name ?? 'Explore Map',
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleSearchPanel,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                tooltip: 'Expand Menu',
                icon: const Icon(Icons.tune_rounded, color: AppTheme.textSecondary, size: 19),
              ),
            ],
          ),
        ),
      );
    }

    final routes = navProvider.filteredRoutes;
    final screenH = MediaQuery.sizeOf(context).height;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: widget.maxWidth,
        maxHeight: isCompact
            ? (routes.isNotEmpty ? screenH * 0.68 : screenH * 0.58)
            : screenH * 0.78,
      ),
      child: Container(
        padding: EdgeInsets.all(isCompact ? 11 : 14),
        decoration: AppTheme.glassCardDecoration(
          glowColor: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.primaryBlue,
          showGlow: _aiPromptMode,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Sleek Brand Header + Actions
            Row(
              children: [
                HyperMapsLogoPin(
                  size: isCompact ? 26 : 30,
                  showGlow: true,
                  glowOpacity: 0.4,
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      RichText(
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        text: TextSpan(
                          children: [
                            TextSpan(
                              text: 'Hyper',
                              style: TextStyle(
                                fontSize: isCompact ? 14.5 : 16,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                                foreground: Paint()
                                  ..shader = const LinearGradient(
                                    colors: [Color(0xFF00D2FF), Color(0xFF00A3FF)],
                                  ).createShader(
                                    const Rect.fromLTWH(0, 0, 100, 30),
                                  ),
                              ),
                            ),
                            TextSpan(
                              text: 'Maps',
                              style: TextStyle(
                                fontSize: isCompact ? 14.5 : 16,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.3,
                                color: AppTheme.hudTextWhite,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!isCompact)
                        Text(
                          navProvider.tr('BY HYPERLOGICS INFOTECH'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 8.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                          ),
                        ),
                    ],
                  ),
                ),
                _CompactHeaderIcon(
                  onPressed: navProvider.openPermissionsDialog,
                  tooltip: navProvider.tr('App Permissions'),
                  icon: navProvider.hasAllRequiredPermissions
                      ? Icons.verified_user_rounded
                      : Icons.gpp_maybe_rounded,
                  color: navProvider.hasAllRequiredPermissions
                      ? AppTheme.neonGreen
                      : AppTheme.neonAmber,
                ),
                _CompactHeaderIcon(
                  onPressed: () {
                    setState(() {
                      _aiPromptMode = !_aiPromptMode;
                      if (_aiPromptMode) _showSuggestions = false;
                    });
                  },
                  tooltip: 'AI Co-Pilot',
                  icon: Icons.auto_awesome_rounded,
                  color: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.textSecondary,
                ),
                _CompactHeaderIcon(
                  onPressed: navProvider.toggleDirectionsMode,
                  tooltip: navProvider.tr('Directions'),
                  icon: Icons.directions_rounded,
                  color: navProvider.isDirectionsMode ? AppTheme.neonGreen : AppTheme.cyberBlue,
                ),
                const SizedBox(width: 2),
                _LanguageDropdown(navProvider: navProvider, compact: isCompact),
                _CompactHeaderIcon(
                  onPressed: navProvider.toggleSearchPanel,
                  tooltip: 'Minimize Panel',
                  icon: Icons.keyboard_arrow_up_rounded,
                  color: AppTheme.textSecondary,
                ),
              ],
            ),

            SizedBox(height: isCompact ? 8 : 10),

            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // A-to-B Directions Planner (Drive, EV, 2W, Walk, Metro/Rail, Ride-Hailing)
                    if (navProvider.isDirectionsMode) ...[
                      if (routes.isNotEmpty && !_editingDirections)
                        _buildCollapsedDirectionsSummary(navProvider)
                      else
                        _buildDirectionsPlanner(navProvider),
                      const SizedBox(height: 8),
                    ],

                    // Clean Authoritative Search Bar (collapsed on mobile when active routes are shown)
                    if (!(isCompact && navProvider.isDirectionsMode && routes.isNotEmpty && !_editingDirections))
                      TextField(
                      controller: _searchCtrl,
                      style: const TextStyle(color: AppTheme.textPrimary, fontSize: 13),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: _aiPromptMode
                            ? 'Ask AI: shortest route to IGI Airport, EV nearby...'
                            : (_pickingOrigin
                                ? '${navProvider.tr('Origin')}: ${navProvider.tr('Search city, route, signals, EV...')}'
                                : navProvider.tr('Search city, route, signals, EV...')),
                        hintStyle: TextStyle(
                          color: _aiPromptMode
                              ? AppTheme.deepPurpleAccent.withValues(alpha: 0.85)
                              : AppTheme.textMuted,
                          fontSize: 12,
                        ),
                        prefixIcon: Icon(
                          _aiPromptMode ? Icons.auto_awesome_rounded : Icons.search_rounded,
                          color: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.cyberBlue,
                          size: 18,
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_searchCtrl.text.trim().isNotEmpty)
                              IconButton(
                                tooltip: _aiPromptMode ? 'Ask AI' : 'Search Place',
                                icon: Icon(
                                  _aiPromptMode ? Icons.send_rounded : Icons.arrow_forward_rounded,
                                  color: _aiPromptMode ? AppTheme.neonGreen : AppTheme.cyberBlue,
                                  size: 17,
                                ),
                                onPressed: () => _handleSearchSubmit(navProvider, _searchCtrl.text),
                              ),
                            if (_searchCtrl.text.isNotEmpty || _showSuggestions)
                              IconButton(
                                icon: const Icon(Icons.close_rounded,
                                    color: AppTheme.textMuted, size: 17),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  navProvider.setSearchQuery('');
                                  setState(() => _showSuggestions = false);
                                },
                              ),
                          ],
                        ),
                        filled: true,
                        fillColor: Colors.white.withValues(alpha: 0.06),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.11)),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.11)),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(11),
                          borderSide: BorderSide(
                            color: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.primaryBlue,
                            width: 1.4,
                          ),
                        ),
                      ),
                      onTap: () {
                        if (!_aiPromptMode) {
                          setState(() => _showSuggestions = true);
                        }
                      },
                      onChanged: (val) {
                        if (_aiPromptMode) {
                          setState(() {});
                        } else {
                          setState(() => _showSuggestions = true);
                          navProvider.setSearchQuery(val);
                        }
                      },
                      onSubmitted: (val) => _handleSearchSubmit(navProvider, val),
                    ),

                    // AI Co-Pilot Reply Banner
                    if (navProvider.aiReplyBanner != null) ...[
                      const SizedBox(height: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                        decoration: BoxDecoration(
                          color: AppTheme.deepPurpleAccent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: AppTheme.deepPurpleAccent.withValues(alpha: 0.38),
                          ),
                        ),
                        child: Row(
                          children: [
                            if (navProvider.isAiBusy)
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            else
                              const Icon(
                                Icons.auto_awesome_rounded,
                                color: AppTheme.deepPurpleAccent,
                                size: 15,
                              ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                navProvider.aiReplyBanner!,
                                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 11),
                              ),
                            ),
                            InkWell(
                              onTap: navProvider.dismissAiReplyBanner,
                              child: const Icon(Icons.close_rounded,
                                  color: AppTheme.textMuted, size: 15),
                            ),
                          ],
                        ),
                      ),
                    ],

                    // Search Suggestions Dropdown (with contact/rating/distance previews)
                    if (!_aiPromptMode && _showSuggestions) ...[
                      const SizedBox(height: 6),
                      Container(
                        constraints: const BoxConstraints(maxHeight: 245),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                        ),
                        child: Material(
                          color: const Color(0xFF0E1525),
                          borderRadius: BorderRadius.circular(10),
                          clipBehavior: Clip.antiAlias,
                          child: navProvider.isSearchingPlaces
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 15,
                                        height: 15,
                                        child: CircularProgressIndicator(strokeWidth: 2),
                                      ),
                                      SizedBox(width: 10),
                                      Text(
                                        'Searching places, transit & addresses...',
                                        style: TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : (navProvider.placeSuggestions.isEmpty
                                  ? const Padding(
                                      padding: EdgeInsets.all(12),
                                      child: Text(
                                        'No matching places found. Try a spot, metro station, company or street.',
                                        style: TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 11,
                                        ),
                                      ),
                                    )
                                  : ListView.separated(
                                      shrinkWrap: true,
                                      itemCount: navProvider.placeSuggestions.length,
                                      separatorBuilder: (_, _) =>
                                          const Divider(color: Colors.white10, height: 1),
                                      itemBuilder: (context, idx) {
                                        final place = navProvider.placeSuggestions[idx];
                                        final addressText =
                                            (place.fullAddress != null &&
                                                    place.fullAddress!.trim().isNotEmpty)
                                                ? place.fullAddress!
                                                : place.subtitle;
                                        return ListTile(
                                          dense: true,
                                          visualDensity: VisualDensity.compact,
                                          contentPadding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 3,
                                          ),
                                          leading: Icon(
                                            _iconForPlaceSuggestion(place),
                                            color: AppTheme.cyberBlue,
                                            size: 18,
                                          ),
                                          title: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  place.title,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: AppTheme.textPrimary,
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                              if (place.categoryLabel.trim().isNotEmpty &&
                                                  place.categoryLabel != 'Place') ...[
                                                const SizedBox(width: 5),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: AppTheme.primaryBlue
                                                        .withValues(alpha: 0.15),
                                                    borderRadius: BorderRadius.circular(5),
                                                  ),
                                                  child: Text(
                                                    place.categoryLabel,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      color: AppTheme.cyberBlue,
                                                      fontSize: 8.5,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          subtitle: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                addressText,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  color: AppTheme.textSecondary,
                                                  fontSize: 10,
                                                ),
                                              ),
                                              if ((place.phone ?? '').trim().isNotEmpty)
                                                Text(
                                                  place.phone!,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: AppTheme.neonGreen,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                            ],
                                          ),
                                          trailing: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (place.distanceKm != null)
                                                Column(
                                                  mainAxisAlignment: MainAxisAlignment.center,
                                                  crossAxisAlignment: CrossAxisAlignment.end,
                                                  children: [
                                                    Text(
                                                      '${place.distanceKm!.toStringAsFixed(1)} km',
                                                      style: const TextStyle(
                                                        color: AppTheme.cyberBlue,
                                                        fontSize: 10,
                                                        fontWeight: FontWeight.w700,
                                                      ),
                                                    ),
                                                    if (place.etaMinutes != null)
                                                      Text(
                                                        '~${place.etaMinutes}m',
                                                        style: const TextStyle(
                                                          color: AppTheme.textMuted,
                                                          fontSize: 9,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              IconButton(
                                                tooltip: 'Navigate here',
                                                constraints: const BoxConstraints(
                                                  minWidth: 28,
                                                  minHeight: 28,
                                                ),
                                                padding: EdgeInsets.zero,
                                                icon: const Icon(
                                                  Icons.directions_rounded,
                                                  color: AppTheme.neonGreen,
                                                  size: 16,
                                                ),
                                                onPressed: () {
                                                  setState(() {
                                                    _showSuggestions = false;
                                                    _searchCtrl.clear();
                                                  });
                                                  navProvider.navigateToPlace(place);
                                                },
                                              ),
                                            ],
                                          ),
                                          onTap: () =>
                                              _applyPickedSuggestion(navProvider, place),
                                        );
                                      },
                                    )),
                        ),
                      ),
                    ],

                    if (!isCompact &&
                        (navProvider.hasActiveRoute || navProvider.isInDriveMode)) ...[
                      const SizedBox(height: 8),
                      const CategoryChipsOverlayBar(),
                    ],

                    // Highlighted Category Results List (sorted by Stage 2 Multi-Factor Rank Score)
                    if (navProvider.selectedPoiCategory != null) ...[
                      const SizedBox(height: 8),
                      _buildCategoryResultsCard(navProvider),
                    ],

                    const SizedBox(height: 8),
                    const Divider(color: AppTheme.surfaceBorder, height: 1),
                    const SizedBox(height: 8),

                    // Explore Mode Quick Actions OR Active Routes + Transit + Ride-Hailing
                    if (navProvider.isRoutingBusy)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 14),
                        child: Center(child: LinearProgressIndicator()),
                      )
                    else if (routes.isEmpty) ...[
                      _buildExploreQuickSection(navProvider),
                    ] else ...[
                      _buildActiveRoutesSection(context, navProvider, routes, isCompact),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildActiveRoutesSection(
    BuildContext context,
    NavigationProvider navProvider,
    List<NavigationRoute> routes,
    bool isCompact,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${navProvider.tr('AVAILABLE ROUTES')} (${routes.length})',
                style: const TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                ),
              ),
            ),
            InkWell(
              onTap: navProvider.clearRouteToExplore,
              child: const Text(
                'Clear',
                style: TextStyle(
                  color: AppTheme.cyberBlue,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        if (navProvider.aiInsight != null) ...[
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            decoration: BoxDecoration(
              color: AppTheme.neonGreen.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  color: AppTheme.neonGreen,
                  size: 13,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '${navProvider.aiInsight!.headline} · ${navProvider.aiInsight!.summary}',
                    maxLines: isCompact ? 2 : 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // Transit Schedules Section when Metro/Rail is selected
        if (navProvider.travelMode == TravelMode.transit) ...[
          const SizedBox(height: 8),
          _buildTransitRoutesSection(navProvider),
        ],

        // Ride-Hailing Comparison Section when Ride Cab is selected
        if (navProvider.travelMode == TravelMode.rideHailing &&
            navProvider.rideOptions.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildRideHailingSection(navProvider),
        ],

        const SizedBox(height: 7),
        ListView.separated(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: routes.length,
          separatorBuilder: (_, _) => const SizedBox(height: 7),
          itemBuilder: (context, index) {
            final route = routes[index];
            final isSelected = navProvider.activeRoute?.id == route.id;
            final trafficColor = route.overallCongestion.color;

            return InkWell(
              onTap: () => navProvider.selectRoute(route),
              borderRadius: BorderRadius.circular(11),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppTheme.primaryBlue.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(
                    color: isSelected
                        ? AppTheme.primaryBlue
                        : Colors.white.withValues(alpha: 0.09),
                    width: isSelected ? 1.4 : 1.0,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          decoration: BoxDecoration(
                            color: AppTheme.neonGreen.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            navProvider.tr(route.routeBadge),
                            style: const TextStyle(
                              color: AppTheme.neonGreen,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 5),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: trafficColor.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            route.overallCongestion.label,
                            style: TextStyle(
                              color: trafficColor,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${route.totalDurationMins} min',
                          style: const TextStyle(
                            color: AppTheme.cyberBlue,
                            fontWeight: FontWeight.w800,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      navProvider.tr(route.name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${route.totalDistanceKm} km · ${route.trafficSignals.length} ${navProvider.tr('Signals')} · ${route.speedCameras.length} ${navProvider.tr('Radars')} · ${route.incidents.length} ${navProvider.tr('Diversions')} · ${route.tollPlazas.length} ${navProvider.tr('Tolls')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 10,
                      ),
                    ),
                    if (isSelected) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ElevatedButton.icon(
                            onPressed: navProvider.enterLiveDriveMode,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.neonGreen,
                              foregroundColor: Colors.black,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: const Icon(Icons.navigation_rounded, size: 14),
                            label: Text(
                              navProvider.tr('Start Drive'),
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: navProvider.isSimulating
                                ? navProvider.pauseDriveSimulation
                                : navProvider.startDriveSimulation,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppTheme.cyberBlue,
                              side: BorderSide(color: AppTheme.cyberBlue.withValues(alpha: 0.45)),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            icon: Icon(
                              navProvider.isSimulating
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              size: 14,
                            ),
                            label: Text(
                              navProvider.isSimulating ? 'Pause Sim' : 'Sim Drive',
                              style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                            ),
                          ),
                          IconButton(
                            onPressed: navProvider.toggleDirectionsStepsSheet,
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            padding: EdgeInsets.zero,
                            tooltip: navProvider.tr('Turn-by-Turn Steps'),
                            icon: const Icon(
                              Icons.list_alt_rounded,
                              color: AppTheme.cyberBlue,
                              size: 18,
                            ),
                          ),
                          IconButton(
                            onPressed: () {
                              final geoJson = navProvider.exportActiveRouteGeoJson();
                              if (geoJson != null) {
                                Clipboard.setData(ClipboardData(text: geoJson));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('GeoJSON road route copied'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              }
                            },
                            constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                            padding: EdgeInsets.zero,
                            tooltip: 'Copy GeoJSON',
                            icon: const Icon(
                              Icons.data_object_rounded,
                              color: AppTheme.deepPurpleAccent,
                              size: 17,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildTransitRoutesSection(NavigationProvider navProvider) {
    if (navProvider.isLoadingTransit) {
      return Container(
        padding: const EdgeInsets.all(10),
        decoration: AppTheme.subtleTileDecoration(),
        child: const Row(
          children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
            SizedBox(width: 8),
            Text(
              'Loading Metro & Train timetables...',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 10.5),
            ),
          ],
        ),
      );
    }
    if (navProvider.transitRoutes.isEmpty) return const SizedBox.shrink();

    return Container(
      padding: const EdgeInsets.all(9),
      decoration: AppTheme.subtleTileDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.directions_subway_rounded, color: AppTheme.cyberBlue, size: 14),
              const SizedBox(width: 6),
              Text(
                navProvider.tr('Public Transport').toUpperCase(),
                style: const TextStyle(
                  color: AppTheme.cyberBlue,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...navProvider.transitRoutes.map((opt) {
            final selected = navProvider.selectedTransitRoute?.id == opt.id;
            return InkWell(
              onTap: () => navProvider.selectTransitRoute(opt),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: selected
                      ? AppTheme.cyberBlue.withValues(alpha: 0.14)
                      : Colors.black.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: selected
                        ? AppTheme.cyberBlue.withValues(alpha: 0.6)
                        : Colors.white.withValues(alpha: 0.08),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            opt.summaryTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${opt.totalDurationMins} min · ${opt.fareText}',
                          style: const TextStyle(
                            color: AppTheme.neonGreen,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 4,
                      runSpacing: 4,
                      children: opt.legs.map((leg) {
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: leg.lineColor.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(leg.type.icon, color: leg.lineColor, size: 11),
                              const SizedBox(width: 3),
                              Text(
                                '${leg.lineCode} (${leg.durationMins}m)',
                                style: TextStyle(
                                  color: leg.lineColor,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Next departure in ${opt.nextDepartureMins} min · ${opt.walkMins} min walk · ${opt.providerTag}',
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 9.5),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildRideHailingSection(NavigationProvider navProvider) {
    final booked = navProvider.activeBookedRide;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: AppTheme.subtleTileDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.local_taxi_rounded, color: AppTheme.neonAmber, size: 14),
              const SizedBox(width: 6),
              Text(
                navProvider.tr('Ride-Hailing').toUpperCase(),
                style: const TextStyle(
                  color: AppTheme.neonAmber,
                  fontSize: 9.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
            ],
          ),
          if (booked != null) ...[
            const SizedBox(height: 6),
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: AppTheme.neonGreen.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.35)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_rounded, color: AppTheme.neonGreen, size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Confirmed: ${booked.providerName} ${booked.vehicleTier} · ${booked.etaPickupMins} min (${booked.fareEstimateText})',
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: navProvider.clearBookedRide,
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: AppTheme.signalRed,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 6),
          ...navProvider.rideOptions.take(3).map(
                (ride) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    children: [
                      Icon(ride.icon, color: ride.accentColor, size: 15),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Text(
                          '${ride.providerName} ${ride.vehicleTier} · ${ride.etaPickupMins}m',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        ride.fareEstimateText,
                        style: TextStyle(
                          color: ride.accentColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => navProvider.bookRideOption(ride),
                        borderRadius: BorderRadius.circular(5),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: ride.accentColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            navProvider.tr('Book Ride'),
                            style: TextStyle(
                              color: ride.accentColor,
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildCategoryResultsCard(NavigationProvider navProvider) {
    final category = navProvider.selectedPoiCategory!;
    final color = _categoryColor(category);
    final icon = _categoryIcon(category);
    final title = _categoryDisplayLabel(category);
    final pois = navProvider.visiblePois;

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 15),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$title (${pois.length})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: navProvider.isLoadingCategoryPois
                    ? null
                    : () => navProvider.selectPoiCategory(category),
                tooltip: 'Refresh Nearby $title',
                constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
                padding: EdgeInsets.zero,
                icon: Icon(Icons.refresh_rounded, color: color, size: 15),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () => navProvider.selectPoiCategory(null),
                borderRadius: BorderRadius.circular(6),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                  child: Text(
                    'Clear',
                    style: TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (navProvider.isLoadingCategoryPois) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              minHeight: 2.5,
              color: color,
              backgroundColor: Colors.white12,
            ),
            const SizedBox(height: 6),
            Text(
              'Fetching live $title near map area...',
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
            ),
          ] else if (pois.isEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'No $title found in this area. Pan the map or tap Refresh.',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10.5),
                  ),
                ),
                TextButton(
                  onPressed: () => navProvider.selectPoiCategory(category),
                  style: TextButton.styleFrom(
                    foregroundColor: color,
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Retry', style: TextStyle(fontSize: 10.5)),
                ),
              ],
            ),
          ] else ...[
            const SizedBox(height: 4),
            const Text(
              'Highlighted on map · Tap any spot for contact & reviews',
              style: TextStyle(color: AppTheme.textMuted, fontSize: 9.5),
            ),
            const SizedBox(height: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 225),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: pois.length,
                separatorBuilder: (_, _) => const Divider(color: Colors.white10, height: 1),
                itemBuilder: (context, idx) {
                  final poi = pois[idx];
                  final isSelected = navProvider.selectedPoi?.id == poi.id;
                  final contactSummary = poi.phone.trim().isNotEmpty
                      ? poi.phone.trim()
                      : (poi.transitDepartures.isNotEmpty
                          ? poi.transitDepartures.first
                          : (poi.website.trim().isNotEmpty
                              ? poi.website.trim()
                              : poi.openHours));

                  return InkWell(
                    onTap: () => navProvider.selectPoi(poi, focusCamera: true),
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 7),
                      decoration: BoxDecoration(
                        color: isSelected ? color.withValues(alpha: 0.14) : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: isSelected
                            ? Border.all(color: color.withValues(alpha: 0.55))
                            : null,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: color.withValues(alpha: isSelected ? 0.28 : 0.15),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected ? Colors.white : color.withValues(alpha: 0.50),
                                width: isSelected ? 1.5 : 1.0,
                              ),
                            ),
                            child: Icon(poi.icon, color: color, size: 15),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        poi.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppTheme.textPrimary,
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    if (poi.specialty.trim().isNotEmpty) ...[
                                      const SizedBox(width: 4),
                                      Flexible(
                                        flex: 0,
                                        child: ConstrainedBox(
                                          constraints: const BoxConstraints(maxWidth: 74),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 4,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: color.withValues(alpha: 0.15),
                                              borderRadius: BorderRadius.circular(4),
                                            ),
                                            child: Text(
                                              poi.specialty,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: color,
                                                fontSize: 8,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 1.5),
                                Text(
                                  poi.address,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 9.5,
                                  ),
                                ),
                                const SizedBox(height: 2.5),
                                Row(
                                  children: [
                                    Icon(
                                      poi.phone.trim().isNotEmpty
                                          ? Icons.call_rounded
                                          : (poi.transitDepartures.isNotEmpty
                                              ? Icons.schedule_rounded
                                              : Icons.info_outline_rounded),
                                      color: poi.phone.trim().isNotEmpty
                                          ? AppTheme.neonGreen
                                          : AppTheme.cyberBlue,
                                      size: 11,
                                    ),
                                    const SizedBox(width: 4),
                                    Expanded(
                                      child: Text(
                                        contactSummary,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: poi.phone.trim().isNotEmpty
                                              ? AppTheme.neonGreen
                                              : AppTheme.textSecondary,
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: color.withValues(alpha: 0.16),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '#${idx + 1}',
                                      style: TextStyle(
                                        color: color,
                                        fontSize: 8.5,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _formatDistanceFromCenter(navProvider, poi),
                                    style: TextStyle(
                                      color: color,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ],
                              ),
                              Text(
                                '★ ${poi.rating.toStringAsFixed(1)} (${poi.reviewCount})',
                                style: const TextStyle(
                                  color: AppTheme.neonAmber,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                poi.isOpenNow ? 'Open' : 'Closed',
                                style: TextStyle(
                                  color: poi.isOpenNow
                                      ? AppTheme.neonGreen
                                      : AppTheme.signalRed,
                                  fontSize: 8.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          IconButton(
                            onPressed: () => navProvider.navigateToPoi(poi),
                            tooltip: 'Navigate Here',
                            style: IconButton.styleFrom(
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              minimumSize: const Size(28, 28),
                              padding: EdgeInsets.zero,
                            ),
                            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                            padding: EdgeInsets.zero,
                            icon: const Icon(
                              Icons.directions_rounded,
                              color: AppTheme.neonGreen,
                              size: 16,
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
        ],
      ),
    );
  }

  Widget _buildExploreQuickSection(NavigationProvider navProvider) {
    final quickDestinations = RoutingAndPlacesService.builtInGlobalPlaces.skip(1).take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'EXPLORE & QUICK DIRECTIONS',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppTheme.textMuted,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.7,
                ),
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: navProvider.toggleAllSignalsBoard,
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                child: Builder(
                  builder: (context) {
                    final nextSig = navProvider.nextTrafficSignal;
                    final sigColor = nextSig == null
                        ? AppTheme.neonGreen
                        : (nextSig.currentState == SignalLightState.red
                            ? AppTheme.signalRed
                            : (nextSig.currentState == SignalLightState.yellow
                                ? AppTheme.neonAmber
                                : AppTheme.neonGreen));
                    final label = nextSig != null
                        ? '${navProvider.buildings3D.length} 3D · ${nextSig.remainingSeconds}s (${navProvider.activeSignals.length} Signals)'
                        : '${navProvider.buildings3D.length} 3D · ${navProvider.activeSignals.length} Signals';
                    return Text(
                      label,
                      style: TextStyle(
                        color: sigColor,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: ElevatedButton.icon(
                onPressed: navProvider.toggleDirectionsMode,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryBlue,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                ),
                icon: const Icon(Icons.directions_rounded, size: 16),
                label: Text(
                  navProvider.tr('Directions'),
                  style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: navProvider.openTransitPlanner,
                style: OutlinedButton.styleFrom(
                  foregroundColor: navProvider.showTransitOverlay
                      ? AppTheme.cyberBlue
                      : AppTheme.textPrimary,
                  side: BorderSide(
                    color: AppTheme.cyberBlue.withValues(
                      alpha: navProvider.showTransitOverlay ? 0.9 : 0.55,
                    ),
                  ),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                ),
                icon: const Icon(Icons.directions_subway_rounded,
                    size: 14, color: AppTheme.cyberBlue),
                label: Text(
                  navProvider.tr('Transit'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  setState(() => _aiPromptMode = true);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.textPrimary,
                  side: BorderSide(color: AppTheme.deepPurpleAccent.withValues(alpha: 0.65)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                ),
                icon: const Icon(Icons.auto_awesome_rounded,
                    size: 14, color: AppTheme.deepPurpleAccent),
                label: const Text(
                  'AI Co-Pilot',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: quickDestinations.map((place) {
            return ActionChip(
              visualDensity: VisualDensity.compact,
              backgroundColor: Colors.white.withValues(alpha: 0.05),
              side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
              avatar: const Icon(Icons.place_outlined, color: AppTheme.cyberBlue, size: 13),
              label: Text(
                place.title.split(',').first,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onPressed: () => navProvider.selectSearchedPlace(place),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildCollapsedDirectionsSummary(NavigationProvider navProvider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: AppTheme.subtleTileDecoration(),
      child: Row(
        children: [
          Icon(navProvider.travelMode.icon, color: AppTheme.cyberBlue, size: 15),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              '${navProvider.originPlace.title.split(',').first} → ${navProvider.destinationPlace.title.split(',').first}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 6),
          InkWell(
            onTap: () => setState(() => _editingDirections = true),
            borderRadius: BorderRadius.circular(6),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: AppTheme.primaryBlue.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(6),
              ),
              child: const Text(
                'Edit',
                style: TextStyle(
                  color: AppTheme.cyberBlue,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDirectionsPlanner(NavigationProvider navProvider) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: AppTheme.subtleTileDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: TravelMode.values.map((mode) {
                final selected = navProvider.travelMode == mode;
                return Padding(
                  padding: const EdgeInsets.only(right: 5),
                  child: ChoiceChip(
                    selected: selected,
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    avatar: Icon(
                      mode.icon,
                      size: 13,
                      color: selected ? Colors.white : AppTheme.textSecondary,
                    ),
                    label: Text(
                      mode.label,
                      style: TextStyle(
                        color: selected ? Colors.white : AppTheme.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selectedColor: AppTheme.primaryBlue,
                    backgroundColor: Colors.white.withValues(alpha: 0.06),
                    side: BorderSide(
                      color: selected
                          ? AppTheme.primaryBlue
                          : Colors.white.withValues(alpha: 0.10),
                    ),
                    onSelected: (_) => navProvider.setTravelMode(mode),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    _waypointPill(
                      icon: Icons.trip_origin_rounded,
                      color: AppTheme.neonGreen,
                      text: navProvider.originPlace.title,
                      onTap: () => setState(() {
                        _pickingOrigin = true;
                        _aiPromptMode = false;
                        _showSuggestions = true;
                      }),
                    ),
                    const SizedBox(height: 5),
                    _waypointPill(
                      icon: Icons.location_on_rounded,
                      color: AppTheme.signalRed,
                      text: navProvider.destinationPlace.title,
                      onTap: () => setState(() {
                        _pickingOrigin = false;
                        _aiPromptMode = false;
                        _showSuggestions = true;
                      }),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                children: [
                  IconButton(
                    onPressed: navProvider.swapOriginAndDestination,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    tooltip: 'Swap',
                    icon: const Icon(Icons.swap_vert_rounded, color: AppTheme.cyberBlue, size: 20),
                  ),
                  InkWell(
                    onTap: navProvider.toggleAvoidTolls,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: navProvider.avoidTolls
                            ? AppTheme.neonAmber.withValues(alpha: 0.16)
                            : Colors.white.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: navProvider.avoidTolls
                              ? AppTheme.neonAmber
                              : Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Text(
                        navProvider.tr('Avoid Tolls'),
                        style: TextStyle(
                          color: navProvider.avoidTolls
                              ? AppTheme.neonAmber
                              : AppTheme.textSecondary,
                          fontSize: 9,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 7),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: navProvider.isRoutingBusy
                  ? null
                  : () async {
                      setState(() => _editingDirections = false);
                      await navProvider.planCustomRoute();
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.neonGreen,
                foregroundColor: Colors.black,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                padding: const EdgeInsets.symmetric(vertical: 8),
              ),
              icon: const Icon(Icons.route_rounded, size: 15),
              label: Text(
                navProvider.tr('Find Shortest & Fastest Roads'),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
              ),
            ),
          ),
          if (navProvider.pitStops.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: navProvider.pitStops.asMap().entries.map((entry) {
                return Chip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: AppTheme.neonAmber.withValues(alpha: 0.14),
                  side: BorderSide(color: AppTheme.neonAmber.withValues(alpha: 0.55)),
                  label: Text(
                    'Stop ${entry.key + 1}: ${entry.value.title}',
                    style: const TextStyle(color: AppTheme.textPrimary, fontSize: 10),
                  ),
                  deleteIcon: const Icon(Icons.close, size: 13, color: AppTheme.textSecondary),
                  onDeleted: () => navProvider.removePitStop(entry.key),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _waypointPill({
    required IconData icon,
    required Color color,
    required String text,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.05),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 14),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompactHeaderIcon extends StatelessWidget {
  final VoidCallback onPressed;
  final String tooltip;
  final IconData icon;
  final Color color;

  const _CompactHeaderIcon({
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
      style: IconButton.styleFrom(
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        minimumSize: const Size(26, 26),
        padding: const EdgeInsets.all(2),
      ),
      constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
      padding: const EdgeInsets.all(2),
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, color: color, size: 17),
    );
  }
}

class _LanguageDropdown extends StatelessWidget {
  final NavigationProvider navProvider;
  final bool compact;

  const _LanguageDropdown({
    required this.navProvider,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: compact ? 5 : 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: navProvider.translationService.currentLanguageCode,
          isDense: true,
          dropdownColor: AppTheme.surfaceDark,
          icon: Icon(Icons.translate_rounded, color: AppTheme.cyberBlue, size: compact ? 13 : 14),
          style: const TextStyle(color: AppTheme.textPrimary, fontSize: 11, fontWeight: FontWeight.bold),
          items: TranslationService.supportedLanguages.map((lang) {
            return DropdownMenuItem<String>(
              value: lang.code,
              child: Text('${lang.nativeName} (${lang.code.toUpperCase()})'),
            );
          }).toList(),
          selectedItemBuilder: (context) {
            return TranslationService.supportedLanguages.map((lang) {
              return Center(
                child: Text(
                  lang.code.toUpperCase(),
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              );
            }).toList();
          },
          onChanged: (code) {
            if (code != null) {
              navProvider.setLanguage(code);
            }
          },
        ),
      ),
    );
  }
}
