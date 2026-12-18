# HyperMaps

Global real-time navigation, live traffic & signal countdowns, architectural 3D city rendering, multi-modal transit routing, and geospatial POI discovery built with Flutter and OpenStreetMap / OSRM / Overpass APIs (plus an optional FastAPI + PostGIS geospatial backend).

## Key Features

- **GeoJSON & Polydata Live Traffic Signals**
  - Discovers real OpenStreetMap (`highway=traffic_signals`) nodes across the visible viewport, **entire district & neighboring cities** (`OsmOverpassService.fetchDistrictAndNearbySignals`), and along active routes (`fetchRouteSignalsAlongPolyline`), strictly filtering out interior residential/colony lanes so only major arterial intersections (`motorway`, `trunk`, `primary`, `secondary`, `tertiary`, and `_link`s) are shown.
  - Emits and parses RFC-7946 GeoJSON `FeatureCollection`s combining road corridor `LineString`s, road-aligned junction stop-zone `Polygon`s, and live `Point` countdown features (`TrafficSignalNode`).
  - Displays real-time 1-second ticking countdown timers, Green Wave speed advisories, 3-bulb signal heads, road-aligned green movement flow arrows, and independent **Left / Thru / Right** directional movement permission icons across `MapCanvas`, `SignalCountdownCard`, `AllSignalsDrawer`, and `DriveSimulationBar`.
  - Cumulatively caches and merges signals across map swipes, pans, and zooms, keeping both city-wide and on-route signals visible simultaneously during navigation.

- **Full-Map Architectural 3D Layout Mode**
  - Fetches OSM building footprints across the active viewport (`out geom 1400`) and accumulates them cumulatively (`_buildings3DById`) across swipes so 3D buildings render across the entire map rather than isolated patches.
  - Renders extruded 2.5D buildings in `_Buildings3DPainter` (`zoom >= 12.8`) with material-aware palettes (glass towers, civic/transit structures, residential blocks), Lambertian directional sun shading, dual-stage ambient occlusion & cast shadows, clipped floor slabs/lit windows, roof parapets, and rooftop penthouses.

- **Transit Mode (Metro, Light Rail & Train Networks)**
  - Fetches live OSM railway/subway/light-rail tracks and transit stations (`OsmOverpassService.fetchViewportTransitNetwork`), rendering elevated 3D-styled colored transit lines and interactive station markers with live departure schedules.
  - Supports dedicated multi-modal **Transit** route planning (`TravelMode.transit`) with walk + rail legs, fares, transfers, and quick toggles from `MapLayersSheet`, `SearchAndRoutePanel`, and the map quick-feature bar.

- **Turn-by-Turn Drive Mode, Safety Radar & HUD**
  - Live GPS tracking and route simulation (`1x`–`8x`), dynamic lane guidance, junction zoom previews, toll plaza alerts, speed cameras (fixed, red-light, section, hidden), speed limit zones, road diversions/closures with detour rerouting, and high-contrast Windshield Mirror HUD (`HudOverlay`) + TTS voice guidance.
  - Multi-style map tiles (`Cyber Dark`, `Street / Clean`, `Satellite`, `Terrain`) with deep zoom support and multi-language translation (`TranslationService`).

- **Two-Stage Spatial POI Search & AI Co-Pilot**
  - Searches real-world places, addresses, and categories (`EV Charging`, `Fuel`, `Parking`, `Restaurants`, `Hospitals`, `Attractions`, `Metro & Trains`) with GeoJSON polygon footprints, Bayesian prominence/detour ranking (`SpatialPoiPipelineService`), `Search this area` bounds filtering, and natural-language AI Co-Pilot commands (`AiCopilotService`).

## Project Structure

```text
hyper_maps/
├── lib/
│   ├── main.dart                          # App entry point (HyperMapsApp)
│   ├── models/                            # Route, signal, POI, incident, radar, toll, 3D building & transit models
│   ├── providers/navigation_provider.dart # Central navigation, telemetry, GeoJSON/Polydata & map state
│   ├── services/                          # Overpass, OSRM/Nominatim/Photon routing, signal ticks, TTS, simulation
│   └── ui/
│       ├── screens/main_navigation_screen.dart
│       ├── theme/app_theme.dart
│       └── widgets/                       # MapCanvas, SignalCountdownCard, SearchAndRoutePanel, drawers & HUD
├── backend/                               # Optional FastAPI + PostGIS nearby-places spatial API
│   ├── app/                               # main.py, db.py, cache.py, ranking.py, models.py
│   ├── migrations/                        # SQL schema migrations
│   └── tests/                             # Spatial API pytest suite
└── test/                                  # Flutter widget & unit tests
```

## Getting Started

### Prerequisites
- Flutter SDK (tested on `3.50.1` / Dart `^3.14.0`)
- Optional for backend: Python 3.11+ and PostgreSQL/PostGIS

### Run the Flutter App

```bash
flutter pub get
flutter run
```

To target Windows desktop or Web directly:

```bash
flutter run -d windows
flutter run -d chrome
```

### Run Tests & Static Analysis

```bash
flutter analyze
flutter test
```

### Optional Spatial Backend (`backend/`)

```bash
cd backend
pip install -r requirements.txt
uvicorn app.main:app --reload
```

Run backend tests:

```bash
pytest backend/tests/
```
