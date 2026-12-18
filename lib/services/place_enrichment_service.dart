import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../models/poi_marker.dart';

/// Enriches a selected [PoiMarker] with live real-world contact details
/// (phone, website, email, opening hours, full address, operator) from
/// OpenStreetMap API v0.6 & Wikidata, plus real photos from OSM `image`,
/// Wikipedia, Wikidata `P18`, and Wikimedia Commons.
class PlaceEnrichmentService {
  static final http.Client _client = http.Client();
  static final Map<String, PoiMarker> _enrichmentCache = {};

  static void resetCacheForTesting() {
    _enrichmentCache.clear();
  }

  /// Computes a zoom-18 Slippy-Map satellite hybrid tile URL centered on [loc]
  /// as an authentic real-world aerial visual preview of the exact plot/building.
  static String buildSatelliteTileUrl(LatLng loc, {int zoom = 18}) {
    final n = pow(2, zoom).toDouble();
    final x = ((loc.longitude + 180.0) / 360.0 * n).floor().clamp(0, n.toInt() - 1);
    final latRad = loc.latitude * pi / 180.0;
    final y = ((1.0 - log(tan(latRad) + 1.0 / cos(latRad)) / pi) / 2.0 * n)
        .floor()
        .clamp(0, n.toInt() - 1);
    return 'https://mt1.google.com/vt/lyrs=y&x=$x&y=$y&z=$zoom';
  }

  static Future<PoiMarker> enrichPoi(PoiMarker poi) async {
    final cached = _enrichmentCache[poi.id];
    if (cached != null) return cached;

    Map<String, dynamic> osmTags = const {};
    if (poi.osmType != null &&
        poi.osmType!.isNotEmpty &&
        poi.osmId != null &&
        poi.osmId!.isNotEmpty) {
      osmTags = await _fetchOsm06Tags(poi.osmType!, poi.osmId!);
    }

    String phone = _firstNonEmpty([
      poi.phone,
      osmTags['phone']?.toString(),
      osmTags['contact:phone']?.toString(),
      osmTags['contact:mobile']?.toString(),
      osmTags['mobile']?.toString(),
    ]);
    String website = _firstNonEmpty([
      poi.website,
      osmTags['website']?.toString(),
      osmTags['contact:website']?.toString(),
      osmTags['url']?.toString(),
    ]);
    String email = _firstNonEmpty([
      poi.email,
      osmTags['email']?.toString(),
      osmTags['contact:email']?.toString(),
    ]);
    String operatorName = _firstNonEmpty([
      poi.operatorName,
      osmTags['operator']?.toString(),
      osmTags['brand']?.toString(),
      osmTags['network']?.toString(),
    ]);
    final openHours = _firstNonEmpty([
      osmTags['opening_hours']?.toString(),
      poi.openHours,
    ]);

    final fullOsmAddr = _buildFullOsmAddress(osmTags);
    final resolvedAddress = fullOsmAddr.isNotEmpty &&
            fullOsmAddr.length > poi.address.length * 0.6
        ? fullOsmAddr
        : poi.address;

    final wikipediaTag = _firstNonEmpty([
      poi.wikipediaTag,
      osmTags['wikipedia']?.toString(),
    ]);
    final wikidataTag = _firstNonEmpty([
      poi.wikidataTag,
      osmTags['wikidata']?.toString(),
    ]);
    final commonsTag = _firstNonEmpty([
      poi.wikimediaCommonsTag,
      osmTags['wikimedia_commons']?.toString(),
    ]);

    final imageUrls = <String>[...poi.imageUrls];
    final directOsmImg = _firstNonEmpty([
      osmTags['image']?.toString(),
      osmTags['image:0']?.toString(),
    ]);
    if (_isValidHttpUrl(directOsmImg) && !imageUrls.contains(directOsmImg)) {
      imageUrls.add(directOsmImg);
    }

    // Parallel Wikidata / Wikipedia / Wikimedia Commons lookups
    final enrichFutures = await Future.wait([
      _fetchWikidataContactsAndImage(wikidataTag),
      _fetchWikipediaImage(wikipediaTag, poi.title, poi.address),
      _fetchWikimediaCommonsImages(commonsTag, poi.location, poi.title, poi.category),
    ]);

    final wdResult = enrichFutures[0] as ({String phone, String website, String email, String imageUrl});
    if (phone.isEmpty && wdResult.phone.isNotEmpty) phone = wdResult.phone;
    if (website.isEmpty && wdResult.website.isNotEmpty) website = wdResult.website;
    if (email.isEmpty && wdResult.email.isNotEmpty) email = wdResult.email;
    if (_isValidHttpUrl(wdResult.imageUrl) && !imageUrls.contains(wdResult.imageUrl)) {
      imageUrls.add(wdResult.imageUrl);
    }

    final wikiImages = enrichFutures[1] as List<String>;
    for (final img in wikiImages) {
      if (_isValidHttpUrl(img) && !imageUrls.contains(img)) {
        imageUrls.add(img);
      }
    }

    final commonsImages = enrichFutures[2] as List<String>;
    for (final img in commonsImages) {
      if (_isValidHttpUrl(img) && !imageUrls.contains(img)) {
        imageUrls.add(img);
      }
    }

    final extraAmenities = <String>[...poi.amenities];
    if (operatorName.isNotEmpty && !extraAmenities.contains(operatorName)) {
      extraAmenities.insert(0, operatorName);
    }
    if (osmTags['emergency'] == 'yes' && !extraAmenities.contains('24x7 Emergency')) {
      extraAmenities.add('24x7 Emergency');
    }
    if (osmTags['beds'] != null && !extraAmenities.any((a) => a.startsWith('Beds:'))) {
      extraAmenities.add('Beds: ${osmTags['beds']}');
    }
    if (osmTags['wheelchair'] == 'yes' &&
        !extraAmenities.contains('Wheelchair Access')) {
      extraAmenities.add('Wheelchair Access');
    }

    final enriched = poi.copyWith(
      address: resolvedAddress,
      phone: phone,
      website: website,
      email: email,
      operatorName: operatorName,
      openHours: openHours.isNotEmpty ? openHours : poi.openHours,
      amenities: extraAmenities,
      imageUrls: imageUrls.take(6).toList(),
      wikipediaTag: wikipediaTag.isNotEmpty ? wikipediaTag : poi.wikipediaTag,
      wikidataTag: wikidataTag.isNotEmpty ? wikidataTag : poi.wikidataTag,
      wikimediaCommonsTag:
          commonsTag.isNotEmpty ? commonsTag : poi.wikimediaCommonsTag,
    );

    _enrichmentCache[poi.id] = enriched;
    return enriched;
  }

