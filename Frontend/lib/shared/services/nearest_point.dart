import 'package:latlong2/latlong.dart';

class NearestPoint<T> {
  const NearestPoint({required this.item, required this.distanceMeters});

  final T item;
  final double distanceMeters;
}

/// Finds the item closest to [location] among items with valid coordinates.
NearestPoint<T>? findNearestByLocation<T>(
  Iterable<T> items,
  LatLng location, {
  required double Function(T item) latitude,
  required double Function(T item) longitude,
}) {
  const distance = Distance(roundResult: false);
  NearestPoint<T>? nearest;
  for (final item in items) {
    final lat = latitude(item);
    final lon = longitude(item);
    if (!lat.isFinite ||
        !lon.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lon < -180 ||
        lon > 180) {
      continue;
    }
    final meters = distance.as(LengthUnit.Meter, location, LatLng(lat, lon));
    if (!meters.isFinite) continue;
    if (nearest == null || meters < nearest.distanceMeters) {
      nearest = NearestPoint<T>(item: item, distanceMeters: meters);
    }
  }
  return nearest;
}
