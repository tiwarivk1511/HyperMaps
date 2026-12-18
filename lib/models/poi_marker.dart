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
  attraction,
}

class PoiReview {
  final String author;
  final double rating;
  final String timeAgo;
  final String comment;
  final String source;

  const PoiReview({
    required this.author,
    required this.rating,
    required this.timeAgo,
    required this.comment,
    this.source = 'Local Guide',
  });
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
  final String website;
  final String email;
  final String operatorName;
  final String specialty;
  final List<String> amenities;
  final List<PoiReview> reviews;
  final List<String> transitDepartures;
  final List<LatLng> polygonPoints;
  final String? osmType;
  final String? osmId;
  final List<String> imageUrls;
  final String? wikipediaTag;
  final String? wikidataTag;
  final String? wikimediaCommonsTag;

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
    this.phone = "",
    this.website = "",
    this.email = "",
    this.operatorName = "",
    this.specialty = "",
    this.amenities = const [],
    this.reviews = const [],
    this.transitDepartures = const [],
    this.polygonPoints = const [],
    this.osmType,
    this.osmId,
    this.imageUrls = const [],
    this.wikipediaTag,
    this.wikidataTag,
    this.wikimediaCommonsTag,
  });

  PoiMarker copyWith({
    String? title,
    String? address,
    LatLng? location,
    PoiCategory? category,
    IconData? icon,
    Color? color,
    String? badgeText,
    double? rating,
    int? reviewCount,
    bool? isOpenNow,
    String? openHours,
    String? phone,
    String? website,
    String? email,
    String? operatorName,
    String? specialty,
    List<String>? amenities,
    List<PoiReview>? reviews,
    List<String>? transitDepartures,
    List<LatLng>? polygonPoints,
    String? osmType,
    String? osmId,
    List<String>? imageUrls,
    String? wikipediaTag,
    String? wikidataTag,
    String? wikimediaCommonsTag,
  }) {
    return PoiMarker(
      id: id,
      title: title ?? this.title,
      address: address ?? this.address,
      location: location ?? this.location,
      category: category ?? this.category,
      icon: icon ?? this.icon,
      color: color ?? this.color,
      badgeText: badgeText ?? this.badgeText,
      rating: rating ?? this.rating,
      reviewCount: reviewCount ?? this.reviewCount,
      isOpenNow: isOpenNow ?? this.isOpenNow,
      openHours: openHours ?? this.openHours,
      phone: phone ?? this.phone,
      website: website ?? this.website,
      email: email ?? this.email,
      operatorName: operatorName ?? this.operatorName,
      specialty: specialty ?? this.specialty,
      amenities: amenities ?? this.amenities,
      reviews: reviews ?? this.reviews,
      transitDepartures: transitDepartures ?? this.transitDepartures,
      polygonPoints: polygonPoints ?? this.polygonPoints,
      osmType: osmType ?? this.osmType,
      osmId: osmId ?? this.osmId,
      imageUrls: imageUrls ?? this.imageUrls,
      wikipediaTag: wikipediaTag ?? this.wikipediaTag,
      wikidataTag: wikidataTag ?? this.wikidataTag,
      wikimediaCommonsTag: wikimediaCommonsTag ?? this.wikimediaCommonsTag,
    );
  }
}
