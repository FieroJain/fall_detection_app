import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import '../../shared/models/hospital.dart';

/// Fetches real nearby hospitals/clinics from the Overpass API (OpenStreetMap).
/// Uses a 3-tier phone resolution system:
///   Tier 1: Overpass OSM tags (phone, contact:phone, contact:mobile)
///   Tier 2: Hardcoded Kerala hospital phone directory
///   Tier 3: Google Places findplacefromtext API
class HospitalService {
  static const String _overpassUrl =
      'https://overpass-api.de/api/interpreter';

  // Google Places API key (same project key used for Firebase/Maps SDK)
  static const String _placesApiKey =
      'AIzaSyCOCmjr42WkDwoJSVU6JenA1nK_zoxiZwU';

  // ── Tier 2: Known Kerala hospital phone directory ────────────────────
  static const Map<String, String> _knownHospitalPhones = {
    // Kochi / Ernakulam
    'amrita institute of medical sciences': '+914842801234',
    'lakeshore hospital': '+914844700800',
    'aster medcity': '+914846700000',
    'ernakulam medical centre': '+914842809000',
    'rajagiri hospital': '+914842526000',
    'lisie hospital': '+914842401011',
    'medical trust hospital': '+914842358001',
    'kims health': '+914842881000',
    'pvs hospital': '+914842405010',
    'sunrise hospital': '+914842390000',
    // Thiruvananthapuram
    'sree chitra tirunal': '+914712524664',
    'kerala institute of medical sciences': '+914712349901',
    'ananthapuri hospital': '+914712535353',
    'government medical college thiruvananthapuram': '+914712528386',
    'ims': '+914712524664',
    // Kozhikode
    'malabar institute of medical sciences': '+914952743000',
    'baby memorial hospital': '+914952723272',
    'government medical college kozhikode': '+914952350216',
    'west coast hospital': '+914952723000',
    // Thrissur
    'amala institute of medical sciences': '+914872304113',
    'jubilee mission hospital': '+914872333500',
    'government medical college thrissur': '+914872234806',
    // Kannur
    'pariyaram medical college': '+914972208000',
    'baby memorial kannur': '+914972700400',
    // Kollam
    'bishop benziger hospital': '+914742763870',
    'government hospital kollam': '+914742792525',
    // Palakkad
    'district hospital palakkad': '+914912505555',
    // Malappuram
    'mims hospital': '+914832733000',
    // Alappuzha
    'government medical college alappuzha': '+914772282057',
    // Kottayam
    'government medical college kottayam': '+914812597970',
    'caritas hospital': '+914822314911',
    // Idukki / Pathanamthitta
    'government hospital pathanamthitta': '+914682322264',
  };

  /// Returns the nearest hospitals & clinics within 5 km of [lat],[lon].
  /// Resolves phone numbers using 3-tier system before returning.
  /// Results are sorted by distance (ascending) and capped at 5.
  static Future<List<Hospital>> getNearbyHospitals(
    double lat,
    double lon,
  ) async {
    final query = '''
[out:json][timeout:10];
(
  node["amenity"="hospital"](around:5000,$lat,$lon);
  way["amenity"="hospital"](around:5000,$lat,$lon);
  node["amenity"="clinic"](around:5000,$lat,$lon);
  way["amenity"="clinic"](around:5000,$lat,$lon);
);
out center body;
''';

    final response = await http.post(
      Uri.parse(_overpassUrl),
      body: {'data': query},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode != 200) {
      throw Exception(
        'Overpass API error: ${response.statusCode} ${response.reasonPhrase}',
      );
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final elements = json['elements'] as List<dynamic>? ?? [];

    final List<Hospital> hospitals = [];

    for (final el in elements) {
      final tags = el['tags'] as Map<String, dynamic>? ?? {};
      final name = tags['name']?.toString();
      if (name == null || name.isEmpty) continue; // skip unnamed

      // Coordinates: nodes have lat/lon directly; ways use center
      double? elLat;
      double? elLon;
      if (el['type'] == 'node') {
        elLat = (el['lat'] as num?)?.toDouble();
        elLon = (el['lon'] as num?)?.toDouble();
      } else if (el['center'] != null) {
        elLat = (el['center']['lat'] as num?)?.toDouble();
        elLon = (el['center']['lon'] as num?)?.toDouble();
      }
      if (elLat == null || elLon == null) continue;

      // ── Tier 1: Overpass OSM tags ──────────────────────────────────
      String? phone = tags['phone']?.toString() ??
          tags['contact:phone']?.toString() ??
          tags['contact:mobile']?.toString();

      // ── Tier 2: Known Kerala hospital phone map ────────────────────
      phone ??= _getKnownPhone(name);

      // Address
      final street = tags['addr:street']?.toString();
      final city = tags['addr:city']?.toString();
      final addressParts = <String>[
        if (street != null && street.isNotEmpty) street,
        if (city != null && city.isNotEmpty) city,
      ];
      final address =
          addressParts.isNotEmpty ? addressParts.join(', ') : null;

      // Type
      final amenity = tags['amenity']?.toString() ?? 'hospital';

      final distance = _haversineKm(lat, lon, elLat, elLon);

      hospitals.add(Hospital(
        name: name,
        lat: elLat,
        lon: elLon,
        distanceKm: double.parse(distance.toStringAsFixed(1)),
        phone: phone,
        address: address,
        type: amenity,
      ));
    }

    // Sort by distance ascending and take top 5
    hospitals.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));
    final top5 = hospitals.take(5).toList();

