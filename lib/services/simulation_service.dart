import 'dart:math';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';
import '../models/traffic_signal.dart';
import '../models/lane_info.dart';
import '../models/speed_camera.dart';
import '../models/navigation_route.dart';
import '../models/poi_marker.dart';
import '../models/road_incident.dart';

class SimulationService {
  /// Subdivides coarse waypoints into dense ~18m steps so drive simulation glides smoothly.
  static List<LatLng> densifyWaypoints(List<LatLng> waypoints, {double stepMeters = 18.0}) {
    if (waypoints.length < 2) return waypoints;
    final List<LatLng> dense = [];
    for (int i = 0; i < waypoints.length - 1; i++) {
      final start = waypoints[i];
      final end = waypoints[i + 1];
      final dist = calculateDistanceMeters(start, end);
      final steps = max(1, (dist / stepMeters).ceil());
      for (int s = 0; s < steps; s++) {
        final t = s / steps;
        dense.add(LatLng(
          start.latitude + (end.latitude - start.latitude) * t,
          start.longitude + (end.longitude - start.longitude) * t,
        ));
      }
    }
    dense.add(waypoints.last);
    return dense;
  }

  /// Finds normalized progress (0.0..1.0) of a coordinate along a polyline.
  static double computeRouteProgress(List<LatLng> routePoints, LatLng target) {
    if (routePoints.length < 2) return 0.0;
    double bestDist = double.infinity;
    int bestIndex = 0;
    for (int i = 0; i < routePoints.length; i++) {
      final d = calculateDistanceMeters(routePoints[i], target);
      if (d < bestDist) {
        bestDist = d;
        bestIndex = i;
      }
    }
    return bestIndex / (routePoints.length - 1);
  }

