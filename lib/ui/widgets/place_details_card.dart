import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../models/poi_marker.dart';
import '../../providers/navigation_provider.dart';
import '../../services/place_enrichment_service.dart';
import '../../services/simulation_service.dart';
import '../theme/app_theme.dart';

class PlaceDetailsCard extends StatefulWidget {
  const PlaceDetailsCard({super.key});

  @override
  State<PlaceDetailsCard> createState() => _PlaceDetailsCardState();
}

class _PlaceDetailsCardState extends State<PlaceDetailsCard> {
  int _selectedTab = 0; // 0: Overview & Contact, 1: Reviews, 2: Ride & Transit
  String? _lastPoiId;

  void _copyValue(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied: $value'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatDistance(NavigationProvider nav, PoiMarker poi) {
    final ref = (nav.hasLiveGpsFix && nav.liveGpsPosition != null)
        ? nav.liveGpsPosition!
        : (nav.lastCategorySearchCenter ?? nav.mapCenter);
    final meters = SimulationService.calculateDistanceMeters(ref, poi.location).round();
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km away';
    }
    return '$meters m away';
  }

  @override
  Widget build(BuildContext context) {
    final navProvider = Provider.of<NavigationProvider>(context);
    final poi = navProvider.selectedPoi;
    if (poi == null) return const SizedBox.shrink();

    if (_lastPoiId != poi.id) {
      _lastPoiId = poi.id;
      _selectedTab = 0;
    }

    final isSaved = navProvider.isPoiSaved(poi.id);
    final maxH = MediaQuery.sizeOf(context).height * 0.66;
    final specialtyText = poi.specialty.trim().isNotEmpty
        ? poi.specialty.trim()
        : (poi.badgeText ?? '').trim();

    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 380, maxHeight: maxH),
      child: Container(
        width: 372,
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.glassCardDecoration(
          glowColor: poi.color,
          showGlow: true,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: Icon, Title, Rating, Open Status, Distance, Close
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: poi.color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: poi.color.withValues(alpha: 0.38)),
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
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14.5,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded, color: AppTheme.neonAmber, size: 14),
                              const SizedBox(width: 2),
                              Text(
                                '${poi.rating.toStringAsFixed(1)} (${poi.reviewCount})',
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: (poi.isOpenNow ? AppTheme.neonGreen : AppTheme.signalRed)
                                  .withValues(alpha: 0.15),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              poi.openHours,
                              style: TextStyle(
                                color: poi.isOpenNow ? AppTheme.neonGreen : AppTheme.signalRed,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            _formatDistance(navProvider, poi),
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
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
                  tooltip: 'Close details',
                  icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 18),
                ),
              ],
            ),

            const SizedBox(height: 10),

            // Segmented Tabs: Overview & Contact | Reviews | Ride & Transit
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
              ),
              child: Row(
                children: [
                  _TabPill(
                    label: navProvider.tr('Contact Details'),
                    selected: _selectedTab == 0,
                    accent: poi.color,
                    onTap: () => setState(() => _selectedTab = 0),
                  ),
                  _TabPill(
                    label: '${navProvider.tr('User Reviews')} (${poi.reviews.length})',
                    selected: _selectedTab == 1,
                    accent: AppTheme.neonAmber,
                    onTap: () => setState(() => _selectedTab = 1),
                  ),
                  _TabPill(
                    label: 'Ride & Transit',
                    selected: _selectedTab == 2,
                    accent: AppTheme.cyberBlue,
                    onTap: () => setState(() => _selectedTab = 2),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 10),

            // Scrollable Tab Body
            Flexible(
              child: SingleChildScrollView(
                child: _selectedTab == 0
                    ? _buildOverviewTab(context, navProvider, poi, specialtyText)
                    : (_selectedTab == 1
                        ? _buildReviewsTab(poi)
                        : _buildRideAndTransitTab(context, navProvider, poi)),
              ),
            ),

            const SizedBox(height: 10),
            const Divider(color: AppTheme.surfaceBorder, height: 1),
            const SizedBox(height: 10),

            // Primary Action Footer (preserves 'Navigate Here' text for UI tests)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => navProvider.navigateToPoi(poi),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      padding: const EdgeInsets.symmetric(vertical: 9),
                    ),
                    icon: const Icon(Icons.directions_rounded, size: 16),
                    label: Text(
                      navProvider.tr('Navigate Here'),
                      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                OutlinedButton.icon(
                  onPressed: () => navProvider.addPitStopFromPoi(poi),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppTheme.textPrimary,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  ),
                  icon: const Icon(Icons.add_location_alt_rounded, size: 15, color: AppTheme.cyberBlue),
                  label: Text(
                    navProvider.tr('Add Pit-Stop'),
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  onPressed: () => navProvider.toggleSavePoi(poi.id),
                  tooltip: navProvider.tr(isSaved ? 'Saved' : 'Save Place'),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.07),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: Icon(
                    isSaved ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                    color: isSaved ? AppTheme.neonAmber : AppTheme.textPrimary,
                    size: 18,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOverviewTab(
    BuildContext context,
    NavigationProvider navProvider,
    PoiMarker poi,
    String specialtyText,
  ) {
    final hasAnyContact = poi.phone.trim().isNotEmpty ||
        poi.website.trim().isNotEmpty ||
        poi.email.trim().isNotEmpty ||
        poi.operatorName.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Real Photos & Live Zoom-18 Satellite View Strip
        _PlaceImagesStrip(
          poi: poi,
          isEnriching: navProvider.isEnrichingPoi,
        ),
        const SizedBox(height: 8),

        // Address Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: AppTheme.subtleTileDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on_outlined, color: AppTheme.cyberBlue, size: 15),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      poi.address,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
              if (specialtyText.isNotEmpty) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(Icons.verified_outlined, color: poi.color, size: 13),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Category · $specialtyText',
                        style: TextStyle(
                          color: poi.color,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        const SizedBox(height: 8),

        // Contact Details Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(10),
          decoration: AppTheme.subtleTileDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      navProvider.tr('Contact Details').toUpperCase(),
                      style: const TextStyle(
                        color: AppTheme.textMuted,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.7,
                      ),
                    ),
                  ),
                  if (navProvider.isEnrichingPoi)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 10,
                          height: 10,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: poi.color,
                          ),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Fetching live details...',
                          style: TextStyle(
                            color: poi.color,
                            fontSize: 9,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 6),
              if (poi.phone.trim().isNotEmpty)
                _ContactRow(
                  icon: Icons.call_rounded,
                  color: AppTheme.neonGreen,
                  text: poi.phone.trim(),
                  onCopy: () => _copyValue(context, 'Phone', poi.phone.trim()),
                ),
              if (poi.website.trim().isNotEmpty)
                _ContactRow(
                  icon: Icons.language_rounded,
                  color: AppTheme.cyberBlue,
                  text: poi.website.trim(),
                  onCopy: () => _copyValue(context, 'Website', poi.website.trim()),
                ),
              if (poi.email.trim().isNotEmpty)
                _ContactRow(
                  icon: Icons.email_outlined,
                  color: AppTheme.neonAmber,
                  text: poi.email.trim(),
                  onCopy: () => _copyValue(context, 'Email', poi.email.trim()),
                ),
              if (poi.operatorName.trim().isNotEmpty)
                _ContactRow(
                  icon: Icons.apartment_rounded,
                  color: AppTheme.textSecondary,
                  text: 'Operator: ${poi.operatorName.trim()}',
                ),
              _ContactRow(
                icon: Icons.schedule_rounded,
                color: poi.isOpenNow ? AppTheme.neonGreen : AppTheme.signalRed,
                text: 'Hours: ${poi.openHours}',
              ),
              if (!hasAnyContact && !navProvider.isEnrichingPoi)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, color: AppTheme.textMuted, size: 12),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'Phone/website not listed on OpenStreetMap',
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 10),
                        ),
                      ),
                      InkWell(
                        onTap: () => _copyValue(
                          context,
                          'Place',
                          '${poi.title}, ${poi.address}',
                        ),
                        child: const Text(
                          'Copy',
                          style: TextStyle(
                            color: AppTheme.cyberBlue,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              _ContactRow(
                icon: Icons.my_location_rounded,
                color: AppTheme.textMuted,
                text:
                    'GPS: ${poi.location.latitude.toStringAsFixed(5)}, ${poi.location.longitude.toStringAsFixed(5)}',
                onCopy: () => _copyValue(
                  context,
                  'GPS',
                  '${poi.location.latitude.toStringAsFixed(5)}, ${poi.location.longitude.toStringAsFixed(5)}',
                ),
              ),
            ],
          ),
        ),

        // Live Metro / Train Schedule Preview for Transit Hubs
        if (poi.transitDepartures.isNotEmpty) ...[
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: AppTheme.cyberBlue.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.cyberBlue.withValues(alpha: 0.25)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.directions_subway_rounded, color: AppTheme.cyberBlue, size: 14),
                    SizedBox(width: 6),
                    Text(
                      'LIVE PUBLIC TRANSPORT SCHEDULE',
                      style: TextStyle(
                        color: AppTheme.cyberBlue,
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ...poi.transitDepartures.map(
                  (dep) => Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: const BoxDecoration(
                            color: AppTheme.neonGreen,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            dep,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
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
        ],

        if (poi.amenities.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: poi.amenities
                .map(
                  (a) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.06),
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                    child: Text(
                      a,
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ],
    );
  }

  Widget _buildReviewsTab(PoiMarker poi) {
    if (poi.reviews.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(14),
        decoration: AppTheme.subtleTileDecoration(),
        child: const Text(
          'No community reviews recorded yet for this location.',
          style: TextStyle(color: AppTheme.textSecondary, fontSize: 11),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: AppTheme.subtleTileDecoration(),
          child: Row(
            children: [
              Text(
                poi.rating.toStringAsFixed(1),
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: List.generate(
                      5,
                      (i) => Icon(
                        i < poi.rating.round() ? Icons.star_rounded : Icons.star_outline_rounded,
                        color: AppTheme.neonAmber,
                        size: 14,
                      ),
                    ),
                  ),
                  Text(
                    '${poi.reviewCount} verified ratings',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ...poi.reviews.map((rev) => _ReviewTile(review: rev)),
      ],
    );
  }

  Widget _buildRideAndTransitTab(
    BuildContext context,
    NavigationProvider navProvider,
    PoiMarker poi,
  ) {
    final rides = navProvider.getRideOptionsForPoi(poi);
    final departures = navProvider.getSelectedPoiDepartures(poi);
    final booked = navProvider.activeBookedRide;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Quick Multimodal Route Buttons
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => navProvider.planTransitToPoi(poi),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.cyberBlue,
                  side: BorderSide(color: AppTheme.cyberBlue.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.directions_subway_rounded, size: 15),
                label: Text(
                  navProvider.tr('Metro & Trains'),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => navProvider.bookRideToPoi(poi),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.neonAmber,
                  side: BorderSide(color: AppTheme.neonAmber.withValues(alpha: 0.45)),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                ),
                icon: const Icon(Icons.local_taxi_rounded, size: 15),
                label: Text(
                  navProvider.tr('Book Ride'),
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),

        if (booked != null) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(
              color: AppTheme.neonGreen.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.neonGreen.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: AppTheme.neonGreen, size: 16),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    'Booked: ${booked.providerName} ${booked.vehicleTier} · ${booked.etaPickupMins} min (${booked.fareEstimateText})',
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: navProvider.clearBookedRide,
                  style: TextButton.styleFrom(
                    foregroundColor: AppTheme.signalRed,
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('Cancel', style: TextStyle(fontSize: 10)),
                ),
              ],
            ),
          ),
        ],

        const SizedBox(height: 9),
        Text(
          navProvider.tr('Ride-Hailing').toUpperCase(),
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 5),
        ...rides.take(3).map(
              (ride) => Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: AppTheme.subtleTileDecoration(),
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: ride.accentColor.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Icon(ride.icon, color: ride.accentColor, size: 15),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${ride.providerName} · ${ride.vehicleTier}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            'Pickup ${ride.etaPickupMins} min · ${ride.tripDurationMins} min ride',
                            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 9.5),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      ride.fareEstimateText,
                      style: TextStyle(
                        color: ride.accentColor,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () => navProvider.bookRideOption(ride),
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                        decoration: BoxDecoration(
                          color: ride.accentColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Book',
                          style: TextStyle(
                            color: ride.accentColor,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

        const SizedBox(height: 8),
        Text(
          'NEARBY METRO & RAIL SCHEDULES',
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 9.5,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.7,
          ),
        ),
        const SizedBox(height: 5),
        ...departures.take(3).map(
              (dep) => Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
                decoration: AppTheme.subtleTileDecoration(),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: dep.lineColor,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(
                        dep.lineCode,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${dep.lineName} · ${dep.direction}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${dep.platform} · ${dep.frequencyText} · ${dep.crowdingLevel}',
                            style: const TextStyle(color: AppTheme.textSecondary, fontSize: 9.5),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          'in ${dep.departsInMins}m',
                          style: const TextStyle(
                            color: AppTheme.neonGreen,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          dep.departureTimeText,
                          style: const TextStyle(color: AppTheme.textMuted, fontSize: 9),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}

class _TabPill extends StatelessWidget {
  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  const _TabPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? accent.withValues(alpha: 0.18) : Colors.transparent,
            borderRadius: BorderRadius.circular(7),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: selected ? accent : AppTheme.textSecondary,
              fontSize: 10,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _ContactRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String text;
  final VoidCallback? onCopy;

  const _ContactRow({
    required this.icon,
    required this.color,
    required this.text,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Icon(icon, color: color, size: 13.5),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: AppTheme.textPrimary, fontSize: 11),
            ),
          ),
          if (onCopy != null)
            InkWell(
              onTap: onCopy,
              borderRadius: BorderRadius.circular(5),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.copy_rounded, color: color, size: 10.5),
                    const SizedBox(width: 3),
                    Text(
                      'Copy',
                      style: TextStyle(
                        color: color,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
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
}

class _ReviewTile extends StatelessWidget {
  final PoiReview review;
  const _ReviewTile({required this.review});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.all(9),
      decoration: AppTheme.subtleTileDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 10,
                backgroundColor: AppTheme.primaryBlue.withValues(alpha: 0.22),
                child: Text(
                  review.author.isNotEmpty ? review.author[0].toUpperCase() : 'U',
                  style: const TextStyle(
                    color: AppTheme.cyberBlue,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  review.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Icon(Icons.star_rounded, color: AppTheme.neonAmber, size: 12),
              const SizedBox(width: 2),
              Text(
                review.rating.toStringAsFixed(1),
                style: const TextStyle(
                  color: AppTheme.neonAmber,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                review.timeAgo,
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 9),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            review.comment,
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 10.5,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            review.source,
            style: TextStyle(
              color: AppTheme.cyberBlue.withValues(alpha: 0.82),
              fontSize: 8.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceImagesStrip extends StatelessWidget {
  final PoiMarker poi;
  final bool isEnriching;

  const _PlaceImagesStrip({
    required this.poi,
    required this.isEnriching,
  });

  @override
  Widget build(BuildContext context) {
    final satelliteUrl = PlaceEnrichmentService.buildSatelliteTileUrl(poi.location, zoom: 18);
    final mediaItems = <({String url, String badge, bool isSatellite})>[
      for (final u in poi.imageUrls) (url: u, badge: 'Real Photo', isSatellite: false),
      (url: satelliteUrl, badge: 'Satellite · 18x', isSatellite: true),
    ];

    return SizedBox(
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: mediaItems.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, idx) {
          final item = mediaItems[idx];
          final cardWidth = mediaItems.length == 1 ? 338.0 : 185.0;

          return InkWell(
            onTap: () {
              showDialog<void>(
                context: context,
                builder: (ctx) => Dialog(
                  backgroundColor: AppTheme.surfaceDark,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${poi.title} · ${item.badge}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () => Navigator.of(ctx).pop(),
                              icon: const Icon(Icons.close_rounded, color: Colors.white70),
                            ),
                          ],
                        ),
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 420, maxWidth: 520),
                        child: InteractiveViewer(
                          child: Image.network(
                            item.url,
                            fit: BoxFit.contain,
                            errorBuilder: (_, _, _) => const SizedBox(
                              height: 180,
                              child: Center(
                                child: Icon(Icons.broken_image_outlined, color: Colors.white38, size: 36),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
              );
            },
            borderRadius: BorderRadius.circular(10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Container(
                width: cardWidth,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.network(
                      item.url,
                      fit: BoxFit.cover,
                      loadingBuilder: (context, child, progress) {
                        if (progress == null) return child;
                        return Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: poi.color,
                            ),
                          ),
                        );
                      },
                      errorBuilder: (_, _, _) => Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(poi.icon, color: poi.color, size: 24),
                            const SizedBox(height: 4),
                            const Text(
                              'Image unavailable',
                              style: TextStyle(color: AppTheme.textMuted, fontSize: 9.5),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (item.isSatellite)
                      Center(
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: poi.color.withValues(alpha: 0.90),
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 6)],
                          ),
                          child: Icon(poi.icon, color: Colors.black, size: 13),
                        ),
                      ),
                    Positioned(
                      left: 6,
                      bottom: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          item.badge,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    if (isEnriching && item.isSatellite && poi.imageUrls.isEmpty)
                      Positioned(
                        right: 6,
                        bottom: 6,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'Loading photos...',
                            style: TextStyle(color: AppTheme.cyberBlue, fontSize: 8.5),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
