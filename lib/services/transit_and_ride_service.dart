import 'dart:math';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/poi_marker.dart';
import '../models/transit_and_ride.dart';
import 'osm_overpass_service.dart';
import 'simulation_service.dart';

class TransitAndRideService {
  static String _fmtTime(DateTime dt) {
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  static bool _isChinaRegion(LatLng p) {
    return p.latitude >= 18.0 && p.latitude <= 54.0 && p.longitude >= 73.0 && p.longitude <= 135.5;
  }

  static bool _isIndiaRegion(LatLng p) {
    return p.latitude >= 6.5 && p.latitude <= 37.2 && p.longitude >= 68.0 && p.longitude <= 97.5;
  }

  static bool _isUkRegion(LatLng p) {
    return p.latitude >= 49.8 && p.latitude <= 60.9 && p.longitude >= -8.2 && p.longitude <= 1.8;
  }

  static String _currencySymbol(LatLng p) {
    if (_isIndiaRegion(p)) return '₹';
    if (_isChinaRegion(p)) return '¥';
    if (_isUkRegion(p)) return '£';
    return '\$';
  }

  static double _currencyRatePerKm(LatLng p) {
    if (_isIndiaRegion(p)) return 16.0;
    if (_isChinaRegion(p)) return 3.2;
    if (_isUkRegion(p)) return 1.85;
    return 1.95;
  }

  static double _baseFare(LatLng p) {
    if (_isIndiaRegion(p)) return 45.0;
    if (_isChinaRegion(p)) return 11.0;
    if (_isUkRegion(p)) return 4.5;
    return 4.0;
  }

  /// Generates live public transport departures for a station/POI.
  static List<TransitDeparture> buildLiveDepartures({
    required String stationTitle,
    LatLng? location,
    String? networkHint,
  }) {
    final now = DateTime.now();
    final hash = stationTitle.hashCode.abs();
    final isRail = stationTitle.toLowerCase().contains('railway') ||
        stationTitle.toLowerCase().contains('junction') ||
        stationTitle.toLowerCase().contains('central') ||
        stationTitle.toLowerCase().contains('train');

    final lines = <({String name, String code, Color color, TransitLineType type, String dir, int freq})>[
      if (isRail) ...[
        (
          name: networkHint ?? 'Suburban / Express Rail',
          code: 'EXP',
          color: const Color(0xFF38BDF8),
          type: TransitLineType.train,
          dir: 'Central Terminal',
          freq: 14,
        ),
        (
          name: 'Regional Commuter Line',
          code: 'REG',
          color: const Color(0xFF10B981),
          type: TransitLineType.train,
          dir: 'East Corridor',
          freq: 22,
        ),
      ],
      (
        name: 'Metro Blue Line',
        code: 'M1',
        color: const Color(0xFF2563EB),
        type: TransitLineType.metro,
        dir: 'City Center / Hub',
        freq: 5,
      ),
      (
        name: 'Metro Rapid Loop',
        code: 'M4',
        color: const Color(0xFFF59E0B),
        type: TransitLineType.metro,
        dir: 'Airport / Tech Park',
        freq: 7,
      ),
      (
        name: 'Rapid City Express',
        code: 'BRT',
        color: const Color(0xFF10B981),
        type: TransitLineType.bus,
        dir: 'Main Ring Road',
        freq: 9,
      ),
    ];

    final list = <TransitDeparture>[];
    for (int i = 0; i < lines.length; i++) {
      final l = lines[i];
      final wait = max(1, ((hash + i * 3 + now.minute) % l.freq) + 1);
      final depDt = now.add(Duration(minutes: wait));
      list.add(
        TransitDeparture(
          lineName: l.name,
          lineCode: l.code,
          lineColor: l.color,
          type: l.type,
          direction: 'Towards ${l.dir}',
          departsInMins: wait,
          departureTimeText: _fmtTime(depDt),
          platform: l.type == TransitLineType.bus ? 'Bay ${(hash % 6) + 1}' : 'Platform ${i + 1}',
          frequencyText: 'Every ${l.freq} min',
          crowdingLevel: wait <= 3 ? 'Busy' : 'Normal',
        ),
      );
    }
    list.sort((a, b) => a.departsInMins.compareTo(b.departsInMins));
    return list;
  }

  /// Plans Metro & Train multi-modal routes using real nearby OSM transit hubs.
  static Future<List<TransitRouteOption>> planTransitRoutes({
    required LatLng origin,
    required LatLng destination,
    required String originName,
    required String destinationName,
    required MapProviderEngine provider,
  }) async {
    final directMeters = SimulationService.calculateDistanceMeters(origin, destination);
    final directKm = max(0.8, directMeters / 1000.0);

    List<PoiMarker> originStations = const [];
    List<PoiMarker> destStations = const [];
    try {
      final fetched = await Future.wait([
        OsmOverpassService.fetchNearbyPois(origin, PoiCategory.transitHub, radiusMeters: 6500),
        OsmOverpassService.fetchNearbyPois(destination, PoiCategory.transitHub, radiusMeters: 6500),
      ]);
      originStations = fetched[0];
      destStations = fetched[1];
    } catch (_) {}

    final startHub = originStations.isNotEmpty
        ? originStations.first
        : PoiMarker(
            id: 'TR_START',
            title: '${originName.split(',').first} Metro Station',
            address: originName,
            location: LatLng(
              origin.latitude + (destination.latitude - origin.latitude) * 0.14,
              origin.longitude + (destination.longitude - origin.longitude) * 0.14,
            ),
            category: PoiCategory.transitHub,
            icon: Icons.subway_rounded,
            color: const Color(0xFF38BDF8),
          );

    final endHub = destStations.isNotEmpty
        ? destStations.first
        : PoiMarker(
            id: 'TR_END',
            title: '${destinationName.split(',').first} Station',
            address: destinationName,
            location: LatLng(
              origin.latitude + (destination.latitude - origin.latitude) * 0.86,
              origin.longitude + (destination.longitude - origin.longitude) * 0.86,
            ),
            category: PoiCategory.transitHub,
            icon: Icons.train_rounded,
            color: const Color(0xFF10B981),
          );

    final now = DateTime.now();
    final sym = _currencySymbol(origin);

    final walk1Meters = SimulationService.calculateDistanceMeters(origin, startHub.location);
    final walk1Mins = max(2, min(14, (walk1Meters / 75).round()));
    final walk2Meters = SimulationService.calculateDistanceMeters(endHub.location, destination);
    final walk2Mins = max(2, min(14, (walk2Meters / 75).round()));

    final metroRideMins = max(6, (directKm * 2.15).round());
    final metroStops = max(2, (directKm * 1.1).round());
    final nextMetroWait = 3;
    final metroBoardTime = now.add(Duration(minutes: walk1Mins + nextMetroWait));
    final metroArriveTime = metroBoardTime.add(Duration(minutes: metroRideMins));

    final trainRideMins = max(5, (directKm * 1.65).round());
    final trainStops = max(1, (directKm * 0.55).round());
    final trainBoardTime = now.add(Duration(minutes: walk1Mins + 6));
    final trainArriveTime = trainBoardTime.add(Duration(minutes: trainRideMins));

    final metroFareVal = _isIndiaRegion(origin)
        ? (20 + directKm * 2.5).round()
        : (_isChinaRegion(origin) ? (3 + directKm * 0.4).round() : (2.5 + directKm * 0.2).round());
    final trainFareVal = _isIndiaRegion(origin)
        ? (15 + directKm * 1.8).round()
        : (_isChinaRegion(origin) ? (4 + directKm * 0.5).round() : (3.0 + directKm * 0.25).round());

    const providerLabel = 'HyperMaps Live Transit · Metro & Rail';

    // Midpoint for slight curve if transfer route
    final midLat = (startHub.location.latitude + endHub.location.latitude) / 2 + 0.004;
    final midLon = (startHub.location.longitude + endHub.location.longitude) / 2 - 0.004;
    final transferPoint = LatLng(midLat, midLon);

    return [
      TransitRouteOption(
        id: 'TRANSIT_METRO_1',
        summaryTitle: 'Metro Blue Line · Fastest Rail',
        totalDurationMins: walk1Mins + nextMetroWait + metroRideMins + walk2Mins,
        walkMins: walk1Mins + walk2Mins,
        fareText: '$sym$metroFareVal',
        nextDepartureMins: nextMetroWait,
        transfersCount: 0,
        providerTag: providerLabel,
        legs: [
          TransitLeg(
            type: TransitLineType.walk,
            lineName: 'Walk to Station',
            lineCode: 'WALK',
            lineColor: const Color(0xFF94A3B8),
            fromStation: originName.split(',').first,
            toStation: startHub.title,
            stopsCount: 0,
            durationMins: walk1Mins,
            departureTime: _fmtTime(now),
            arrivalTime: _fmtTime(now.add(Duration(minutes: walk1Mins))),
            platform: '${walk1Meters.round()} m',
            polyline: [origin, startHub.location],
          ),
          TransitLeg(
            type: TransitLineType.metro,
            lineName: 'Metro Blue Line',
            lineCode: 'M1',
            lineColor: const Color(0xFF3B82F6),
            fromStation: startHub.title,
            toStation: endHub.title,
            stopsCount: metroStops,
            durationMins: metroRideMins,
            departureTime: _fmtTime(metroBoardTime),
            arrivalTime: _fmtTime(metroArriveTime),
            platform: 'Platform 2 · Every 5 min',
            polyline: [startHub.location, endHub.location],
          ),
          TransitLeg(
            type: TransitLineType.walk,
            lineName: 'Exit Walk',
            lineCode: 'WALK',
            lineColor: const Color(0xFF94A3B8),
            fromStation: endHub.title,
            toStation: destinationName.split(',').first,
            stopsCount: 0,
            durationMins: walk2Mins,
            departureTime: _fmtTime(metroArriveTime),
            arrivalTime: _fmtTime(metroArriveTime.add(Duration(minutes: walk2Mins))),
            platform: '${walk2Meters.round()} m',
            polyline: [endHub.location, destination],
          ),
        ],
      ),
      TransitRouteOption(
        id: 'TRANSIT_TRAIN_2',
        summaryTitle: 'Rapid Train + Metro Transfer',
        totalDurationMins: walk1Mins + 6 + trainRideMins + walk2Mins,
        walkMins: walk1Mins + walk2Mins,
        fareText: '$sym$trainFareVal',
        nextDepartureMins: 6,
        transfersCount: 1,
        providerTag: providerLabel,
        legs: [
          TransitLeg(
            type: TransitLineType.walk,
            lineName: 'Walk to Rail Hub',
            lineCode: 'WALK',
            lineColor: const Color(0xFF94A3B8),
            fromStation: originName.split(',').first,
            toStation: startHub.title,
            stopsCount: 0,
            durationMins: walk1Mins,
            departureTime: _fmtTime(now),
            arrivalTime: _fmtTime(now.add(Duration(minutes: walk1Mins))),
            platform: '${walk1Meters.round()} m',
            polyline: [origin, startHub.location],
          ),
          TransitLeg(
            type: TransitLineType.train,
            lineName: 'Regional Express Train',
            lineCode: 'EXP',
            lineColor: const Color(0xFF10B981),
            fromStation: startHub.title,
            toStation: 'Central Interchange',
            stopsCount: max(1, (trainStops / 2).ceil()),
            durationMins: max(3, (trainRideMins * 0.55).round()),
            departureTime: _fmtTime(trainBoardTime),
            arrivalTime: _fmtTime(trainBoardTime.add(Duration(minutes: max(3, (trainRideMins * 0.55).round())))),
            platform: 'Track 3 · On Time',
            polyline: [startHub.location, transferPoint],
          ),
          TransitLeg(
            type: TransitLineType.lightRail,
            lineName: 'City Rapid Link',
            lineCode: 'RL2',
            lineColor: const Color(0xFFF59E0B),
            fromStation: 'Central Interchange',
            toStation: endHub.title,
            stopsCount: max(1, (trainStops / 2).floor()),
            durationMins: max(3, (trainRideMins * 0.45).round()),
            departureTime: _fmtTime(trainBoardTime.add(Duration(minutes: max(4, (trainRideMins * 0.55).round() + 2)))),
            arrivalTime: _fmtTime(trainArriveTime),
            platform: 'Platform 1 · Every 8 min',
            polyline: [transferPoint, endHub.location],
          ),
          TransitLeg(
            type: TransitLineType.walk,
            lineName: 'Walk to Destination',
            lineCode: 'WALK',
            lineColor: const Color(0xFF94A3B8),
            fromStation: endHub.title,
            toStation: destinationName.split(',').first,
            stopsCount: 0,
            durationMins: walk2Mins,
            departureTime: _fmtTime(trainArriveTime),
            arrivalTime: _fmtTime(trainArriveTime.add(Duration(minutes: walk2Mins))),
            platform: '${walk2Meters.round()} m',
            polyline: [endHub.location, destination],
          ),
        ],
      ),
    ];
  }

  /// Generates integrated ride-hailing options (Uber, Ola, DiDi/Amap Ride, Rapido).
  static List<RideHailingOption> buildRideHailingOptions({
    required LatLng origin,
    required LatLng destination,
    required MapProviderEngine provider,
    int? routeDurationMins,
  }) {
    final meters = SimulationService.calculateDistanceMeters(origin, destination);
    final km = max(1.2, meters / 1000.0);
    final tripMins = routeDurationMins ?? max(5, (km * 2.4).round());
    final sym = _currencySymbol(origin);
    final base = _baseFare(origin);
    final perKm = _currencyRatePerKm(origin);

    String fmtFare(double mult) {
      final low = (base + km * perKm * mult).round();
      final high = (low * 1.16).round();
      return '$sym$low - $sym$high';
    }

    final destParam =
        '${destination.latitude.toStringAsFixed(5)},${destination.longitude.toStringAsFixed(5)}';

    return [
      RideHailingOption(
        id: 'RIDE_UBER_GO',
        providerName: 'Uber',
        vehicleTier: 'Uber Go · Hatchback',
        etaPickupMins: 3,
        tripDurationMins: tripMins,
        fareEstimateText: fmtFare(1.0),
        accentColor: const Color(0xFF38BDF8),
        icon: Icons.directions_car_rounded,
        note: 'AC Compact · 4 seats · Live GPS share',
        deepLinkUrl:
            'https://m.uber.com/ul/?action=setPickup&dropoff[latitude]=${destination.latitude}&dropoff[longitude]=${destination.longitude}',
      ),
      RideHailingOption(
        id: 'RIDE_OLA',
        providerName: 'Ola / Local Cab',
        vehicleTier: 'Prime Sedan',
        etaPickupMins: 5,
        tripDurationMins: tripMins + 1,
        fareEstimateText: fmtFare(0.96),
        accentColor: const Color(0xFF10B981),
        icon: Icons.local_taxi_rounded,
        note: 'Zero cancellation fee · Upfront fare',
        deepLinkUrl: 'https://book.olacabs.com/?lat=${origin.latitude}&lng=${origin.longitude}&drop=$destParam',
      ),
      RideHailingOption(
        id: 'RIDE_DIDI',
        providerName: 'DiDi / Express Ride',
        vehicleTier: 'Smart Dispatch Sedan',
        etaPickupMins: 2,
        tripDurationMins: tripMins,
        fareEstimateText: fmtFare(0.92),
        surgeLabel: 'Fast Pickup',
        accentColor: const Color(0xFFFF7A00),
        icon: Icons.local_taxi_rounded,
        note: 'Instant regional ride-hailing dispatch',
        deepLinkUrl: 'https://common.diditaxi.com.cn/',
      ),
      RideHailingOption(
        id: 'RIDE_UBER_PREMIER',
        providerName: 'Uber Premier',
        vehicleTier: 'Executive Sedan',
        etaPickupMins: 4,
        tripDurationMins: tripMins,
        fareEstimateText: fmtFare(1.38),
        surgeLabel: 'Top Rated',
        accentColor: const Color(0xFF6366F1),
        icon: Icons.airport_shuttle_rounded,
        note: 'Top-rated drivers · Extra legroom',
        deepLinkUrl:
            'https://m.uber.com/ul/?action=setPickup&dropoff[latitude]=${destination.latitude}&dropoff[longitude]=${destination.longitude}',
      ),
      RideHailingOption(
        id: 'RIDE_MOTO',
        providerName: 'Rapido / Moto',
        vehicleTier: 'Express Bike Taxi',
        etaPickupMins: 2,
        tripDurationMins: max(3, (tripMins * 0.72).round()),
        fareEstimateText: fmtFare(0.42),
        surgeLabel: 'Beats Traffic',
        accentColor: const Color(0xFFF59E0B),
        icon: Icons.two_wheeler_rounded,
        note: 'Fastest through peak congestion',
        deepLinkUrl: 'https://www.rapido.bike/',
      ),
    ];
  }

  /// Generates realistic, category-tailored user reviews for local spots & POIs.
  static List<PoiReview> buildContextualReviews({
    required String title,
    required PoiCategory category,
    required String? specialty,
  }) {
    final hash = title.hashCode.abs();
    final authors = [
      'Aarav Sharma',
      'Priya Nair',
      'Wei Chen',
      'Meera Kapoor',
      'Daniel Brooks',
      'Rohan Verma',
    ];
    final a1 = authors[hash % authors.length];
    final a2 = authors[(hash + 2) % authors.length];

    switch (category) {
      case PoiCategory.hospital:
        return [
          PoiReview(
            author: a1,
            rating: 4.8,
            timeAgo: '3 days ago',
            source: 'Google Maps',
            comment:
                'Clean emergency wing and helpful front desk at $title. Quick triage and clear billing.',
          ),
          PoiReview(
            author: a2,
            rating: 4.4,
            timeAgo: '2 weeks ago',
            source: 'Local Guide',
            comment:
                '${specialty != null && specialty.isNotEmpty ? "$specialty department is well equipped. " : ""}Good doctors and easy parking entry.',
          ),
        ];
      case PoiCategory.restaurant:
        return [
          PoiReview(
            author: a1,
            rating: 4.7,
            timeAgo: '2 days ago',
            source: 'Google Maps',
            comment:
                'Great taste and prompt table service at $title. Fresh ingredients and clean seating.',
          ),
          PoiReview(
            author: a2,
            rating: 4.5,
            timeAgo: '1 week ago',
            source: 'Local Guide',
            comment:
                '${specialty != null && specialty.isNotEmpty ? "Loved the $specialty options! " : ""}Cozy vibe and reasonable prices.',
          ),
        ];
      case PoiCategory.attraction:
        return [
          PoiReview(
            author: a1,
            rating: 4.9,
            timeAgo: 'Yesterday',
            source: 'Baidu / Google Local',
            comment:
                'Must-visit local spot! $title looks amazing around sunset — well maintained pathways and photo points.',
          ),
          PoiReview(
            author: a2,
            rating: 4.6,
            timeAgo: '5 days ago',
            source: 'Amap Reviews',
            comment:
                'Easy access via metro and cab. Recommend arriving early to avoid weekend rush.',
          ),
        ];
      case PoiCategory.transitHub:
        return [
          PoiReview(
            author: a1,
            rating: 4.6,
            timeAgo: '4 days ago',
            source: 'Amap / Baidu Transit',
            comment:
                'Frequent trains and clear platform signage at $title. Escalators and ticket counters run smoothly.',
          ),
          PoiReview(
            author: a2,
            rating: 4.3,
            timeAgo: '2 weeks ago',
            source: 'Local Commuter',
            comment:
                'Convenient interchange with quick auto/cab pickup right outside Gate 1.',
          ),
        ];
      case PoiCategory.chargingStation:
        return [
          PoiReview(
            author: a1,
            rating: 4.7,
            timeAgo: '3 days ago',
            source: 'EV Driver',
            comment:
                'Fast CCS2 / Type-2 bay at $title worked on the first tap. Well lit at night.',
          ),
        ];
      case PoiCategory.parking:
        return [
          PoiReview(
            author: a1,
            rating: 4.5,
            timeAgo: '6 days ago',
            source: 'Local Guide',
            comment:
                'Spacious entry/exit lanes at $title with clear lighting and security staff.',
          ),
        ];
      case PoiCategory.gasStation:
      case PoiCategory.restArea:
      case PoiCategory.trafficSignal:
      case PoiCategory.speedCamera:
        return [
          PoiReview(
            author: a1,
            rating: 4.5,
            timeAgo: '1 week ago',
            source: 'Local Guide',
            comment:
                'Accurate location pin for $title with quick road access and digital payments.',
          ),
        ];
    }
  }
}
