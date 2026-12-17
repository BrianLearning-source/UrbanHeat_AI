import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:urbanheat_ai/core/failures.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';

String _weeklyFallbackHeatmapJson() => '''
{
  "week": "2026-12-21",
  "weekday": "Monday",
  "requested_models": ["model1", "model2"],
  "grid_points": 3,
  "returned_points": 3,
  "points": [
    {
      "point_id": 102,
      "latitude": -7.95,
      "longitude": 112.63,
      "predicted_lst_c": 35.6,
      "predicted_anomaly_c": null,
      "lst_status": "available",
      "anomaly_status": "not_available",
      "observed_lst_c": null,
      "model_version": "urbanheat_extratrees_lst_v1_fixed"
    }
  ],
  "layers": {
    "model1": {
      "source_table": "weekly_lst_prediction_point",
      "week_column": "week_start",
      "available_points": 3,
      "missing_points": 0,
      "notes": ["Model 1 v1 computed from stored ndvi/ndbi."]
    },
    "model2": {
      "source_table": "weekly_lst_prediction_point",
      "week_column": "week_start",
      "available_points": 0,
      "missing_points": 3,
      "notes": ["Model 2 anomaly is not available."]
    }
  },
  "model_versions": ["urbanheat_extratrees_lst_v1_fixed"],
  "model1_calibration": {
    "status": "uncalibrated",
    "applied": false,
    "surface_category": "unknown",
    "calibration_version": "uncalibrated-v1",
    "provenance": "No validated surface calibration parameters exist.",
    "explanation": "Uncalibrated Model 1 satellite-derived LST prediction."
  },
  "dataset_version": {
    "id": "version-1",
    "version_code": "training_v3_test",
    "status": "active",
    "grid_count": 116
  },
  "evaluation": {
    "status": "outside_evaluated_holdout",
    "period_start": "2026-05-04",
    "period_end": "2026-09-28"
  },
  "quality": {
    "week": "2026-12-21",
    "status": "complete",
    "evaluation": {
      "status": "outside_evaluated_holdout",
      "period_start": "2026-05-04",
      "period_end": "2026-09-28"
    }
  },
  "warnings": [
    "This week uses weekly_lst_prediction_point: Model 2 anomaly is not available."
  ]
}
''';

String _mitigationsJson() => '''
{
  "point_id": 80,
  "week_start": "2026-10-12",
  "latitude": -7.95,
  "longitude": 112.63,
  "model1_status": "available",
  "model2_status": "available",
  "model1_predicted_lst_c": 33.4,
  "model2_predicted_anomaly_c": 0.8,
  "model1_calibration": {
    "status": "uncalibrated",
    "applied": false,
    "calibration_version": "uncalibrated-v1"
  },
  "heat_context": {
    "lst_category": "moderate",
    "anomaly_category": "warmer_than_city",
    "lst_c": 33.4,
    "anomaly_c": 0.8,
    "summary": "Model 1 satellite LST estimate is 33.40 °C (moderate)."
  },
  "recommendations": [
    {
      "id": "greening-low-ndvi",
      "category": "Vegetation & Tree Canopy",
      "title": "Plant shade trees and increase tree canopy cover",
      "priority": "high",
      "target": "Exposed streets",
      "impact": "Not quantified",
      "description": "Planting shade trees may reduce local exposure.",
      "badge": "Data-driven recommendation",
      "details": "Prioritize native shade trees.",
      "implementation_steps": ["Identify unshaded sidewalks."],
      "reason": "Archived NDVI is at or below 0.25.",
      "origin": "data_driven",
      "planning_eligible": true,
      "data_status": "sufficient",
      "evidence": [
        {
          "source": "model2_feature",
          "feature": "ndvi",
          "label": "NDVI (vegetation index)",
          "value": 0.22,
          "unit": "index",
          "note": "Low NDVI indicates limited vegetation cover."
        }
      ]
    },
    {
      "id": "ctx-pedestrian-canopies",
      "category": "Shade Canopies & Awnings",
      "title": "Install shade canopies along walkways",
      "priority": "medium",
      "target": "Pedestrian walkways",
      "impact": "Not quantified",
      "description": "Preventive shade structures.",
      "badge": "Contextual prevention",
      "details": "Prioritize exposed entrances.",
      "origin": "contextual"
    }
  ],
  "missing_inputs": ["Road density / surface-material feature"],
  "notes": ["High-LST rule not triggered."],
  "warnings": ["Recommendations are rule-based planning options."],
  "dataset_version": {
    "id": "version-1",
    "version_code": "training_v3_test",
    "status": "active",
    "grid_count": 116
  },
  "evaluation": {
    "status": "outside_evaluated_holdout",
    "period_start": "2026-05-04",
    "period_end": "2026-09-28"
  },
  "quality": {
    "week": "2026-10-12",
    "status": "complete",
    "evaluation": {
      "status": "outside_evaluated_holdout",
      "period_start": "2026-05-04",
      "period_end": "2026-09-28"
    }
  }
}
''';

