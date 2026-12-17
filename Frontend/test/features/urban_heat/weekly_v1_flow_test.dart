import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';

/// End-to-end data-flow test for the weekly Model 1 v1 integration.
///
/// The real [UrbanHeatApiRepository] and API models are wired to a mocked
/// HTTP backend that mirrors the FastAPI contracts for `/weeks/available`,
/// `/heatmap`, `/predict`, `/mitigations`, and `/weekly-lst`.
void main() {
  const archiveWeek = '2026-11-02';
  const weeklyWeek = '2026-12-21';

  Map<String, dynamic> weeklyFallbackHeatmap() => {
    'week': weeklyWeek,
    'weekday': 'Monday',
    'requested_models': ['model1', 'model2'],
    'grid_points': 3,
    'returned_points': 3,
    'points': [
      {
        'point_id': 102,
        'latitude': -7.95,
        'longitude': 112.63,
        'predicted_lst_c': 35.6,
        'predicted_anomaly_c': null,
        'lst_status': 'available',
        'anomaly_status': 'not_available',
      },
    ],
    'layers': {
      'model1': {
        'source_table': 'weekly_lst_prediction_point',
        'week_column': 'week_start',
        'available_points': 3,
        'missing_points': 0,
        'notes': ['Model 1 v1 computed from stored ndvi/ndbi.'],
      },
      'model2': {
        'source_table': 'weekly_lst_prediction_point',
        'week_column': 'week_start',
        'available_points': 0,
        'missing_points': 3,
        'notes': ['Model 2 anomaly is not available.'],
      },
    },
    'model_versions': ['urbanheat_extratrees_lst_v1_fixed'],
    'model1_calibration': {
      'status': 'uncalibrated',
      'applied': false,
      'calibration_version': 'uncalibrated-v1',
    },
    'dataset_version': {
      'id': 'version-1',
      'version_code': 'training_v3_test',
      'status': 'active',
      'grid_count': 116,
    },
    'evaluation': {
      'status': 'outside_evaluated_holdout',
      'period_start': '2026-05-04',
      'period_end': '2026-09-28',
    },
    'quality': {
      'week': weeklyWeek,
      'status': 'complete',
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
    'warnings': ['This week uses weekly_lst_prediction_point.'],
  };

  Map<String, dynamic> archiveHeatmap() => {
    'week': archiveWeek,
    'weekday': 'Monday',
    'requested_models': ['model1', 'model2'],
    'grid_points': 3,
    'returned_points': 3,
    'points': [
      {
        'point_id': 102,
        'latitude': -7.95,
        'longitude': 112.63,
        'predicted_lst_c': 35.6,
        'predicted_anomaly_c': -0.25,
        'lst_status': 'available',
        'anomaly_status': 'available',
        'lst_calibration_status': 'uncalibrated',
        'observed_lst_c': 29.5,
        'is_full_week': true,
        'label_valid': true,
        'n_real_days': 7,
      },
    ],
    'layers': {
      'model1': {
        'source_table': 'urban_heat_ml_weekly_model1_v1_fixed',
        'week_column': 'week',
        'available_points': 3,
        'missing_points': 0,
      },
      'model2': {
        'source_table': 'urban_heat_ml_weekly_model2_v1_fixed',
        'week_column': 'week_start',
        'available_points': 3,
        'missing_points': 0,
      },
    },
    'model1_calibration': {
      'status': 'uncalibrated',
      'applied': false,
      'calibration_version': 'uncalibrated-v1',
    },
    'dataset_version': {
      'id': 'version-1',
      'version_code': 'training_v3_test',
      'status': 'active',
      'grid_count': 116,
    },
    'evaluation': {
      'status': 'outside_evaluated_holdout',
      'period_start': '2026-05-04',
      'period_end': '2026-09-28',
    },
    'quality': {
      'week': archiveWeek,
      'status': 'complete',
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
    'warnings': [],
  };

  Map<String, dynamic> archivePrediction() => {
    'point_id': 102,
    'week_start': archiveWeek,
    'latitude': -7.95,
    'longitude': 112.63,
    'model1': {
      'status': 'available',
      'value_c': 35.6,
      'model_version': 'urbanheat_extratrees_lst_v1_fixed',
      'target': 'lst_weekly_real',
      'source_table': 'urban_heat_ml_weekly_model1_v1_fixed',
      'features': ['ndvi', 'ndbi'],
      'feature_values': {'ndvi': 0.3, 'ndbi': 0.05},
      'shap_base_value_c': 34.4,
      'shap_factors': [
        {
          'feature': 'ndvi',
          'title': 'Low Canopy Deficit (NDVI)',
          'value': 0.3,
          'contribution_celsius': 2.1,
          'percentage': 70,
          'direction': 'increase',
          'impact_label': '+70% impact',
        },
        {
          'feature': 'ndbi',
          'title': 'Built-up Surface (NDBI)',
          'value': 0.05,
          'contribution_celsius': -0.9,
          'percentage': 30,
          'direction': 'decrease',
          'impact_label': '-30% impact',
        },
      ],
      'shap_notes': [
        'SHAP values explain the Model 1 prediction; they are attributions, not causal effects.',
      ],
      'calibration': {
        'status': 'uncalibrated',
        'applied': false,
        'calibration_version': 'uncalibrated-v1',
      },
    },
    'model2': {
      'status': 'available',
      'value_c': -0.25,
      'source_table': 'urban_heat_ml_weekly_model2_v1_fixed',
    },
    'prediction_persisted': false,
    'warnings': [],
    'dataset_version': {
      'id': 'version-1',
      'version_code': 'training_v3_test',
      'status': 'active',
      'grid_count': 116,
    },
    'evaluation': {
      'status': 'outside_evaluated_holdout',
      'period_start': '2026-05-04',
      'period_end': '2026-09-28',
    },
    'quality': {
      'week': archiveWeek,
      'status': 'complete',
      'is_full_week': true,
      'label_valid': true,
      'n_real_days': 7,
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
  };

  Map<String, dynamic> weeklyPrediction() => {
    'point_id': 102,
    'week_start': weeklyWeek,
    'latitude': -7.95,
    'longitude': 112.63,
    'model1': {
      'status': 'available',
      'value_c': 35.6,
      'model_version': 'urbanheat_extratrees_lst_v1_fixed',
      'target': 'weekly_lst_prediction_point.predicted_lst_c',
      'source_table': 'weekly_lst_prediction_point',
      'features': ['ndvi'],
      'feature_values': {'ndvi': 0.3},
      'shap_factors': [],
      'shap_notes': ['SHAP unavailable: test double has no tree model.'],
    },
    'model2': {
      'status': 'not_available',
      'value_c': null,
      'source_table': 'weekly_lst_prediction_point',
    },
    'prediction_persisted': false,
    'warnings': [
      'This point/week uses weekly_lst_prediction_point; Model 2 anomaly is not available.',
    ],
    'dataset_version': {
      'id': 'version-1',
      'version_code': 'training_v3_test',
      'status': 'active',
      'grid_count': 116,
    },
    'evaluation': {
      'status': 'outside_evaluated_holdout',
      'period_start': '2026-05-04',
      'period_end': '2026-09-28',
    },
    'quality': {
      'week': weeklyWeek,
      'status': 'no_source',
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
  };

  Map<String, dynamic> mitigations() => {
    'point_id': 102,
    'week_start': archiveWeek,
    'latitude': -7.95,
    'longitude': 112.63,
    'model1_status': 'available',
    'model2_status': 'available',
    'model1_predicted_lst_c': 35.6,
    'model2_predicted_anomaly_c': -0.25,
    'heat_context': {
      'lst_category': 'elevated',
      'anomaly_category': 'near_city_average',
      'lst_c': 35.6,
      'anomaly_c': -0.25,
      'summary': 'Model 1 satellite LST estimate is 35.60 °C (elevated).',
    },
    'recommendations': [
      {
        'id': 'greening-low-ndvi',
        'category': 'Vegetation & Tree Canopy',
        'title': 'Plant shade trees and increase tree canopy cover',
        'priority': 'high',
        'target': 'Exposed streets',
        'impact': 'Not quantified',
        'description': 'Planting shade trees may reduce local exposure.',
        'badge': 'Data-driven recommendation',
        'details': 'Prioritize native shade trees.',
        'implementation_steps': ['Identify unshaded sidewalks.'],
        'reason': 'Archived NDVI is at or below 0.25.',
        'origin': 'data_driven',
        'planning_eligible': true,
        'data_status': 'sufficient',
        'evidence': [
          {
            'source': 'model2_feature',
            'feature': 'ndvi',
            'label': 'NDVI (vegetation index)',
            'value': 0.22,
            'unit': 'index',
            'note': 'Low NDVI indicates limited vegetation cover.',
          },
        ],
      },
      {
        'id': 'ctx-pedestrian-canopies',
        'category': 'Shade Canopies & Awnings',
        'title': 'Install shade canopies along walkways',
        'priority': 'medium',
        'target': 'Pedestrian walkways',
        'impact': 'Not quantified',
        'description': 'Preventive shade structures.',
        'badge': 'Contextual prevention',
        'details': 'Prioritize exposed entrances.',
        'origin': 'contextual',
      },
    ],
    'missing_inputs': ['Road density / surface-material feature'],
    'notes': ['High-LST rule evaluated.'],
    'warnings': ['Recommendations are rule-based planning options.'],
    'dataset_version': {
      'id': 'version-1',
      'version_code': 'training_v3_test',
      'status': 'active',
      'grid_count': 116,
    },
    'quality': {
      'week': archiveWeek,
      'status': 'complete',
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
  };

  test('weekly v1 flow is consistent from weeks to prediction and mitigation',
      () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      final path = request.url.path;
      final query = request.url.queryParameters;
      calls.add('${request.method} $path?${request.url.query}');

      if (path == '/weeks/available') {
        return http.Response(
          jsonEncode({
            'requested_model': 'both',
            'weeks': {
              'model1': [
                {'week': archiveWeek},
              ],
              'model2': <Object>[],
            },
            'shared_weeks': [archiveWeek, weeklyWeek],
            'notes': [],
          }),
          200,
        );
      }
      if (path == '/heatmap') {
        expect(query['model'], 'both');
        return http.Response(
          jsonEncode(
            query['week'] == archiveWeek
                ? archiveHeatmap()
                : weeklyFallbackHeatmap(),
          ),
          200,
        );
      }
      if (path == '/predict') {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['point_id'], 102);
        return http.Response(
          jsonEncode(
            body['week_start'] == archiveWeek
                ? archivePrediction()
                : weeklyPrediction(),
          ),
          200,
        );
      }
      if (path == '/mitigations') {
        expect(query['point_id'], '102');
        expect(query['week'], archiveWeek);
        return http.Response(jsonEncode(mitigations()), 200);
      }
      if (path == '/weekly-lst') {
        expect(query['week'], weeklyWeek);
        return http.Response(
          jsonEncode({
            'week': weeklyWeek,
            'source_table': 'weekly_lst_prediction',
            'districts': [
              {
                'kecamatan': 'Blimbing',
                'week_start': weeklyWeek,
                'n_points': 16,
                'predicted_lst_c': 31.55,
                'model_version': 'urbanheat_extratrees_lst_v1_fixed',
              },
              {
                'kecamatan': 'Klojen',
                'week_start': weeklyWeek,
                'n_points': 7,
                'predicted_lst_c': 31.696,
                'model_version': 'urbanheat_extratrees_lst_v1_fixed',
              },
            ],
            'available_weeks': ['2026-12-14', weeklyWeek],
            'model_versions': ['urbanheat_extratrees_lst_v1_fixed'],
            'warnings': [],
          }),
          200,
        );
      }
      return http.Response('{"detail":"Not found"}', 404);
    });
    final repository = UrbanHeatApiRepository(
      client: client,
      uriBuilder: (path) => Uri.parse('http://test$path'),
    );

    // 1. Shared weeks are the union of archive and weekly-point weeks.
    final weeks = await repository.availableWeeks();
    expect(
      weeks.map((week) => week.toIso8601String().substring(0, 10)),
      [archiveWeek, weeklyWeek],
    );

    // 2. Archive week: heatmap, SHAP prediction, hotspots inputs, mitigation.
    final archiveHeat = await repository.heatmap(
      week: weeks.first,
      model: 'both',
    );
    final archivePoint = archiveHeat.points.single;
    expect(archiveHeat.layers['model1']?.sourceTable,
        'urban_heat_ml_weekly_model1_v1_fixed');
    expect(archivePoint.predictedLstC, 35.6);
    expect(archivePoint.predictedAnomalyC, -0.25);

    final archivePredict = await repository.predict(
      pointId: archivePoint.pointId,
      weekStart: weeks.first,
    );
    expect(archivePredict.model1.valueC, archivePoint.predictedLstC);
    expect(archivePredict.model2.valueC, archivePoint.predictedAnomalyC);
    expect(
      archivePredict.model1.sourceTable,
      archiveHeat.layers['model1']?.sourceTable,
    );
    final shap = archivePredict.model1.shapFactors;
    expect(shap, hasLength(2));
    expect(archivePredict.model1.shapBaseValueC, 34.4);
    expect(
      archivePredict.model1.shapBaseValueC! +
          shap.fold<double>(0, (sum, factor) => sum + factor.contributionCelsius),
      35.6,
    );
    expect(archivePredict.model1.calibration?.status, 'uncalibrated');
    expect(archivePredict.predictionPersisted, isFalse);
    expect(archivePredict.quality?.status, 'complete');

    final mitigationData = await repository.getMitigationsData(
      '102',
      weekStart: weeks.first,
    );
    expect(mitigationData.failure, isNull);
    expect(mitigationData.data?.model1Status, 'available');
    expect(mitigationData.data?.model2Status, 'available');
    expect(mitigationData.data?.heatContext?.lstCategory, 'elevated');
    expect(
      mitigationData.data?.recommendations.map((item) => item.origin),
      containsAll(['data_driven', 'contextual']),
    );
    expect(mitigationData.data?.missingInputs, isNotEmpty);
    final mapped = await repository.getMitigations(
      '102',
      weekStart: weeks.first,
    );
    expect(mapped.failure, isNull);
    expect(mapped.data?.first.title,
        'Plant shade trees and increase tree canopy cover');
    expect(mapped.data?.first.evidenceSummary, contains('NDVI (vegetation index)'));

    // 3. Weekly-point week: computed fallback for Model 1, no Model 2.
    final weeklyHeat = await repository.heatmap(
      week: weeks.last,
      model: 'both',
    );
    final weeklyPoint = weeklyHeat.points.single;
    expect(
      weeklyHeat.layers['model1']?.sourceTable,
      'weekly_lst_prediction_point',
    );
    expect(weeklyHeat.layers['model2']?.availablePoints, 0);
    expect(weeklyPoint.predictedLstC, 35.6);
    expect(weeklyPoint.predictedAnomalyC, isNull);

    final weeklyPredict = await repository.predict(
      pointId: weeklyPoint.pointId,
      weekStart: weeks.last,
    );
    expect(weeklyPredict.model1.valueC, weeklyPoint.predictedLstC);
    expect(
      weeklyPredict.model1.sourceTable,
      'weekly_lst_prediction_point',
    );
    expect(
      weeklyPredict.model1.target,
      'weekly_lst_prediction_point.predicted_lst_c',
    );
    expect(weeklyPredict.model1.shapFactors, isEmpty);
    expect(weeklyPredict.model1.shapNotes, isNotEmpty);
    expect(weeklyPredict.model2.isAvailable, isFalse);
    expect(weeklyPredict.warnings.single, contains('weekly_lst_prediction_point'));

    // 4. District outlook and audit trail of the HTTP calls.
    final weeklyLst = await repository.weeklyLst(week: weeks.last);
    expect(weeklyLst.week, DateTime(2026, 12, 21));
    expect(weeklyLst.districts.map((district) => district.kecamatan),
        ['Blimbing', 'Klojen']);
    expect(weeklyLst.availableWeeks, hasLength(2));

    expect(
      calls.map((call) => call.split('?').first),
      containsAll([
        'GET /weeks/available',
        'GET /heatmap',
        'POST /predict',
        'GET /mitigations',
        'GET /weekly-lst',
      ]),
    );
  });
}
