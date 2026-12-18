import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum MapProviderEngine {
  googleMaps,
  amapGaode,
  baiduMaps,
  openStreetMap,
}

extension MapProviderEngineMeta on MapProviderEngine {
  String get displayName {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return "Google Maps";
      case MapProviderEngine.amapGaode:
        return "Amap (Gaode)";
      case MapProviderEngine.baiduMaps:
        return "Baidu Maps";
      case MapProviderEngine.openStreetMap:
        return "OpenStreetMap";
    }
  }

  String get shortLabel {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return "Google";
      case MapProviderEngine.amapGaode:
        return "Amap";
      case MapProviderEngine.baiduMaps:
        return "Baidu";
      case MapProviderEngine.openStreetMap:
        return "OSM";
    }
  }

  String get nativeBadge {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return "G";
      case MapProviderEngine.amapGaode:
        return "高德";
      case MapProviderEngine.baiduMaps:
        return "百度";
      case MapProviderEngine.openStreetMap:
        return "OSM";
    }
  }

  String get capabilitiesSubtitle {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return "Global Detailed Mapping · Live Traffic · Reviews";
      case MapProviderEngine.amapGaode:
        return "Gaode Precision · Real-Time Traffic · DiDi Ride";
      case MapProviderEngine.baiduMaps:
        return "City Transit · Metro Schedules · Local Spots";
      case MapProviderEngine.openStreetMap:
        return "Open Vector 3D Buildings · Community Telemetry";
    }
  }

  Color get accentColor {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return const Color(0xFF4285F4);
      case MapProviderEngine.amapGaode:
        return const Color(0xFF00B2FF);
      case MapProviderEngine.baiduMaps:
        return const Color(0xFF3385FF);
      case MapProviderEngine.openStreetMap:
        return const Color(0xFF10B981);
    }
  }

  IconData get icon {
    switch (this) {
      case MapProviderEngine.googleMaps:
        return Icons.public_rounded;
      case MapProviderEngine.amapGaode:
        return Icons.navigation_rounded;
      case MapProviderEngine.baiduMaps:
        return Icons.directions_subway_rounded;
      case MapProviderEngine.openStreetMap:
        return Icons.layers_rounded;
    }
  }
}

enum TransitLineType {
  walk,
  metro,
  train,
  lightRail,
  bus,
}

extension TransitLineTypeMeta on TransitLineType {
  String get label {
    switch (this) {
      case TransitLineType.walk:
        return "Walk";
      case TransitLineType.metro:
        return "Metro";
      case TransitLineType.train:
        return "Train";
      case TransitLineType.lightRail:
        return "Rapid Rail";
      case TransitLineType.bus:
        return "Express Bus";
    }
  }

  IconData get icon {
    switch (this) {
      case TransitLineType.walk:
        return Icons.directions_walk_rounded;
      case TransitLineType.metro:
        return Icons.subway_rounded;
      case TransitLineType.train:
        return Icons.train_rounded;
      case TransitLineType.lightRail:
        return Icons.tram_rounded;
      case TransitLineType.bus:
        return Icons.directions_bus_rounded;
    }
  }
}

class TransitNetworkLine {
  final String id;
  final String name;
  final String code;
  final Color color;
  final TransitLineType type;
  final List<LatLng> polyline;

  const TransitNetworkLine({
    required this.id,
    required this.name,
    required this.code,
    required this.color,
    required this.type,
    required this.polyline,
  });
}

class TransitDeparture {
  final String lineName;
  final String lineCode;
  final Color lineColor;
  final TransitLineType type;
  final String direction;
  final int departsInMins;
  final String departureTimeText;
  final String platform;
  final String frequencyText;
  final String crowdingLevel;

  const TransitDeparture({
    required this.lineName,
    required this.lineCode,
    required this.lineColor,
    required this.type,
    required this.direction,
    required this.departsInMins,
    required this.departureTimeText,
    required this.platform,
    required this.frequencyText,
    this.crowdingLevel = "Moderate",
  });
}

class TransitLeg {
  final TransitLineType type;
  final String lineName;
  final String lineCode;
  final Color lineColor;
  final String fromStation;
  final String toStation;
  final int stopsCount;
  final int durationMins;
  final String departureTime;
  final String arrivalTime;
  final String platform;
  final List<LatLng> polyline;

  const TransitLeg({
    required this.type,
    required this.lineName,
    required this.lineCode,
    required this.lineColor,
    required this.fromStation,
    required this.toStation,
    required this.stopsCount,
    required this.durationMins,
    required this.departureTime,
    required this.arrivalTime,
    this.platform = "Platform 1",
    this.polyline = const [],
  });
}

class TransitRouteOption {
  final String id;
  final String summaryTitle;
  final int totalDurationMins;
  final int walkMins;
  final String fareText;
  final int nextDepartureMins;
  final int transfersCount;
  final String providerTag;
  final List<TransitLeg> legs;

  const TransitRouteOption({
    required this.id,
    required this.summaryTitle,
    required this.totalDurationMins,
    required this.walkMins,
    required this.fareText,
    required this.nextDepartureMins,
    required this.transfersCount,
    required this.providerTag,
    required this.legs,
  });

  List<LatLng> get allPoints => legs.expand((l) => l.polyline).toList();
}

class RideHailingOption {
  final String id;
  final String providerName;
  final String vehicleTier;
  final int etaPickupMins;
  final int tripDurationMins;
  final String fareEstimateText;
  final String? surgeLabel;
  final Color accentColor;
  final IconData icon;
  final String note;
  final String deepLinkUrl;

  const RideHailingOption({
    required this.id,
    required this.providerName,
    required this.vehicleTier,
    required this.etaPickupMins,
    required this.tripDurationMins,
    required this.fareEstimateText,
    this.surgeLabel,
    required this.accentColor,
    required this.icon,
    required this.note,
    required this.deepLinkUrl,
  });
}
