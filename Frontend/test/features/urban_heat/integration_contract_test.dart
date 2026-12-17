import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/app/router.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/domain/entities/hotspot.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/area_detail_page.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/home_page.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/hotspots_page.dart';
import 'package:urbanheat_ai/shared/widgets/urban_heat_map.dart';

void main() {
  final points = [
    const ApiHeatmapPoint(
      pointId: 7,
      latitude: -7.951,
      longitude: 112.631,
      predictedLstC: 31.25,
      predictedAnomalyC: -1.5,
    ),
    const ApiHeatmapPoint(
      pointId: 8,
      latitude: -7.952,
      longitude: 112.632,
      predictedLstC: 33.75,
      predictedAnomalyC: 2.25,
    ),
  ];

  test('raster samples use Model 1 LST values when that layer is selected', () {
    final samples = buildHeatSurfaceSamples(points, (point) => point.predictedLstC);

    expect(samples.map((sample) => sample.value), [31.25, 33.75]);
    expect(samples.map((sample) => sample.latitude), [-7.951, -7.952]);
    expect(samples.map((sample) => sample.longitude), [112.631, 112.632]);
  });

  test('raster samples use Model 2 anomaly values when that layer is selected', () {
    final samples = buildHeatSurfaceSamples(
      points,
      (point) => point.predictedAnomalyC,
    );

    expect(samples.map((sample) => sample.value), [-1.5, 2.25]);
    expect(samples.map((sample) => sample.value), isNot(contains(31.25)));
  });

  test('raster and home mean discard null and non-finite LST values', () {
    final invalid = [
      ...points,
      const ApiHeatmapPoint(
        pointId: 9,
        latitude: -7.953,
        longitude: 112.633,
      ),
      ApiHeatmapPoint(
        pointId: 10,
        latitude: -7.954,
        longitude: 112.634,
        predictedLstC: double.nan,
        predictedAnomalyC: double.infinity,
      ),
    ];

    expect(
      buildHeatSurfaceSamples(invalid, (point) => point.predictedAnomalyC)
          .map((sample) => sample.pointId),
      [7, 8],
    );
    expect(validPredictedLstValues(invalid), [31.25, 33.75]);
    expect(meanPredictedLstC(invalid), 32.5);
    expect(meanPredictedLstC(const []), isNull);
  });

  test('hotspot navigation preserves a numeric point ID end to end', () {
    const hotspot = Hotspot(
      rank: 1,
      gridId: '42',
      title: 'Point ID #42',
      district: '',
      tag: 'Above city mean LST',
      temp: 33.1,
      status: 'Model 1 predicted LST',
      riskLevel: 'HIGH',
      latitude: -7.95,
      longitude: 112.63,
    );
    final prediction = ApiPrediction(
      pointId: 42,
      weekStart: DateTime.utc(2026, 5, 4),
      model1: const ApiModelOutput(status: 'available'),
      model2: const ApiModelOutput(status: 'available'),
    );

    expect(hotspotAreaDetailPath(hotspot), '/hotspots/area/42');
    expect(pointIdFromRouteParameter('42'), 42);
    expect(pointIdFromRouteParameter('MC-204'), isNull);
    expect(predictionMatchesPointId(prediction, 42), isTrue);
    expect(predictionMatchesPointId(prediction, 43), isFalse);
  });

  test('predict JSON parses feature values as inputs, not importance', () {
    final prediction = ApiPrediction.fromJson({
      'point_id': 42,
      'week_start': '2026-05-04',
      'latitude': -7.95,
      'longitude': 112.63,
      'model1': {
        'status': 'available',
        'value_c': 31.2,
        'features': ['ndvi', 'rainfall'],
        'feature_values': {'ndvi': 0.42, 'rainfall': 11.5},
      },
      'model2': {'status': 'available', 'value_c': 1.1},
    });

    expect(prediction.model1.features, ['ndvi', 'rainfall']);
    expect(prediction.model1.featureValues, {'ndvi': 0.42, 'rainfall': 11.5});
    expect(prediction.model1.hasVerifiedFeatureImportance, isFalse);
  });
}