void main() {
  test('heatmap parses weekly-point fallback, layers and calibration', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/heatmap');
      expect(request.url.queryParameters['week'], '2026-12-21');
      expect(request.url.queryParameters['model'], 'model1');
      return http.Response(
        _weeklyFallbackHeatmapJson(),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final data = await repository.heatmap(
      week: DateTime.utc(2026, 12, 21),
      model: 'model1',
    );

    expect(data.week, DateTime(2026, 12, 21));
    expect(data.gridPoints, 3);
    expect(data.points.single.pointId, 102);
    expect(data.points.single.predictedLstC, 35.6);
    expect(data.points.single.predictedAnomalyC, isNull);
    expect(data.points.single.lstStatus, 'available');
    expect(data.points.single.anomalyStatus, 'not_available');
    expect(
      data.layers['model1']?.sourceTable,
      'weekly_lst_prediction_point',
    );
    expect(data.layers['model1']?.availablePoints, 3);
    expect(data.layers['model2']?.availablePoints, 0);
    expect(data.model1Calibration?.status, 'uncalibrated');
    expect(data.model1Calibration?.applied, isFalse);
    expect(data.quality?.status, 'complete');
    expect(data.quality?.datasetVersionCode, 'training_v3_test');
    expect(data.warnings.single, contains('weekly_lst_prediction_point'));
  });

  test('predict parses SHAP attribution fields and provenance', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/predict');
      final body = request.body;
      expect(body, contains('"point_id":102'));
      expect(body, contains('"week_start":"2026-11-02"'));
      return http.Response(
        '''
{
  "point_id": 102,
  "week_start": "2026-11-02",
  "latitude": -7.95,
  "longitude": 112.63,
  "model1": {
    "status": "available",
    "value_c": 35.6,
    "model_version": "urbanheat_extratrees_lst_v1_fixed",
    "target": "lst_weekly_real",
    "unit": "degree_Celsius",
    "source_table": "urban_heat_ml_weekly_model1_v1_fixed",
    "features": ["latitude", "longitude", "ndvi", "ndbi", "aqua_share", "doy_sin", "doy_cos"],
    "feature_values": {"latitude": -7.95, "longitude": 112.63, "ndvi": 0.3, "ndbi": 0.05},
    "shap_factors": [
      {"feature": "ndvi", "title": "Low Canopy Deficit (NDVI)", "value": 0.3, "contribution_celsius": 2.1, "percentage": 70, "direction": "increase", "impact_label": "+70% impact"},
      {"feature": "ndbi", "title": "Built-up Surface (NDBI)", "value": 0.05, "contribution_celsius": -0.9, "percentage": 30, "direction": "decrease", "impact_label": "-30% impact"}
    ],
    "shap_base_value_c": 34.4,
    "shap_notes": ["SHAP values explain the Model 1 prediction; they are attributions, not causal effects."],
    "calibration": {"status": "uncalibrated", "applied": false, "calibration_version": "uncalibrated-v1"}
  },
  "model2": {"status": "available", "value_c": -0.25, "source_table": "urban_heat_ml_weekly_model2_v1_fixed"},
  "prediction_persisted": false,
  "warnings": ["Model 1 LST and Model 2 anomaly are separate layers; they are not averaged or added together."],
  "dataset_version": {"id": "version-1", "version_code": "training_v3_test", "status": "active", "grid_count": 116},
  "evaluation": {"status": "outside_evaluated_holdout", "period_start": "2026-05-04", "period_end": "2026-09-28"},
  "quality": {"week": "2026-11-02", "status": "complete", "is_full_week": true, "label_valid": true, "n_real_days": 7, "evaluation": {"status": "outside_evaluated_holdout", "period_start": "2026-05-04", "period_end": "2026-09-28"}}
}
''',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final prediction = await repository.predict(
      pointId: 102,
      weekStart: DateTime.utc(2026, 11, 2),
    );

    expect(prediction.model1.valueC, 35.6);
    expect(prediction.model1.modelVersion, 'urbanheat_extratrees_lst_v1_fixed');
    expect(prediction.model1.sourceTable, 'urban_heat_ml_weekly_model1_v1_fixed');
    expect(prediction.model1.shapFactors, hasLength(2));
    expect(prediction.model1.shapFactors.first.feature, 'ndvi');
    expect(
      prediction.model1.shapFactors.first.contributionCelsius,
      2.1,
    );
    expect(prediction.model1.shapBaseValueC, 34.4);
    expect(prediction.model1.shapNotes.single, contains('not causal effects'));
    expect(prediction.model1.calibration?.status, 'uncalibrated');
    expect(prediction.model2.valueC, -0.25);
    expect(prediction.predictionPersisted, isFalse);
    expect(prediction.quality?.status, 'complete');
    expect(prediction.quality?.isFullWeek, isTrue);
    expect(prediction.quality?.nRealDays, 7);
    expect(prediction.quality?.datasetVersionCode, 'training_v3_test');
  });

  test('predict parses weekly-point fallback and caches per point and week',
      () async {
    var postCount = 0;
    final client = MockClient((request) async {
      expect(request.url.path, '/predict');
      postCount++;
      final isWeeklyWeek = request.body.contains('2026-12-21');
      return http.Response(
        isWeeklyWeek
            ? '''
{
  "point_id": 102,
  "week_start": "2026-12-21",
  "latitude": -7.95,
  "longitude": 112.63,
  "model1": {"status": "available", "value_c": 35.6, "model_version": "urbanheat_extratrees_lst_v1_fixed", "target": "weekly_lst_prediction_point.predicted_lst_c", "source_table": "weekly_lst_prediction_point", "features": ["latitude", "longitude", "ndvi", "ndbi"], "shap_factors": [], "shap_notes": ["SHAP unavailable: test double has no tree model."]},
  "model2": {"status": "not_available", "value_c": null, "source_table": "weekly_lst_prediction_point"},
  "prediction_persisted": false,
  "warnings": ["This point/week uses weekly_lst_prediction_point (Model 1 urbanheat_extratrees_lst_v1_fixed); Model 2 anomaly is not available."],
  "quality": {"week": "2026-12-21", "status": "no_source", "evaluation": {"status": "outside_evaluated_holdout", "period_start": "2026-05-04", "period_end": "2026-09-28"}}
}
'''
            : '''
{
  "point_id": 102,
  "week_start": "2026-11-02",
  "latitude": -7.95,
  "longitude": 112.63,
  "model1": {"status": "available", "value_c": 35.6, "source_table": "urban_heat_ml_weekly_model1_v1_fixed"},
  "model2": {"status": "available", "value_c": -0.25, "source_table": "urban_heat_ml_weekly_model2_v1_fixed"},
  "prediction_persisted": false,
  "warnings": []
}
''',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final weekly = await repository.predict(
      pointId: 102,
      weekStart: DateTime.utc(2026, 12, 21),
    );
    expect(weekly.model1.sourceTable, 'weekly_lst_prediction_point');
    expect(
      weekly.model1.target,
      'weekly_lst_prediction_point.predicted_lst_c',
    );
    expect(weekly.model1.valueC, 35.6);
    expect(weekly.model1.shapFactors, isEmpty);
    expect(weekly.model1.shapNotes, isNotEmpty);
    expect(weekly.model2.isAvailable, isFalse);
    expect(weekly.model2.sourceTable, 'weekly_lst_prediction_point');
    expect(weekly.quality?.status, 'no_source');
    expect(weekly.warnings.single, contains('weekly_lst_prediction_point'));

    // Same point and week are served from the in-memory cache.
    await repository.predict(
      pointId: 102,
      weekStart: DateTime.utc(2026, 12, 21),
    );
    expect(postCount, 1);

    // A different week is a different cache key.
    final archive = await repository.predict(
      pointId: 102,
      weekStart: DateTime.utc(2026, 11, 2),
    );
    expect(postCount, 2);
    expect(archive.model1.sourceTable, 'urban_heat_ml_weekly_model1_v1_fixed');
    expect(archive.model2.valueC, -0.25);
  });

  test('weeklyLst sends the selected week and parses districts', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/weekly-lst');
      expect(request.url.queryParameters['week'], '2026-12-21');
      return http.Response(
        '''
{
  "week": "2026-12-21",
  "source_table": "weekly_lst_prediction",
  "districts": [
    {"kecamatan": "Blimbing", "week_start": "2026-12-21", "n_points": 16, "predicted_lst_c": 31.55, "model_version": "urbanheat_extratrees_lst_v1_fixed"},
    {"kecamatan": "Klojen", "week_start": "2026-12-21", "n_points": 7, "predicted_lst_c": 31.696, "model_version": "urbanheat_extratrees_lst_v1_fixed"}
  ],
  "available_weeks": ["2026-12-14", "2026-12-21"],
  "model_versions": ["urbanheat_extratrees_lst_v1_fixed"],
  "warnings": ["District LST values are weekly predictions."]
}
''',
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final data = await repository.weeklyLst(week: DateTime.utc(2026, 12, 21));

    expect(data.week, DateTime(2026, 12, 21));
    expect(data.districts, hasLength(2));
    expect(data.districts.first.kecamatan, 'Blimbing');
    expect(data.districts.last.predictedLstC, 31.696);
    expect(data.modelVersions, ['urbanheat_extratrees_lst_v1_fixed']);
    expect(data.availableWeeks, hasLength(2));
    expect(data.warnings.single, contains('District LST values'));
  });

  test('getMitigationsData parses develop contract and maps to domain', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/mitigations');
      expect(request.url.queryParameters['point_id'], '80');
      expect(request.url.queryParameters['week'], '2026-10-12');
      return http.Response(
        _mitigationsJson(),
        200,
        headers: {'content-type': 'application/json'},
      );
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final result = await repository.getMitigationsData(
      '80',
      weekStart: DateTime.utc(2026, 10, 12),
    );

    expect(result.failure, isNull);
    final data = result.data!;
    expect(data.pointId, 80);
    expect(data.model1Status, 'available');
    expect(data.model2Status, 'available');
    expect(data.heatContext?.lstCategory, 'moderate');
    expect(data.heatContext?.anomalyCategory, 'warmer_than_city');
    expect(data.recommendations, hasLength(2));
    expect(data.recommendations.first.origin, 'data_driven');
    expect(data.recommendations.first.evidence.single.feature, 'ndvi');
    expect(data.recommendations[1].origin, 'contextual');
    expect(data.missingInputs, ['Road density / surface-material feature']);
    expect(data.quality?.status, 'complete');
    expect(repository.lastMitigations, same(data));

    final mapped = await repository.getMitigations(
      '80',
      weekStart: DateTime.utc(2026, 10, 12),
    );
    expect(mapped.failure, isNull);
    final mitigations = mapped.data!;
    expect(mitigations, hasLength(2));
    expect(mitigations.first.title, contains('Plant shade trees'));
    expect(mitigations.first.priority, 'high');
    expect(mitigations.first.origin, 'data_driven');
    expect(mitigations.first.planningEligible, isTrue);
    expect(mitigations.first.implementationSteps, isNotEmpty);
    expect(mitigations.first.evidence.single.value, 0.22);
    expect(mitigations[1].origin, 'contextual');
  });

  test('getMitigationsData uses the latest available week when omitted',
      () async {
    final requested = <String>[];
    final client = MockClient((request) async {
      requested.add('${request.url.path}?${request.url.query}');
      if (request.url.path == '/weeks/available') {
        expect(request.url.queryParameters['model'], 'both');
        return http.Response(
          '{"requested_model":"both","weeks":{},"shared_weeks":["2026-12-14","2026-12-21"],"notes":[]}',
          200,
        );
      }
      if (request.url.path == '/mitigations') {
        expect(request.url.queryParameters['point_id'], '80');
        expect(request.url.queryParameters['week'], '2026-12-21');
        return http.Response(_mitigationsJson(), 200);
      }
      return http.Response('Not found', 404);
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final result = await repository.getMitigationsData('80');

    expect(result.failure, isNull);
    expect(result.data?.pointId, 80);
    expect(requested.first, contains('/weeks/available'));
    expect(requested.last, contains('/mitigations'));
  });

  test('getMitigationsData rejects invalid grid IDs without a request',
      () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      return http.Response('{}', 200);
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final result = await repository.getMitigationsData('MC-204');

    expect(result.data, isNull);
    expect(result.failure, isA<UnexpectedFailure>());
    expect(calls, 0);
  });

  test('mitigation and weekly endpoints map backend failures to NetworkFailure',
      () async {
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

    final mitigations = await repository.getMitigationsData(
      '80',
      weekStart: DateTime.utc(2026, 10, 12),
    );
    expect(mitigations.data, isNull);
    expect(mitigations.failure, isA<NetworkFailure>());

    await expectLater(
      () => repository.weeklyLst(week: DateTime.utc(2026, 12, 21)),
      throwsA(isA<ApiException>()),
    );

    final mapped = await repository.getMitigations(
      '80',
      weekStart: DateTime.utc(2026, 10, 12),
    );
    expect(mapped.data, isNull);
    expect(mapped.failure, isA<NetworkFailure>());
  });

  test('timeout during mitigation request becomes a NetworkFailure',
      () async {
    final client = MockClient((request) async {
      throw TimeoutException('test timeout');
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    final result = await repository.getMitigationsData(
      '80',
      weekStart: DateTime.utc(2026, 10, 12),
    );

    expect(result.data, isNull);
    expect(result.failure, isA<NetworkFailure>());
  });
}
