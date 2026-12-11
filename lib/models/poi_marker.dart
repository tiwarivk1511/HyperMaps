import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

enum PoiCategory {
  chargingStation,
  gasStation,
  trafficSignal,
  speedCamera,
  restArea,
  parking,
  restaurant,
  hospital,
  transitHub,
}

class PoiMarker {
  final String id;
  final String title;
  final String address;
  final LatLng location;
  final PoiCategory category;
  final IconData icon;
  final Color color;
  final String? badgeText;
  final double rating;
  final int reviewCount;
  final bool isOpenNow;
  final String openHours;
  final String phone;
  final List<String> amenities;

  const PoiMarker({
    required this.id,
    required this.title,
    required this.address,
    required this.location,
    required this.category,
    required this.icon,
    required this.color,
    this.badgeText,
    this.rating = 4.6,
    this.reviewCount = 320,
    this.isOpenNow = true,
    this.openHours = "Open 24 Hours",
    this.phone = "+1-800-555-0199",
    this.amenities = const [],
  });
}
