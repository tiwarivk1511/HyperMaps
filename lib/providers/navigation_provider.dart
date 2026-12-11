import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../models/building_3d.dart';
import '../models/lane_info.dart';
import '../models/navigation_route.dart';
import '../models/poi_marker.dart';
import '../models/road_incident.dart';
import '../models/speed_camera.dart';
import '../models/traffic_signal.dart';
import '../services/ai_copilot_service.dart';
import '../services/audio_guidance_service.dart';
import '../services/osm_overpass_service.dart';
import '../services/permissions_service.dart';
import '../services/routing_and_places_service.dart';
import '../services/simulation_service.dart';
import '../services/traffic_signal_service.dart';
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
  final PermissionsService permissionsService = PermissionsService();
  final AudioGuidanceService audioService = AudioGuidanceService();
  final TranslationService translationService = TranslationService();
  final Random _random = Random();

  // Default to clean Google Maps-style Explore Mode (NOT Drive Mode on startup)
  MapDisplayMode _mapMode = MapDisplayMode.browsing2D;
  MapDisplayMode get mapMode => _mapMode;

  MapTileStyle _mapTileStyle = MapTileStyle.cyberDark;
  MapTileStyle get mapTileStyle => _mapTileStyle;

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

  bool _showPoisOverlay = true;
  bool get showPoisOverlay => _showPoisOverlay;

  bool _showIncidentsOverlay = true;
  bool get showIncidentsOverlay => _showIncidentsOverlay;

  bool _showMapLayersSheet = false;
  bool get showMapLayersSheet => _showMapLayersSheet;

  bool _showDirectionsStepsSheet = false;
  bool get showDirectionsStepsSheet => _showDirectionsStepsSheet;

  bool _showIncidentPicker = false;
  bool get showIncidentPicker => _showIncidentPicker;

  // Routes & A-to-B Directions Planner (empty until user requests Directions)
  List<NavigationRoute> _availableRoutes = [];
  List<NavigationRoute> get availableRoutes => _availableRoutes;

  NavigationRoute? _activeRoute;
  NavigationRoute? get activeRoute => _activeRoute;

  List<LatLng> _cachedRoutePoints = [];
  List<LatLng> get routePoints => _cachedRoutePoints;

  TravelMode _travelMode = TravelMode.drive;
  TravelMode get travelMode => _travelMode;

  bool _avoidTolls = false;
  bool get avoidTolls => _avoidTolls;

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

  PlaceSuggestion? _searchedPlacePin;
  PlaceSuggestion? get searchedPlacePin => _searchedPlacePin;

  Timer? _searchDebounce;
  Timer? _viewportDebounce;

  // Real OSM Viewport Data (3D Buildings, Explore Signals, Explore POIs, Explore Incidents)
  LatLng _mapCenter = const LatLng(28.6129, 77.2295);
  LatLng get mapCenter => _mapCenter;

  double _currentZoom = 15.2;
  double get currentZoom => _currentZoom;

  List<Building3DFootprint> _buildings3D = [];
  List<Building3DFootprint> get buildings3D => _buildings3D;

  List<PoiMarker> _nearbyExplorePois = [];
  final List<RoadIncident> _exploreIncidents = [];

  List<RoadIncident> get visibleIncidents {
    if (!_showIncidentsOverlay) return const [];
    return _activeRoute?.incidents ?? _exploreIncidents;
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

  // Live Signals (ALL signals + upcoming signals strictly ahead)
  List<TrafficSignalNode> get activeSignals => _signalService.activeSignals;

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

  // Live Road Incidents
  RoadIncident? _activeIncidentAlert;
  RoadIncident? get activeIncidentAlert => _activeIncidentAlert;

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

  NavigationProvider() {
    translationService.setListener(() => notifyListeners());
    audioService.attach(
      translationService: translationService,
      onAnnouncement: () => notifyListeners(),
    );
    _initExploreData();
  }

  String tr(String englishText) => translationService.tr(englishText);

  Future<void> setLanguage(String langCode) async {
    await translationService.setLanguage(langCode);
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
    // Start in clean Google Maps Explore Mode with real OSM signals & 3D buildings
    _mapMode = MapDisplayMode.browsing2D;
    _activeRoute = null;
    _availableRoutes = [];
    _cachedRoutePoints = [];
    _cameraTarget = _mapCenter;
    _refreshViewportOsmData(_mapCenter, _currentZoom);
    if (!permissionsService.isTestEnvironment) {
      _bootstrapPermissionsAndLocation();
    }
  }

  Future<void> _bootstrapPermissionsAndLocation() async {
    await permissionsService.checkAllPermissions();
    if (_isDisposed) return;

    if (permissionsService.hasLocationPermission) {
      await locateUserPosition(moveCamera: true);
    }

    if (!permissionsService.allPermissionsGranted && !_isDisposed) {
      _showPermissionsDialog = true;
    }
    notifyListeners();
  }

  void openPermissionsDialog() {
    _showPermissionsDialog = true;
    notifyListeners();
  }

  void dismissPermissionsDialog() {
    _showPermissionsDialog = false;
    notifyListeners();
  }

  Future<void> requestSinglePermission(AppPermissionType type) async {
    _isRequestingPermissions = true;
    notifyListeners();
    try {
      final status = await permissionsService.requestPermission(type);
      if (type == AppPermissionType.location && status.isGranted) {
        await locateUserPosition(moveCamera: true);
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
      }
      if (permissionsService.allPermissionsGranted) {
        _showPermissionsDialog = false;
        audioService.announce(
          "All navigation permissions granted. Live GPS & alerts active.",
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
    _vehiclePosition = pos;
    _originPlace = PlaceSuggestion(
      id: "LIVE_GPS",
      title: "My Live Location",
      subtitle: "${pos.latitude.toStringAsFixed(4)}, ${pos.longitude.toStringAsFixed(4)}",
      location: pos,
      categoryLabel: "GPS",
    );

    if (_activeRoute == null) {
      _mapCenter = pos;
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

  Future<void> _refreshViewportOsmData(LatLng center, double zoom) async {
    if (_isDisposed) return;

    final futures = <Future<void>>[];

    if (_activeRoute == null && _showSignalsOverlay) {
      futures.add(
        OsmOverpassService.fetchViewportTrafficSignals(center).then((signals) {
          if (_isDisposed || _activeRoute != null) return;
          if (signals.isNotEmpty) {
            _signalService.initializeSignals(signals, () {
              notifyListeners();
            });
            notifyListeners();
          }
        }),
      );
    }

    if (_show3DBuildings && zoom >= 14.0) {
      futures.add(
        OsmOverpassService.fetch3DBuildings(center).then((buildings) {
          if (_isDisposed) return;
          _buildings3D = buildings;
          notifyListeners();
        }),
      );
    }

    await Future.wait(futures);
  }

  void onMapCameraChanged(LatLng center, double zoom) {
    _mapCenter = center;
    _currentZoom = zoom;
    if (_isSimulating) return;

    _viewportDebounce?.cancel();
    _viewportDebounce = Timer(const Duration(milliseconds: 550), () {
      _refreshViewportOsmData(center, zoom);
    });
  }

  void _loadRoute(NavigationRoute route, {bool resetMode = true}) {
    _activeRoute = route;
    _cachedRoutePoints = route.allPoints;
    _currentPointIndex = 0;
    if (_cachedRoutePoints.isNotEmpty) {
      _vehiclePosition = _cachedRoutePoints.first;
      _cameraTarget = _cachedRoutePoints.first;
      _vehicleHeading = _cachedRoutePoints.length > 1
          ? SimulationService.calculateBearing(_cachedRoutePoints[0], _cachedRoutePoints[1])
          : 0.0;
    }
    _vehicleSpeedKmH = 0;
    _activeSpeedCameraAlert = null;
    _activeSectionSpeedCamera = null;
    _activeIncidentAlert = null;
    _selectedPoi = null;

    if (resetMode) {
      _mapMode = MapDisplayMode.routeSelection;
    }

    _signalService.initializeSignals(route.trafficSignals, () {
      _updateSignalAndTelemetry();
      notifyListeners();
    });

    _aiInsight = AiCopilotService.analyzeRoute(route, _availableRoutes);
    _updateSignalAndTelemetry();
    _requestedZoom = 14.0;
    _cameraMoveRevision++;

    if (_show3DBuildings && _cachedRoutePoints.isNotEmpty) {
      OsmOverpassService.fetch3DBuildings(_cachedRoutePoints.first).then((b) {
        if (!_isDisposed) {
          _buildings3D = b;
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
      _buildings3D = [];
    }
    notifyListeners();
  }

  void toggleTrafficOverlay() {
    _showTrafficOverlay = !_showTrafficOverlay;
    notifyListeners();
  }

  void toggleSignalsOverlay() {
    _showSignalsOverlay = !_showSignalsOverlay;
    if (_showSignalsOverlay && _activeRoute == null) {
      _refreshViewportOsmData(_mapCenter, _currentZoom);
    }
    notifyListeners();
  }

  void toggleCamerasOverlay() {
    _showCamerasOverlay = !_showCamerasOverlay;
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
      _showIncidentPicker = false;
    }
    notifyListeners();
  }

  void toggleDirectionsStepsSheet() {
    _showDirectionsStepsSheet = !_showDirectionsStepsSheet;
    if (_showDirectionsStepsSheet) {
      _showMapLayersSheet = false;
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
    _cameraTarget = place.location;
    _mapCenter = place.location;
    _requestedZoom = 15.6;
    _cameraMoveRevision++;

    _selectedPoi = PoiMarker(
      id: place.id,
      title: place.title,
      address: place.subtitle,
      location: place.location,
      category: PoiCategory.restArea,
      icon: Icons.location_on_rounded,
      color: AppTheme.cyberBlue,
      badgeText: place.categoryLabel,
      rating: 4.6,
      reviewCount: 120,
      isOpenNow: true,
      openHours: 'Google/OSM Verified',
      amenities: [
        place.categoryLabel,
        '${place.location.latitude.toStringAsFixed(4)}, ${place.location.longitude.toStringAsFixed(4)}',
      ],
    );

    _refreshViewportOsmData(place.location, _requestedZoom);
    notifyListeners();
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
        location: poi.location,
        categoryLabel: poi.category.name,
      ),
    );
  }

  Future<void> planCustomRoute({bool preferShortest = false}) async {
    _isRoutingBusy = true;
    notifyListeners();

    final waypoints = <LatLng>[
      _originPlace.location,
      ..._pitStops.map((p) => p.location),
      _destinationPlace.location,
    ];

    final routes = await RoutingAndPlacesService.calculateRoutes(
      waypoints: waypoints,
      originName: _originPlace.title,
      destinationName: _destinationPlace.title,
      travelMode: _travelMode,
      avoidTolls: _avoidTolls,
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
      pauseDriveSimulation();
      _loadRoute(chosen, resetMode: true);
    }
    notifyListeners();
  }

  void clearRouteToExplore() {
    _pitStops.clear();
    _isDirectionsMode = false;
    _activeRoute = null;
    _availableRoutes = [];
    _cachedRoutePoints = [];
    _aiInsight = null;
    _upcomingSignals = [];
    _currentStep = null;
    _activeLaneGuidance = null;
    _activeJunctionPreview = null;
    _activeSpeedCameraAlert = null;
    _activeSectionSpeedCamera = null;
    _activeIncidentAlert = null;
    _showDirectionsStepsSheet = false;
    _showAllSignalsBoard = false;
    pauseDriveSimulation();
    _mapMode = MapDisplayMode.browsing2D;
    _refreshViewportOsmData(_mapCenter, _currentZoom);
    notifyListeners();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _searchDebounce?.cancel();
    if (query.trim().isEmpty) {
      _placeSuggestions = RoutingAndPlacesService.builtInGlobalPlaces.take(6).toList();
      _isSearchingPlaces = false;
      notifyListeners();
      return;
    }

    _isSearchingPlaces = true;
    notifyListeners();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      final results = await RoutingAndPlacesService.searchPlaces(
        query,
        proximityCenter: _mapCenter,
      );
      if (_isDisposed) return;
      _placeSuggestions = results;
      _isSearchingPlaces = false;
      notifyListeners();
    });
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
            startDriveSimulation();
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
    final newIncident = RoadIncident(
      id: "INC_${DateTime.now().millisecondsSinceEpoch}",
      type: type,
      location: _activeRoute != null ? _vehiclePosition : _mapCenter,
      description: "${type.label} · Live report",
      reportedAt: DateTime.now(),
      confirmations: 1,
      routeProgress: routeProgress,
    );
    if (_activeRoute != null) {
      final updated = [..._activeRoute!.incidents, newIncident];
      _activeRoute = _activeRoute!.copyWith(incidents: updated);
    } else {
      _exploreIncidents.add(newIncident);
    }
    _showIncidentPicker = false;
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
    }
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

  void startDriveSimulation() {
    if (_activeRoute == null) return;
    if (_currentPointIndex >= _cachedRoutePoints.length - 1) {
      _currentPointIndex = 0;
      _vehiclePosition = _cachedRoutePoints.first;
    }
    _isSimulating = true;
    _isSearchPanelExpanded = false;
    _is3DTiltEnabled = true;
    _mapMode = MapDisplayMode.drive3DPerspective;
    _cameraTarget = _vehiclePosition;
    _requestedZoom = 16.5;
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
    if (_activeRoute == null) return;
    final progress = routeProgress;

    final aheadSignals = _signalService.activeSignals
        .where((s) => s.routeProgress >= progress - 0.005)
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
      }
    } else {
      _distanceToNextSignalMeters = 0;
    }

    NavigationStep? upcomingStep;
    for (final step in _activeRoute!.steps) {
      if (step.routeProgress >= progress - 0.01) {
        upcomingStep = step;
        break;
      }
    }
    upcomingStep ??= _activeRoute!.steps.isNotEmpty ? _activeRoute!.steps.last : null;
    _currentStep = upcomingStep;

    if (upcomingStep != null) {
      _distanceToNextManeuverMeters =
          SimulationService.calculateDistanceMeters(_vehiclePosition, upcomingStep.location).round();
      if (upcomingStep.laneGuidance != null && _distanceToNextManeuverMeters <= 950) {
        _activeLaneGuidance = upcomingStep.laneGuidance;
        _activeJunctionPreview =
            _distanceToNextManeuverMeters <= 380 ? upcomingStep.laneGuidance : null;
      } else {
        _activeLaneGuidance = upcomingStep.laneGuidance;
        _activeJunctionPreview = null;
      }
    } else {
      _activeLaneGuidance = null;
      _activeJunctionPreview = null;
      _distanceToNextManeuverMeters = 0;
    }

    SpeedCamera? upcomingCam;
    double camMinDist = double.infinity;
    for (final cam in _activeRoute!.speedCameras) {
      if (cam.routeProgress < progress - 0.02) continue;
      final dist = SimulationService.calculateDistanceMeters(_vehiclePosition, cam.location);
      if (dist < 450 && dist < camMinDist) {
        camMinDist = dist;
        upcomingCam = cam;
      }
    }

    if (upcomingCam != null && upcomingCam.id != _activeSpeedCameraAlert?.id) {
      _activeSpeedCameraAlert = upcomingCam;
      _distanceToCameraMeters = camMinDist.round();
      audioService.playSpeedCameraWarning(upcomingCam.speedLimitKmH, _vehicleSpeedKmH);
    } else if (upcomingCam == null) {
      _activeSpeedCameraAlert = null;
      _distanceToCameraMeters = 0;
    } else {
      _distanceToCameraMeters = camMinDist.round();
    }

    SpeedCamera? sectionCam;
    for (final cam in _activeRoute!.speedCameras) {
      if (cam.type == CameraType.sectionSpeed) {
        final dist = SimulationService.calculateDistanceMeters(_vehiclePosition, cam.location);
        if (dist < 600) {
          sectionCam = cam;
          _sectionRemainingMeters =
              max(120, (cam.sectionLengthMeters * 0.65).round() - (600 - dist).round());
          _sectionAverageSpeedKmH = max(38, (_vehicleSpeedKmH > 0 ? _vehicleSpeedKmH - 2 : 48));
          break;
        }
      }
    }
    _activeSectionSpeedCamera = sectionCam;

    RoadIncident? nearInc;
    for (final inc in _activeRoute!.incidents) {
      if (inc.routeProgress < progress - 0.01) continue;
      final d = SimulationService.calculateDistanceMeters(_vehiclePosition, inc.location);
      if (d < 350) {
        nearInc = inc;
        break;
      }
    }
    _activeIncidentAlert = nearInc;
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
    final combined = <PoiMarker>[];
    final seen = <String>{};
    for (final p in [...?_activeRoute?.pois, ..._nearbyExplorePois]) {
      if (seen.add(p.id)) combined.add(p);
    }
    if (_selectedPoiCategory == null) return combined;
    return combined.where((p) => p.category == _selectedPoiCategory).toList();
  }

  Future<void> selectPoiCategory(PoiCategory? cat) async {
    _selectedPoiCategory = cat;
    notifyListeners();
    if (cat != null) {
      final fetched = await OsmOverpassService.fetchNearbyPois(_mapCenter, cat);
      if (!_isDisposed && fetched.isNotEmpty) {
        _nearbyExplorePois = fetched;
        notifyListeners();
      }
    }
  }

  void selectPoi(PoiMarker? poi) {
    _selectedPoi = poi;
    notifyListeners();
  }

  @override
  void notifyListeners() {
    if (!_isDisposed) {
      super.notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _searchDebounce?.cancel();
    _viewportDebounce?.cancel();
    _simTimer?.cancel();
    audioService.detach();
    _signalService.dispose();
    super.dispose();
  }
}
