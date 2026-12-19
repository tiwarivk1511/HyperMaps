import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../models/building_3d.dart';
import '../models/lane_info.dart';
import '../models/navigation_route.dart' hide RideHailingOption;
import '../models/poi_marker.dart';
import '../models/road_incident.dart';
import '../models/speed_camera.dart';
import '../models/speed_limit_zone.dart';
import '../models/toll_plaza.dart';
import '../models/traffic_road_flow.dart';
import '../models/traffic_signal.dart';
import '../models/transit_and_ride.dart';
import '../services/ai_copilot_service.dart';
import '../services/audio_guidance_service.dart';
import '../services/live_websocket_service.dart';
import '../services/osm_overpass_service.dart';
import '../services/permissions_service.dart';
import '../services/place_enrichment_service.dart';
import '../services/routing_and_places_service.dart';
import '../services/simulation_service.dart';
import '../services/spatial_poi_pipeline_service.dart';
import '../services/traffic_signal_service.dart';
import '../services/transit_and_ride_service.dart';
import '../services/translation_service.dart';
import '../ui/theme/app_theme.dart';

enum MapDisplayMode {
  browsing2D,
  routeSelection,
  drive2D,
  drive3DPerspective,
  hudMode,
}

enum MapTileStyle {
  cyberDark,
  voyagerStreet,
  satelliteHybrid,
  terrainTopo,
}

class NavigationProvider extends ChangeNotifier {
  final TrafficSignalService _signalService = TrafficSignalService();
  final PermissionsService permissionsService;
  final AudioGuidanceService audioService = AudioGuidanceService();
  final TranslationService translationService = TranslationService();
  final LiveWebSocketService _wsService;
  StreamSubscription<LiveWsEvent>? _wsSub;
  DateTime? _lastWsTelemetryAt;
  final Random _random = Random();

  LiveWsConnectionState get wsConnectionState => _wsService.state;
  int? get wsLatencyMs => _wsService.latencyMs;
  int get wsMessageCount => _wsService.messageCount;
  String get wsEndpointUrl => _wsService.endpointUrl;

  Future<void> reconnectLiveWebSocket() => _wsService.reconnectNow();

  // Default to clean Google Maps-style Explore Mode (NOT Drive Mode on startup)
  MapDisplayMode _mapMode = MapDisplayMode.browsing2D;
  MapDisplayMode get mapMode => _mapMode;

  MapTileStyle _mapTileStyle = MapTileStyle.voyagerStreet;
  MapTileStyle get mapTileStyle => _mapTileStyle;

  bool get isLightMapStyle =>
      _mapTileStyle == MapTileStyle.voyagerStreet ||
      _mapTileStyle == MapTileStyle.terrainTopo;

  MapProviderEngine _mapProviderEngine = MapProviderEngine.googleMaps;
  MapProviderEngine get mapProviderEngine => _mapProviderEngine;

  bool _is3DTiltEnabled = true;
  bool get is3DTiltEnabled => _is3DTiltEnabled;

  bool _show3DBuildings = true;
  bool get show3DBuildings => _show3DBuildings;

  bool get is3DView =>
      _is3DTiltEnabled || _mapMode == MapDisplayMode.drive3DPerspective;

  bool get isInDriveMode =>
      _isSimulating ||
      _mapMode == MapDisplayMode.drive2D ||
      _mapMode == MapDisplayMode.drive3DPerspective ||
      _mapMode == MapDisplayMode.hudMode;

  bool get hasActiveRoute => _activeRoute != null;

  // Independent Google Maps Layer Toggles
  bool _showTrafficOverlay = true;
  bool get showTrafficOverlay => _showTrafficOverlay;

  bool _showSignalsOverlay = true;
  bool get showSignalsOverlay => _showSignalsOverlay;

  bool _showCamerasOverlay = true;
  bool get showCamerasOverlay => _showCamerasOverlay;

  bool _showSpeedLimitsOverlay = true;
  bool get showSpeedLimitsOverlay => _showSpeedLimitsOverlay;

  bool _showPoisOverlay = true;
  bool get showPoisOverlay => _showPoisOverlay;

  bool _showIncidentsOverlay = true;
  bool get showIncidentsOverlay => _showIncidentsOverlay;

  bool _showTransitOverlay = false;
  bool get showTransitOverlay => _showTransitOverlay || _travelMode == TravelMode.transit;

  bool _isLoadingTransitOverlay = false;
  bool get isLoadingTransitOverlay => _isLoadingTransitOverlay;

  bool _satelliteReliefIn3D = true;
  bool get satelliteReliefIn3D => _satelliteReliefIn3D;

  bool _showMapLayersSheet = false;
  bool get showMapLayersSheet => _showMapLayersSheet;

  bool _showDirectionsStepsSheet = false;
  bool get showDirectionsStepsSheet => _showDirectionsStepsSheet;

  bool _showHazardsBoard = false;
  bool get showHazardsBoard => _showHazardsBoard;

  int _hazardsTabIndex = 0;
  int get hazardsTabIndex => _hazardsTabIndex;

  bool _showIncidentPicker = false;
  bool get showIncidentPicker => _showIncidentPicker;

  // Routes & A-to-B Directions Planner (empty until user requests Directions)
  List<NavigationRoute> _availableRoutes = [];
  List<NavigationRoute> get availableRoutes => _availableRoutes;

  NavigationRoute? _activeRoute;
  NavigationRoute? get activeRoute => _activeRoute;

  List<LatLng> _cachedRoutePoints = [];
  List<LatLng> get routePoints => _cachedRoutePoints;

  int _dismissSuggestionsNonce = 0;
  int get dismissSuggestionsNonce => _dismissSuggestionsNonce;

  /// RFC-7946 GeoJSON FeatureCollection covering all active & alternate corridors.
  Map<String, dynamic> get routesGeoJsonFeatureCollection =>
      RoutingAndPlacesService.buildRoutesGeoJsonFeatureCollection(
        _availableRoutes,
        activeRouteId: _activeRoute?.id,
      );

  /// Encoded Polyline6 string for the primary active route corridor.
  String get encodedActiveRoutePolyline =>
      RoutingAndPlacesService.encodePolyline(_cachedRoutePoints, precision: 6);

  TravelMode _travelMode = TravelMode.drive;
  TravelMode get travelMode => _travelMode;

  bool _avoidTolls = false;
  bool get avoidTolls => _avoidTolls;

  // Transit (Metro & Trains) + Ride-Hailing Integration
  List<TransitRouteOption> _transitRoutes = const [];
  List<TransitRouteOption> get transitRoutes => _transitRoutes;

  TransitRouteOption? _selectedTransitRoute;
  TransitRouteOption? get selectedTransitRoute => _selectedTransitRoute;

  bool _isLoadingTransit = false;
  bool get isLoadingTransit => _isLoadingTransit;

  List<RideHailingOption> _rideOptions = const [];
  List<RideHailingOption> get rideOptions => _rideOptions;

  RideHailingOption? _activeBookedRide;
  RideHailingOption? get activeBookedRide => _activeBookedRide;

  PlaceSuggestion _originPlace = RoutingAndPlacesService.builtInGlobalPlaces[0];
  PlaceSuggestion get originPlace => _originPlace;

  PlaceSuggestion _destinationPlace = RoutingAndPlacesService.builtInGlobalPlaces[1];
  PlaceSuggestion get destinationPlace => _destinationPlace;

  final List<PlaceSuggestion> _pitStops = [];
  List<PlaceSuggestion> get pitStops => List.unmodifiable(_pitStops);

  bool _isRoutingBusy = false;
  bool get isRoutingBusy => _isRoutingBusy;

  bool _isDirectionsMode = false;
  bool get isDirectionsMode => _isDirectionsMode;

  // Live Place Search & Pinned Place
  List<PlaceSuggestion> _placeSuggestions =
      RoutingAndPlacesService.builtInGlobalPlaces.take(6).toList();
  List<PlaceSuggestion> get placeSuggestions => _placeSuggestions;

  bool _isSearchingPlaces = false;
  bool get isSearchingPlaces => _isSearchingPlaces;

  bool _isLoadingCategoryPois = false;
  bool get isLoadingCategoryPois => _isLoadingCategoryPois;

  bool _isEnrichingPoi = false;
  bool get isEnrichingPoi => _isEnrichingPoi;
  int _poiEnrichEpoch = 0;

  PlaceSuggestion? _searchedPlacePin;
  PlaceSuggestion? get searchedPlacePin => _searchedPlacePin;

  Timer? _searchDebounce;
  Timer? _viewportDebounce;
  Timer? _signalDebounce;
  Timer? _buildings3DDebounce;
  Timer? _categorySearchDebounce;
  Completer<void>? _pendingCategoryCompleter;
  DateTime? _lastCategoryTapAt;
  int _viewportRefreshEpoch = 0;
  int _signalRefreshEpoch = 0;
  int _buildings3DEpoch = 0;
  int _searchRequestEpoch = 0;
  int _categoryRequestEpoch = 0;
  final List<PlaceSuggestion> _recentSearches = [];
  List<PlaceSuggestion> get recentSearches => List.unmodifiable(_recentSearches);
  int _ignoreAutoCameraRevision = -1;
  LatLng? _lastOsmFetchCenter;
  double? _lastSignalFetchZoom;
  SpatialBounds? _lastSignalCoveredBounds;
  SpatialBounds? _last3DBuildingsBounds;
  SpatialBounds? _lastTransitBounds;
  LatLng? _lastCategorySearchCenter;
  LatLng? get lastCategorySearchCenter => _lastCategorySearchCenter;
  double? _lastCategorySearchZoom;
  SpatialBounds? _mapViewportBounds;
  SpatialBounds? get mapViewportBounds => _mapViewportBounds;
  Map<String, double> _poiRankScores = const {};
  double? poiRankScore(String id) => _poiRankScores[id];
  bool _showSearchThisAreaButton = false;
  bool get showSearchThisAreaButton => _showSearchThisAreaButton;

  // Real OSM Viewport Data (3D Buildings, Explore Signals, Road Polylines, POIs, Incidents)
  LatLng _mapCenter = const LatLng(28.6129, 77.2295);
  LatLng get mapCenter => _mapCenter;

  double _currentZoom = 15.2;
  double get currentZoom => _currentZoom;

  final Map<String, Building3DFootprint> _buildings3DById = {};
  List<Building3DFootprint> _buildings3D = [];
  List<Building3DFootprint> get buildings3D => _buildings3D;

  List<TransitNetworkLine> _viewportTransitLines = const [];
  List<TransitNetworkLine> get viewportTransitLines =>
      showTransitOverlay ? _viewportTransitLines : const [];

  List<PoiMarker> _viewportTransitStations = const [];
  List<PoiMarker> get viewportTransitStations =>
      showTransitOverlay ? _viewportTransitStations : const [];

  void _mergeTransitSnapshot(OsmViewportTransitSnapshot snapshot) {
    final mergedLines = <String, TransitNetworkLine>{
      for (final l in _viewportTransitLines) l.id: l,
    };
    for (final l in snapshot.lines) {
      mergedLines[l.id] = l;
    }
    final allLines = mergedLines.values.toList();
    // Keep mainline rail first if trimmed so Metro/LightRail tracks (added/prioritized) stay on top
    if (allLines.length > 480) {
      final metroFirst = [
        ...allLines.where((l) => l.type == TransitLineType.metro || l.type == TransitLineType.lightRail),
        ...allLines.where((l) => l.type != TransitLineType.metro && l.type != TransitLineType.lightRail),
      ];
      _viewportTransitLines = metroFirst.take(480).toList();
    } else {
      _viewportTransitLines = allLines;
    }

    final mergedStations = <String, PoiMarker>{
      for (final s in _viewportTransitStations) s.id: s,
    };
    for (final s in snapshot.stations) {
      mergedStations[s.id] = s;
    }
    final allStations = mergedStations.values.toList();
    allStations.sort((a, b) {
      final da = SimulationService.calculateDistanceMeters(_mapCenter, a.location);
      final db = SimulationService.calculateDistanceMeters(_mapCenter, b.location);
      return da.compareTo(db);
    });
    _viewportTransitStations = allStations.take(320).toList();
  }

  List<PoiMarker> _nearbyExplorePois = [];
  final List<RoadIncident> _exploreIncidents = [];
  List<SpeedCamera> _viewportCameras = [];
  List<SpeedLimitZone> _viewportSpeedLimits = [];
  List<List<LatLng>> _viewportSignalRoads = const [];
  final Map<String, TrafficSignalNode> _citySignalsById = {};
  List<TrafficSignalNode> _citySignals = const [];
  List<TrafficSignalNode> _routeSignals = const [];
  Set<String> _routeSignalIds = const {};
  List<TrafficRoadFlow> _viewportTrafficFlows = const [];
  List<List<LatLng>> _viewportSafetyPolylines = const [];

  List<List<LatLng>> get viewportSignalRoads =>
      _showSignalsOverlay ? _viewportSignalRoads : const [];

  List<TrafficRoadFlow> get viewportTrafficFlows =>
      _showTrafficOverlay ? _viewportTrafficFlows : const [];

  List<List<LatLng>> get viewportSafetyPolylines => _viewportSafetyPolylines;

  /// RFC-7946 GeoJSON snapshot of the active viewport or planned route + snapped signals & diversions.
  Map<String, dynamic> get activeGeoJsonFeatureCollection {
    final features = <Map<String, dynamic>>[
      if (_activeRoute != null && _cachedRoutePoints.length >= 2) ...[
        {
          'type': 'Feature',
          'properties': {
            'feature_type': 'active_route',
            'name': _activeRoute!.name,
          },
          'geometry': {
            'type': 'LineString',
            'coordinates':
                _cachedRoutePoints.map((p) => [p.longitude, p.latitude]).toList(),
          },
        },
        for (final leg in _activeRoute!.transitLegs)
          if (leg.points.length >= 2)
            {
              'type': 'Feature',
              'properties': {
                'feature_type': 'transit_leg',
                'mode': leg.modeLabel,
                'line': leg.lineName,
                'from': leg.fromStop,
                'to': leg.toStop,
              },
              'geometry': {
                'type': 'LineString',
                'coordinates':
                    leg.points.map((p) => [p.longitude, p.latitude]).toList(),
              },
            },
      ]
      else ...[
        for (final road in _viewportSignalRoads)
          if (road.length >= 2)
            {
              'type': 'Feature',
              'properties': {'feature_type': 'signal_corridor'},
              'geometry': {
                'type': 'LineString',
                'coordinates': road.map((p) => [p.longitude, p.latitude]).toList(),
              },
            },
        for (final flow in _viewportTrafficFlows)
          if (flow.points.length >= 2)
            {
              'type': 'Feature',
              'properties': {
                'feature_type': 'traffic_flow',
                'road': flow.roadName,
                'congestion': flow.congestion.name,
                'speed_kmh': flow.currentSpeedKmH,
              },
              'geometry': {
                'type': 'LineString',
                'coordinates': flow.points.map((p) => [p.longitude, p.latitude]).toList(),
              },
            },
      ],
      for (final sig in visibleSignals) ...sig.toGeoJsonPolydataFeatures(),
      for (final inc in visibleIncidents) inc.toGeoJsonFeature(),
      for (final poi in visiblePois)
        {
          'type': 'Feature',
          'properties': {
            'feature_type': 'poi',
            'id': poi.id,
            'name': poi.title,
            'category': poi.category.name,
            'rating': poi.rating,
            'review_count': poi.reviewCount,
            'is_open': poi.isOpenNow,
          },
          'geometry': poi.polygonPoints.length >= 3
              ? {
                  'type': 'Polygon',
                  'coordinates': [
                    poi.polygonPoints.map((p) => [p.longitude, p.latitude]).toList(),
                  ],
                }
              : {
                  'type': 'Point',
                  'coordinates': [poi.location.longitude, poi.location.latitude],
                },
        },
    ];
    return {
      'type': 'FeatureCollection',
      'features': features,
    };
  }

  List<RoadIncident> get visibleIncidents {
    if (!_showIncidentsOverlay) return const [];
    return _activeRoute?.incidents ?? _exploreIncidents;
  }