  static List<NavigationRoute> getMockRoutes() {
    // =========================================================================
    // ROUTE 1: New Delhi Central Green-Wave Corridor (India Gate -> Connaught Place -> AIIMS Ring)
    // =========================================================================
    final delhiSeg1 = densifyWaypoints([
      const LatLng(28.6129, 77.2295), // India Gate Circle
      const LatLng(28.6142, 77.2240),
      const LatLng(28.6155, 77.2190), // Signal 1
      const LatLng(28.6180, 77.2165),
    ]);
    final delhiSeg2 = densifyWaypoints([
      const LatLng(28.6180, 77.2165),
      const LatLng(28.6225, 77.2160), // Signal 2
      const LatLng(28.6275, 77.2175),
      const LatLng(28.6315, 77.2195), // Signal 3: Connaught Place Outer
    ]);
    final delhiSeg3 = densifyWaypoints([
      const LatLng(28.6315, 77.2195),
      const LatLng(28.6328, 77.2255), // Signal 4: Barakhamba Rd
      const LatLng(28.6310, 77.2320),
      const LatLng(28.6270, 77.2385), // Signal 5: Mandi House / ITO
    ]);
    final delhiSeg4 = densifyWaypoints([
      const LatLng(28.6270, 77.2385),
      const LatLng(28.6220, 77.2420),
      const LatLng(28.6165, 77.2450), // Signal 6: Pragati Maidan Tunnel
      const LatLng(28.6110, 77.2485),
    ]);

    final delhiAll = [...delhiSeg1, ...delhiSeg2, ...delhiSeg3, ...delhiSeg4];

    final List<TrafficSignalNode> delhiSignals = [
      TrafficSignalNode(
        id: "DL_SIG_01",
        junctionName: "Kartavya Path & Janpath Crossing",
        location: const LatLng(28.6155, 77.2190),
        currentState: SignalLightState.green,
        remainingSeconds: 26,
        totalCycleSeconds: 60,
        greenDuration: 30,
        redDuration: 27,
        greenWaveTargetSpeedKmH: 45,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6155, 77.2190)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 11),
          LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 26),
          LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 26),
        ],
      ),
      TrafficSignalNode(
        id: "DL_SIG_02",
        junctionName: "Sansad Marg & Tolstoy Intersection",
        location: const LatLng(28.6225, 77.2160),
        currentState: SignalLightState.red,
        remainingSeconds: 15,
        totalCycleSeconds: 55,
        greenDuration: 28,
        redDuration: 24,
        greenWaveTargetSpeedKmH: 48,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6225, 77.2160)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 22),
          LaneSignalState(laneName: "Straight", state: SignalLightState.red, remainingSeconds: 15),
          LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 15),
        ],
      ),
      TrafficSignalNode(
        id: "DL_SIG_03",
        junctionName: "Connaught Place Outer Radial Hub",
        location: const LatLng(28.6315, 77.2195),
        currentState: SignalLightState.green,
        remainingSeconds: 32,
        totalCycleSeconds: 65,
        greenDuration: 34,
        redDuration: 28,
        greenWaveTargetSpeedKmH: 44,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6315, 77.2195)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 18),
          LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 32),
          LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 9),
        ],
      ),
      TrafficSignalNode(
        id: "DL_SIG_04",
        junctionName: "Barakhamba Avenue Smart Signal",
        location: const LatLng(28.6328, 77.2255),
        currentState: SignalLightState.green,
        remainingSeconds: 21,
        totalCycleSeconds: 60,
        greenDuration: 30,
        redDuration: 27,
        greenWaveTargetSpeedKmH: 50,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6328, 77.2255)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 7),
          LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 21),
          LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 21),
        ],
      ),
      TrafficSignalNode(
        id: "DL_SIG_05",
        junctionName: "Mandi House Circular Junction",
        location: const LatLng(28.6270, 77.2385),
        currentState: SignalLightState.red,
        remainingSeconds: 18,
        totalCycleSeconds: 58,
        greenDuration: 27,
        redDuration: 28,
        greenWaveTargetSpeedKmH: 42,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6270, 77.2385)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 18),
          LaneSignalState(laneName: "Straight", state: SignalLightState.red, remainingSeconds: 18),
          LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 24),
        ],
      ),
      TrafficSignalNode(
        id: "DL_SIG_06",
        junctionName: "Pragati Maidan Underpass Exit",
        location: const LatLng(28.6165, 77.2450),
        currentState: SignalLightState.green,
        remainingSeconds: 29,
        totalCycleSeconds: 60,
        greenDuration: 32,
        redDuration: 25,
        greenWaveTargetSpeedKmH: 52,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6165, 77.2450)),
        laneSignals: const [
          LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 29),
          LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 29),
          LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 12),
        ],
      ),
    ];

    final delhiCameras = [
      SpeedCamera(
        id: "DL_CAM_01",
        type: CameraType.redLightCamera,
        speedLimitKmH: 50,
        location: const LatLng(28.6148, 77.2215),
        title: "Janpath Red-Light AI Radar",
        subtext: "Red-Light Violation & Speed Limit 50 km/h",
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6148, 77.2215)),
      ),
      SpeedCamera(
        id: "DL_CAM_02",
        type: CameraType.sectionSpeed,
        speedLimitKmH: 60,
        location: const LatLng(28.6250, 77.2166),
        title: "Connaught Section Speed Zone",
        subtext: "Average Speed Monitoring • 1.2 km Zone",
        sectionLengthMeters: 1200,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6250, 77.2166)),
      ),
      SpeedCamera(
        id: "DL_CAM_03",
        type: CameraType.busLaneCamera,
        speedLimitKmH: 50,
        location: const LatLng(28.6318, 77.2290),
        title: "Barakhamba Bus Lane Camera",
        subtext: "Dedicated Bus Lane Active • 08:00–20:00",
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6318, 77.2290)),
      ),
      SpeedCamera(
        id: "DL_CAM_04",
        type: CameraType.speedTrap,
        speedLimitKmH: 70,
        location: const LatLng(28.6195, 77.2435),
        title: "Pragati Tunnel Speed Radar",
        subtext: "High-Precision Doppler Radar • 70 km/h",
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6195, 77.2435)),
      ),
    ];

    final delhiSteps = [
      NavigationStep(
        instruction: "Continue West along Kartavya Path Green Wave",
        roadName: "Kartavya Path",
        location: const LatLng(28.6148, 77.2215),
        distanceText: "650m",
        icon: Icons.straight_rounded,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6148, 77.2215)),
        laneGuidance: const JunctionLaneGuidance(
          junctionId: "DL_J1",
          junctionTitle: "Janpath Smart Crossing",
          instruction: "Keep in middle 2 lanes for Green Wave sync",
          distanceToManeuverMeters: 280,
          diagramType: JunctionDiagramType.crossIntersection,
          lanes: [
            LaneInfo(laneIndex: 0, type: LaneType.leftOnly, isRecommended: false, label: "Left"),
            LaneInfo(laneIndex: 1, type: LaneType.straightOnly, isRecommended: true, label: "Straight"),
            LaneInfo(laneIndex: 2, type: LaneType.straightOnly, isRecommended: true, label: "Straight"),
            LaneInfo(laneIndex: 3, type: LaneType.rightStraight, isRecommended: false, label: "Right/Str"),
            LaneInfo(laneIndex: 4, type: LaneType.busLane, isRecommended: false, isBusOnly: true, label: "Bus"),
          ],
        ),
      ),
      NavigationStep(
        instruction: "Turn Right onto Connaught Outer Radial",
        roadName: "Connaught Circus",
        location: const LatLng(28.6315, 77.2195),
        distanceText: "1.8km",
        icon: Icons.turn_right_rounded,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6315, 77.2195)),
        laneGuidance: const JunctionLaneGuidance(
          junctionId: "DL_J2",
          junctionTitle: "Connaught Radial Interchange",
          instruction: "Use right 2 lanes to merge into Outer Circle",
          distanceToManeuverMeters: 320,
          diagramType: JunctionDiagramType.elevatedRampRight,
          lanes: [
            LaneInfo(laneIndex: 0, type: LaneType.leftOnly, isRecommended: false, label: "Inner"),
            LaneInfo(laneIndex: 1, type: LaneType.straightOnly, isRecommended: false, label: "Straight"),
            LaneInfo(laneIndex: 2, type: LaneType.rightStraight, isRecommended: true, label: "Right/Str"),
            LaneInfo(laneIndex: 3, type: LaneType.rightOnly, isRecommended: true, label: "Right"),
          ],
        ),
      ),
      NavigationStep(
        instruction: "Enter Pragati Express Tunnel Ramp",
        roadName: "Pragati Corridor",
        location: const LatLng(28.6165, 77.2450),
        distanceText: "2.4km",
        icon: Icons.merge_rounded,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6165, 77.2450)),
        laneGuidance: const JunctionLaneGuidance(
          junctionId: "DL_J3",
          junctionTitle: "Pragati Underpass Split",
          instruction: "Keep Left for Express Tunnel · Tidal Lane Open",
          distanceToManeuverMeters: 300,
          diagramType: JunctionDiagramType.tunnelEntrance,
          lanes: [
            LaneInfo(laneIndex: 0, type: LaneType.reversibleLane, isRecommended: true, isTidal: true, label: "Tidal"),
            LaneInfo(laneIndex: 1, type: LaneType.straightOnly, isRecommended: true, label: "Tunnel"),
            LaneInfo(laneIndex: 2, type: LaneType.rightOnly, isRecommended: false, label: "Surface"),
          ],
        ),
      ),
      NavigationStep(
        instruction: "Arrive at Ring Expressway Hub",
        roadName: "Ring Road Hub",
        location: const LatLng(28.6110, 77.2485),
        distanceText: "Destination",
        icon: Icons.flag_rounded,
        routeProgress: 1.0,
      ),
    ];

    final delhiPois = [
      const PoiMarker(
        id: "DL_POI_1",
        title: "Connaught EV Supercharger Hub",
        address: "Block B Outer Circle • 18 Fast Chargers",
        location: LatLng(28.6305, 77.2180),
        category: PoiCategory.chargingStation,
        icon: Icons.ev_station_rounded,
        color: Color(0xFF00E5FF),
        badgeText: "180 kW",
        rating: 4.9,
        reviewCount: 1280,
        openHours: "Open 24 Hours",
        amenities: ["180 kW CCS2", "Cafe Lounge", "Restrooms", "Wi-Fi"],
      ),
      const PoiMarker(
        id: "DL_POI_2",
        title: "Janpath Smart Fuel & Rest",
        address: "Janpath Avenue • 24/7 Automated Pump",
        location: LatLng(28.6190, 77.2175),
        category: PoiCategory.gasStation,
        icon: Icons.local_gas_station_rounded,
        color: Color(0xFFFFD600),
        badgeText: "24h",
        rating: 4.6,
        reviewCount: 840,
        openHours: "Open 24 Hours",
        amenities: ["Fast Pay", "Air Pump", "Convenience Store"],
      ),
      const PoiMarker(
        id: "DL_POI_3",
        title: "Mandi House Underground Parking",
        address: "420 Spaces Available • EV Bays",
        location: LatLng(28.6285, 77.2360),
        category: PoiCategory.parking,
        icon: Icons.local_parking_rounded,
        color: Color(0xFF00E676),
        badgeText: "420 free",
        rating: 4.7,
        reviewCount: 530,
        openHours: "06:00 – 23:30",
        amenities: ["Covered", "CCTV", "EV Charging", "Wheelchair Access"],
      ),
      const PoiMarker(
        id: "DL_POI_4",
        title: "Connaught Bistro & Coffee Express",
        address: "Radial Road 4 • Drive-Thru & Dine-In",
        location: LatLng(28.6320, 77.2225),
        category: PoiCategory.restaurant,
        icon: Icons.restaurant_rounded,
        color: Color(0xFFFF9100),
        badgeText: "4.8★",
        rating: 4.8,
        reviewCount: 2140,
        openHours: "07:00 – 01:00",
        amenities: ["Quick Pit-Stop", "Drive-Thru", "Valet"],
      ),
    ];

    final delhiIncidents = [
      RoadIncident(
        id: "DL_INC_1",
        type: IncidentType.roadwork,
        location: const LatLng(28.6245, 77.2165),
        description: "Right lane maintenance · Keep left",
        reportedAt: DateTime.now().subtract(const Duration(minutes: 6)),
        confirmations: 14,
        routeProgress: computeRouteProgress(delhiAll, const LatLng(28.6245, 77.2165)),
      ),
    ];

    final routeDelhi1 = NavigationRoute(
      id: "R_DL_01",
      city: "New Delhi",
      name: "New Delhi Green-Wave Corridor",
      originName: "India Gate Circle",
      destinationName: "Ring Expressway Hub",
      routeBadge: "Green Wave",
      tagline: "6 Live Signals • Optimal 45 km/h Band • Save 7 mins",
      totalDistanceKm: 8.4,
      totalDurationMins: 14,
      tollCostUsd: 0,
      segments: [
        RouteSegment(points: delhiSeg1, congestion: CongestionLevel.freeFlow, lengthKm: 1.9),
        RouteSegment(points: delhiSeg2, congestion: CongestionLevel.moderate, lengthKm: 2.3),
        RouteSegment(points: delhiSeg3, congestion: CongestionLevel.freeFlow, lengthKm: 2.2),
        RouteSegment(points: delhiSeg4, congestion: CongestionLevel.heavy, lengthKm: 2.0),
      ],
      trafficSignals: delhiSignals,
      speedCameras: delhiCameras,
      steps: delhiSteps,
      pois: delhiPois,
      incidents: delhiIncidents,
    );

    // =========================================================================
    // ROUTE 2: Mumbai Bandra-Worli Sea Link & Coastal Express
    // =========================================================================
    final mumbaiSeg1 = densifyWaypoints([
      const LatLng(19.0440, 72.8205), // Bandra Reclamation
      const LatLng(19.0365, 72.8170),
      const LatLng(19.0290, 72.8155), // Sea Link North
    ]);
    final mumbaiSeg2 = densifyWaypoints([
      const LatLng(19.0290, 72.8155),
      const LatLng(19.0195, 72.8150), // Mid Sea Link
      const LatLng(19.0105, 72.8165), // Worli Sea Face Signal
      const LatLng(19.0020, 72.8185),
    ]);
    final mumbaiSeg3 = densifyWaypoints([
      const LatLng(19.0020, 72.8185),
      const LatLng(18.9945, 72.8215), // Haji Ali Junction
      const LatLng(18.9880, 72.8240),
    ]);
    final mumbaiAll = [...mumbaiSeg1, ...mumbaiSeg2, ...mumbaiSeg3];

    final routeMumbai = NavigationRoute(
      id: "R_BOM_01",
      city: "Mumbai",
      name: "Mumbai Coastal & Sea Link Express",
      routeBadge: "Fastest",
      tagline: "4 Smart Signals • Sea Link Expressway • High Speed",
      totalDistanceKm: 9.6,
      totalDurationMins: 13,
      tollCostUsd: 1,
      segments: [
        RouteSegment(points: mumbaiSeg1, congestion: CongestionLevel.freeFlow, lengthKm: 3.1),
        RouteSegment(points: mumbaiSeg2, congestion: CongestionLevel.freeFlow, lengthKm: 4.2),
        RouteSegment(points: mumbaiSeg3, congestion: CongestionLevel.moderate, lengthKm: 2.3),
      ],
      trafficSignals: [
        TrafficSignalNode(
          id: "BOM_SIG_01",
          junctionName: "Bandra Toll Plaza Smart Gate",
          location: const LatLng(19.0365, 72.8170),
          currentState: SignalLightState.green,
          remainingSeconds: 34,
          totalCycleSeconds: 60,
          greenDuration: 36,
          redDuration: 21,
          greenWaveTargetSpeedKmH: 55,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(19.0365, 72.8170)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 34),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 34),
            LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 10),
          ],
        ),
        TrafficSignalNode(
          id: "BOM_SIG_02",
          junctionName: "Worli Sea Face Coastal Signal",
          location: const LatLng(19.0105, 72.8165),
          currentState: SignalLightState.red,
          remainingSeconds: 16,
          totalCycleSeconds: 55,
          greenDuration: 28,
          redDuration: 24,
          greenWaveTargetSpeedKmH: 50,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(19.0105, 72.8165)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 20),
            LaneSignalState(laneName: "Straight", state: SignalLightState.red, remainingSeconds: 16),
            LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 16),
          ],
        ),
        TrafficSignalNode(
          id: "BOM_SIG_03",
          junctionName: "Haji Ali Coastal Interchange",
          location: const LatLng(18.9945, 72.8215),
          currentState: SignalLightState.green,
          remainingSeconds: 24,
          totalCycleSeconds: 60,
          greenDuration: 30,
          redDuration: 27,
          greenWaveTargetSpeedKmH: 46,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(18.9945, 72.8215)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 9),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 24),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 24),
          ],
        ),
      ],
      speedCameras: [
        SpeedCamera(
          id: "BOM_CAM_01",
          type: CameraType.sectionSpeed,
          speedLimitKmH: 80,
          location: const LatLng(19.0240, 72.8152),
          title: "Sea Link Section Speed Zone",
          subtext: "Average Speed Radar • 80 km/h Limit",
          sectionLengthMeters: 2400,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(19.0240, 72.8152)),
        ),
      ],
      steps: [
        NavigationStep(
          instruction: "Merge onto Bandra-Worli Sea Link Express",
          roadName: "Sea Link Express",
          location: const LatLng(19.0290, 72.8155),
          distanceText: "1.6km",
          icon: Icons.straight_rounded,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(19.0290, 72.8155)),
          laneGuidance: const JunctionLaneGuidance(
            junctionId: "BOM_J1",
            junctionTitle: "Sea Link Express Merge",
            instruction: "Stay in center 3 express lanes",
            distanceToManeuverMeters: 250,
            diagramType: JunctionDiagramType.multiLaneSplit,
            lanes: [
              LaneInfo(laneIndex: 0, type: LaneType.straightOnly, isRecommended: true, label: "Fast"),
              LaneInfo(laneIndex: 1, type: LaneType.straightOnly, isRecommended: true, label: "Express"),
              LaneInfo(laneIndex: 2, type: LaneType.straightOnly, isRecommended: true, label: "Express"),
              LaneInfo(laneIndex: 3, type: LaneType.rightOnly, isRecommended: false, label: "Exit"),
            ],
          ),
        ),
        NavigationStep(
          instruction: "Continue South toward Haji Ali Coastal Tunnel",
          roadName: "Worli Sea Face",
          location: const LatLng(18.9945, 72.8215),
          distanceText: "3.2km",
          icon: Icons.turn_slight_left_rounded,
          routeProgress: computeRouteProgress(mumbaiAll, const LatLng(18.9945, 72.8215)),
        ),
      ],
      pois: const [
        PoiMarker(
          id: "BOM_POI_1",
          title: "Worli Waterfront EV Ultra",
          address: "Worli Sea Face • 12 Hyperchargers",
          location: LatLng(19.0080, 72.8172),
          category: PoiCategory.chargingStation,
          icon: Icons.ev_station_rounded,
          color: Color(0xFF00E5FF),
          badgeText: "240 kW",
        ),
      ],
    );

    // =========================================================================
    // ROUTE 3: Shanghai Lujiazui Cyber Express (Global Benchmark Route)
    // =========================================================================
    final shSeg1 = densifyWaypoints([
      const LatLng(31.2304, 121.4737),
      const LatLng(31.2340, 121.4825),
      const LatLng(31.2370, 121.4920),
    ]);
    final shSeg2 = densifyWaypoints([
      const LatLng(31.2370, 121.4920),
      const LatLng(31.2410, 121.5010),
      const LatLng(31.2450, 121.5090),
      const LatLng(31.2470, 121.5130),
    ]);
    final shAll = [...shSeg1, ...shSeg2];

    final routeShanghai = NavigationRoute(
      id: "R_SHA_01",
      city: "Shanghai",
      name: "Shanghai Lujiazui Cyber Express",
      routeBadge: "Eco Sync",
      tagline: "4 Synced Signals • Bund Tunnel • AI Lane Guidance",
      totalDistanceKm: 7.5,
      totalDurationMins: 12,
      segments: [
        RouteSegment(points: shSeg1, congestion: CongestionLevel.moderate, lengthKm: 3.1),
        RouteSegment(points: shSeg2, congestion: CongestionLevel.freeFlow, lengthKm: 4.4),
      ],
      trafficSignals: [
        TrafficSignalNode(
          id: "SH_SIG_01",
          junctionName: "Yan'an East Rd & Xizang Crossing",
          location: const LatLng(31.2340, 121.4825),
          currentState: SignalLightState.green,
          remainingSeconds: 28,
          totalCycleSeconds: 60,
          greenWaveTargetSpeedKmH: 44,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2340, 121.4825)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 12),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 28),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 28),
          ],
        ),
        TrafficSignalNode(
          id: "SH_SIG_02",
          junctionName: "Bund Cross-River Tunnel Signal",
          location: const LatLng(31.2370, 121.4920),
          currentState: SignalLightState.red,
          remainingSeconds: 14,
          totalCycleSeconds: 50,
          greenWaveTargetSpeedKmH: 48,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2370, 121.4920)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 14),
            LaneSignalState(laneName: "Straight", state: SignalLightState.red, remainingSeconds: 14),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 30),
          ],
        ),
        TrafficSignalNode(
          id: "SH_SIG_03",
          junctionName: "Lujiazui Ring Financial Hub",
          location: const LatLng(31.2410, 121.5010),
          currentState: SignalLightState.green,
          remainingSeconds: 35,
          totalCycleSeconds: 70,
          greenWaveTargetSpeedKmH: 50,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2410, 121.5010)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 20),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 35),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 35),
          ],
        ),
        TrafficSignalNode(
          id: "SH_SIG_04",
          junctionName: "Century Avenue Green Wave Plaza",
          location: const LatLng(31.2450, 121.5090),
          currentState: SignalLightState.green,
          remainingSeconds: 22,
          totalCycleSeconds: 60,
          greenWaveTargetSpeedKmH: 45,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2450, 121.5090)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 8),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 22),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 22),
          ],
        ),
      ],
      speedCameras: [
        SpeedCamera(
          id: "SH_CAM_01",
          type: CameraType.sectionSpeed,
          speedLimitKmH: 80,
          location: const LatLng(31.2390, 121.4965),
          title: "Bund Tunnel Section Speed",
          subtext: "Avg Speed Limit 80 km/h",
          sectionLengthMeters: 1600,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2390, 121.4965)),
        ),
      ],
      steps: [
        NavigationStep(
          instruction: "Enter Bund Cross-River Express Tunnel",
          roadName: "Yan'an Elevated",
          location: const LatLng(31.2370, 121.4920),
          distanceText: "1.5km",
          icon: Icons.navigation_rounded,
          routeProgress: computeRouteProgress(shAll, const LatLng(31.2370, 121.4920)),
          laneGuidance: const JunctionLaneGuidance(
            junctionId: "SH_J1",
            junctionTitle: "Bund Tunnel Entry",
            instruction: "Stay in Left 2 Express Lanes",
            distanceToManeuverMeters: 300,
            diagramType: JunctionDiagramType.tunnelEntrance,
            lanes: [
              LaneInfo(laneIndex: 0, type: LaneType.leftStraight, isRecommended: true, label: "Express"),
              LaneInfo(laneIndex: 1, type: LaneType.straightOnly, isRecommended: true, label: "Express"),
              LaneInfo(laneIndex: 2, type: LaneType.busLane, isRecommended: false, isBusOnly: true, label: "Bus"),
            ],
          ),
        ),
      ],
      pois: const [
        PoiMarker(
          id: "SH_POI_1",
          title: "Lujiazui Supercharge Station",
          address: "Century Ave • 24 Ultra-Fast Stalls",
          location: LatLng(31.2430, 121.5045),
          category: PoiCategory.chargingStation,
          icon: Icons.ev_station_rounded,
          color: Color(0xFF00E5FF),
          badgeText: "360 kW",
        ),
      ],
    );

    // =========================================================================
    // ROUTE 4: London Central Thames Green-Wave Route (Global City Demo)
    // =========================================================================
    final ldnSeg1 = densifyWaypoints([
      const LatLng(51.5007, -0.1246), // Westminster Bridge
      const LatLng(51.5045, -0.1205), // Victoria Embankment Signal 1
      const LatLng(51.5085, -0.1145), // Waterloo Bridge Signal 2
      const LatLng(51.5110, -0.1040), // Blackfriars Signal 3
      const LatLng(51.5122, -0.0910), // City Tower Hub
    ]);

    final routeLondon = NavigationRoute(
      id: "R_LDN_01",
      city: "London",
      name: "London Embankment Smart Corridor",
      routeBadge: "Avoid Traffic",
      tagline: "3 Live Signals • Low Emission Zone • Smooth Flow",
      totalDistanceKm: 4.8,
      totalDurationMins: 11,
      segments: [
        RouteSegment(points: ldnSeg1, congestion: CongestionLevel.freeFlow, lengthKm: 4.8),
      ],
      trafficSignals: [
        TrafficSignalNode(
          id: "LDN_SIG_01",
          junctionName: "Victoria Embankment & Horse Guards",
          location: const LatLng(51.5045, -0.1205),
          currentState: SignalLightState.green,
          remainingSeconds: 25,
          totalCycleSeconds: 55,
          greenDuration: 28,
          redDuration: 24,
          greenWaveTargetSpeedKmH: 38,
          routeProgress: computeRouteProgress(ldnSeg1, const LatLng(51.5045, -0.1205)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.green, remainingSeconds: 25),
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 25),
            LaneSignalState(laneName: "Right", state: SignalLightState.red, remainingSeconds: 11),
          ],
        ),
        TrafficSignalNode(
          id: "LDN_SIG_02",
          junctionName: "Waterloo Bridge Smart Crossing",
          location: const LatLng(51.5085, -0.1145),
          currentState: SignalLightState.red,
          remainingSeconds: 13,
          totalCycleSeconds: 55,
          greenDuration: 27,
          redDuration: 25,
          greenWaveTargetSpeedKmH: 40,
          routeProgress: computeRouteProgress(ldnSeg1, const LatLng(51.5085, -0.1145)),
          laneSignals: const [
            LaneSignalState(laneName: "Left", state: SignalLightState.red, remainingSeconds: 13),
            LaneSignalState(laneName: "Straight", state: SignalLightState.red, remainingSeconds: 13),
          ],
        ),
        TrafficSignalNode(
          id: "LDN_SIG_03",
          junctionName: "Blackfriars Underpass Junction",
          location: const LatLng(51.5110, -0.1040),
          currentState: SignalLightState.green,
          remainingSeconds: 30,
          totalCycleSeconds: 60,
          greenDuration: 32,
          redDuration: 25,
          greenWaveTargetSpeedKmH: 42,
          routeProgress: computeRouteProgress(ldnSeg1, const LatLng(51.5110, -0.1040)),
          laneSignals: const [
            LaneSignalState(laneName: "Straight", state: SignalLightState.green, remainingSeconds: 30),
            LaneSignalState(laneName: "Right", state: SignalLightState.green, remainingSeconds: 18),
          ],
        ),
      ],
      speedCameras: [
        SpeedCamera(
          id: "LDN_CAM_01",
          type: CameraType.speedTrap,
          speedLimitKmH: 48,
          location: const LatLng(51.5065, -0.1175),
          title: "Embankment Average Speed Camera",
          subtext: "30 mph (48 km/h) Speed Enforcement",
          routeProgress: computeRouteProgress(ldnSeg1, const LatLng(51.5065, -0.1175)),
        ),
      ],
      steps: [
        NavigationStep(
          instruction: "Continue East along Victoria Embankment",
          roadName: "Victoria Embankment",
          location: const LatLng(51.5085, -0.1145),
          distanceText: "1.4km",
          icon: Icons.straight_rounded,
          routeProgress: computeRouteProgress(ldnSeg1, const LatLng(51.5085, -0.1145)),
          laneGuidance: const JunctionLaneGuidance(
            junctionId: "LDN_J1",
            junctionTitle: "Waterloo Underpass",
            instruction: "Stay in right lane to enter underpass",
            distanceToManeuverMeters: 240,
            diagramType: JunctionDiagramType.elevatedRampRight,
            lanes: [
              LaneInfo(laneIndex: 0, type: LaneType.busLane, isRecommended: false, isBusOnly: true, label: "Bus"),
              LaneInfo(laneIndex: 1, type: LaneType.leftOnly, isRecommended: false, label: "Bridge"),
              LaneInfo(laneIndex: 2, type: LaneType.straightOnly, isRecommended: true, label: "Tunnel"),
            ],
          ),
        ),
      ],
      pois: const [
        PoiMarker(
          id: "LDN_POI_1",
          title: "Blackfriars Rapid Charge Hub",
          address: "Thames North Bank • 8 Chargers",
          location: LatLng(51.5105, -0.1065),
          category: PoiCategory.chargingStation,
          icon: Icons.ev_station_rounded,
          color: Color(0xFF00E5FF),
          badgeText: "150 kW",
        ),
      ],
    );

    return [routeDelhi1, routeMumbai, routeShanghai, routeLondon];
  }

  /// Calculates bearing angle in degrees between two LatLng points
  static double calculateBearing(LatLng start, LatLng end) {
    if (start == end) return 0.0;
    final lat1 = start.latitude * (pi / 180);
    final lon1 = start.longitude * (pi / 180);
    final lat2 = end.latitude * (pi / 180);
    final lon2 = end.longitude * (pi / 180);

    final dLon = lon2 - lon1;
    final y = sin(dLon) * cos(lat2);
    final x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(dLon);

    final radians = atan2(y, x);
    return (radians * 180 / pi + 360) % 360;
  }

  /// Calculates distance in meters between two LatLng coordinates
  static double calculateDistanceMeters(LatLng start, LatLng end) {
    const Distance distance = Distance();
    return distance.as(LengthUnit.Meter, start, end);
  }
}
