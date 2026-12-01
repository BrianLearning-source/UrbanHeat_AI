import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/heatmap_observation.dart';
import 'package:urbanheat_ai/shared/widgets/urban_heat_map.dart';

import '../../support/test_blank_tile_provider.dart';

void main() {
  setUp(() { UrbanHeatMap.testTileProvider = TestBlankTileProvider(); UrbanHeatMap.testTileUrlTemplate = testBlankTileUrlTemplate; UrbanHeatMap.disableMarkerPulseForTests = true; });
  tearDown(() { UrbanHeatMap.testTileProvider = null; UrbanHeatMap.testTileUrlTemplate = null; UrbanHeatMap.disableMarkerPulseForTests = false; });
  test('coordinate validation rejects non-finite and out-of-range values', () {
    expect(UrbanHeatMap.hasValidCoordinate(-7.95, 112.63), isTrue);
    expect(UrbanHeatMap.hasValidCoordinate(90, 180), isTrue);
    expect(UrbanHeatMap.hasValidCoordinate(double.nan, 112.63), isFalse);
    expect(UrbanHeatMap.hasValidCoordinate(91, 112.63), isFalse);
    expect(UrbanHeatMap.hasValidCoordinate(-7.95, -181), isFalse);
  });

  testWidgets('filters invalid records instead of plotting their coordinates', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: UrbanHeatMap(
            observations: [
              HeatmapObservation(
                id: 1,
                date: DateTime.utc(2024, 6, 8),
                latitude: 91,
                longitude: 112.63,
                lst: 31.7,
              ),
            ],
          ),
        ),
      ),
    );

    expect(
      find.text('No verified geographic data is available for this area.'),
      findsOneWidget,
    );
    expect(find.byType(FlutterMap), findsOneWidget);
  });

  testWidgets(
    'renders recorded locations and does not invent a single-point surface',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: UrbanHeatMap(
              observations: [
                HeatmapObservation(
                  id: 1,
                  date: DateTime.utc(2024, 6, 8),
                  latitude: -7.95,
                  longitude: 112.63,
                  lst: 31.7,
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.byType(FlutterMap), findsOneWidget);
      expect(
        find.text(
          'A surface estimate needs at least two distinct recorded locations.',
        ),
        findsOneWidget,
      );
      expect(find.byType(OverlayImageLayer), findsNothing);
    },
  );

  test('IDW surface is transparent outside data support and interpolates', () {
    final blue = const Color(0xFF0000FF).toARGB32();
    final red = const Color(0xFFFF0000).toARGB32();
    final pixels = renderUrbanHeatSurfacePixels({
      'samples': <List<double>>[
        [0, 0, 10],
        [0, 0.01, 30],
      ],
      'bounds': <double>[-0.03, 0.04, -0.03, 0.03],
      'range': <double>[10, 30],
      'colors': <int>[blue, red],
    });

    const width = 180;
    final latitudeRadians = 0.03 * math.pi / 180;
    final northMercator = math.log(math.tan(math.pi / 4 + latitudeRadians / 2));
    final southMercator = math.log(math.tan(math.pi / 4 - latitudeRadians / 2));
    final height =
        (width * (northMercator - southMercator) / (0.07 * math.pi / 180))
            .round()
            .clamp(72, 360);
    final supportedOffset = (height ~/ 2 * width + 77) * 4;
    final midpointOffset = (height ~/ 2 * width + 90) * 4;
    const unsupportedOffset = 0;

    expect(pixels[supportedOffset + 3], greaterThan(0));
    expect(pixels[unsupportedOffset + 3], 0);
    expect(pixels[midpointOffset + 3], greaterThan(0));
    expect(pixels[midpointOffset], greaterThan(0));
    expect(pixels[midpointOffset + 2], greaterThan(0));
  });
}
