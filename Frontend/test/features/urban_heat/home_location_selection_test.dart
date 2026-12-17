import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/home_page.dart';

void main() {
  const points = [
    ApiHeatmapPoint(
      pointId: 1,
      latitude: -7.9388,
      longitude: 112.5735,
      predictedLstC: 30.1,
    ),
    ApiHeatmapPoint(
      pointId: 2,
      latitude: -7.95,
      longitude: 112.63,
      predictedLstC: 31.4,
    ),
    ApiHeatmapPoint(
      pointId: 3,
      latitude: -7.98,
      longitude: 112.66,
      predictedLstC: 29.8,
    ),
  ];

  test('validHindcastPoints drops invalid rows', () {
    final heatmap = ApiHeatmapData(
      week: DateTime.utc(2026, 12, 21),
      points: [
        ...points,
        const ApiHeatmapPoint(
          pointId: 0,
          latitude: -7.95,
          longitude: 112.63,
          predictedLstC: 32.0,
        ),
        const ApiHeatmapPoint(pointId: 4, latitude: -7.95, longitude: 112.63),
        const ApiHeatmapPoint(
          pointId: 5,
          latitude: -7.95,
          longitude: 112.63,
          predictedLstC: double.nan,
        ),
        const ApiHeatmapPoint(
          pointId: 6,
          latitude: 95,
          longitude: 112.63,
          predictedLstC: 32.0,
        ),
      ],
    );

    expect(validHindcastPoints(heatmap).map((p) => p.pointId), [1, 2, 3]);
    expect(validHindcastPoints(null), isEmpty);
  });

  test('findNearestHindcastPoint picks the closest grid point', () {
    final nearest = findNearestHindcastPoint(
      points,
      const LatLng(-7.951, 112.631),
    );

    expect(nearest, isNotNull);
    expect(nearest!.point.pointId, 2);
    expect(nearest.distanceMeters, inInclusiveRange(100, 300));

    final farNearest = findNearestHindcastPoint(
      points,
      const LatLng(-7.99, 112.67),
    );
    expect(farNearest!.point.pointId, 3);
    expect(
      findNearestHindcastPoint(const [], const LatLng(-7.95, 112.63)),
      isNull,
    );
  });

  test('formatNearestDistance uses meters and kilometers', () {
    expect(formatNearestDistance(850), '850 m');
    expect(formatNearestDistance(1500), '1.5 km');
    expect(formatNearestDistance(12345), '12 km');
    expect(formatNearestDistance(double.nan), 'N/A');
  });
}