  static Future<Map<String, dynamic>> _fetchOsm06Tags(
    String osmType,
    String osmId,
  ) async {
    final normType = osmType.toLowerCase();
    if (normType != 'node' && normType != 'way' && normType != 'relation') {
      return const {};
    }
    try {
      final uri = Uri.https(
        'api.openstreetmap.org',
        '/api/0.6/$normType/$osmId.json',
      );
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const {};
      final decoded = jsonDecode(res.body) as Map<String, dynamic>;
      final elements = decoded['elements'] as List<dynamic>? ?? const [];
      if (elements.isEmpty) return const {};
      final first = elements.first as Map<String, dynamic>;
      return (first['tags'] as Map<String, dynamic>?) ?? const {};
    } catch (_) {
      return const {};
    }
  }

  static Future<({String phone, String website, String email, String imageUrl})>
      _fetchWikidataContactsAndImage(String wikidataId) async {
    if (!wikidataId.startsWith('Q')) {
      return (phone: '', website: '', email: '', imageUrl: '');
    }
    try {
      final uri = Uri.https(
        'www.wikidata.org',
        '/wiki/Special:EntityData/$wikidataId.json',
      );
      final res = await _client
          .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) {
        return (phone: '', website: '', email: '', imageUrl: '');
      }
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final entities = data['entities'] as Map<String, dynamic>? ?? const {};
      final entity = entities[wikidataId] as Map<String, dynamic>? ?? const {};
      final claims = entity['claims'] as Map<String, dynamic>? ?? const {};

      String claimString(String prop) {
        final list = claims[prop] as List<dynamic>?;
        if (list == null || list.isEmpty) return '';
        final mainsnak = (list.first as Map<String, dynamic>)['mainsnak']
            as Map<String, dynamic>?;
        final dv = mainsnak?['datavalue'] as Map<String, dynamic>?;
        return (dv?['value'] ?? '').toString().trim();
      }

      final website = claimString('P856');
      final phone = claimString('P1329');
      final email = claimString('P968').replaceFirst('mailto:', '');
      final p18File = claimString('P18');
      final imageUrl = p18File.isNotEmpty
          ? 'https://commons.wikimedia.org/wiki/Special:FilePath/${Uri.encodeComponent(p18File.replaceAll(' ', '_'))}?width=640'
          : '';

      return (phone: phone, website: website, email: email, imageUrl: imageUrl);
    } catch (_) {
      return (phone: '', website: '', email: '', imageUrl: '');
    }
  }

  static Future<List<String>> _fetchWikipediaImage(
    String wikipediaTag,
    String title,
    String address,
  ) async {
    try {
      String lang = 'en';
      String pageTitle = '';
      if (wikipediaTag.contains(':')) {
        final idx = wikipediaTag.indexOf(':');
        lang = wikipediaTag.substring(0, idx).trim();
        pageTitle = wikipediaTag.substring(idx + 1).trim();
      } else if (wikipediaTag.isNotEmpty) {
        pageTitle = wikipediaTag.trim();
      }

      if (pageTitle.isEmpty) {
        // High-confidence search by exact place title
        final cleanTitle = title.trim();
        if (cleanTitle.length < 4) return const [];
        final cityHint = address.split(',').take(2).join(' ').trim();
        final searchUri = Uri.https('en.wikipedia.org', '/w/api.php', {
          'action': 'query',
          'list': 'search',
          'srsearch': '$cleanTitle $cityHint',
          'srlimit': '2',
          'format': 'json',
        });
        final sRes = await _client
            .get(searchUri, headers: const {'User-Agent': 'HyperMaps/3.0'})
            .timeout(const Duration(seconds: 4));
        if (sRes.statusCode != 200) return const [];
        final sJson = jsonDecode(sRes.body) as Map<String, dynamic>;
        final hits = ((sJson['query'] as Map<String, dynamic>?)?['search']
                as List<dynamic>?) ??
            const [];
        final tokens = cleanTitle
            .toLowerCase()
            .split(RegExp(r'[\s,.-]+'))
            .where((t) => t.length >= 4 && !_genericWords.contains(t))
            .toList();
        if (tokens.isEmpty) return const [];
        for (final h in hits) {
          final hitTitle = ((h as Map<String, dynamic>)['title'] ?? '').toString();
          final hitLower = hitTitle.toLowerCase();
          final matches = tokens.where((t) => hitLower.contains(t)).length;
          if (matches >= max(1, (tokens.length * 0.6).ceil())) {
            pageTitle = hitTitle;
            break;
          }
        }
      }

      if (pageTitle.isEmpty) return const [];
      final encodedTitle = Uri.encodeComponent(pageTitle.replaceAll(' ', '_'));
      final sumUri = Uri.https(
        '$lang.wikipedia.org',
        '/api/rest_v1/page/summary/$encodedTitle',
      );
      final res = await _client
          .get(sumUri, headers: const {'User-Agent': 'HyperMaps/3.0'})
          .timeout(const Duration(seconds: 4));
      if (res.statusCode != 200) return const [];
      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final thumb = ((json['thumbnail'] as Map<String, dynamic>?)?['source'] ?? '')
          .toString();
      final orig = ((json['originalimage'] as Map<String, dynamic>?)?['source'] ?? '')
          .toString();
      return [
        if (_isValidHttpUrl(thumb)) thumb,
        if (_isValidHttpUrl(orig) && orig != thumb) orig,
      ];
    } catch (_) {
      return const [];
    }
  }

  static Future<List<String>> _fetchWikimediaCommonsImages(
    String commonsTag,
    LatLng loc,
    String title,
    PoiCategory category,
  ) async {
    final urls = <String>[];
    try {
      if (commonsTag.startsWith('Category:')) {
        final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
          'action': 'query',
          'generator': 'categorymembers',
          'gcmtitle': commonsTag,
          'gcmtype': 'file',
          'gcmlimit': '5',
          'prop': 'imageinfo',
          'iiprop': 'url',
          'iiurlwidth': '640',
          'format': 'json',
        });
        final res = await _client
            .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          urls.addAll(_extractCommonsUrls(jsonDecode(res.body) as Map<String, dynamic>));
        }
      } else if (commonsTag.startsWith('File:')) {
        final file = commonsTag.replaceFirst('File:', '').trim();
        urls.add(
          'https://commons.wikimedia.org/wiki/Special:FilePath/${Uri.encodeComponent(file.replaceAll(' ', '_'))}?width=640',
        );
      }

      if (urls.isEmpty) {
        final tokens = title
            .toLowerCase()
            .split(RegExp(r'[\s,.-]+'))
            .where((t) => t.length >= 4 && !_genericWords.contains(t))
            .toList();
        final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
          'action': 'query',
          'generator': 'geosearch',
          'ggscoord': '${loc.latitude.toStringAsFixed(5)}|${loc.longitude.toStringAsFixed(5)}',
          'ggsradius': category == PoiCategory.attraction || category == PoiCategory.transitHub
              ? '600'
              : '400',
          'ggsnamespace': '6',
          'ggslimit': '6',
          'prop': 'imageinfo',
          'iiprop': 'url',
          'iiurlwidth': '640',
          'format': 'json',
        });
        final res = await _client
            .get(uri, headers: const {'User-Agent': 'HyperMaps/3.0'})
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as Map<String, dynamic>;
          final pages = ((data['query'] as Map<String, dynamic>?)?['pages']
                  as Map<String, dynamic>?) ??
              const {};
          for (final entry in pages.values) {
            final page = entry as Map<String, dynamic>;
            final fileTitle = (page['title'] ?? '').toString().toLowerCase();
            final titleMatch = tokens.isNotEmpty && tokens.any((t) => fileTitle.contains(t));
            final allowCloseLandmark =
                category == PoiCategory.attraction || category == PoiCategory.transitHub;
            if (!titleMatch && !allowCloseLandmark) continue;
            final infos = page['imageinfo'] as List<dynamic>? ?? const [];
            if (infos.isNotEmpty) {
              final info = infos.first as Map<String, dynamic>;
              final imgUrl = (info['thumburl'] ?? info['url'] ?? '').toString();
              if (_isValidHttpUrl(imgUrl) && !urls.contains(imgUrl)) {
                urls.add(imgUrl);
              }
            }
          }
        }
      }
    } catch (_) {}
    return urls;
  }

  static List<String> _extractCommonsUrls(Map<String, dynamic> data) {
    final pages = ((data['query'] as Map<String, dynamic>?)?['pages']
            as Map<String, dynamic>?) ??
        const {};
    final urls = <String>[];
    for (final entry in pages.values) {
      final page = entry as Map<String, dynamic>;
      final infos = page['imageinfo'] as List<dynamic>? ?? const [];
      if (infos.isNotEmpty) {
        final info = infos.first as Map<String, dynamic>;
        final u = (info['thumburl'] ?? info['url'] ?? '').toString();
        if (_isValidHttpUrl(u)) urls.add(u);
      }
    }
    return urls;
  }

  static String _buildFullOsmAddress(Map<String, dynamic> tags) {
    final direct = (tags['addr:full'] ?? '').toString().trim();
    if (direct.isNotEmpty) {
      final city = (tags['addr:city'] ?? tags['addr:district'] ?? '').toString().trim();
      final pin = (tags['addr:postcode'] ?? '').toString().trim();
      return [
        direct,
        if (city.isNotEmpty && !direct.contains(city)) city,
        if (pin.isNotEmpty && !direct.contains(pin)) pin,
      ].join(', ');
    }
    final parts = [
      tags['addr:housenumber']?.toString(),
      tags['addr:street']?.toString(),
      tags['addr:suburb']?.toString() ?? tags['addr:place']?.toString(),
      tags['addr:city']?.toString() ?? tags['addr:district']?.toString(),
      tags['addr:state']?.toString(),
      tags['addr:postcode']?.toString(),
    ].where((e) => e != null && e.trim().isNotEmpty).map((e) => e!.trim()).toSet().toList();
    return parts.join(', ');
  }

  static String _firstNonEmpty(List<String?> candidates) {
    for (final c in candidates) {
      if (c != null && c.trim().isNotEmpty && c.trim().toLowerCase() != 'null') {
        return c.trim();
      }
    }
    return '';
  }

  static bool _isValidHttpUrl(String url) {
    final lower = url.toLowerCase();
    return (lower.startsWith('https://') || lower.startsWith('http://')) &&
        !lower.endsWith('.svg');
  }

  static const Set<String> _genericWords = {
    'hospital',
    'clinic',
    'medical',
    'centre',
    'center',
    'trauma',
    'care',
    'nursing',
    'home',
    'station',
    'petrol',
    'pump',
    'fuel',
    'charging',
    'restaurant',
    'cafe',
    'hotel',
    'parking',
    'india',
    'uttar',
    'pradesh',
    'delhi',
    'ghaziabad',
  };
}