    // ── Tier 3: Google Places API for hospitals still missing phone ───
    await _resolvePhoneViaPlaces(top5);

    return top5;
  }

  /// Tier 2 — fuzzy match against the known Kerala hospital phone directory.
  static String? _getKnownPhone(String hospitalName) {
    final nameLower = hospitalName.toLowerCase().trim();
    for (final entry in _knownHospitalPhones.entries) {
      if (nameLower.contains(entry.key) ||
          entry.key.contains(nameLower)) {
        return entry.value;
      }
    }
    return null;
  }

  /// Tier 3 — call Google Places findplacefromtext API in parallel
  /// for hospitals that still have no phone after Tier 1 & 2.
  static Future<void> _resolvePhoneViaPlaces(
    List<Hospital> hospitals,
  ) async {
    final futures = <Future<void>>[];

    for (int i = 0; i < hospitals.length; i++) {
      if (hospitals[i].phone != null) continue; // already has phone

      futures.add(_fetchPhoneFromPlaces(hospitals[i]).then((phone) {
        if (phone != null) {
          hospitals[i] = hospitals[i].copyWith(phone: phone);
        }
      }));
    }

    if (futures.isNotEmpty) {
      print('[HospitalService] 📞 Tier 3: Fetching phone for '
          '${futures.length} hospital(s) via Google Places API');
      await Future.wait(futures);
    }
  }

  /// Calls Google Places findplacefromtext API for a single hospital.
  static Future<String?> _fetchPhoneFromPlaces(Hospital hospital) async {
    try {
      final input = Uri.encodeComponent(hospital.name);
      final url = 'https://maps.googleapis.com/maps/api/place/'
          'findplacefromtext/json'
          '?input=$input'
          '&inputtype=textquery'
          '&fields=formatted_phone_number'
          '&locationbias=circle:500@${hospital.lat},${hospital.lon}'
          '&key=$_placesApiKey';

      final response = await http.get(Uri.parse(url))
          .timeout(const Duration(seconds: 5));

      if (response.statusCode == 200) {
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        final candidates = json['candidates'] as List<dynamic>?;
        if (candidates != null && candidates.isNotEmpty) {
          final phone = candidates[0]['formatted_phone_number']?.toString();
          if (phone != null && phone.isNotEmpty) {
            print('[HospitalService] ✅ Tier 3 found phone for '
                '${hospital.name}: $phone');
            return phone;
          }
        }
      }
    } catch (e) {
      print('[HospitalService] ⚠️ Places API error for '
          '${hospital.name}: $e');
    }
    return null;
  }

  /// Haversine formula — returns distance in kilometres between two lat/lon
  /// points on Earth.
  static double _haversineKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = _degToRad(lat2 - lat1);
    final dLon = _degToRad(lon2 - lon1);
    final a = sin(dLat / 2) * sin(dLat / 2) +
        cos(_degToRad(lat1)) *
            cos(_degToRad(lat2)) *
            sin(dLon / 2) *
            sin(dLon / 2);
    final c = 2 * atan2(sqrt(a), sqrt(1 - a));
    return earthRadiusKm * c;
  }

  static double _degToRad(double deg) => deg * (pi / 180);
}
