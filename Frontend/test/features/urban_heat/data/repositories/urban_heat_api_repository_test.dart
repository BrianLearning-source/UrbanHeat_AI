import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:urbanheat_ai/core/failures.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';

void main() {
  test('heatmap parses real grid points and model outputs', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/heatmap');
      expect(request.url.queryParameters['week'], '2026-05-04');
      return http.Response(
        '{"week":"2026-05-04","grid_points":1,"requested_models":["model1","model2"],'
        '"points":[{"point_id":12,"latitude":-7.95,"longitude":112.63,'
        '"predicted_lst_c":28.6523,"predicted_anomaly_c":-1.1785,'
        '"lst_status":"available","anomaly_status":"available"}],'
        '"layers":{"model1":{"source_table":"tbl_urban_heat_ml_weekly_model1_v1_fixed",'
        '"available_points":1,"missing_points":0,"notes":[]}},'
        '"warnings":["Hindcast only."]}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final data = await repository.heatmap(week: DateTime.utc(2026, 5, 4));

    expect(data.gridPoints, 1);
    expect(data.points.single.pointId, 12);
    expect(data.points.single.predictedLstC, 28.6523);
    expect(data.points.single.predictedAnomalyC, -1.1785);
    expect(data.layers['model1']?.sourceTable, contains('model1'));
    expect(data.warnings, ['Hindcast only.']);
  });

  test('weeklyLst parses district predictions and available weeks', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/weekly-lst');
      expect(request.url.queryParameters, isEmpty);
      return http.Response(
        '{"week":"2026-12-21","source_table":"weekly_lst_prediction",'
        '"districts":[{"kecamatan":"Blimbing","week_start":"2026-12-21",'
        '"n_points":16,"predicted_lst_c":28.881,"model_version":"v2"},'
        '{"kecamatan":"Klojen","week_start":"2026-12-21",'
        '"n_points":7,"predicted_lst_c":29.828,"model_version":"v2"}],'
        '"available_weeks":["2026-12-14","2026-12-21"],'
        '"model_versions":["v2"],"warnings":[]}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final data = await repository.weeklyLst();

    expect(data.week, DateTime(2026, 12, 21));
    expect(data.districts.length, 2);
    expect(data.districts.first.kecamatan, 'Blimbing');
    expect(data.districts.first.predictedLstC, 28.881);
    expect(data.districts.first.nPoints, 16);
    expect(data.modelVersions, ['v2']);
    expect(data.availableWeeks.length, 2);
  });

  test('predict posts the selected point and Monday week', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/predict');
      expect(request.body, contains('"point_id":12'));
      expect(request.body, contains('"week_start":"2026-05-04"'));
      return http.Response(
        '{"point_id":12,"week_start":"2026-05-04","latitude":-7.95,'
        '"longitude":112.63,"model1":{"status":"available","value_c":28.65,'
        '"target":"absolute_weekly_lst_c","unit":"celsius",'
        '"features":["latitude","longitude"],'
        '"feature_values":{"latitude":-7.95,"longitude":112.63},"notes":[]},'
        '"model2":{"status":"available","value_c":-1.18,'
        '"target":"spatial_anomaly_c","unit":"celsius",'
        '"features":[],"feature_values":{},"notes":[]},'
        '"warnings":["Hindcast only."]}',
        200,
        headers: {'content-type': 'application/json'},
      );
    });

    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final prediction = await repository.predict(
      pointId: 12,
      weekStart: DateTime.utc(2026, 5, 4),
    );

    expect(prediction.model1.valueC, 28.65);
    expect(prediction.model1.featureValues['latitude'], -7.95);
    expect(prediction.model2.valueC, -1.18);
    expect(prediction.warnings, ['Hindcast only.']);
  });

  test('getHotspots maps backend failures to a network failure', () async {
    final client = MockClient((request) async {
      return http.Response(
        '{"detail":"SELECT failed on urban_heat_grid_points"}',
        503,
        headers: {'content-type': 'application/json'},
      );
    });

    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final result = await repository.getHotspots();

    expect(result.data, isNull);
    expect(result.failure, isA<NetworkFailure>());
  });

  test('predict reuses matching point and week cache', () async {
    var postCount = 0;
    final client = MockClient((request) async {
      postCount++;
      return http.Response(
        '{"point_id":12,"week_start":"2026-05-04","latitude":-7.95,'
        '"longitude":112.63,"model1":{"status":"available","value_c":28.65},'
        '"model2":{"status":"available","value_c":-1.18},'
        '"prediction_persisted":false,"warnings":[]}',
        200,
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );
    final week = DateTime.utc(2026, 5, 4);
    await repository.predict(pointId: 12, weekStart: week);
    await repository.predict(pointId: 12, weekStart: week);
    expect(postCount, 1);
  });

  test('timeout errors are normalized for prediction requests', () async {
    final client = MockClient((request) async {
      throw TimeoutException('test timeout');
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );
    expect(
      () =>
          repository.predict(pointId: 12, weekStart: DateTime.utc(2026, 5, 4)),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          contains('timed out'),
        ),
      ),
    );
  });
}