  List<SpeedCamera> get visibleSpeedCameras {
    if (!_showCamerasOverlay) return const [];
    if (_activeRoute == null) return _viewportCameras;
    final merged = <SpeedCamera>[..._activeRoute!.speedCameras];
    for (final cam in _viewportCameras) {
      if (!merged.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, cam.location) < 60,
      )) {
        merged.add(cam);
      }
    }
    return merged;
  }

  List<SpeedLimitZone> get visibleSpeedLimitZones {
    if (!_showSpeedLimitsOverlay) return const [];
    return _activeRoute != null ? _activeRoute!.speedLimitZones : _viewportSpeedLimits;
  }

  // AI Co-Pilot State
  AiRouteInsight? _aiInsight;
  AiRouteInsight? get aiInsight => _aiInsight;

  String? _aiReplyBanner;
  String? get aiReplyBanner => _aiReplyBanner;

  bool _isAiBusy = false;
  bool get isAiBusy => _isAiBusy;

  // Simulation State
  bool _isSimulating = false;
  bool get isSimulating => _isSimulating;

  double _simSpeedMultiplier = 1.0;
  double get simSpeedMultiplier => _simSpeedMultiplier;

  int _currentPointIndex = 0;
  int get currentPointIndex => _currentPointIndex;

  double get routeProgress {
    if (_cachedRoutePoints.length <= 1) return 0.0;
    return (_currentPointIndex / (_cachedRoutePoints.length - 1)).clamp(0.0, 1.0);
  }

  LatLng _vehiclePosition = const LatLng(28.6129, 77.2295);
  LatLng get vehiclePosition => _vehiclePosition;

  LatLng _cameraTarget = const LatLng(28.6129, 77.2295);
  LatLng get cameraTarget => _cameraTarget;

  double _vehicleHeading = 0.0;
  double get vehicleHeading => _vehicleHeading;

  int _vehicleSpeedKmH = 0;
  int get vehicleSpeedKmH => _vehicleSpeedKmH;

  Timer? _simTimer;

  bool _isSignalWithinBounds(TrafficSignalNode signal, SpatialBounds bounds) {
    final lat = signal.location.latitude;
    final lng = signal.location.longitude;
    return lat >= bounds.swLat &&
        lat <= bounds.neLat &&
        lng >= bounds.swLng &&
        lng <= bounds.neLng;
  }

  // Live Signals strictly filtered to the currently visible map viewport bounds
  List<TrafficSignalNode> get activeSignals {
    final all = _signalService.activeSignals;
    final bounds = _mapViewportBounds;
    if (bounds == null) return all;
    return all.where((s) => _isSignalWithinBounds(s, bounds)).toList();
  }

  List<TrafficSignalNode> get visibleSignals =>
      _showSignalsOverlay ? activeSignals : const [];

  List<TrafficSignalNode> get routeSignals {
    if (_activeRoute == null) return const [];
    return _signalService.activeSignals
        .where((s) => _routeSignalIds.contains(s.id))
        .toList();
  }

  bool isRouteSignal(String signalId) =>
      _activeRoute != null && _routeSignalIds.contains(signalId);

  int _signalDataVersion = 0;
  int _cachedGeoJsonVersion = -1;
  Map<String, dynamic>? _cachedSignalsGeoJson;
  int _cachedPolydataVersion = -1;
  ({
    List<TrafficSignalNode> signals,
    List<List<LatLng>> roadPolylines,
    List<List<LatLng>> junctionPolygons,
  })? _cachedSignalPolydata;

  void _invalidateSignalCache() {
    _signalDataVersion++;
  }

  /// RFC-7946 GeoJSON FeatureCollection for traffic signals + road polydata + junction stop-zones.
  Map<String, dynamic> get signalsGeoJsonFeatureCollection {
    if (_cachedSignalsGeoJson != null && _cachedGeoJsonVersion == _signalDataVersion) {
      return _cachedSignalsGeoJson!;
    }
    final built = OsmOverpassService.buildSignalsGeoJsonFeatureCollection(
      signals: visibleSignals,
      roadPolylines: viewportSignalRoads,
    );
    _cachedSignalsGeoJson = built;
    _cachedGeoJsonVersion = _signalDataVersion;
    return built;
  }

  /// Parsed GeoJSON & Polydata signal bundle for map rendering (memoized per revision).
  ({
    List<TrafficSignalNode> signals,
    List<List<LatLng>> roadPolylines,
    List<List<LatLng>> junctionPolygons,
  }) get signalGeoJsonPolydata {
    if (_cachedSignalPolydata != null && _cachedPolydataVersion == _signalDataVersion) {
      return _cachedSignalPolydata!;
    }
    final parsed = TrafficSignalNode.parseFromGeoJsonFeatureCollection(
      signalsGeoJsonFeatureCollection,
    );
    _cachedSignalPolydata = parsed;
    _cachedPolydataVersion = _signalDataVersion;
    return parsed;
  }

  /// Loads traffic signals and road polydata directly from an RFC-7946 GeoJSON FeatureCollection.
  void loadSignalsFromGeoJson(Map<String, dynamic> geoJson) {
    final parsed = TrafficSignalNode.parseFromGeoJsonFeatureCollection(geoJson);
    if (parsed.roadPolylines.isNotEmpty) {
      _viewportSignalRoads = parsed.roadPolylines;
    }
    _citySignalsById
      ..clear()
      ..addEntries(parsed.signals.map((s) => MapEntry(s.id, s)));
    _citySignals = _citySignalsById.values.toList();
    _syncCombinedSignalsToService();
    _updateSignalAndTelemetry();
    _invalidateSignalCache();
    notifyListeners();
  }

  void _mergeCitySignalsSnapshot(OsmViewportSignalsSnapshot snapshot) {
    if (snapshot.signals.isNotEmpty) {
      for (final sig in snapshot.signals) {
        _citySignalsById[sig.id] = sig;
      }
      // Keep the nearest 1500 signals to the active map center for instant scroll cache hits
      if (_citySignalsById.length > 1500) {
        final sorted = _citySignalsById.values.toList()
          ..sort((a, b) {
            final da = SimulationService.calculateDistanceMeters(_mapCenter, a.location);
            final db = SimulationService.calculateDistanceMeters(_mapCenter, b.location);
            return da.compareTo(db);
          });
        _citySignalsById
          ..clear()
          ..addEntries(sorted.take(1500).map((s) => MapEntry(s.id, s)));
      }
      _citySignals = _citySignalsById.values.toList();
    }
    if (snapshot.roadPolylines.isNotEmpty) {
      _viewportSignalRoads = snapshot.roadPolylines;
    }
    _syncCombinedSignalsToService();
    _updateSignalAndTelemetry();
    _invalidateSignalCache();
  }

  void _syncCombinedSignalsToService() {
    final combined = <TrafficSignalNode>[..._routeSignals];
    for (final citySig in _citySignals) {
      final duplicate = combined.any(
        (r) =>
            r.id == citySig.id ||
            SimulationService.calculateDistanceMeters(r.location, citySig.location) < 25.0,
      );
      if (!duplicate) {
        combined.add(citySig);
      }
    }
    _signalService.mergeSignalsPreservingLiveState(combined, () {
      _updateSignalAndTelemetry();
      _invalidateSignalCache();
      notifyListeners();
    });
    _invalidateSignalCache();
  }

  List<TrafficSignalNode> _upcomingSignals = [];
  List<TrafficSignalNode> get upcomingSignals => _upcomingSignals;

  TrafficSignalNode? get nextTrafficSignal =>
      _upcomingSignals.isNotEmpty ? _upcomingSignals.first : null;

  int _distanceToNextSignalMeters = 0;
  int get distanceToNextSignalMeters => _distanceToNextSignalMeters;

  GreenWaveAdvisory _greenWaveAdvisory = const GreenWaveAdvisory(
    minSpeedKmH: 40,
    maxSpeedKmH: 48,
    recommendedSpeedKmH: 45,
    waitCycles: 0,
    adviceText: "Pass on current green",
  );
  GreenWaveAdvisory get greenWaveAdvisory => _greenWaveAdvisory;
  int get greenWaveRecommendedSpeedKmH => _greenWaveAdvisory.recommendedSpeedKmH;

  // Active Maneuver, Lane Guidance & 3D Junction Enlargement
  NavigationStep? _currentStep;
  NavigationStep? get currentStep => _currentStep;

  int _distanceToNextManeuverMeters = 0;
  int get distanceToNextManeuverMeters => _distanceToNextManeuverMeters;

  JunctionLaneGuidance? _activeLaneGuidance;
  JunctionLaneGuidance? get activeLaneGuidance => _activeLaneGuidance;

  JunctionLaneGuidance? _activeJunctionPreview;
  JunctionLaneGuidance? get activeJunctionPreview => _activeJunctionPreview;

  // Speed Camera & Section Speed Zone
  SpeedCamera? _activeSpeedCameraAlert;
  SpeedCamera? get activeSpeedCameraAlert => _activeSpeedCameraAlert;

  int _distanceToCameraMeters = 0;
  int get distanceToCameraMeters => _distanceToCameraMeters;

  SpeedCamera? _activeSectionSpeedCamera;
  SpeedCamera? get activeSectionSpeedCamera => _activeSectionSpeedCamera;

  int _sectionRemainingMeters = 0;
  int get sectionRemainingMeters => _sectionRemainingMeters;

  int _sectionAverageSpeedKmH = 0;
  int get sectionAverageSpeedKmH => _sectionAverageSpeedKmH;

  // Live Road Incidents & Diversions
  RoadIncident? _activeIncidentAlert;
  RoadIncident? get activeIncidentAlert => _activeIncidentAlert;

  // Live Auto-Refresh State (keeps cameras, speed limits, diversions & signals updated)
  Timer? _liveSyncTimer;
  DateTime? _lastLiveSyncAt;
  DateTime? get lastLiveSyncAt => _lastLiveSyncAt;
  bool _isLiveSyncing = false;
  bool get isLiveSyncing => _isLiveSyncing;
  bool _autoRefreshEnabled = true;
  bool get autoRefreshEnabled => _autoRefreshEnabled;

  String get liveSyncStatusText {
    if (_isLiveSyncing) return "Syncing live data...";
    if (_lastLiveSyncAt == null) return "Live Sync Ready";
    final secs = DateTime.now().difference(_lastLiveSyncAt!).inSeconds;
    if (secs < 8) return "LIVE · Updated just now";
    if (secs < 60) return "LIVE · ${secs}s ago";
    final mins = (secs / 60).floor();
    return "LIVE · ${mins}m ago";
  }

  int get currentRoadSpeedLimitKmH {
    if (_activeSpeedCameraAlert != null) {
      return _activeSpeedCameraAlert!.speedLimitKmH;
    }
    final zones = visibleSpeedLimitZones;
    if (zones.isEmpty) {
      return _activeRoute?.defaultSpeedLimitKmH ?? 50;
    }
    if (_activeRoute != null) {
      final progress = routeProgress;
      SpeedLimitZone? matched;
      for (final z in zones) {
        if (z.routeProgress <= progress + 0.015) {
          matched = z;
        }
      }
      if (matched != null) return matched.speedLimitKmH;
      return zones.first.speedLimitKmH;
    }
    final ref = _hasLiveGpsFix ? _vehiclePosition : _mapCenter;
    SpeedLimitZone? nearest;
    double bestDist = double.infinity;
    for (final z in zones) {
      final d = SimulationService.calculateDistanceMeters(ref, z.location);
      if (d < bestDist && d < 900) {
        bestDist = d;
        nearest = z;
      }
    }
    return nearest?.speedLimitKmH ?? 50;
  }

  String get currentSpeedLimitRoadName {
    final zones = visibleSpeedLimitZones;
    if (zones.isEmpty) return _currentStep?.roadName ?? "Current Road";
    if (_activeRoute != null) {
      final progress = routeProgress;
      SpeedLimitZone? matched;
      for (final z in zones) {
        if (z.routeProgress <= progress + 0.015) matched = z;
      }
      return (matched ?? zones.first).roadName;
    }
    return zones.first.roadName;
  }

  bool get isOverSpeedLimit =>
      _vehicleSpeedKmH > currentRoadSpeedLimitKmH && _vehicleSpeedKmH > 0;

  ({SpeedLimitZone zone, int distanceMeters})? get upcomingSpeedLimitChange {
    final route = _activeRoute;
    if (route == null || route.speedLimitZones.isEmpty) return null;
    final currentLimit = currentRoadSpeedLimitKmH;
    final progress = routeProgress;
    for (final z in route.speedLimitZones) {
      if (z.routeProgress <= progress + 0.005) continue;
      if (z.speedLimitKmH != currentLimit) {
        final d = SimulationService.calculateDistanceMeters(_vehiclePosition, z.location).round();
        if (d <= 1500) {
          return (zone: z, distanceMeters: d);
        }
      }
    }
    return null;
  }

  List<({SpeedCamera camera, int distanceMeters})> get upcomingSpeedCameras {
    final route = _activeRoute;
    final list = <({SpeedCamera camera, int distanceMeters})>[];
    if (route != null) {
      final progress = routeProgress;
      for (final cam in route.speedCameras) {
        if (cam.routeProgress >= progress - 0.015) {
          final d =
              SimulationService.calculateDistanceMeters(_vehiclePosition, cam.location).round();
          list.add((camera: cam, distanceMeters: d));
        }
      }
    } else {
      final ref = _hasLiveGpsFix ? _vehiclePosition : _mapCenter;
      for (final cam in _viewportCameras) {
        final d = SimulationService.calculateDistanceMeters(ref, cam.location).round();
        list.add((camera: cam, distanceMeters: d));
      }
    }
    list.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return list;
  }

  List<({SpeedCamera camera, int distanceMeters})> get upcomingHiddenCameras =>
      upcomingSpeedCameras.where((c) => c.camera.isConcealed).toList();

  List<({RoadIncident incident, int distanceMeters})> get upcomingDiversions {
    final list = <({RoadIncident incident, int distanceMeters})>[];
    if (_activeRoute != null) {
      final progress = routeProgress;
      for (final inc in _activeRoute!.incidents) {
        if (inc.routeProgress >= progress - 0.015) {
          final d =
              SimulationService.calculateDistanceMeters(_vehiclePosition, inc.location).round();
          list.add((incident: inc, distanceMeters: d));
        }
      }
    } else {
      final ref = _hasLiveGpsFix ? _vehiclePosition : _mapCenter;
      for (final inc in _exploreIncidents) {
        final d = SimulationService.calculateDistanceMeters(ref, inc.location).round();
        list.add((incident: inc, distanceMeters: d));
      }
    }
    list.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return list;
  }

  ({RoadIncident incident, int distanceMeters})? get activeDiversionAlert {
    for (final item in upcomingDiversions) {
      if (item.incident.type.isDiversionOrClosure && item.distanceMeters <= 950) {
        return item;
      }
    }
    return null;
  }

  // Search, POIs, Saved Bookmarks & Panels
  String _searchQuery = "";
  String get searchQuery => _searchQuery;

  PoiCategory? _selectedPoiCategory;
  PoiCategory? get selectedPoiCategory => _selectedPoiCategory;

  PoiMarker? _selectedPoi;
  PoiMarker? get selectedPoi => _selectedPoi;

  final Set<String> _savedPlaceIds = {};
  bool isPoiSaved(String id) => _savedPlaceIds.contains(id);

  bool _isSearchPanelExpanded = true;
  bool get isSearchPanelExpanded => _isSearchPanelExpanded;

  bool _showAllSignalsBoard = false;
  bool get showAllSignalsBoard => _showAllSignalsBoard;

  bool _isHudFlipped = false;
  bool get isHudFlipped => _isHudFlipped;

  bool _isDisposed = false;

  // Live GPS Drive Tracking & Real-Time Traffic/Toll Telemetry
  bool _isLiveGpsTracking = false;
  bool get isLiveGpsTracking => _isLiveGpsTracking;

  LatLng? _liveGpsPosition;
  LatLng? get liveGpsPosition => _liveGpsPosition;
  DateTime? _lastGpsFixTime;
  Timer? _speedZeroDecayTimer;

  final Set<String> _spokenManeuverKeys = {};
  final Set<String> _spokenSignalIds = {};
  final Set<String> _spokenTollIds = {};
  final Set<String> _spokenIncidentIds = {};
  final Set<String> _spokenCameraIds = {};
  final Set<String> _spokenSpeedLimitZoneIds = {};
  final Set<String> _spokenDiversionIds = {};

  StreamSubscription<Position>? _gpsStreamSub;
  LatLng? _lastCorridorRefreshPos;

  CongestionLevel _currentTrafficLevel = CongestionLevel.freeFlow;
  CongestionLevel get currentTrafficLevel => _currentTrafficLevel;

  CongestionLevel _aheadTrafficLevel = CongestionLevel.freeFlow;
  CongestionLevel get aheadTrafficLevel => _aheadTrafficLevel;

  String get trafficStatusText {
    switch (_aheadTrafficLevel) {
      case CongestionLevel.freeFlow:
        return "Free Flow · Clear Ahead";
      case CongestionLevel.moderate:
        return "Moderate Traffic Ahead";
      case CongestionLevel.heavy:
        return "Heavy Congestion Ahead";
      case CongestionLevel.gridlock:
        return "Gridlock Ahead · Reroute/Express";
    }
  }

  List<TollPlaza> get allTollPlazas => _activeRoute?.tollPlazas ?? const [];

  List<({TollPlaza plaza, int distanceMeters})> get upcomingTollPlazas {
    final route = _activeRoute;
    if (route == null) return const [];
    final progress = routeProgress;
    final list = <({TollPlaza plaza, int distanceMeters})>[];
    for (final toll in route.tollPlazas) {
      if (toll.routeProgress >= progress - 0.005) {
        final d = SimulationService.calculateDistanceMeters(_vehiclePosition, toll.location).round();
        list.add((plaza: toll, distanceMeters: d));
      }
    }
    list.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return list;
  }

  ({TollPlaza plaza, int distanceMeters})? get nextTollPlaza {
    final list = upcomingTollPlazas;
    return list.isNotEmpty ? list.first : null;
  }

  // App Permissions & Live GPS State
  bool _showPermissionsDialog = false;
  bool get showPermissionsDialog => _showPermissionsDialog;

  bool _isRequestingPermissions = false;
  bool get isRequestingPermissions => _isRequestingPermissions;

  bool _hasLiveGpsFix = false;
  bool get hasLiveGpsFix => _hasLiveGpsFix;

  Map<AppPermissionType, AppPermissionStatus> get permissionStatuses =>
      permissionsService.statuses;

  bool get hasAllRequiredPermissions => permissionsService.allPermissionsGranted;

  int get grantedPermissionsCount =>
      permissionsService.statuses.values.where((s) => s.isGranted).length;

  int get totalPermissionsCount => AppPermissionType.values.length;

  // Map center/zoom trigger
  int _cameraMoveRevision = 0;
  int get cameraMoveRevision => _cameraMoveRevision;
  double _requestedZoom = 15.2;
  double get requestedZoom => _requestedZoom;

  NavigationProvider({
    PermissionsService? permissionsService,
    LiveWebSocketService? webSocketService,
  })  : permissionsService = permissionsService ?? PermissionsService(),
        _wsService = webSocketService ?? LiveWebSocketService() {
    translationService.setListener(() => notifyListeners());
    _wsSub = _wsService.events.listen(_handleLiveWsEvent);
    audioService.attach(
      translationService: translationService,
      onAnnouncement: () => notifyListeners(),
      enableTts: !this.permissionsService.isTestEnvironment,
    );
    _initExploreData();
  }

  String tr(String englishText) => translationService.tr(englishText);

  Future<void> setLanguage(String langCode) async {
    await translationService.setLanguage(langCode);
    await audioService.syncLanguage(langCode);
    if (langCode != 'en' && _activeRoute != null) {
      final dynamicStrings = <String>[
        _activeRoute!.name,
        _activeRoute!.tagline,
        _activeRoute!.routeBadge,
        ..._activeRoute!.trafficSignals.map((s) => s.junctionName),
        ..._activeRoute!.steps.map((s) => s.instruction),
        ..._activeRoute!.speedCameras.map((c) => c.title),
      ];
      await translationService.preTranslateBatch(dynamicStrings, langCode);
    }
  }

  void _initExploreData() {
    _mapMode = MapDisplayMode.browsing2D;
    _activeRoute = null;
    _availableRoutes = [];
    _cachedRoutePoints = [];
    _cameraTarget = _mapCenter;
    _refreshViewportOsmData(_mapCenter, _currentZoom);
    if (!permissionsService.isTestEnvironment) {
      _bootstrapPermissionsAndLocation();
      _startContinuousLiveSync();
      unawaited(_wsService.connect());
    }
  }

  void _startContinuousLiveSync() {
    _liveSyncTimer?.cancel();
    _liveSyncTimer = Timer.periodic(const Duration(seconds: 45), (_) {
      if (_isDisposed || !_autoRefreshEnabled || permissionsService.isTestEnvironment) return;
      unawaited(refreshAllLiveSafetyData(forceRefresh: true));
    });
  }

  void toggleAutoRefresh() {
    _autoRefreshEnabled = !_autoRefreshEnabled;
    if (_autoRefreshEnabled && !permissionsService.isTestEnvironment) {
      _startContinuousLiveSync();
      unawaited(refreshAllLiveSafetyData(forceRefresh: true));
    } else {
      _liveSyncTimer?.cancel();
    }
    notifyListeners();
  }

  Future<void> refreshAllLiveSafetyData({bool forceRefresh = true}) async {
    if (_isDisposed || _isLiveSyncing) return;
    _isLiveSyncing = true;
    notifyListeners();

    try {
      final anchor = _activeRoute != null
          ? _vehiclePosition
          : (_hasLiveGpsFix && _liveGpsPosition != null ? _liveGpsPosition! : _mapCenter);

      await Future.wait([
        _refreshViewportOsmData(anchor, _currentZoom, forceRefresh: forceRefresh),
        if (_activeRoute != null) _refreshAheadCorridorIfNeeded(anchor),
      ]);

      final cutoff = DateTime.now().subtract(const Duration(minutes: 45));
      _exploreIncidents.removeWhere((inc) => !inc.isOfficialOsm && inc.reportedAt.isBefore(cutoff));
      if (_activeRoute != null) {
        final freshIncidents = _activeRoute!.incidents
            .where((inc) => inc.isOfficialOsm || inc.reportedAt.isAfter(cutoff))
            .toList();
        if (freshIncidents.length != _activeRoute!.incidents.length) {
          _activeRoute = _activeRoute!.copyWith(
            incidents: freshIncidents,
            liveDataUpdatedAt: DateTime.now(),
          );
          _updateSignalAndTelemetry();
        }
      }
      _lastLiveSyncAt = DateTime.now();
    } finally {
      _isLiveSyncing = false;
      notifyListeners();
    }
  }

  @visibleForTesting
  Future<void> bootstrapPermissionsForTesting() =>
      _bootstrapPermissionsAndLocation();

  Future<void> _bootstrapPermissionsAndLocation() async {
    await permissionsService.checkAllPermissions();
    if (_isDisposed) return;

    if (permissionsService.hasLocationPermission) {
      await locateUserPosition(moveCamera: true);
      await startLiveGpsTracking();
    }

    if (!permissionsService.hasPromptedOnce &&
        !permissionsService.allPermissionsGranted &&
        !_isDisposed) {
      _showPermissionsDialog = true;
      notifyListeners();
      await permissionsService.markPromptedOnce();
    } else {
      notifyListeners();
    }
  }

  void openPermissionsDialog() {
    _showPermissionsDialog = true;
    notifyListeners();
  }

  void dismissPermissionsDialog() {
    _showPermissionsDialog = false;
    unawaited(permissionsService.markPromptedOnce());
    notifyListeners();
  }

  Future<void> requestSinglePermission(AppPermissionType type) async {
    _isRequestingPermissions = true;
    notifyListeners();
    try {
      final status = await permissionsService.requestPermission(type);
      if (type == AppPermissionType.location && status.isGranted) {
        await locateUserPosition(moveCamera: true);
        await startLiveGpsTracking();
      }
      if (permissionsService.allPermissionsGranted) {
        _showPermissionsDialog = false;
      }
    } finally {
      _isRequestingPermissions = false;
      notifyListeners();
    }
  }

  Future<void> requestAllAppPermissions() async {
    _isRequestingPermissions = true;
    notifyListeners();
    try {
      await permissionsService.requestAllPermissions();
      if (permissionsService.hasLocationPermission) {
        await locateUserPosition(moveCamera: true);
        await startLiveGpsTracking();
      }
      if (permissionsService.allPermissionsGranted) {
        _showPermissionsDialog = false;
        audioService.announce(
          "All navigation permissions granted. Live GPS and voice guidance active.",
          severity: VoiceAlertSeverity.greenWave,
        );
      }
    } finally {
      _isRequestingPermissions = false;
      notifyListeners();
    }
  }

  Future<bool> locateUserPosition({bool moveCamera = true}) async {
    final pos = await permissionsService.fetchCurrentGpsPosition();
    if (_isDisposed || pos == null) return false;

    _hasLiveGpsFix = true;
    _liveGpsPosition = pos;
    if (!_isSimulating) {
      _vehiclePosition = pos;
    }
    _originPlace = PlaceSuggestion(
      id: "LIVE_GPS",
      title: "My Live Location",
      subtitle: "${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}",
      location: pos,
      categoryLabel: "GPS",
    );

    if (_activeRoute == null) {
      _mapCenter = pos;
    } else if (!_isSimulating && _cachedRoutePoints.isNotEmpty) {
      _currentPointIndex = _findNearestRouteIndex(pos);
      _updateSignalAndTelemetry();
    }
    if (moveCamera) {
      _cameraTarget = pos;
      _requestedZoom = 15.8;
      _cameraMoveRevision++;
    }
    _refreshViewportOsmData(pos, _requestedZoom);
    notifyListeners();
    return true;
  }

  Future<void> startLiveGpsTracking() async {
    if (permissionsService.isTestEnvironment) return;
    if (!permissionsService.hasLocationPermission) {
      await requestSinglePermission(AppPermissionType.location);
    }
    if (!permissionsService.hasLocationPermission || _isDisposed) return;

    await _gpsStreamSub?.cancel();
    _isLiveGpsTracking = true;
    _gpsStreamSub = permissionsService.watchPositionStream().listen(
      _onLiveGpsPosition,
      onError: (_) {},
    );
    notifyListeners();
  }

  Future<void> stopLiveGpsTracking() async {
    _isLiveGpsTracking = false;
    _speedZeroDecayTimer?.cancel();
    await _gpsStreamSub?.cancel();
    _gpsStreamSub = null;
    if (!_isSimulating) {
      _vehicleSpeedKmH = 0;
    }
    notifyListeners();
  }

  void _onLiveGpsPosition(Position pos) {
    applyLiveGpsPosition(
      latitude: pos.latitude,
      longitude: pos.longitude,
      speedMetersPerSecond: pos.speed,
      headingDegrees: pos.heading,
      timestamp: pos.timestamp,
    );
  }

  @visibleForTesting
  void applyLiveGpsPosition({
    required double latitude,
    required double longitude,
    double? speedMetersPerSecond,
    double? headingDegrees,
    DateTime? timestamp,
  }) {
    if (_isDisposed) return;
    final newPos = LatLng(latitude, longitude);
    final now = timestamp ?? DateTime.now();
    final prevPos = _liveGpsPosition ?? _vehiclePosition;
    final movedMeters = SimulationService.calculateDistanceMeters(prevPos, newPos);

    _hasLiveGpsFix = true;
    _liveGpsPosition = newPos;

    if (!_isSimulating) {
      double computedKmh = 0.0;
      if (speedMetersPerSecond != null &&
          speedMetersPerSecond.isFinite &&
          speedMetersPerSecond > 0.30) {
        computedKmh = speedMetersPerSecond * 3.6;
      } else if (_lastGpsFixTime != null) {
        final dtSec = now.difference(_lastGpsFixTime!).inMilliseconds / 1000.0;
        if (dtSec >= 0.4 && dtSec <= 30.0 && movedMeters >= 1.5) {
          computedKmh = (movedMeters / dtSec) * 3.6;
        }
      }
      _vehicleSpeedKmH = computedKmh.round().clamp(0, 180);

      _speedZeroDecayTimer?.cancel();
      _speedZeroDecayTimer = Timer(const Duration(seconds: 5), () {
        if (!_isDisposed && !_isSimulating && _vehicleSpeedKmH != 0) {
          _vehicleSpeedKmH = 0;
          notifyListeners();
        }
      });

      _vehiclePosition = newPos;
      _originPlace = PlaceSuggestion(
        id: "LIVE_GPS",
        title: "My Live Location",
        subtitle: "${newPos.latitude.toStringAsFixed(4)}, ${newPos.longitude.toStringAsFixed(4)}",
        location: newPos,
        categoryLabel: "GPS",
      );

      if (headingDegrees != null &&
          headingDegrees.isFinite &&
          headingDegrees >= 0 &&
          ((speedMetersPerSecond ?? 0) > 0.6 || computedKmh > 3.0)) {
        _vehicleHeading = _lerpAngle(_vehicleHeading, headingDegrees, 0.55);
      } else if (movedMeters > 2.0) {
        _vehicleHeading = SimulationService.calculateBearing(prevPos, newPos);
      }

      if (_activeRoute != null && _cachedRoutePoints.isNotEmpty) {
        _currentPointIndex = _findNearestRouteIndex(newPos);
        _updateSignalAndTelemetry();
      } else if (_activeRoute == null) {
        _mapCenter = newPos;
      }

      if (isInDriveMode) {
        _cameraTarget = newPos;
        _cameraMoveRevision++;
      }

      if (!permissionsService.isTestEnvironment &&
          (_lastCorridorRefreshPos == null ||
              SimulationService.calculateDistanceMeters(_lastCorridorRefreshPos!, newPos) > 150)) {
        _lastCorridorRefreshPos = newPos;
        _refreshViewportOsmData(newPos, _currentZoom);
        _refreshAheadCorridorIfNeeded(newPos);
      }
    }

    _lastGpsFixTime = now;
    notifyListeners();
  }

  int _findNearestRouteIndex(LatLng pos) {
    if (_cachedRoutePoints.isEmpty) return 0;
    double bestDist = double.infinity;
    int bestIdx = _currentPointIndex.clamp(0, _cachedRoutePoints.length - 1);
    for (int i = 0; i < _cachedRoutePoints.length; i++) {
      final d = SimulationService.calculateDistanceMeters(_cachedRoutePoints[i], pos);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  Future<void> _refreshAheadCorridorIfNeeded(LatLng userPos) async {
    if (_isDisposed || _activeRoute == null) return;
    final enriched = await OsmOverpassService.fetchAheadCorridorFeatures(
      userPosition: userPos,
      routePoints: _cachedRoutePoints,
      steps: _activeRoute!.steps,
    );
    if (_isDisposed || _activeRoute == null) return;

    final mergedSignals = <TrafficSignalNode>[..._activeRoute!.trafficSignals];
    for (final sig in enriched.routeSignals) {
      if (!mergedSignals.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, sig.location) < 65,
      )) {
        mergedSignals.add(sig);
      }
    }
    mergedSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final mergedCameras = <SpeedCamera>[..._activeRoute!.speedCameras];
    for (final cam in enriched.cameras) {
      if (!mergedCameras.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, cam.location) < 55,
      )) {
        mergedCameras.add(cam);
      }
    }
    mergedCameras.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final mergedSpeedLimits = <SpeedLimitZone>[..._activeRoute!.speedLimitZones];
    for (final z in enriched.speedLimitZones) {
      if (!mergedSpeedLimits.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, z.location) < 120,
      )) {
        mergedSpeedLimits.add(z);
      }
    }
    mergedSpeedLimits.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final mergedIncidents = <RoadIncident>[..._activeRoute!.incidents];
    for (final div in enriched.diversions) {
      final existingIdx = mergedIncidents.indexWhere(
        (e) =>
            e.id == div.id ||
            SimulationService.calculateDistanceMeters(e.location, div.location) < 120,
      );
      if (existingIdx == -1) {
        mergedIncidents.add(div);
      } else {
        mergedIncidents[existingIdx] = div;
      }
    }
    mergedIncidents.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final mergedTolls = <TollPlaza>[..._activeRoute!.tollPlazas];
    for (final toll in enriched.tollPlazas) {
      if (!mergedTolls.any(
        (e) => SimulationService.calculateDistanceMeters(e.location, toll.location) < 300,
      )) {
        mergedTolls.add(toll);
      }
    }
    mergedTolls.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    final changed = mergedSignals.length != _activeRoute!.trafficSignals.length ||
        mergedCameras.length != _activeRoute!.speedCameras.length ||
        mergedSpeedLimits.length != _activeRoute!.speedLimitZones.length ||
        mergedIncidents.length != _activeRoute!.incidents.length ||
        mergedTolls.length != _activeRoute!.tollPlazas.length;

    _lastLiveSyncAt = enriched.fetchedAt;
    if (changed) {
      _activeRoute = _activeRoute!.copyWith(
        trafficSignals: mergedSignals,
        speedCameras: mergedCameras,
        speedLimitZones: mergedSpeedLimits,
        incidents: mergedIncidents,
        tollPlazas: mergedTolls,
        liveDataUpdatedAt: enriched.fetchedAt,
      );
      _routeSignals = mergedSignals;
      _routeSignalIds = mergedSignals.map((s) => s.id).toSet();
      _syncCombinedSignalsToService();
      _updateSignalAndTelemetry();
      _invalidateSignalCache();
      notifyListeners();
    }
  }

  @visibleForTesting
  Future<void> refreshViewportForTesting(
    LatLng center,
    double zoom, {
    bool forceRefresh = false,
  }) =>
      _refreshViewportOsmData(center, zoom, forceRefresh: forceRefresh);

  @visibleForTesting
  void seedViewportFeaturesForTesting({
    List<Building3DFootprint>? buildings3D,
    List<TrafficSignalNode>? signals,
    List<List<LatLng>>? signalRoads,
    List<TrafficRoadFlow>? trafficFlows,
    List<SpeedCamera>? cameras,
    List<SpeedLimitZone>? speedLimits,
    List<RoadIncident>? diversions,
  }) {
    if (buildings3D != null) {
      _buildings3DById
        ..clear()
        ..addEntries(buildings3D.map((b) => MapEntry(b.id, b)));
      _buildings3D = _buildings3DById.values.toList();
    }
    if (signalRoads != null) _viewportSignalRoads = signalRoads;
    if (signals != null) {
      _citySignalsById
        ..clear()
        ..addEntries(signals.map((s) => MapEntry(s.id, s)));
      _citySignals = _citySignalsById.values.toList();
      _syncCombinedSignalsToService();
      _updateSignalAndTelemetry();
    }
    if (trafficFlows != null) _viewportTrafficFlows = trafficFlows;
    if (cameras != null) _viewportCameras = cameras;
    if (speedLimits != null) _viewportSpeedLimits = speedLimits;
    if (diversions != null) {
      _exploreIncidents
        ..clear()
        ..addAll(diversions);
    }
    notifyListeners();
  }

  SpatialBounds _computePaddedSignalBounds(
    LatLng center,
    double zoom,
    SpatialBounds? viewport,
  ) {
    final effectiveRadius = OsmOverpassService.signalFetchRadiusForZoom(zoom);
    if (viewport == null) {
      return (
        swLat: center.latitude - effectiveRadius,
        swLng: center.longitude - effectiveRadius,
        neLat: center.latitude + effectiveRadius,
        neLng: center.longitude + effectiveRadius,
      );
    }
    final rawLatSpan = (viewport.neLat - viewport.swLat).abs();
    final rawLonSpan = (viewport.neLng - viewport.swLng).abs();
    final halfLat = min(0.30, max(effectiveRadius, rawLatSpan * 0.80));
    final halfLon = min(0.34, max(effectiveRadius, rawLonSpan * 0.80));
    return (
      swLat: center.latitude - halfLat,
      swLng: center.longitude - halfLon,
      neLat: center.latitude + halfLat,
      neLng: center.longitude + halfLon,
    );
  }

  bool _isViewportCoveredBySignalPrefetch(SpatialBounds bounds) {
    final covered = _lastSignalCoveredBounds;
    if (covered == null) return false;
    return bounds.swLat >= covered.swLat &&
        bounds.neLat <= covered.neLat &&
        bounds.swLng >= covered.swLng &&
        bounds.neLng <= covered.neLng;
  }

  Future<void> _refreshSignalsForViewport(
    LatLng center,
    double zoom, {
    bool forceRefresh = false,
  }) async {
    if (_isDisposed || !_showSignalsOverlay) return;

    final int sigEpoch = ++_signalRefreshEpoch;
    final viewBounds = _mapViewportBounds;
    final coveredEnvelope = _computePaddedSignalBounds(center, zoom, viewBounds);
    _lastSignalFetchZoom = zoom;

    final snapshot = await OsmOverpassService.fetchViewportSignalsWithRoads(
      center,
      zoom: zoom,
      bounds: viewBounds,
      forceRefresh: forceRefresh,
      isCancelled: () => _isDisposed || sigEpoch != _signalRefreshEpoch,
    );
    if (_isDisposed ||
        sigEpoch != _signalRefreshEpoch ||
        !snapshot.fetchSucceeded) {
      return;
    }

    _lastSignalCoveredBounds = coveredEnvelope;
    final beforeVisibleIds = activeSignals.map((s) => s.id).toSet();
    final beforeNextId = nextTrafficSignal?.id;
    _mergeCitySignalsSnapshot(snapshot);
    final afterVisibleIds = activeSignals.map((s) => s.id).toSet();
    final changed = beforeVisibleIds.length != afterVisibleIds.length ||
        !beforeVisibleIds.containsAll(afterVisibleIds) ||
        beforeNextId != nextTrafficSignal?.id ||
        snapshot.roadPolylines.isNotEmpty;
    if (changed) {
      notifyListeners();
    }
  }

  Future<void> _refreshViewportOsmData(
    LatLng center,
    double zoom, {
    bool forceRefresh = false,
    bool includeSignals = true,
    bool includeBuildings = true,
  }) async {
    if (_isDisposed) return;

    final int epoch = ++_viewportRefreshEpoch;
    _lastOsmFetchCenter = center;
    final futures = <Future<void>>[];

    if (includeSignals && _showSignalsOverlay) {
      futures.add(
        _refreshSignalsForViewport(
          center,
          zoom,
          forceRefresh: forceRefresh,
        ),
      );
    }

    if (_activeRoute == null && _showTrafficOverlay) {
      futures.add(
        OsmOverpassService.fetchViewportTrafficFlowsSnapshot(
          center,
          forceRefresh: forceRefresh,
        ).then((snapshot) {
          if (_isDisposed ||
              _activeRoute != null ||
              epoch != _viewportRefreshEpoch ||
              !snapshot.fetchSucceeded) {
            return;
          }
          _viewportTrafficFlows = snapshot.flows;
          notifyListeners();
        }),
      );
    }

    if (_showCamerasOverlay || _showSpeedLimitsOverlay || _showIncidentsOverlay) {
      futures.add(
        OsmOverpassService.fetchViewportSafetyFeatures(
          center,
          forceRefresh: forceRefresh,
        ).then((snapshot) {
          if (_isDisposed ||
              epoch != _viewportRefreshEpoch ||
              !snapshot.fetchSucceeded) {
            return;
          }
          _viewportCameras = snapshot.cameras;
          _viewportSpeedLimits = snapshot.speedLimits;
          _viewportSafetyPolylines = snapshot.safetyRoadPolylines;
          if (_activeRoute == null) {
            final manual = _exploreIncidents.where((e) => !e.isOfficialOsm).toList();
            _exploreIncidents
              ..clear()
              ..addAll(snapshot.diversions)
              ..addAll(manual);
          }
          _lastLiveSyncAt = snapshot.fetchedAt;
          notifyListeners();
        }),
      );
    }

    if (includeBuildings && _show3DBuildings && zoom >= 13.5) {
      futures.add(
        _refresh3DBuildingsForViewport(
          center,
          zoom,
          forceRefresh: forceRefresh,
        ),
      );
    }

    if (showTransitOverlay) {
      _lastTransitBounds = _mapViewportBounds;
      _isLoadingTransitOverlay = true;
      futures.add(
        OsmOverpassService.fetchViewportTransitNetwork(
          center,
          bounds: _mapViewportBounds,
          forceRefresh: forceRefresh,
        ).then((snapshot) {
          if (_isDisposed || epoch != _viewportRefreshEpoch) {
            return;
          }
          _isLoadingTransitOverlay = false;
          if (!snapshot.fetchSucceeded) {
            notifyListeners();
            return;
          }
          _mergeTransitSnapshot(snapshot);
          notifyListeners();
        }).catchError((_) {
          if (!_isDisposed && epoch == _viewportRefreshEpoch) {
            _isLoadingTransitOverlay = false;
            notifyListeners();
          }
        }),
      );
    }

    await Future.wait(futures);
    if (_wsService.state == LiveWsConnectionState.connected) {
      _wsService.subscribeViewport(
        lat: center.latitude,
        lng: center.longitude,
        zoom: zoom,
        bounds: _mapViewportBounds,
        signalIds: activeSignals.take(40).map((s) => s.id).toList(),
      );
    }
  }

  void onMapCameraChanged(
    LatLng center,
    double zoom, {
    SpatialBounds? bounds,
    bool hasGesture = true,
  }) {
    final prevSignalIds = _showSignalsOverlay
        ? activeSignals.map((s) => s.id).toSet()
        : const <String>{};
    final prevNextId = nextTrafficSignal?.id;

    _mapCenter = center;
    _currentZoom = zoom;
    if (bounds != null) {
      _mapViewportBounds = bounds;
    }
    if (_isSimulating) return;

    if (_selectedPoiCategory != null && _lastCategorySearchCenter != null) {
      final isProgrammaticFocus =
          !hasGesture && _ignoreAutoCameraRevision == _cameraMoveRevision;
      if (!isProgrammaticFocus) {
        final movedMeters = SpatialPoiPipelineService.haversineDistanceMeters(
          _lastCategorySearchCenter!,
          center,
        );
        final radius =
            SpatialPoiPipelineService.getCategorySearchRadius(_selectedPoiCategory!);
        final panThresholdExceeded = movedMeters > (radius * 0.20);
        final double zoomScaleDelta = _lastCategorySearchZoom == null
            ? 0.0
            : (pow(2.0, (_lastCategorySearchZoom! - zoom).abs()) - 1.0).toDouble();
        final zoomThresholdExceeded = zoomScaleDelta > 0.20;
        if ((panThresholdExceeded || zoomThresholdExceeded) &&
            !_showSearchThisAreaButton) {
          _showSearchThisAreaButton = true;
          notifyListeners();
        }
      }
    }

    final movedMeters = _lastOsmFetchCenter == null
        ? double.infinity
        : SimulationService.calculateDistanceMeters(_lastOsmFetchCenter!, center);
    if (_showSignalsOverlay) {
      _updateSignalAndTelemetry();
      final nextSignalIds = activeSignals.map((s) => s.id).toSet();
      final viewportSignalsChanged =
          prevSignalIds.length != nextSignalIds.length ||
          !prevSignalIds.containsAll(nextSignalIds) ||
          nextTrafficSignal?.id != prevNextId;
      if (viewportSignalsChanged) {
        _invalidateSignalCache();
        notifyListeners();
      }

      // Fast silent background pre-fetch for signals (120ms debounce) on Zoom In, Zoom Out,
      // or panning beyond the pre-buffered 1.6x envelope
      final zoomedForSignals = _lastSignalFetchZoom == null ||
          (zoom - _lastSignalFetchZoom!).abs() >= 0.55;
      final movedBeyondSignalBuffer = bounds != null
          ? !_isViewportCoveredBySignalPrefetch(bounds)
          : movedMeters >= 280;
      if (zoomedForSignals || movedBeyondSignalBuffer) {
        _signalDebounce?.cancel();
        _signalDebounce = Timer(const Duration(milliseconds: 120), () {
          _refreshSignalsForViewport(center, zoom);
        });
      }
    }
    final swipedBeyondLast3DBounds = _show3DBuildings &&
        zoom >= 13.5 &&
        bounds != null &&
        (_last3DBuildingsBounds == null ||
            bounds.swLat < _last3DBuildingsBounds!.swLat ||
            bounds.swLng < _last3DBuildingsBounds!.swLng ||
            bounds.neLat > _last3DBuildingsBounds!.neLat ||
            bounds.neLng > _last3DBuildingsBounds!.neLng);
    if (swipedBeyondLast3DBounds) {
      _buildings3DDebounce?.cancel();
      _buildings3DDebounce = Timer(const Duration(milliseconds: 85), () {
        unawaited(_refresh3DBuildingsForViewport(center, zoom));
      });
    }
    final swipedBeyondLastTransitBounds = showTransitOverlay &&
        bounds != null &&
        (_lastTransitBounds == null ||
            bounds.swLat < _lastTransitBounds!.swLat ||
            bounds.swLng < _lastTransitBounds!.swLng ||
            bounds.neLat > _lastTransitBounds!.neLat ||
            bounds.neLng > _lastTransitBounds!.neLng);
    final hasNonSignalLoaded =
        (!_showTrafficOverlay || _activeRoute != null || _viewportTrafficFlows.isNotEmpty) &&
        (!showTransitOverlay || _viewportTransitLines.isNotEmpty || _viewportTransitStations.isNotEmpty) &&
        (!_show3DBuildings || zoom < 13.5 || _buildings3D.isNotEmpty);
    if (movedMeters < 110 &&
        !swipedBeyondLast3DBounds &&
        !swipedBeyondLastTransitBounds &&
        hasNonSignalLoaded) {
      return;
    }

    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(const Duration(milliseconds: 350), () {
      _refreshViewportOsmData(
        center,
        zoom,
        includeSignals: false,
        includeBuildings: !swipedBeyondLast3DBounds,
      );
    });
  }

  Future<void> _refresh3DBuildingsForViewport(
    LatLng center,
    double zoom, {
    bool forceRefresh = false,
  }) async {
    if (_isDisposed || !_show3DBuildings || zoom < 13.5) return;
    final bEpoch = ++_buildings3DEpoch;
    final coveredBounds = _mapViewportBounds;
    final snapshot = await OsmOverpassService.fetch3DBuildingsSnapshot(
      center,
      zoom: zoom,
      bounds: coveredBounds,
      forceRefresh: forceRefresh,
      onPartialLoaded: (partial) {
        if (_isDisposed || bEpoch != _buildings3DEpoch || partial.isEmpty) return;
        _merge3DBuildingsSnapshot(partial);
        notifyListeners();
      },
    );
    if (_isDisposed || bEpoch != _buildings3DEpoch || !snapshot.fetchSucceeded) {
      return;
    }
    if (coveredBounds != null) {
      _last3DBuildingsBounds = coveredBounds;
    }
    _merge3DBuildingsSnapshot(snapshot.buildings);
    notifyListeners();
  }

  void _merge3DBuildingsSnapshot(List<Building3DFootprint> incoming) {
    if (incoming.isEmpty) return;
    for (final b in incoming) {
      _buildings3DById[b.id] = b;
    }
    if (_buildings3DById.length > 9000) {
      final sorted = _buildings3DById.values.toList()
        ..sort((a, b) {
          final pa = a.polygon.first;
          final pb = b.polygon.first;
          final da = SimulationService.calculateDistanceMeters(_mapCenter, pa);
          final db = SimulationService.calculateDistanceMeters(_mapCenter, pb);
          return da.compareTo(db);
        });
      _buildings3DById
        ..clear()
        ..addEntries(sorted.take(9000).map((b) => MapEntry(b.id, b)));
    }
    _buildings3D = _buildings3DById.values.toList();
  }

  void _loadRoute(NavigationRoute route, {bool resetMode = true}) {
    _activeRoute = route;
    _cachedRoutePoints = route.allPoints;
    _spokenManeuverKeys.clear();
    _spokenSignalIds.clear();
    _spokenTollIds.clear();
    _spokenIncidentIds.clear();
    _spokenCameraIds.clear();
    _spokenSpeedLimitZoneIds.clear();
    _spokenDiversionIds.clear();
    _lastLiveSyncAt = route.liveDataUpdatedAt ?? DateTime.now();

    if (_hasLiveGpsFix && _liveGpsPosition != null) {
      _vehiclePosition = _liveGpsPosition!;
      _currentPointIndex = _findNearestRouteIndex(_vehiclePosition);
      _cameraTarget = _vehiclePosition;
    } else {
      _currentPointIndex = 0;
      if (_cachedRoutePoints.isNotEmpty) {
        _vehiclePosition = _cachedRoutePoints.first;
        _cameraTarget = _cachedRoutePoints.first;
        _vehicleHeading = _cachedRoutePoints.length > 1
            ? SimulationService.calculateBearing(_cachedRoutePoints[0], _cachedRoutePoints[1])
            : 0.0;
      }
    }
    if (!_isLiveGpsTracking && !_hasLiveGpsFix) {
      _vehicleSpeedKmH = 0;
    }
    _activeSpeedCameraAlert = null;
    _activeSectionSpeedCamera = null;
    _activeIncidentAlert = null;
    _selectedPoi = null;
    _activeBookedRide = null;

    if (resetMode) {
      _mapMode = MapDisplayMode.routeSelection;
    }

    final mergedRouteSignals = <TrafficSignalNode>[...route.trafficSignals];
    if (mergedRouteSignals.isEmpty && _signalService.activeSignals.isNotEmpty && _cachedRoutePoints.length >= 2) {
      for (final sig in _signalService.activeSignals) {
        final snap = OsmOverpassService.projectPointOntoPolyline(_cachedRoutePoints, sig.location);
        if (snap.distanceMeters <= 38.0 &&
            !mergedRouteSignals.any(
              (e) => SimulationService.calculateDistanceMeters(e.location, snap.snappedPoint) < 25.0,
            )) {
          mergedRouteSignals.add(
            sig.copyWith(
              location: snap.snappedPoint,
              routeProgress: snap.progress,
            ),
          );
        }
      }
      mergedRouteSignals.sort((a, b) => a.routeProgress.compareTo(b.routeProgress));
      if (mergedRouteSignals.isNotEmpty) {
        _activeRoute = route.copyWith(trafficSignals: mergedRouteSignals);
      }
    }

    _routeSignals = mergedRouteSignals;
    _routeSignalIds = mergedRouteSignals.map((s) => s.id).toSet();
    _syncCombinedSignalsToService();

    if (_showSignalsOverlay && _citySignals.isEmpty && _cachedRoutePoints.isNotEmpty) {
      _refreshViewportOsmData(_cachedRoutePoints.first, _currentZoom);
    }

    _aiInsight = AiCopilotService.analyzeRoute(route, _availableRoutes);
    _updateSignalAndTelemetry();
    _requestedZoom = 14.0;
    _cameraMoveRevision++;

    if (_show3DBuildings && _cachedRoutePoints.isNotEmpty) {
      OsmOverpassService.fetch3DBuildingsSnapshot(
        _cachedRoutePoints.first,
        zoom: _currentZoom,
        bounds: _mapViewportBounds,
      ).then((snap) {
        if (!_isDisposed && snap.fetchSucceeded) {
          _merge3DBuildingsSnapshot(snap.buildings);
          notifyListeners();
        }
      });
    }

    if (translationService.currentLanguageCode != 'en') {
      setLanguage(translationService.currentLanguageCode);
    }
  }

  // ===========================================================================
  // Google Maps Style Layers, 3D Buildings, Search, Directions & AI Co-Pilot
  // ===========================================================================

  void setMapTileStyle(MapTileStyle style) {
    _mapTileStyle = style;
    notifyListeners();
  }

  void setMapProviderEngine(MapProviderEngine engine) {
    if (_mapProviderEngine == engine) return;
    _mapProviderEngine = engine;
    if (engine == MapProviderEngine.amapGaode || engine == MapProviderEngine.baiduMaps) {
      if (_mapTileStyle == MapTileStyle.cyberDark || _mapTileStyle == MapTileStyle.terrainTopo) {
        _mapTileStyle = MapTileStyle.voyagerStreet;
      }
    }
    if (_activeRoute != null || _isDirectionsMode) {
      _rideOptions = TransitAndRideService.buildRideHailingOptions(
        origin: _originPlace.location,
        destination: _destinationPlace.location,
        provider: _mapProviderEngine,
        routeDurationMins: _activeRoute?.totalDurationMins,
      );
    }
    notifyListeners();
  }

  void selectTransitRoute(TransitRouteOption option) {
    _selectedTransitRoute = option;
    final pts = option.allPoints;
    if (pts.isNotEmpty) {
      _cameraTarget = pts[pts.length ~/ 2];
      _requestedZoom = 13.4;
      _cameraMoveRevision++;
    }
    notifyListeners();
  }

  void bookRideOption(RideHailingOption option) {
    _activeBookedRide = option;
    audioService.announce(
      "${option.providerName} ${option.vehicleTier} requested. Pickup in ${option.etaPickupMins} minutes.",
      severity: VoiceAlertSeverity.info,
    );
    notifyListeners();
  }

  void clearBookedRide() {
    _activeBookedRide = null;
    notifyListeners();
  }

  List<TransitDeparture> getSelectedPoiDepartures(PoiMarker poi) {
    return TransitAndRideService.buildLiveDepartures(
      stationTitle: poi.title,
      location: poi.location,
      networkHint: poi.operatorName.isNotEmpty ? poi.operatorName : null,
    );
  }

  List<RideHailingOption> getRideOptionsForPoi(PoiMarker poi) {
    final origin = _hasLiveGpsFix && _liveGpsPosition != null ? _liveGpsPosition! : _mapCenter;
    return TransitAndRideService.buildRideHailingOptions(
      origin: origin,
      destination: poi.location,
      provider: _mapProviderEngine,
    );
  }

  void toggle3DView() {
    _is3DTiltEnabled = !_is3DTiltEnabled;
    if (isInDriveMode) {
      _mapMode = _is3DTiltEnabled
          ? MapDisplayMode.drive3DPerspective
          : MapDisplayMode.drive2D;
    }
    notifyListeners();
  }

  void toggle3DBuildings() {
    _show3DBuildings = !_show3DBuildings;
    if (_show3DBuildings) {
      _refreshViewportOsmData(_mapCenter, _currentZoom);
    } else {
      _buildings3DById.clear();
      _buildings3D = [];
    }
    notifyListeners();
  }

  void toggleSatelliteReliefIn3D() {
    _satelliteReliefIn3D = !_satelliteReliefIn3D;
    notifyListeners();
  }

  void toggleTransitOverlay() {
    _showTransitOverlay = !_showTransitOverlay;
    if (_showTransitOverlay) {
      _isLoadingTransitOverlay = true;
      _refreshViewportOsmData(_mapCenter, _currentZoom, forceRefresh: true);
    } else {
      _isLoadingTransitOverlay = false;
    }
    notifyListeners();
  }

  void openTransitPlanner() {
    _showTransitOverlay = true;
    _travelMode = TravelMode.transit;
    _isDirectionsMode = true;
    _isSearchPanelExpanded = true;
    _showMapLayersSheet = false;
    _showAllSignalsBoard = false;
    _showHazardsBoard = false;
    _showDirectionsStepsSheet = false;
    _isLoadingTransitOverlay = true;
    _dismissSuggestionsNonce++;
    _refreshViewportOsmData(_mapCenter, _currentZoom);
    if (!_isRoutingBusy) {
      unawaited(planCustomRoute());
    } else {
      notifyListeners();
    }
  }

  void toggleTrafficOverlay() {
    _showTrafficOverlay = !_showTrafficOverlay;
    if (_showTrafficOverlay && _activeRoute == null) {
      _refreshViewportOsmData(_mapCenter, _currentZoom);
    }
    notifyListeners();
  }

  void toggleSignalsOverlay() {
    _showSignalsOverlay = !_showSignalsOverlay;
    if (_showSignalsOverlay) {
      _refreshSignalsForViewport(_mapCenter, _currentZoom);
    }
    _updateSignalAndTelemetry();
    _invalidateSignalCache();
    notifyListeners();
  }

  void toggleCamerasOverlay() {
    _showCamerasOverlay = !_showCamerasOverlay;
    if (_showCamerasOverlay) {
      _refreshViewportOsmData(_mapCenter, _currentZoom);
    }
    notifyListeners();
  }

  void toggleSpeedLimitsOverlay() {
    _showSpeedLimitsOverlay = !_showSpeedLimitsOverlay;
    notifyListeners();
  }

  void togglePoisOverlay() {
    _showPoisOverlay = !_showPoisOverlay;
    notifyListeners();
  }

  void toggleIncidentsOverlay() {
    _showIncidentsOverlay = !_showIncidentsOverlay;
    notifyListeners();
  }

  void toggleMapLayersSheet() {
    _showMapLayersSheet = !_showMapLayersSheet;
    if (_showMapLayersSheet) {
      _showDirectionsStepsSheet = false;
      _showHazardsBoard = false;
      _showIncidentPicker = false;
    }
    notifyListeners();
  }

  void toggleDirectionsStepsSheet() {
    _showDirectionsStepsSheet = !_showDirectionsStepsSheet;
    if (_showDirectionsStepsSheet) {
      _showMapLayersSheet = false;
      _showAllSignalsBoard = false;
      _showHazardsBoard = false;
    }
    notifyListeners();
  }

  void setHazardsTabIndex(int tabIndex) {
    _hazardsTabIndex = tabIndex.clamp(0, 2);
    notifyListeners();
  }

  void openHazardsBoard({int tabIndex = 0}) {
    _hazardsTabIndex = tabIndex.clamp(0, 2);
    _showHazardsBoard = true;
    _showMapLayersSheet = false;
    _showDirectionsStepsSheet = false;
    _showAllSignalsBoard = false;
    notifyListeners();
  }

  void toggleHazardsBoard() {
    _showHazardsBoard = !_showHazardsBoard;
    if (_showHazardsBoard) {
      _showMapLayersSheet = false;
      _showDirectionsStepsSheet = false;
      _showAllSignalsBoard = false;
    }
    notifyListeners();
  }

  void toggleIncidentPicker() {
    _showIncidentPicker = !_showIncidentPicker;
    notifyListeners();
  }

  void toggleDirectionsMode() {
    _isDirectionsMode = !_isDirectionsMode;
    notifyListeners();
  }

  void setTravelMode(TravelMode mode) {
    _travelMode = mode;
    _dismissSuggestionsNonce++;
    if (mode == TravelMode.transit) {
      _showTransitOverlay = true;
      _refreshViewportOsmData(_mapCenter, _currentZoom);
    }
    if (_isDirectionsMode || _activeRoute != null) {
      planCustomRoute();
    } else {
      notifyListeners();
    }
  }

  void toggleAvoidTolls() {
    _avoidTolls = !_avoidTolls;
    if (_isDirectionsMode || _activeRoute != null) {
      planCustomRoute();
    } else {
      notifyListeners();
    }
  }

  void setOriginPlace(PlaceSuggestion place) {
    _originPlace = place;
    _isDirectionsMode = true;
    planCustomRoute();
  }

  void setDestinationPlace(PlaceSuggestion place) {
    _destinationPlace = place;
    _isDirectionsMode = true;
    planCustomRoute();
  }

  /// Google Maps style: tapping a searched place drops a pin, focuses the camera,
  /// opens PlaceDetailsCard, and lets the user click "Directions" or "Start Drive".
  void selectSearchedPlace(PlaceSuggestion place) {
    _searchedPlacePin = place;
    _destinationPlace = place;
    _recentSearches.removeWhere((p) => p.id == place.id || p.title == place.title);
    _recentSearches.insert(0, place);
    if (_recentSearches.length > 5) {
      _recentSearches.removeLast();
    }
    _cameraTarget = place.location;
    _mapCenter = place.location;
    _requestedZoom = 16.0;
    _cameraMoveRevision++;

    final resolvedAddress = (place.fullAddress != null && place.fullAddress!.trim().isNotEmpty)
        ? place.fullAddress!.trim()
        : place.subtitle;

    final resolvedTitle = place.title;
    final lowerHint = '${place.categoryLabel} $resolvedTitle'.toLowerCase();
    PoiCategory inferredCategory = PoiCategory.restArea;
    IconData inferredIcon = Icons.location_on_rounded;
    Color inferredColor = AppTheme.primaryBlue;

    if (lowerHint.contains('hospital') ||
        lowerHint.contains('clinic') ||
        lowerHint.contains('medical') ||
        lowerHint.contains('pharmacy')) {
      inferredCategory = PoiCategory.hospital;
      inferredIcon = Icons.local_hospital_rounded;
      inferredColor = AppTheme.signalRed;
    } else if (lowerHint.contains('cafe') ||
        lowerHint.contains('restaurant') ||
        lowerHint.contains('coffee') ||
        lowerHint.contains('bakery') ||
        lowerHint.contains('dining')) {
      inferredCategory = PoiCategory.restaurant;
      inferredIcon = Icons.restaurant_rounded;
      inferredColor = AppTheme.neonAmber;
    } else if (lowerHint.contains('ev') || lowerHint.contains('charging')) {
      inferredCategory = PoiCategory.chargingStation;
      inferredIcon = Icons.ev_station_rounded;
      inferredColor = AppTheme.cyberBlue;
    } else if (lowerHint.contains('fuel') ||
        lowerHint.contains('petrol') ||
        lowerHint.contains('gas') ||
        lowerHint.contains('cng')) {
      inferredCategory = PoiCategory.gasStation;
      inferredIcon = Icons.local_gas_station_rounded;
      inferredColor = AppTheme.neonAmber;
    } else if (lowerHint.contains('parking')) {
      inferredCategory = PoiCategory.parking;
      inferredIcon = Icons.local_parking_rounded;
      inferredColor = AppTheme.neonGreen;
    } else if (lowerHint.contains('metro') ||
        lowerHint.contains('subway') ||
        lowerHint.contains('rail') ||
        lowerHint.contains('train') ||
        lowerHint.contains('station') ||
        lowerHint.contains('transit')) {
      inferredCategory = PoiCategory.transitHub;
      inferredIcon = Icons.subway_rounded;
      inferredColor = AppTheme.cyberBlue;
    } else if (lowerHint.contains('attraction') ||
        lowerHint.contains('museum') ||
        lowerHint.contains('monument') ||
        lowerHint.contains('fort') ||
        lowerHint.contains('park') ||
        lowerHint.contains('temple') ||
        lowerHint.contains('landmark')) {
      inferredCategory = PoiCategory.attraction;
      inferredIcon = Icons.attractions_rounded;
      inferredColor = AppTheme.deepPurpleAccent;
    }

    final departures = inferredCategory == PoiCategory.transitHub
        ? TransitAndRideService.buildLiveDepartures(
            stationTitle: resolvedTitle,
            location: place.location,
            networkHint: place.operatorName,
          )
            .take(4)
            .map(
              (d) => '${d.lineCode} · ${d.lineName} in ${d.departsInMins} min (${d.platform})',
            )
            .toList()
        : const <String>[];

    _selectedPoi = PoiMarker(
      id: place.id,
      title: resolvedTitle,
      address: resolvedAddress,
      location: place.location,
      category: inferredCategory,
      icon: inferredIcon,
      color: inferredColor,
      badgeText: place.categoryLabel,
      rating: place.rating ?? 4.6,
      reviewCount: place.reviewCount ?? 120,
      isOpenNow: place.isOpenNow ?? true,
      openHours: place.openingHours ?? 'Open · Verified Hours',
      phone: place.phone ?? '',
      website: place.website ?? '',
      email: place.email ?? '',
      operatorName: place.operatorName ?? '',
      specialty: place.categoryLabel,
      amenities: [
        place.categoryLabel,
        if (place.distanceKm != null) '${place.distanceKm!.toStringAsFixed(1)} km away',
        if (place.etaMinutes != null) '~${place.etaMinutes} min drive',
        '${place.location.latitude.toStringAsFixed(4)}, ${place.location.longitude.toStringAsFixed(4)}',
      ],
      reviews: place.reviews.isNotEmpty
          ? place.reviews
          : OsmOverpassService.buildCommunityReviews(
              id: place.id,
              title: resolvedTitle,
              category: inferredCategory,
              specialty: place.categoryLabel,
              operatorName: place.operatorName,
            ),
      transitDepartures: departures,
      polygonPoints: place.polygonPoints,
      osmType: place.osmType,
      osmId: place.osmId,
      imageUrls: place.imageUrls,
      wikipediaTag: place.wikipediaTag,
      wikidataTag: place.wikidataTag,
    );

    _refreshViewportOsmData(place.location, _requestedZoom);
    notifyListeners();
    _enrichSelectedPoi(_selectedPoi!);
  }

  void swapOriginAndDestination() {
    final tmp = _originPlace;
    _originPlace = _destinationPlace;
    _destinationPlace = tmp;
    planCustomRoute();
  }

  void removePitStop(int index) {
    if (index >= 0 && index < _pitStops.length) {
      _pitStops.removeAt(index);
      planCustomRoute();
    }
  }

  Future<void> navigateToPlace(PlaceSuggestion place) async {
    _originPlace = PlaceSuggestion(
      id: "CUR_LOC",
      title: "Current Position",
      subtitle:
          "${_vehiclePosition.latitude.toStringAsFixed(4)}, ${_vehiclePosition.longitude.toStringAsFixed(4)}",
      location: _vehiclePosition,
      categoryLabel: "GPS",
    );
    _destinationPlace = place;
    _isDirectionsMode = true;
    await planCustomRoute();
  }

  Future<void> addPitStopFromPoi(PoiMarker poi) async {
    _pitStops.add(
      PlaceSuggestion(
        id: poi.id,
        title: poi.title,
        subtitle: poi.address,
        location: poi.location,
        categoryLabel: poi.category.name,
      ),
    );
    _selectedPoi = null;
    _isDirectionsMode = true;
    await planCustomRoute();
    audioService.announce(
      "Pit-stop added: ${poi.title}",
      severity: VoiceAlertSeverity.info,
    );
  }

  Future<void> navigateToPoi(PoiMarker poi) async {
    _selectedPoi = null;
    await navigateToPlace(
      PlaceSuggestion(
        id: poi.id,
        title: poi.title,
        subtitle: poi.address,
        fullAddress: poi.address,
        location: poi.location,
        categoryLabel: poi.badgeText ?? poi.category.name,
        phone: poi.phone,
        website: poi.website,
        email: poi.email,
        operatorName: poi.operatorName,
        openingHours: poi.openHours,
        rating: poi.rating,
        reviewCount: poi.reviewCount,
        isOpenNow: poi.isOpenNow,
        reviews: poi.reviews,
      ),
    );
  }

  Future<void> planTransitToPoi(PoiMarker poi) async {
    _travelMode = TravelMode.transit;
    await navigateToPoi(poi);
  }

  Future<void> bookRideToPoi(PoiMarker poi) async {
    _travelMode = TravelMode.rideHailing;
    await navigateToPoi(poi);
    if (!_isDisposed) {
      final options = _rideOptions.isNotEmpty ? _rideOptions : getRideOptionsForPoi(poi);
      if (options.isNotEmpty) {
        bookRideOption(options.first);
      }
    }
  }

  Future<void> planCustomRoute({
    bool preferShortest = false,
    bool forceRefresh = false,
  }) async {
    _isRoutingBusy = true;
    notifyListeners();

    final waypoints = <LatLng>[
      _originPlace.location,
      ..._pitStops.map((p) => p.location),
      _destinationPlace.location,
    ];

    _rideOptions = TransitAndRideService.buildRideHailingOptions(
      origin: _originPlace.location,
      destination: _destinationPlace.location,
      provider: _mapProviderEngine,
    );

    if (_travelMode == TravelMode.transit) {
      _isLoadingTransit = true;
      notifyListeners();
      unawaited(
        TransitAndRideService.planTransitRoutes(
          origin: _originPlace.location,
          destination: _destinationPlace.location,
          originName: _originPlace.title,
          destinationName: _destinationPlace.title,
          provider: _mapProviderEngine,
        ).then((options) {
          if (_isDisposed) return;
          _transitRoutes = options;
          _selectedTransitRoute = options.isNotEmpty ? options.first : null;
          _isLoadingTransit = false;
          notifyListeners();
        }).catchError((_) {
          if (_isDisposed) return;
          _isLoadingTransit = false;
          notifyListeners();
        }),
      );
    } else {
      _transitRoutes = const [];
      _selectedTransitRoute = null;
      _isLoadingTransit = false;
    }

    final routes = await RoutingAndPlacesService.calculateRoutes(
      waypoints: waypoints,
      originName: _originPlace.title,
      destinationName: _destinationPlace.title,
      travelMode: _travelMode,
      avoidTolls: _avoidTolls,
      forceRefresh: forceRefresh,
    );

    _isRoutingBusy = false;
    if (routes.isNotEmpty && !_isDisposed) {
      _availableRoutes = routes;
      NavigationRoute chosen = routes.first;
      if (preferShortest && routes.length > 1) {
        chosen = routes.reduce(
          (a, b) => a.totalDistanceKm <= b.totalDistanceKm ? a : b,
        );
      }
      _rideOptions = TransitAndRideService.buildRideHailingOptions(
        origin: _originPlace.location,
        destination: _destinationPlace.location,
        provider: _mapProviderEngine,
        routeDurationMins: chosen.totalDurationMins,
      );
      pauseDriveSimulation();
      _loadRoute(chosen, resetMode: true);
    }
    notifyListeners();
  }

  Future<void> rerouteAroundDiversion(RoadIncident diversion) async {
    if (_activeRoute == null) return;
    audioService.announce(
      "Recalculating alternate route to bypass ${diversion.type.label}.",
      severity: VoiceAlertSeverity.warning,
      interrupt: true,
    );

    final alternatives = _availableRoutes.where((r) => r.id != _activeRoute!.id).toList();
    for (final alt in alternatives) {
      final passesClose = alt.allPoints.any(
        (pt) => SimulationService.calculateDistanceMeters(pt, diversion.location) < 90,
      );
      if (!passesClose) {
        _loadRoute(alt, resetMode: false);
        notifyListeners();
        return;
      }
    }

    _originPlace = PlaceSuggestion(
      id: "REROUTE_CUR",
      title: "Current Position",
      subtitle:
          "${_vehiclePosition.latitude.toStringAsFixed(4)}, ${_vehiclePosition.longitude.toStringAsFixed(4)}",
      location: _vehiclePosition,
      categoryLabel: "GPS",
    );
    await planCustomRoute(forceRefresh: true);
  }

  void clearRouteToExplore() {
    _pitStops.clear();
    _isDirectionsMode = false;
    _activeRoute = null;
    _activeBookedRide = null;
    _availableRoutes = [];
    _cachedRoutePoints = [];
    _spokenManeuverKeys.clear();
    _spokenSignalIds.clear();
    _spokenTollIds.clear();
    _spokenIncidentIds.clear();
    _spokenCameraIds.clear();
    _spokenSpeedLimitZoneIds.clear();
    _spokenDiversionIds.clear();
    _aiInsight = null;
    _routeSignals = const [];
    _routeSignalIds = const {};
    _syncCombinedSignalsToService();
    _upcomingSignals = [];
    _currentStep = null;
    _activeLaneGuidance = null;
    _activeJunctionPreview = null;
    _activeSpeedCameraAlert = null;
    _activeSectionSpeedCamera = null;
    _activeIncidentAlert = null;
    _showDirectionsStepsSheet = false;
    _showAllSignalsBoard = false;
    _showHazardsBoard = false;
    _transitRoutes = const [];
    _selectedTransitRoute = null;
    _rideOptions = const [];
    _activeBookedRide = null;
    pauseDriveSimulation();
    _mapMode = MapDisplayMode.browsing2D;
    _refreshViewportOsmData(_mapCenter, _currentZoom);
    notifyListeners();
  }

  List<PlaceSuggestion> _defaultEmptySearchSuggestions() {
    final seen = <String>{};
    final combined = <PlaceSuggestion>[];
    for (final p in [..._recentSearches, ...RoutingAndPlacesService.builtInGlobalPlaces]) {
      final key = p.title.toLowerCase().trim();
      if (seen.add(key)) {
        combined.add(p.withDistanceFrom(_mapCenter));
      }
      if (combined.length >= 6) break;
    }
    return combined;
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _searchDebounce?.cancel();
    final epoch = ++_searchRequestEpoch;
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _placeSuggestions = _defaultEmptySearchSuggestions();
      _isSearchingPlaces = false;
      notifyListeners();
      return;
    }

    _isSearchingPlaces = true;
    notifyListeners();
    _searchDebounce = Timer(const Duration(milliseconds: 200), () async {
      final results = await RoutingAndPlacesService.searchPlaces(
        trimmed,
        proximityCenter: _mapCenter,
      );
      if (_isDisposed || epoch != _searchRequestEpoch) return;
      _placeSuggestions = results;
      _isSearchingPlaces = false;
      notifyListeners();
    });
  }

  /// Immediately searches without waiting for debounce when the user presses Enter/Search.
  Future<PlaceSuggestion?> submitInstantSearch(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return null;
    _searchDebounce?.cancel();
    final epoch = ++_searchRequestEpoch;
    _searchQuery = query;
    _isSearchingPlaces = true;
    notifyListeners();

    final results = await RoutingAndPlacesService.searchPlaces(
      trimmed,
      proximityCenter: _mapCenter,
    );
    if (_isDisposed || epoch != _searchRequestEpoch) return null;
    _placeSuggestions = results;
    _isSearchingPlaces = false;
    notifyListeners();
    return results.isNotEmpty ? results.first : null;
  }

  Future<void> askAiCopilot(String prompt) async {
    final trimmed = prompt.trim();
    if (trimmed.isEmpty) return;

    _isAiBusy = true;
    final parsed = AiCopilotService.parseUserPrompt(trimmed);
    _aiReplyBanner = parsed.reply;
    notifyListeners();

    try {
      switch (parsed.intent) {
        case AiIntentType.switchSatellite:
          setMapTileStyle(MapTileStyle.satelliteHybrid);
          break;
        case AiIntentType.switchDarkMap:
          setMapTileStyle(MapTileStyle.cyberDark);
          break;
        case AiIntentType.toggle3DView:
          toggle3DView();
          break;
        case AiIntentType.changeLanguage:
          await setLanguage(parsed.languageCode ?? 'hi');
          break;
        case AiIntentType.start3DDrive:
          if (_activeRoute != null) {
            await enterLiveDriveMode();
          } else {
            _aiReplyBanner = "AI Co-Pilot: Search or select a destination first to start 3D Drive.";
          }
          break;
        case AiIntentType.nearbyCategory:
          await selectPoiCategory(parsed.category);
          break;
        case AiIntentType.planRoute:
          if (parsed.targetQuery != null) {
            final hits = await RoutingAndPlacesService.searchPlaces(
              parsed.targetQuery!,
              proximityCenter: _mapCenter,
            );
            if (hits.isNotEmpty) {
              _travelMode = parsed.travelMode ?? _travelMode;
              _avoidTolls = parsed.avoidTolls;
              _originPlace = PlaceSuggestion(
                id: 'GPS_START',
                title: 'Current Position',
                subtitle:
                    '${_vehiclePosition.latitude.toStringAsFixed(4)}, ${_vehiclePosition.longitude.toStringAsFixed(4)}',
                location: _vehiclePosition,
                categoryLabel: 'GPS',
              );
              _destinationPlace = hits.first;
              _searchedPlacePin = hits.first;
              _isDirectionsMode = true;
              await planCustomRoute(preferShortest: parsed.preferShortest);
              _aiReplyBanner =
                  "AI Co-Pilot: Ready — ${_activeRoute?.routeBadge ?? 'GeoJSON'} route to ${hits.first.title} (${_activeRoute?.totalDistanceKm ?? 0} km, ${_activeRoute?.totalDurationMins ?? 0} min).";
            } else {
              _aiReplyBanner =
                  'AI Co-Pilot: Could not find "${parsed.targetQuery}". Try another landmark or city.';
            }
          }
          break;
        case AiIntentType.searchPlace:
          if (parsed.targetQuery != null) {
            final hits = await RoutingAndPlacesService.searchPlaces(
              parsed.targetQuery!,
              proximityCenter: _mapCenter,
            );
            _placeSuggestions = hits;
            if (hits.isNotEmpty) {
              selectSearchedPlace(hits.first);
              _aiReplyBanner = "AI Co-Pilot: Pinned ${hits.first.title}. Tap Directions to route!";
            }
          }
          break;
      }
    } finally {
      _isAiBusy = false;
      notifyListeners();
    }
  }

  void dismissAiReplyBanner() {
    _aiReplyBanner = null;
    notifyListeners();
  }

  String? exportActiveRouteGeoJson() {
    if (_activeRoute == null) return null;
    return RoutingAndPlacesService.exportRouteToGeoJson(_activeRoute!);
  }

  void jumpToStep(NavigationStep step) {
    if (_cachedRoutePoints.isEmpty) return;
    double bestDist = double.infinity;
    int bestIdx = 0;
    for (int i = 0; i < _cachedRoutePoints.length; i++) {
      final d = SimulationService.calculateDistanceMeters(_cachedRoutePoints[i], step.location);
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    _currentPointIndex = bestIdx;
    _vehiclePosition = _cachedRoutePoints[bestIdx];
    _cameraTarget = _vehiclePosition;
    _requestedZoom = 16.5;
    _cameraMoveRevision++;
    _updateSignalAndTelemetry();
    notifyListeners();
  }

  void reportIncident(IncidentType type) {
    final rawLoc = _activeRoute != null ? _vehiclePosition : _mapCenter;
    LatLng snappedLoc = rawLoc;
    List<LatLng> affectedPoly = const [];

    if (_activeRoute != null && _cachedRoutePoints.length >= 2) {
      final snap = OsmOverpassService.projectPointOntoPolyline(_cachedRoutePoints, rawLoc);
      snappedLoc = snap.snappedPoint;
      final centerIdx =
          (snap.progress * (_cachedRoutePoints.length - 1)).round().clamp(0, _cachedRoutePoints.length - 1);
      final start = max(0, centerIdx - 5);
      final end = min(_cachedRoutePoints.length - 1, centerIdx + 6);
      if (end > start) {
        affectedPoly = _cachedRoutePoints.sublist(start, end + 1);
      }
    } else if (_viewportTrafficFlows.isNotEmpty || _viewportSignalRoads.isNotEmpty) {
      final snap = OsmOverpassService.snapPointToRoadPolylines(
        [
          ..._viewportTrafficFlows.map((f) => f.points),
          ..._viewportSignalRoads,
        ],
        rawLoc,
        maxDistanceMeters: 45.0,
      );
      if (snap != null) {
        snappedLoc = snap.snappedPoint;
        affectedPoly = snap.roadPolyline;
      }
    }

    final newIncident = RoadIncident(
      id: "INC_${DateTime.now().millisecondsSinceEpoch}",
      type: type,
      location: snappedLoc,
      description: "${type.label} · Live report",
      reportedAt: DateTime.now(),
      confirmations: 1,
      routeProgress: routeProgress,
      affectedPolyline: affectedPoly,
    );
    if (_activeRoute != null) {
      final updated = [..._activeRoute!.incidents, newIncident];
      _activeRoute = _activeRoute!.copyWith(incidents: updated);
    } else {
      _exploreIncidents.add(newIncident);
    }
    _showIncidentPicker = false;
    if (_activeRoute != null) {
      _updateSignalAndTelemetry();
    }
    _wsService.sendHazardReport(
      id: newIncident.id,
      kind: type.name,
      lat: snappedLoc.latitude,
      lng: snappedLoc.longitude,
      title: type.label,
      description: newIncident.description,
    );
    audioService.announce(
      "Reported: ${type.label}. Thanks for helping drivers.",
      severity: VoiceAlertSeverity.warning,
    );
    notifyListeners();
  }

  void confirmIncident(String id) {
    if (_activeRoute != null) {
      final updated = _activeRoute!.incidents.map((inc) {
        if (inc.id == id) return inc.copyWith(confirmations: inc.confirmations + 1);
        return inc;
      }).toList();
      _activeRoute = _activeRoute!.copyWith(incidents: updated);
    } else {
      for (int i = 0; i < _exploreIncidents.length; i++) {
        if (_exploreIncidents[i].id == id) {
          _exploreIncidents[i] =
              _exploreIncidents[i].copyWith(confirmations: _exploreIncidents[i].confirmations + 1);
        }
      }
    }
    notifyListeners();
  }

  void toggleSavePoi(String poiId) {
    if (_savedPlaceIds.contains(poiId)) {
      _savedPlaceIds.remove(poiId);
    } else {
      _savedPlaceIds.add(poiId);
    }
    notifyListeners();
  }

  String buildShareEtaSummary() {
    final routeName = _activeRoute?.name ?? "HyperMaps Explore";
    final eta = estimatedArrivalTime;
    final hh = eta.hour.toString().padLeft(2, '0');
    final mm = eta.minute.toString().padLeft(2, '0');
    return "HyperMaps Live Trip: $routeName | Remaining: ${remainingDistanceKm.toStringAsFixed(1)} km ($remainingMinutes min) | ETA: $hh:$mm | Pos: ${_vehiclePosition.latitude.toStringAsFixed(4)}, ${_vehiclePosition.longitude.toStringAsFixed(4)}";
  }

  // ===========================================================================
  // Drive Simulation & Core Navigation Controls
  // ===========================================================================

  void setMapMode(MapDisplayMode mode) {
    _mapMode = mode;
    if (mode == MapDisplayMode.drive3DPerspective) {
      _is3DTiltEnabled = true;
      _isSearchPanelExpanded = false;
    } else if (mode == MapDisplayMode.drive2D) {
      _is3DTiltEnabled = false;
      _isSearchPanelExpanded = false;
    }
    notifyListeners();
  }

  void toggleSearchPanel() {
    _isSearchPanelExpanded = !_isSearchPanelExpanded;
    notifyListeners();
  }

  void toggleAllSignalsBoard() {
    _showAllSignalsBoard = !_showAllSignalsBoard;
    if (_showAllSignalsBoard) {
      _showDirectionsStepsSheet = false;
      _showHazardsBoard = false;
    }
    notifyListeners();
  }

  void focusOnLocation(LatLng target, {double zoom = 16.5}) {
    _cameraTarget = target;
    _mapCenter = target;
    _requestedZoom = zoom;
    _cameraMoveRevision++;
    notifyListeners();
  }

  void toggleHudFlipped() {
    _isHudFlipped = !_isHudFlipped;
    notifyListeners();
  }

  void recenterCamera({double zoom = 16.0}) {
    _cameraTarget = _activeRoute != null ? _vehiclePosition : _mapCenter;
    _requestedZoom = zoom;
    _cameraMoveRevision++;
    notifyListeners();
  }

  Future<void> recenterOnLiveGps({double zoom = 15.8}) async {
    if (!permissionsService.hasLocationPermission) {
      await requestSinglePermission(AppPermissionType.location);
    }
    if (permissionsService.hasLocationPermission) {
      final located = await locateUserPosition(moveCamera: true);
      if (located) return;
    } else {
      _showPermissionsDialog = true;
      notifyListeners();
    }
    recenterCamera(zoom: zoom);
  }

  void selectRoute(NavigationRoute route) {
    pauseDriveSimulation();
    _loadRoute(route, resetMode: true);
    notifyListeners();
  }

  Future<void> enterLiveDriveMode() async {
    if (_activeRoute == null) return;
    _isSimulating = false;
    _simTimer?.cancel();
    _isSearchPanelExpanded = false;
    _is3DTiltEnabled = true;
    _mapMode = MapDisplayMode.drive3DPerspective;
    _requestedZoom = 16.8;
    _isLiveGpsTracking = true;

    if (_liveGpsPosition != null) {
      _vehiclePosition = _liveGpsPosition!;
    }
    if (_cachedRoutePoints.isNotEmpty) {
      _currentPointIndex = _findNearestRouteIndex(_vehiclePosition);
    }
    _cameraTarget = _vehiclePosition;
    _cameraMoveRevision++;

    _spokenManeuverKeys.add('now_0');
    _updateSignalAndTelemetry();
    final firstInstruction = _currentStep?.instruction ?? _activeRoute!.name;
    audioService.announce(
      "Live GPS Drive Mode active. $firstInstruction",
      severity: VoiceAlertSeverity.info,
    );
    notifyListeners();

    if (!permissionsService.isTestEnvironment) {
      await startLiveGpsTracking();
      await locateUserPosition(moveCamera: true);
    }
  }

  void startDriveSimulation() {
    if (_activeRoute == null) return;
    _isLiveGpsTracking = false;
    _gpsStreamSub?.cancel();
    _gpsStreamSub = null;
    if (_currentPointIndex >= _cachedRoutePoints.length - 1) {
      _currentPointIndex = 0;
      _vehiclePosition = _cachedRoutePoints.first;
    }
    _isSimulating = true;
    _isSearchPanelExpanded = false;
    _is3DTiltEnabled = true;
    _mapMode = MapDisplayMode.drive3DPerspective;
    _cameraTarget = _vehiclePosition;
    _requestedZoom = 16.8;
    _cameraMoveRevision++;
    _runSimStep();
    audioService.announce(
      "Drive mode started. Follow Green Wave speed advisory.",
      severity: VoiceAlertSeverity.info,
    );
    notifyListeners();
  }

  void pauseDriveSimulation() {
    _isSimulating = false;
    _simTimer?.cancel();
    _vehicleSpeedKmH = 0;
    notifyListeners();
  }

  void exitDriveModeToRoutePreview() {
    pauseDriveSimulation();
    stopLiveGpsTracking();
    _mapMode = MapDisplayMode.routeSelection;
    _isSearchPanelExpanded = true;
    notifyListeners();
  }

  void setSimSpeedMultiplier(double speed) {
    _simSpeedMultiplier = speed;
    if (_isSimulating) {
      _simTimer?.cancel();
      _runSimStep();
    }
    notifyListeners();
  }

  void skipToNextSignal() {
    if (_activeRoute == null || nextTrafficSignal == null) return;
    final targetLoc = nextTrafficSignal!.location;
    double minDistance = double.infinity;
    int targetIndex = _currentPointIndex;

    for (int i = _currentPointIndex; i < _cachedRoutePoints.length; i++) {
      final d = SimulationService.calculateDistanceMeters(_cachedRoutePoints[i], targetLoc);
      if (d < minDistance) {
        minDistance = d;
        targetIndex = i;
      }
    }

    final jumpIndex = max(_currentPointIndex, targetIndex - 4);
    _currentPointIndex = jumpIndex;
    _vehiclePosition = _cachedRoutePoints[_currentPointIndex];
    _cameraTarget = _vehiclePosition;
    if (_currentPointIndex < _cachedRoutePoints.length - 1) {
      _vehicleHeading = SimulationService.calculateBearing(
        _vehiclePosition,
        _cachedRoutePoints[_currentPointIndex + 1],
      );
    }
    _updateSignalAndTelemetry();
    _cameraMoveRevision++;
    notifyListeners();
  }

  void _runSimStep() {
    _simTimer?.cancel();
    const int tickMs = 150;
    _simTimer = Timer.periodic(const Duration(milliseconds: tickMs), (timer) {
      if (!_isSimulating || _activeRoute == null) {
        timer.cancel();
        return;
      }

      if (_currentPointIndex < _cachedRoutePoints.length - 1) {
        final nextSig = nextTrafficSignal;
        if (nextSig != null &&
            _distanceToNextSignalMeters < 22 &&
            nextSig.currentState == SignalLightState.red) {
          _vehicleSpeedKmH = 0;
          _updateSignalAndTelemetry();
          notifyListeners();
          return;
        }

        final stepAdvance =
            max(1, (_simSpeedMultiplier >= 4 ? (_simSpeedMultiplier / 2).round() : 1));
        final nextIndex = min(_cachedRoutePoints.length - 1, _currentPointIndex + stepAdvance);

        final prevPos = _vehiclePosition;
        _currentPointIndex = nextIndex;
        _vehiclePosition = _cachedRoutePoints[_currentPointIndex];
        _cameraTarget = _vehiclePosition;

        if (SimulationService.calculateDistanceMeters(prevPos, _vehiclePosition) > 1.0) {
          final targetHeading = SimulationService.calculateBearing(prevPos, _vehiclePosition);
          _vehicleHeading = _lerpAngle(_vehicleHeading, targetHeading, 0.45);
        }

        int baseCruise = _travelMode == TravelMode.walk
            ? 5
            : (_travelMode == TravelMode.twoWheeler ? 34 : 46);
        int targetSpeed = _greenWaveAdvisory.recommendedSpeedKmH > 0 && _travelMode != TravelMode.walk
            ? _greenWaveAdvisory.recommendedSpeedKmH
            : baseCruise;
        if (nextSig != null && _distanceToNextSignalMeters < 95) {
          if (nextSig.currentState == SignalLightState.red) {
            targetSpeed = (18 * (_distanceToNextSignalMeters / 95)).round().clamp(6, 25);
          } else if (nextSig.currentState == SignalLightState.yellow) {
            targetSpeed = 22;
          }
        }
        final jitter = _random.nextInt(5) - 2;
        _vehicleSpeedKmH = (targetSpeed + jitter).clamp(0, 92);

        _updateSignalAndTelemetry();
        if (_lastCorridorRefreshPos == null ||
            SimulationService.calculateDistanceMeters(_lastCorridorRefreshPos!, _vehiclePosition) >
                220) {
          _lastCorridorRefreshPos = _vehiclePosition;
          _refreshViewportOsmData(_vehiclePosition, _currentZoom);
        }
        notifyListeners();
      } else {
        _isSimulating = false;
        _vehicleSpeedKmH = 0;
        audioService.announce(
          "Destination reached! Safe driving.",
          severity: VoiceAlertSeverity.greenWave,
        );
        timer.cancel();
        notifyListeners();
      }
    });
  }

  double _lerpAngle(double a, double b, double t) {
    final diff = ((b - a + 540) % 360) - 180;
    return (a + diff * t + 360) % 360;
  }

  void _updateSignalAndTelemetry() {
    if (_activeRoute == null) {
      final inViewSignals = activeSignals;
      if (!_showSignalsOverlay || inViewSignals.isEmpty) {
        _upcomingSignals = [];
        _distanceToNextSignalMeters = 0;
        return;
      }
      final anchor = (_isLiveGpsTracking || _hasLiveGpsFix)
          ? _vehiclePosition
          : _mapCenter;
      final sorted = List<TrafficSignalNode>.from(inViewSignals)
        ..sort((a, b) {
          final da = SimulationService.calculateDistanceMeters(anchor, a.location);
          final db = SimulationService.calculateDistanceMeters(anchor, b.location);
          return da.compareTo(db);
        });
      _upcomingSignals = sorted;
      final nearest = sorted.first;
      _distanceToNextSignalMeters =
          SimulationService.calculateDistanceMeters(anchor, nearest.location).round();
      _greenWaveAdvisory = _signalService.calculateGreenWaveAdvisory(
        nearest,
        _distanceToNextSignalMeters,
        _vehicleSpeedKmH,
      );
      return;
    }
    final progress = routeProgress;
    if (isInDriveMode) {
      _sendWsTelemetryIfDue();
    }

    _analyzeLiveTrafficAtProgress(progress);

    final aheadSignals = _signalService.activeSignals
        .where(
          (s) =>
              (_routeSignalIds.isEmpty || _routeSignalIds.contains(s.id)) &&
              s.routeProgress >= progress - 0.005,
        )
        .toList()
      ..sort((a, b) => a.routeProgress.compareTo(b.routeProgress));

    _upcomingSignals = aheadSignals;

    if (aheadSignals.isNotEmpty) {
      final nearest = aheadSignals.first;
      _distanceToNextSignalMeters =
          SimulationService.calculateDistanceMeters(_vehiclePosition, nearest.location).round();
      _greenWaveAdvisory = _signalService.calculateGreenWaveAdvisory(
        nearest,
        _distanceToNextSignalMeters,
        _vehicleSpeedKmH,
      );

      if (_distanceToNextSignalMeters < 180 &&
          nearest.currentState == SignalLightState.red &&
          nearest.remainingSeconds == 3) {
        audioService.playSignalChime(turningGreen: true);
      } else if (isInDriveMode &&
          _distanceToNextSignalMeters <= 140 &&
          nearest.currentState == SignalLightState.red &&
          nearest.remainingSeconds > 6 &&
          _spokenSignalIds.add(nearest.id)) {
        audioService.playSignalChime(
          turningGreen: false,
          junctionName: nearest.junctionName,
          distanceMeters: _distanceToNextSignalMeters,
          remainingSeconds: nearest.remainingSeconds,
        );
      }
    } else {
      _distanceToNextSignalMeters = 0;
    }

    NavigationStep? upcomingStep;
    int upcomingStepIdx = -1;
    for (int i = 0; i < _activeRoute!.steps.length; i++) {
      final step = _activeRoute!.steps[i];
      if (step.routeProgress >= progress - 0.01) {
        upcomingStep = step;
        upcomingStepIdx = i;
        break;
      }
    }
    if (upcomingStep == null && _activeRoute!.steps.isNotEmpty) {
      upcomingStepIdx = _activeRoute!.steps.length - 1;
      upcomingStep = _activeRoute!.steps.last;
    }
    _currentStep = upcomingStep;

    if (upcomingStep != null) {
      _distanceToNextManeuverMeters =
          SimulationService.calculateDistanceMeters(_vehiclePosition, upcomingStep.location).round();
      final dynamicGuidance = _buildTrafficAwareLaneGuidance(
        upcomingStep: upcomingStep,
        distToTurnMeters: _distanceToNextManeuverMeters,
      );
      _activeLaneGuidance = dynamicGuidance;
      _activeJunctionPreview =
          _distanceToNextManeuverMeters <= 380 ? dynamicGuidance : null;

      if (isInDriveMode && (_isLiveGpsTracking || _isSimulating)) {
        if (_distanceToNextManeuverMeters <= 75 &&
            _spokenManeuverKeys.add('now_$upcomingStepIdx')) {
          audioService.announceManeuver(
            upcomingStep.instruction,
            _distanceToNextManeuverMeters,
          );
        } else if (_distanceToNextManeuverMeters >= 200 &&
            _distanceToNextManeuverMeters <= 360 &&
            _spokenManeuverKeys.add('approach_$upcomingStepIdx')) {
          audioService.announceManeuver(
            upcomingStep.instruction,
            _distanceToNextManeuverMeters,
          );
        }
      }
    } else {
      _activeLaneGuidance = null;
      _activeJunctionPreview = null;
      _distanceToNextManeuverMeters = 0;
    }

    if (isInDriveMode && (_isLiveGpsTracking || _isSimulating)) {
      final upcomingToll = nextTollPlaza;
      if (upcomingToll != null &&
          upcomingToll.distanceMeters <= 800 &&
          _spokenTollIds.add(upcomingToll.plaza.id)) {
        audioService.announceTollAhead(
          upcomingToll.plaza.name,
          upcomingToll.distanceMeters,
        );
      }
    }

    SpeedCamera? upcomingCam;
    double camMinDist = double.infinity;
    for (final cam in _activeRoute!.speedCameras) {
      if (cam.routeProgress < progress - 0.02) continue;
      final dist = SimulationService.calculateDistanceMeters(_vehiclePosition, cam.location);
      if (dist < 650 && dist < camMinDist) {
        camMinDist = dist;
        upcomingCam = cam;
      }
    }

    if (upcomingCam != null) {
      _activeSpeedCameraAlert = upcomingCam;
      _distanceToCameraMeters = camMinDist.round();
      if (_spokenCameraIds.add(upcomingCam.id)) {
        audioService.playSpeedCameraWarning(
          upcomingCam.speedLimitKmH,
          _vehicleSpeedKmH,
          distanceMeters: _distanceToCameraMeters,
          cameraLabel: upcomingCam.type.displayLabel,
        );
      }
    } else {
      _activeSpeedCameraAlert = null;
      _distanceToCameraMeters = 0;
    }

    final speedChange = upcomingSpeedLimitChange;
    if (isInDriveMode &&
        speedChange != null &&
        speedChange.distanceMeters <= 320 &&
        _spokenSpeedLimitZoneIds.add(speedChange.zone.id)) {
      audioService.announceSpeedLimitChange(
        newLimitKmH: speedChange.zone.speedLimitKmH,
        distanceMeters: speedChange.distanceMeters,
        roadName: speedChange.zone.roadName,
      );
    }

    SpeedCamera? sectionCam;
    for (final cam in _activeRoute!.speedCameras) {
      if (cam.type == CameraType.sectionSpeed) {
        final dist = SimulationService.calculateDistanceMeters(_vehiclePosition, cam.location);
        if (dist < 700) {
          sectionCam = cam;
          _sectionRemainingMeters =
              max(120, (cam.sectionLengthMeters * 0.65).round() - (700 - dist).round());
          _sectionAverageSpeedKmH = max(38, (_vehicleSpeedKmH > 0 ? _vehicleSpeedKmH - 2 : 48));
          break;
        }
      }
    }
    _activeSectionSpeedCamera = sectionCam;

    RoadIncident? nearInc;
    int nearIncDist = 0;
    for (final inc in _activeRoute!.incidents) {
      if (inc.routeProgress < progress - 0.01) continue;
      final d = SimulationService.calculateDistanceMeters(_vehiclePosition, inc.location);
      if (d < 900) {
        nearInc = inc;
        nearIncDist = d.round();
        break;
      }
    }
    _activeIncidentAlert = nearInc;
    if (isInDriveMode && nearInc != null && nearIncDist <= 750) {
      if (nearInc.type.isDiversionOrClosure && _spokenDiversionIds.add(nearInc.id)) {
        audioService.announceDiversionAhead(
          title: nearInc.roadName.isNotEmpty ? nearInc.roadName : nearInc.type.label,
          detourInstruction: nearInc.detourInstruction,
          distanceMeters: nearIncDist,
          isClosure: nearInc.type == IncidentType.roadClosure,
        );
      } else if (!nearInc.type.isDiversionOrClosure &&
          nearIncDist <= 400 &&
          _spokenIncidentIds.add(nearInc.id)) {
        audioService.announceIncidentAhead(nearInc.type.label, nearIncDist);
      }
    }
  }

  void _analyzeLiveTrafficAtProgress(double progress) {
    final route = _activeRoute;
    if (route == null || route.segments.isEmpty) {
      _currentTrafficLevel = CongestionLevel.freeFlow;
      _aheadTrafficLevel = CongestionLevel.freeFlow;
      return;
    }

    final totalKm = route.segments.fold<double>(0.0, (acc, s) => acc + s.lengthKm);
    if (totalKm <= 0) {
      _currentTrafficLevel = route.segments.first.congestion;
      _aheadTrafficLevel = route.overallCongestion;
      return;
    }

    double accum = 0;
    CongestionLevel currentSeg = route.segments.first.congestion;
    CongestionLevel aheadWorst = CongestionLevel.freeFlow;
    final aheadLimit = (progress + 0.10).clamp(0.0, 1.0);

    for (final seg in route.segments) {
      final segStart = accum / totalKm;
      accum += seg.lengthKm;
      final segEnd = accum / totalKm;

      if (progress >= segStart && progress <= segEnd) {
        currentSeg = seg.congestion;
      }
      if (segEnd >= progress && segStart <= aheadLimit) {
        if (seg.congestion.index > aheadWorst.index) {
          aheadWorst = seg.congestion;
        }
      }
    }

    for (final inc in route.incidents) {
      if (inc.routeProgress >= progress - 0.01 && inc.routeProgress <= aheadLimit) {
        if (inc.type == IncidentType.accident || inc.type == IncidentType.laneClosure) {
          aheadWorst = CongestionLevel.heavy;
        } else if (aheadWorst == CongestionLevel.freeFlow) {
          aheadWorst = CongestionLevel.moderate;
        }
      }
    }

    _currentTrafficLevel = currentSeg;
    _aheadTrafficLevel = aheadWorst;
  }

  JunctionLaneGuidance? _buildTrafficAwareLaneGuidance({
    required NavigationStep upcomingStep,
    required int distToTurnMeters,
  }) {
    final instrLower = upcomingStep.instruction.toLowerCase();
    final isRightTurn = instrLower.contains('right');
    final isLeftTurn = instrLower.contains('left') && !instrLower.contains('slight');
    final isTollAhead = nextTollPlaza != null && nextTollPlaza!.distanceMeters <= 1200;
    final isHeavyAhead = _aheadTrafficLevel == CongestionLevel.heavy ||
        _aheadTrafficLevel == CongestionLevel.gridlock;
    final isModerateAhead = _aheadTrafficLevel == CongestionLevel.moderate;

    final base = upcomingStep.laneGuidance ??
        JunctionLaneGuidance(
          junctionId: 'DYN_${upcomingStep.roadName}',
          junctionTitle: upcomingStep.roadName.isNotEmpty ? upcomingStep.roadName : 'Corridor',
          instruction: upcomingStep.instruction,
          distanceToManeuverMeters: distToTurnMeters,
          diagramType: isRightTurn
              ? JunctionDiagramType.elevatedRampRight
              : (isLeftTurn
                  ? JunctionDiagramType.elevatedRampLeft
                  : JunctionDiagramType.multiLaneSplit),
          lanes: [
            LaneInfo(
              laneIndex: 0,
              type: isLeftTurn ? LaneType.leftOnly : LaneType.leftStraight,
              isRecommended: isLeftTurn,
              label: isLeftTurn ? 'Turn L' : 'Left',
            ),
            LaneInfo(
              laneIndex: 1,
              type: LaneType.straightOnly,
              isRecommended: !isLeftTurn && !isRightTurn,
              label: 'Express',
            ),
            LaneInfo(
              laneIndex: 2,
              type: LaneType.straightOnly,
              isRecommended: !isLeftTurn && !isRightTurn,
              label: 'Express',
            ),
            LaneInfo(
              laneIndex: 3,
              type: isRightTurn ? LaneType.rightOnly : LaneType.rightStraight,
              isRecommended: isRightTurn,
              label: isRightTurn ? 'Turn R' : 'Curb',
            ),
          ],
        );

    String dynamicInstruction = base.instruction;
    if (isTollAhead) {
      dynamicInstruction =
          "Toll Plaza ${nextTollPlaza!.distanceMeters} m · Use FASTag Express lanes";
    } else if (distToTurnMeters <= 450 && (isRightTurn || isLeftTurn)) {
      dynamicInstruction =
          "${distToTurnMeters}m · ${upcomingStep.instruction}${isHeavyAhead ? ' (Slow lane)' : ''}";
    } else if (isHeavyAhead) {
      dynamicInstruction = "Heavy traffic ahead · Keep in Express / Inner lanes";
    } else if (isModerateAhead) {
      dynamicInstruction = "Moderate flow · Maintain center-express lane";
    }

    final updatedLanes = base.lanes.map((lane) {
      bool rec = lane.isRecommended;
      String lbl = lane.label;

      if (isTollAhead) {
        rec = lane.type == LaneType.straightOnly;
        if (rec) lbl = "FASTag";
      } else if (distToTurnMeters > 500 && isHeavyAhead && !isRightTurn && !isLeftTurn) {
        if (lane.type == LaneType.straightOnly) {
          rec = true;
          lbl = "Express";
        } else if (lane.type == LaneType.rightStraight || lane.type == LaneType.leftStraight) {
          rec = false;
        }
      } else if (distToTurnMeters <= 500) {
        if (isRightTurn) {
          rec = lane.type == LaneType.rightOnly || lane.type == LaneType.rightStraight;
        } else if (isLeftTurn) {
          rec = lane.type == LaneType.leftOnly || lane.type == LaneType.leftStraight;
        }
      }

      return LaneInfo(
        laneIndex: lane.laneIndex,
        type: lane.type,
        isRecommended: rec,
        isBusOnly: lane.isBusOnly,
        isTidal: lane.isTidal,
        label: lbl,
      );
    }).toList();

    return JunctionLaneGuidance(
      junctionId: base.junctionId,
      junctionTitle: base.junctionTitle,
      instruction: dynamicInstruction,
      distanceToManeuverMeters: distToTurnMeters,
      diagramType: base.diagramType,
      lanes: updatedLanes,
    );
  }

  double get remainingDistanceKm {
    if (_activeRoute == null) return 0.0;
    return (_activeRoute!.totalDistanceKm * (1.0 - routeProgress))
        .clamp(0.0, _activeRoute!.totalDistanceKm);
  }

  int get remainingMinutes {
    if (_activeRoute == null) return 0;
    return max(1, (_activeRoute!.totalDurationMins * (1.0 - routeProgress)).ceil());
  }

  DateTime get estimatedArrivalTime => DateTime.now().add(Duration(minutes: remainingMinutes));

  List<NavigationRoute> get filteredRoutes {
    if (_searchQuery.trim().isEmpty || _isDirectionsMode) return _availableRoutes;
    final q = _searchQuery.toLowerCase();
    final matches = _availableRoutes.where((r) {
      return r.name.toLowerCase().contains(q) ||
          r.city.toLowerCase().contains(q) ||
          r.tagline.toLowerCase().contains(q) ||
          r.pois.any((p) => p.title.toLowerCase().contains(q));
    }).toList();
    return matches.isNotEmpty ? matches : _availableRoutes;
  }

  List<PoiMarker> get visiblePois {
    if (!_showPoisOverlay) return const [];
    final anchor = _lastCategorySearchCenter ?? _mapCenter;
    if (_selectedPoiCategory == null) {
      final combined = <PoiMarker>[];
      final seen = <String>{};
      for (final p in [...?_activeRoute?.pois, ..._nearbyExplorePois]) {
        if (seen.add(p.id)) combined.add(p);
      }
      return combined;
    }

    final cat = _selectedPoiCategory!;
    final radius = SpatialPoiPipelineService.getCategorySearchRadius(cat);
    bool matchesSelected(PoiCategory pCat) =>
        pCat == cat ||
        (cat == PoiCategory.gasStation && pCat == PoiCategory.chargingStation);

    final combined = <PoiMarker>[];
    final seen = <String>{};
    for (final p in _nearbyExplorePois) {
      if (matchesSelected(p.category) && seen.add(p.id)) combined.add(p);
    }
    if (_activeRoute != null) {
      for (final p in _activeRoute!.pois) {
        if (!matchesSelected(p.category)) continue;
        final withinSearchArea =
            SpatialPoiPipelineService.haversineDistanceMeters(anchor, p.location) <=
                radius * 1.5;
        if (withinSearchArea && seen.add(p.id)) {
          combined.add(p);
        }
      }
    }
    return SpatialPoiPipelineService.rankCandidates(
      combined,
      anchor,
      cat,
      routePolyline: _activeRoute?.allPoints,
    );
  }

  Future<void> selectPoiCategory(PoiCategory? cat) async {
    _categorySearchDebounce?.cancel();
    if (_pendingCategoryCompleter != null &&
        !_pendingCategoryCompleter!.isCompleted) {
      _pendingCategoryCompleter!.complete();
    }
    _pendingCategoryCompleter = null;
    _categoryRequestEpoch++;
    final int epoch = _categoryRequestEpoch;

    _selectedPoiCategory = cat;
    _showSearchThisAreaButton = false;
    if (cat == null) {
      _lastCategorySearchCenter = null;
      _lastCategorySearchZoom = null;
      _isLoadingCategoryPois = false;
      _poiRankScores = const {};
      notifyListeners();
      return;
    }

    if (cat == PoiCategory.transitHub) {
      _showTransitOverlay = true;
      _isLoadingTransitOverlay = true;
      _lastTransitBounds = _mapViewportBounds;
      unawaited(
        OsmOverpassService.fetchViewportTransitNetwork(
          _mapCenter,
          bounds: _mapViewportBounds,
        ).then((snap) {
          if (_isDisposed) return;
          _isLoadingTransitOverlay = false;
          if (snap.fetchSucceeded) {
            _mergeTransitSnapshot(snap);
          }
          notifyListeners();
        }).catchError((_) {
          if (!_isDisposed) {
            _isLoadingTransitOverlay = false;
            notifyListeners();
          }
        }),
      );
    }

    _showPoisOverlay = true;
    _isLoadingCategoryPois = true;
    _isSearchPanelExpanded = true;
    notifyListeners();

    final now = DateTime.now();
    final isRapidTap = _lastCategoryTapAt != null &&
        now.difference(_lastCategoryTapAt!).inMilliseconds < 250;
    _lastCategoryTapAt = now;

    if (isRapidTap) {
      final completer = Completer<void>();
      _pendingCategoryCompleter = completer;
      _categorySearchDebounce = Timer(const Duration(milliseconds: 120), () async {
        await _executeCategorySearch(cat, epoch);
        if (!completer.isCompleted) completer.complete();
      });
      return completer.future;
    }

    await _executeCategorySearch(cat, epoch);
  }

  Future<void> _executeCategorySearch(
    PoiCategory cat,
    int epoch, {
    bool forceRefresh = false,
    bool strictBoundsOnly = false,
  }) async {
    if (_isDisposed || _categoryRequestEpoch != epoch || _selectedPoiCategory != cat) {
      return;
    }

    try {
      // Anchor on the active map viewport center so searches work seamlessly BOTH
      // near the user's live GPS location AND at any random global location panned to.
      final anchor = _mapCenter;
      _lastCategorySearchCenter = anchor;
      _lastCategorySearchZoom = _currentZoom;

      final fetched = await SpatialPoiPipelineService.fetchAndRankPois(
        anchor: anchor,
        category: cat,
        bounds: _mapViewportBounds,
        strictBoundsOnly: strictBoundsOnly,
        routePolyline: _activeRoute?.allPoints,
        forceRefresh: forceRefresh,
        isCancelled: () =>
            _isDisposed || _categoryRequestEpoch != epoch || _selectedPoiCategory != cat,
      );

      if (_isDisposed ||
          _categoryRequestEpoch != epoch ||
          _selectedPoiCategory != cat) {
        return;
      }

      _nearbyExplorePois = fetched;
      final scored = SpatialPoiPipelineService.rankCandidatesWithScores(
        fetched,
        anchor,
        cat,
        routePolyline: _activeRoute?.allPoints,
      );
      _poiRankScores = {
        for (final entry in scored) entry.poi.id: entry.score,
      };

      // Focus camera nicely when top results lie slightly away from center
      if (!forceRefresh && fetched.isNotEmpty && !isInDriveMode) {
        final top = fetched.take(4).toList();
        double avgLat = 0;
        double avgLon = 0;
        for (final p in top) {
          avgLat += p.location.latitude;
          avgLon += p.location.longitude;
        }
        final centerFocus = LatLng(avgLat / top.length, avgLon / top.length);
        final distToFirst = SpatialPoiPipelineService.haversineDistanceMeters(
          anchor,
          fetched.first.location,
        );
        if (distToFirst > 600 || top.length == 1) {
          _cameraTarget = fetched.length == 1 ? fetched.first.location : centerFocus;
          _requestedZoom = distToFirst > 5000 ? 13.4 : 14.5;
          _cameraMoveRevision++;
          _ignoreAutoCameraRevision = _cameraMoveRevision;
          _lastCategorySearchZoom = _requestedZoom;
        }
      }
    } finally {
      if (!_isDisposed && _categoryRequestEpoch == epoch) {
        _isLoadingCategoryPois = false;
        notifyListeners();
      }
    }
  }

  Future<void> searchCurrentArea() async {
    final cat = _selectedPoiCategory;
    if (cat == null) return;
    _categorySearchDebounce?.cancel();
    _categoryRequestEpoch++;
    final int epoch = _categoryRequestEpoch;

    _showSearchThisAreaButton = false;
    _isLoadingCategoryPois = true;
    notifyListeners();

    await _executeCategorySearch(
      cat,
      epoch,
      forceRefresh: true,
      strictBoundsOnly: _mapViewportBounds != null,
    );
  }

  void selectPoi(PoiMarker? poi, {bool focusCamera = false}) {
    _poiEnrichEpoch++;
    _selectedPoi = poi;
    if (poi == null) {
      _isEnrichingPoi = false;
      notifyListeners();
      return;
    }
    if (focusCamera) {
      _cameraTarget = poi.location;
      _mapCenter = poi.location;
      _requestedZoom = max(_currentZoom, 16.0);
      _cameraMoveRevision++;
      _ignoreAutoCameraRevision = _cameraMoveRevision;
    }
    notifyListeners();
    _enrichSelectedPoi(poi);
  }

  Future<void> _enrichSelectedPoi(PoiMarker poi) async {
    final int epoch = ++_poiEnrichEpoch;
    _isEnrichingPoi = true;
    notifyListeners();

    try {
      final enriched = await PlaceEnrichmentService.enrichPoi(poi);
      if (_isDisposed || _poiEnrichEpoch != epoch || _selectedPoi?.id != poi.id) {
        return;
      }
      _selectedPoi = enriched;
      final idx = _nearbyExplorePois.indexWhere((p) => p.id == poi.id);
      if (idx != -1) {
        final updated = List<PoiMarker>.from(_nearbyExplorePois);
        updated[idx] = enriched;
        _nearbyExplorePois = updated;
      }
    } finally {
      if (!_isDisposed && _poiEnrichEpoch == epoch) {
        _isEnrichingPoi = false;
        notifyListeners();
      }
    }
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  void _handleLiveWsEvent(LiveWsEvent event) {
    if (_isDisposed) return;
    switch (event.type) {
      case LiveWsEventType.connectionChanged:
      case LiveWsEventType.pong:
        if (event.type == LiveWsEventType.connectionChanged &&
            _wsService.state == LiveWsConnectionState.connected) {
          _wsService.subscribeViewport(
            lat: _mapCenter.latitude,
            lng: _mapCenter.longitude,
            zoom: _currentZoom,
            bounds: _mapViewportBounds,
            signalIds: activeSignals.take(40).map((s) => s.id).toList(),
          );
        }
        notifyListeners();
        break;
      case LiveWsEventType.viewportSubscribed:
      case LiveWsEventType.signalSync:
        final hazardsRaw = event.payload['hazards'];
        if (hazardsRaw is List) {
          for (final raw in hazardsRaw) {
            if (raw is Map<String, dynamic>) {
              _ingestIncomingWsHazard(raw);
            }
          }
        }
        final signalsRaw = event.payload['signals'];
        if (signalsRaw is List && signalsRaw.isNotEmpty) {
          bool updated = false;
          for (final raw in signalsRaw) {
            if (raw is! Map<String, dynamic>) continue;
            final sid = raw['id']?.toString();
            final serverEpoch = (raw['server_epoch'] as num?)?.toInt() ?? event.serverEpochSec;
            if (sid != null && _citySignalsById.containsKey(sid)) {
              _citySignalsById[sid] = OsmOverpassService.resyncSignalToEpoch(
                _citySignalsById[sid]!,
                serverEpoch,
              );
              updated = true;
            }
          }
          if (updated) {
            _citySignals = _citySignalsById.values.toList();
            _syncCombinedSignalsToService();
            _updateSignalAndTelemetry();
            _invalidateSignalCache();
          }
        }
        _lastLiveSyncAt = DateTime.now();
        notifyListeners();
        break;
      case LiveWsEventType.hazardBroadcast:
        final rawHazard = event.payload['hazard'];
        if (rawHazard is Map<String, dynamic> && _ingestIncomingWsHazard(rawHazard)) {
          _lastLiveSyncAt = DateTime.now();
          if (_activeRoute != null) {
            _updateSignalAndTelemetry();
          }
          notifyListeners();
        }
        break;
      case LiveWsEventType.trafficDelta:
      case LiveWsEventType.transitUpdate:
        _lastLiveSyncAt = DateTime.now();
        notifyListeners();
        break;
    }
  }

  bool _ingestIncomingWsHazard(Map<String, dynamic> raw) {
    final id = (raw['id'] ?? '').toString().trim();
    final lat = (raw['lat'] as num?)?.toDouble();
    final lng = (raw['lng'] as num?)?.toDouble();
    if (id.isEmpty || lat == null || lng == null) return false;
    final alreadyExists = _exploreIncidents.any((e) => e.id == id) ||
        (_activeRoute?.incidents.any((e) => e.id == id) ?? false);
    if (alreadyExists) return false;

    final kindName = (raw['kind'] ?? '').toString().toLowerCase();
    final IncidentType incType = IncidentType.values.firstWhere(
      (t) => t.name.toLowerCase() == kindName || kindName.contains(t.name.toLowerCase()),
      orElse: () => IncidentType.roadClosure,
    );
    final inc = RoadIncident(
      id: id,
      type: incType,
      location: LatLng(lat, lng),
      description: (raw['description'] ?? raw['title'] ?? incType.label).toString(),
      reportedAt: DateTime.now(),
      confirmations: 1,
      routeProgress: 0.0,
    );
    if (_activeRoute != null) {
      _activeRoute = _activeRoute!.copyWith(
        incidents: [..._activeRoute!.incidents, inc],
      );
    } else {
      _exploreIncidents.add(inc);
    }
    return true;
  }

  void _sendWsTelemetryIfDue() {
    if (_wsService.state != LiveWsConnectionState.connected) return;
    final now = DateTime.now();
    if (_lastWsTelemetryAt != null &&
        now.difference(_lastWsTelemetryAt!).inMilliseconds < 1800) {
      return;
    }
    _lastWsTelemetryAt = now;
    _wsService.sendTelemetry(
      lat: _vehiclePosition.latitude,
      lng: _vehiclePosition.longitude,
      speedKmH: _vehicleSpeedKmH.toDouble(),
      heading: _vehicleHeading,
      routeId: _activeRoute?.id,
    );
  }

  @override
  void dispose() {
    _isDisposed = true;
    _searchDebounce?.cancel();
    _viewportDebounce?.cancel();
    _signalDebounce?.cancel();
    _buildings3DDebounce?.cancel();
    _categorySearchDebounce?.cancel();
    if (_pendingCategoryCompleter != null &&
        !_pendingCategoryCompleter!.isCompleted) {
      _pendingCategoryCompleter!.complete();
    }
    _liveSyncTimer?.cancel();
    _simTimer?.cancel();
    _speedZeroDecayTimer?.cancel();
    _gpsStreamSub?.cancel();
    unawaited(_wsSub?.cancel());
    unawaited(_wsService.dispose());
    audioService.detach();
    _signalService.dispose();
    super.dispose();
  }
}
