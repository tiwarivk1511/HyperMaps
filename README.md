# HyperMaps

Global real-time navigation, live traffic & signal countdowns, architectural 3D city rendering, multi-modal transit routing, and geospatial POI discovery built with Flutter and OpenStreetMap / OSRM / Overpass APIs (plus an optional FastAPI + PostGIS geospatial backend).

---

## 🖥️ System Requirements & Minimum Configurations

To install and run **HyperMaps** smoothly on Windows PC, your system should meet or exceed the following specifications:

| Component | Minimum Requirements | Recommended Specifications |
| :--- | :--- | :--- |
| **Operating System** | Windows 10 (64-bit, Version 1809+) | Windows 11 (64-bit, latest build) |
| **Processor (CPU)** | Dual-core Intel Core i3 / AMD Ryzen 3 (2.0 GHz) | Quad-core Intel Core i5 / AMD Ryzen 5 or higher |
| **System Memory (RAM)** | 4 GB RAM | 8 GB RAM or higher |
| **Graphics (GPU)** | DirectX 11 / OpenGL 3.3 compatible GPU | Intel Iris Xe / NVIDIA GeForce / AMD Radeon GPU with updated drivers |
| **Storage** | 250 MB free disk space | 1 GB free disk space (for map tile caching) |
| **Network** | Broadband Internet Connection | High-speed Internet for live OSM tiles, Overpass signals, OSRM routing & TTS |
| **Audio** | Audio output device (for Voice Navigation & TTS) | Speakers or Headset |

---

## 💻 WinGet & CLI Installation Commands

You can download and install **HyperMaps** directly from the Windows Terminal / PowerShell CLI using **WinGet**:

### Option 1: Direct WinGet Manifest Installation (Online)
Run this command in PowerShell or Windows Terminal to install directly from the remote repository manifest:
```powershell
winget install --manifest https://raw.githubusercontent.com/tiwarivk1511/HyperMaps/main/tools/winget/HyperMaps.yaml
```

### Option 2: Local Manifest Installation (from Repository Root)
If you have cloned the repository, run:
```powershell
winget install --manifest tools/winget/HyperMaps.yaml
```

### Option 3: One-Liner PowerShell Download & Silent Install (`.msi`)
Download the `.msi` installer binary and trigger silent installation in one command:
```powershell
powershell -Command "Invoke-WebRequest -Uri 'https://github.com/tiwarivk1511/HyperMaps/raw/main/dist/HyperMaps-v1.0.0.msi' -OutFile 'HyperMaps-v1.0.0.msi'; msiexec /i HyperMaps-v1.0.0.msi /qb"
```

---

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

---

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
├── tools/                                 # Build & installer scripts
│   ├── inno_setup.iss                     # Inno Setup compiler configuration
│   ├── build_installer.ps1                # Inno Setup .exe installer generator script
│   ├── hyper_maps.wxs                     # WiX Toolset XML configuration for MSI package
│   ├── setup_wix.ps1                      # WiX standalone binaries downloader
│   ├── build_msi.ps1                      # WiX .msi installer generator script
│   └── winget/
│       └── HyperMaps.yaml                 # WinGet package manifest specification
├── backend/                               # Optional FastAPI + PostGIS nearby-places spatial API
│   ├── app/                               # main.py, db.py, cache.py, ranking.py, models.py
│   ├── migrations/                        # SQL schema migrations
│   └── tests/                             # Spatial API pytest suite
└── test/                                  # Flutter widget & unit tests
```

---

## Getting Started

### Prerequisites
- Flutter SDK (tested on `3.50.1` / Dart `^3.14.0`)
- Visual Studio 2022 / 2026 with "Desktop development with C++" workload (for Windows desktop build)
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

---

## 📦 Windows PC Build & Installer Generation

### 1. Build Standalone Windows Executable
To generate the release executable and dependencies:
```bash
flutter build windows --release
```
The output directory will be created at: `build/windows/x64/runner/Release/`

### 2. Generate Installable Windows Setup (`.exe` Installer)
To compile the single-file setup installer (`HyperMaps-Setup-v1.0.0.exe`):

```powershell
powershell -ExecutionPolicy Bypass -File "tools/build_installer.ps1"
```
The output setup installer file will be generated at:
`dist/HyperMaps-Setup-v1.0.0.exe`

### 3. Generate Windows Installer Package (`.msi` Package)
To compile the official Windows Installer MSI package (`HyperMaps-v1.0.0.msi`):

```powershell
powershell -ExecutionPolicy Bypass -File "tools/build_msi.ps1"
```
The output MSI package file will be generated at:
`dist/HyperMaps-v1.0.0.msi`

---

## Run Tests & Static Analysis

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
