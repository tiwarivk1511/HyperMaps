import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../models/navigation_route.dart';
import '../../models/poi_marker.dart';
import '../../providers/navigation_provider.dart';
import '../../services/routing_and_places_service.dart';
import '../../services/translation_service.dart';
import '../theme/app_theme.dart';

class SearchAndRoutePanel extends StatefulWidget {
  final double maxWidth;

  const SearchAndRoutePanel({super.key, this.maxWidth = 370});

  @override
  State<SearchAndRoutePanel> createState() => _SearchAndRoutePanelState();
}

class _SearchAndRoutePanelState extends State<SearchAndRoutePanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  bool _pickingOrigin = false;
  bool _showSuggestions = false;
  bool _aiPromptMode = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final isDrive = navProvider.isInDriveMode;

    // Compact Turn-by-Turn Maneuver Card when collapsed in Drive Mode
    if (!navProvider.isSearchPanelExpanded) {
      final step = navProvider.currentStep;
      return ConstrainedBox(
        constraints: BoxConstraints(maxWidth: widget.maxWidth),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: AppTheme.glassCardDecoration(
            glowColor: AppTheme.neonGreen,
            showGlow: isDrive,
          ),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: AppTheme.neonGreen.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.neonGreen, width: 1.5),
                ),
                child: Icon(
                  step?.icon ?? Icons.navigation_rounded,
                  color: AppTheme.neonGreen,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      navProvider.hasActiveRoute
                          ? "${navProvider.distanceToNextManeuverMeters} m"
                          : "HYPERMAPS PRO",
                      style: const TextStyle(
                        color: AppTheme.cyberBlue,
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        height: 1.0,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      navProvider.tr(step?.instruction ?? navProvider.activeRoute?.name ?? "Explore Map"),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: navProvider.toggleSearchPanel,
                tooltip: "Expand Menu",
                icon: const Icon(Icons.tune_rounded, color: Colors.white70, size: 20),
              ),
            ],
          ),
        ),
      );
    }

    final routes = navProvider.filteredRoutes;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: widget.maxWidth,
        maxHeight: MediaQuery.sizeOf(context).height * 0.74,
      ),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.glassCardDecoration(
          glowColor: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.cyberBlue,
          showGlow: _aiPromptMode,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            // App Brand Header + AI Co-Pilot + Directions Toggle + Language Selector + Collapse
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(7),
                  decoration: BoxDecoration(
                    color: AppTheme.cyberBlue.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.explore_rounded, color: AppTheme.cyberBlue, size: 20),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "HYPERMAPS PRO",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.0,
                        ),
                      ),
                      Text(
                        navProvider.tr("Pro Global Navigation"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.cyberBlue,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: navProvider.openPermissionsDialog,
                  visualDensity: VisualDensity.compact,
                  tooltip: navProvider.tr("App Permissions"),
                  icon: Icon(
                    navProvider.hasAllRequiredPermissions
                        ? Icons.verified_user_rounded
                        : Icons.gpp_maybe_rounded,
                    color: navProvider.hasAllRequiredPermissions
                        ? AppTheme.neonGreen
                        : AppTheme.neonAmber,
                    size: 19,
                  ),
                ),
                IconButton(
                  onPressed: () {
                    setState(() {
                      _aiPromptMode = !_aiPromptMode;
                      if (_aiPromptMode) _showSuggestions = false;
                    });
                  },
                  visualDensity: VisualDensity.compact,
                  tooltip: "AI Co-Pilot",
                  icon: Icon(
                    Icons.auto_awesome_rounded,
                    color: _aiPromptMode ? AppTheme.deepPurpleAccent : Colors.white70,
                    size: 19,
                  ),
                ),
                IconButton(
                  onPressed: navProvider.toggleDirectionsMode,
                  visualDensity: VisualDensity.compact,
                  tooltip: navProvider.tr("Directions"),
                  icon: Icon(
                    Icons.directions_rounded,
                    color: navProvider.isDirectionsMode ? AppTheme.neonGreen : AppTheme.cyberBlue,
                    size: 20,
                  ),
                ),
                _LanguageDropdown(navProvider: navProvider),
                IconButton(
                  onPressed: navProvider.toggleSearchPanel,
                  visualDensity: VisualDensity.compact,
                  tooltip: "Minimize Panel",
                  icon: const Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white70),
                ),
              ],
            ),

            const SizedBox(height: 10),

            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
            // Google Maps A-to-B Directions Planner (when Directions Mode active)
            if (navProvider.isDirectionsMode) ...[
              _buildDirectionsPlanner(navProvider),
              const SizedBox(height: 10),
            ],

            // Global Place Search + AI Co-Pilot Input
            TextField(
              controller: _searchCtrl,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: _aiPromptMode
                    ? "Ask AI: shortest route to IGI Airport, EV nearby..."
                    : (_pickingOrigin
                        ? "${navProvider.tr("Origin")}: ${navProvider.tr("Search city, route, signals, EV...")}"
                        : navProvider.tr("Search city, route, signals, EV...")),
                hintStyle: TextStyle(
                  color: _aiPromptMode
                      ? AppTheme.deepPurpleAccent.withValues(alpha: 0.85)
                      : Colors.white.withValues(alpha: 0.42),
                  fontSize: 12,
                ),
                prefixIcon: Icon(
                  _aiPromptMode ? Icons.auto_awesome_rounded : Icons.search_rounded,
                  color: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.cyberBlue,
                  size: 19,
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_aiPromptMode && _searchCtrl.text.trim().isNotEmpty)
                      IconButton(
                        tooltip: "Ask AI",
                        icon: const Icon(Icons.send_rounded, color: AppTheme.neonGreen, size: 17),
                        onPressed: () {
                          final q = _searchCtrl.text.trim();
                          _searchCtrl.clear();
                          navProvider.askAiCopilot(q);
                        },
                      ),
                    if (_searchCtrl.text.isNotEmpty || _showSuggestions)
                      IconButton(
                        icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 17),
                        onPressed: () {
                          _searchCtrl.clear();
                          navProvider.setSearchQuery("");
                          setState(() => _showSuggestions = false);
                        },
                      ),
                  ],
                ),
                filled: true,
                fillColor: Colors.black.withValues(alpha: 0.42),
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppTheme.surfaceBorder),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(
                    color: _aiPromptMode ? AppTheme.deepPurpleAccent : AppTheme.cyberBlue,
                    width: 1.5,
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
              onSubmitted: (val) {
                if (val.trim().isEmpty) return;
                if (_aiPromptMode) {
                  _searchCtrl.clear();
                  navProvider.askAiCopilot(val);
                } else if (navProvider.placeSuggestions.isNotEmpty) {
                  final top = navProvider.placeSuggestions.first;
                  setState(() {
                    _showSuggestions = false;
                    _searchCtrl.clear();
                  });
                  if (_pickingOrigin) {
                    _pickingOrigin = false;
                    navProvider.setOriginPlace(top);
                  } else if (navProvider.isDirectionsMode) {
                    navProvider.setDestinationPlace(top);
                  } else {
                    navProvider.selectSearchedPlace(top);
                  }
                }
              },
            ),

            // AI Co-Pilot Reply Banner
            if (navProvider.aiReplyBanner != null) ...[
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                decoration: BoxDecoration(
                  color: AppTheme.deepPurpleAccent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppTheme.deepPurpleAccent.withValues(alpha: 0.6)),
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
                      const Icon(Icons.auto_awesome_rounded,
                          color: AppTheme.deepPurpleAccent, size: 15),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        navProvider.aiReplyBanner!,
                        style: const TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ),
                    InkWell(
                      onTap: navProvider.dismissAiReplyBanner,
                      child: const Icon(Icons.close_rounded, color: Colors.white54, size: 15),
                    ),
                  ],
                ),
              ),
            ],

            // Multi-Source Search Suggestions Dropdown (Photon + Nominatim + Landmarks)
            if (!_aiPromptMode && _showSuggestions) ...[
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 175),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppTheme.cyberBlue.withValues(alpha: 0.45)),
                ),
                child: Material(
                  color: const Color(0xFF0C1220),
                  borderRadius: BorderRadius.circular(11),
                  clipBehavior: Clip.antiAlias,
                  child: navProvider.isSearchingPlaces
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: Center(
                            child: SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        )
                      : (navProvider.placeSuggestions.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(12),
                              child: Text(
                                "No matching places found. Try city or landmark name.",
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.65),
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
                                return ListTile(
                                  dense: true,
                                  visualDensity: VisualDensity.compact,
                                  leading: const Icon(
                                    Icons.location_on_rounded,
                                    color: AppTheme.cyberBlue,
                                    size: 18,
                                  ),
                                  title: Text(
                                    place.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  subtitle: Text(
                                    place.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.6),
                                      fontSize: 10,
                                    ),
                                  ),
                                  trailing: place.distanceKm != null
                                      ? Text(
                                          "${place.distanceKm!.toStringAsFixed(1)} km",
                                          style: const TextStyle(
                                            color: AppTheme.cyberBlue,
                                            fontSize: 10,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        )
                                      : null,
                                  onTap: () {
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
                                  },
                                );
                              },
                            )),
                ),
              ),
            ],

            const SizedBox(height: 8),

            // Real OSM Nearby POI Filter Chips
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _buildPoiChip(
                    context,
                    PoiCategory.chargingStation,
                    navProvider.tr("EV Charging"),
                    Icons.ev_station_rounded,
                    AppTheme.cyberBlue,
                  ),
                  _buildPoiChip(
                    context,
                    PoiCategory.gasStation,
                    navProvider.tr("Fuel"),
                    Icons.local_gas_station_rounded,
                    AppTheme.neonAmber,
                  ),
                  _buildPoiChip(
                    context,
                    PoiCategory.parking,
                    navProvider.tr("Parking"),
                    Icons.local_parking_rounded,
                    AppTheme.neonGreen,
                  ),
                  _buildPoiChip(
                    context,
                    PoiCategory.restaurant,
                    navProvider.tr("Restaurants"),
                    Icons.restaurant_rounded,
                    Colors.orangeAccent,
                  ),
                  _buildPoiChip(
                    context,
                    PoiCategory.hospital,
                    "Hospitals",
                    Icons.local_hospital_rounded,
                    AppTheme.signalRed,
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),
            const Divider(color: AppTheme.surfaceBorder, height: 1),
            const SizedBox(height: 8),

            // Explore Mode Quick Actions OR Active Routes List
            if (navProvider.isRoutingBusy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Center(child: LinearProgressIndicator()),
              )
            else if (routes.isEmpty) ...[
              _buildExploreQuickSection(navProvider),
            ] else ...[
              Row(
                children: [
                  Expanded(
                    child: Text(
                      "${navProvider.tr("AVAILABLE ROUTES")} (${routes.length})",
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.65),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 1.0,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: navProvider.clearRouteToExplore,
                    child: const Text(
                      "Clear",
                      style: TextStyle(
                        color: AppTheme.cyberBlue,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              if (navProvider.aiInsight != null) ...[
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppTheme.neonGreen.withValues(alpha: 0.09),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.35)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.auto_awesome_rounded,
                              color: AppTheme.neonGreen, size: 13),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              navProvider.aiInsight!.headline,
                              style: const TextStyle(
                                color: AppTheme.neonGreen,
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        navProvider.aiInsight!.summary,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.8),
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 6),
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: routes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final route = routes[index];
                    final isSelected = navProvider.activeRoute?.id == route.id;

                    return InkWell(
                      onTap: () => navProvider.selectRoute(route),
                      borderRadius: BorderRadius.circular(12),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? AppTheme.cyberBlue.withValues(alpha: 0.14)
                              : Colors.black.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected ? AppTheme.cyberBlue : Colors.white12,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppTheme.neonGreen.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    navProvider.tr(route.routeBadge),
                                    style: const TextStyle(
                                      color: AppTheme.neonGreen,
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    route.city,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.65),
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                Text(
                                  "${route.totalDurationMins} min",
                                  style: const TextStyle(
                                    color: AppTheme.cyberBlue,
                                    fontWeight: FontWeight.w900,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              navProvider.tr(route.name),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    "${route.totalDistanceKm} km · ${route.trafficSignals.length} ${navProvider.tr("Signals")}",
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(alpha: 0.65),
                                      fontSize: 11,
                                    ),
                                  ),
                                ),
                                if (isSelected) ...[
                                  IconButton(
                                    onPressed: () {
                                      final geoJson = navProvider.exportActiveRouteGeoJson();
                                      if (geoJson != null) {
                                        Clipboard.setData(ClipboardData(text: geoJson));
                                        ScaffoldMessenger.of(context).showSnackBar(
                                          const SnackBar(
                                            content: Text("GeoJSON road route copied"),
                                            duration: Duration(seconds: 2),
                                          ),
                                        );
                                      }
                                    },
                                    visualDensity: VisualDensity.compact,
                                    tooltip: "Copy GeoJSON",
                                    icon: const Icon(
                                      Icons.data_object_rounded,
                                      color: AppTheme.deepPurpleAccent,
                                      size: 17,
                                    ),
                                  ),
                                  IconButton(
                                    onPressed: navProvider.toggleDirectionsStepsSheet,
                                    visualDensity: VisualDensity.compact,
                                    tooltip: navProvider.tr("Turn-by-Turn Steps"),
                                    icon: const Icon(
                                      Icons.list_alt_rounded,
                                      color: AppTheme.cyberBlue,
                                      size: 18,
                                    ),
                                  ),
                                  ElevatedButton.icon(
                                    onPressed: navProvider.isSimulating
                                        ? navProvider.pauseDriveSimulation
                                        : navProvider.startDriveSimulation,
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: navProvider.isSimulating
                                          ? AppTheme.signalRed
                                          : AppTheme.neonGreen,
                                      foregroundColor: Colors.black,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 10, vertical: 4),
                                      minimumSize: Size.zero,
                                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                    ),
                                    icon: Icon(
                                      navProvider.isSimulating
                                          ? Icons.pause_rounded
                                          : Icons.navigation_rounded,
                                      size: 14,
                                    ),
                                    label: Text(
                                      navProvider.tr(
                                        navProvider.isSimulating ? "Pause" : "Start Drive",
                                      ),
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w900,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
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

  Widget _buildExploreQuickSection(NavigationProvider navProvider) {
    final quickDestinations = RoutingAndPlacesService.builtInGlobalPlaces.skip(1).take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                "EXPLORE & QUICK DIRECTIONS",
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6),
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                ),
              ),
            ),
            Text(
              "${navProvider.buildings3D.length} 3D · ${navProvider.activeSignals.length} Signals",
              style: const TextStyle(
                color: AppTheme.neonGreen,
                fontSize: 10,
                fontWeight: FontWeight.bold,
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
                  backgroundColor: AppTheme.cyberBlue,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.directions_rounded, size: 16),
                label: Text(
                  navProvider.tr("Directions"),
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  setState(() => _aiPromptMode = true);
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.deepPurpleAccent,
                  side: const BorderSide(color: AppTheme.deepPurpleAccent),
                  padding: const EdgeInsets.symmetric(vertical: 8),
                ),
                icon: const Icon(Icons.auto_awesome_rounded, size: 15),
                label: const Text(
                  "AI Co-Pilot",
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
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
              backgroundColor: Colors.black.withValues(alpha: 0.42),
              side: const BorderSide(color: Colors.white12),
              avatar: const Icon(Icons.place_outlined, color: AppTheme.cyberBlue, size: 13),
              label: Text(
                place.title.split(',').first,
                style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
              ),
              onPressed: () => navProvider.selectSearchedPlace(place),
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildDirectionsPlanner(NavigationProvider navProvider) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.surfaceBorder),
      ),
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
                      color: selected ? Colors.black : Colors.white70,
                    ),
                    label: Text(
                      mode.label,
                      style: TextStyle(
                        color: selected ? Colors.black : Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    selectedColor: AppTheme.cyberBlue,
                    backgroundColor: Colors.white10,
                    onSelected: (_) => navProvider.setTravelMode(mode),
                  ),
                );
              }).toList(),
            ),
          ),
          const SizedBox(height: 6),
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
                    const SizedBox(height: 4),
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
                    visualDensity: VisualDensity.compact,
                    tooltip: "Swap",
                    icon: const Icon(Icons.swap_vert_rounded, color: AppTheme.cyberBlue, size: 20),
                  ),
                  InkWell(
                    onTap: navProvider.toggleAvoidTolls,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: navProvider.avoidTolls
                            ? AppTheme.neonAmber.withValues(alpha: 0.2)
                            : Colors.white10,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: navProvider.avoidTolls ? AppTheme.neonAmber : Colors.white24,
                        ),
                      ),
                      child: Text(
                        navProvider.tr("Avoid Tolls"),
                        style: TextStyle(
                          color: navProvider.avoidTolls ? AppTheme.neonAmber : Colors.white70,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: navProvider.isRoutingBusy ? null : () => navProvider.planCustomRoute(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.neonGreen,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(vertical: 7),
              ),
              icon: const Icon(Icons.route_rounded, size: 15),
              label: Text(
                navProvider.tr("Find Shortest & Fastest Roads"),
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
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
                  backgroundColor: AppTheme.neonAmber.withValues(alpha: 0.16),
                  side: const BorderSide(color: AppTheme.neonAmber),
                  label: Text(
                    "Stop ${entry.key + 1}: ${entry.value.title}",
                    style: const TextStyle(color: Colors.white, fontSize: 10),
                  ),
                  deleteIcon: const Icon(Icons.close, size: 13, color: Colors.white70),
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
          color: Colors.white.withValues(alpha: 0.06),
          borderRadius: BorderRadius.circular(8),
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
                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPoiChip(
    BuildContext context,
    PoiCategory category,
    String label,
    IconData icon,
    Color color,
  ) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final isSelected = navProvider.selectedPoiCategory == category;

    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: FilterChip(
        selected: isSelected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        avatar: Icon(icon, color: isSelected ? Colors.black : color, size: 14),
        label: Text(
          label,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white,
            fontSize: 11,
            fontWeight: FontWeight.bold,
          ),
        ),
        backgroundColor: Colors.black.withValues(alpha: 0.45),
        selectedColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.6), width: 1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        onSelected: (selected) {
          navProvider.selectPoiCategory(selected ? category : null);
        },
      ),
    );
  }
}

class _LanguageDropdown extends StatelessWidget {
  final NavigationProvider navProvider;

  const _LanguageDropdown({required this.navProvider});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppTheme.cyberBlue.withValues(alpha: 0.45)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: navProvider.translationService.currentLanguageCode,
          isDense: true,
          dropdownColor: AppTheme.surfaceDark,
          icon: const Icon(Icons.translate_rounded, color: AppTheme.cyberBlue, size: 14),
          style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
          items: TranslationService.supportedLanguages.map((lang) {
            return DropdownMenuItem<String>(
              value: lang.code,
              child: Text("${lang.nativeName} (${lang.code.toUpperCase()})"),
            );
          }).toList(),
          selectedItemBuilder: (context) {
            return TranslationService.supportedLanguages.map((lang) {
              return Center(
                child: Text(
                  lang.code.toUpperCase(),
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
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
