import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/heatmap_observation.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/heatmap_page.dart';

void main() {
  final date = DateTime.utc(2026, 12, 21);
  final observations = [
    HeatmapObservation(
      id: 1,
      date: date,
      latitude: -7.9388,
      longitude: 112.5735,
      lst: 30.1,
    ),
    HeatmapObservation(
      id: 2,
      date: date,
      latitude: -7.95,
      longitude: 112.63,
      lst: 31.4,
    ),
    HeatmapObservation(
      id: 3,
      date: date,
      latitude: -7.98,
      longitude: 112.66,
      lst: 29.8,
    ),
  ];

  test('selects the first grid point without location or manual selection', () {
    expect(selectHeatmapObservation(observations)?.id, 1);
  });

  test('selects the nearest grid point when location is available', () {
    final selected = selectHeatmapObservation(
      observations,
      userLocation: const LatLng(-7.951, 112.631),
    );

    expect(selected?.id, 2);
  });

  test('manual selection overrides the nearest grid point', () {
    final selected = selectHeatmapObservation(
      observations,
      selectedId: 3,
      userLocation: const LatLng(-7.951, 112.631),
    );

    expect(selected?.id, 3);
  });

  test('missing manual selection falls back to the nearest grid point', () {
    final selected = selectHeatmapObservation(
      observations,
      selectedId: 99,
      userLocation: const LatLng(-7.951, 112.631),
    );

    expect(selected?.id, 2);
  });

  test('empty observations return null', () {
    expect(selectHeatmapObservation(const []), isNull);
  });
}
