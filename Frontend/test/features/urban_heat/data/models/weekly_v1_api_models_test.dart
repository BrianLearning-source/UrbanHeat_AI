import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';

void main() {
  group('ApiShapFactor', () {
    test('parses attribution fields', () {
      final factor = ApiShapFactor.fromJson({
        'feature': 'ndvi',
        'title': 'Low Canopy Deficit (NDVI)',
        'value': 0.15,
        'contribution_celsius': 1.2345,
        'percentage': 62,
        'direction': 'increase',
        'impact_label': '+62% impact',
      });

      expect(factor.feature, 'ndvi');
      expect(factor.title, 'Low Canopy Deficit (NDVI)');
      expect(factor.value, 0.15);
      expect(factor.contributionCelsius, 1.2345);
      expect(factor.percentage, 62);
      expect(factor.direction, 'increase');
      expect(factor.impactLabel, '+62% impact');
    });

    test('falls back for missing fields and title', () {
      final factor = ApiShapFactor.fromJson({
        'feature': 'ndbi',
        'contribution_celsius': '-0.5',
        'percentage': '18',
      });

      expect(factor.feature, 'ndbi');
      expect(factor.title, 'ndbi');
      expect(factor.value, isNull);
      expect(factor.contributionCelsius, -0.5);
      expect(factor.percentage, 18);
      expect(factor.direction, '');
      expect(factor.impactLabel, '');
    });
  });

  group('ApiModelOutput', () {
    test('parses SHAP fields, provenance and calibration', () {
      final output = ApiModelOutput.fromJson({
        'status': 'available',
        'value_c': 31.2,
        'model_version': 'urbanheat_extratrees_lst_v1_fixed',
        'target': 'lst_weekly_real',
        'unit': 'degree_Celsius',
        'source_table': 'urban_heat_ml_weekly_model1_v1_fixed',
        'features': ['latitude', 'ndvi'],
        'feature_values': {'latitude': -7.95, 'ndvi': 0.3},
        'shap_factors': [
          {
            'feature': 'ndvi',
            'title': 'Low Canopy Deficit (NDVI)',
            'contribution_celsius': 2.0,
            'percentage': 100,
            'direction': 'increase',
            'impact_label': '+100% impact',
          },
        ],
        'shap_base_value_c': 29.2,
        'shap_notes': ['SHAP values explain the Model 1 prediction.'],
        'notes': ['Weekly prediction computed by Model 1 v1.'],
        'calibration': {
          'status': 'uncalibrated',
          'applied': false,
          'calibration_version': 'uncalibrated-v1',
        },
      });

      expect(output.isAvailable, isTrue);
      expect(output.hasVerifiedFeatureImportance, isTrue);
      expect(output.valueC, 31.2);
      expect(output.modelVersion, 'urbanheat_extratrees_lst_v1_fixed');
      expect(output.sourceTable, 'urban_heat_ml_weekly_model1_v1_fixed');
      expect(output.featureValues['ndvi'], 0.3);
      expect(output.shapFactors.single.feature, 'ndvi');
      expect(output.shapBaseValueC, 29.2);
      expect(output.shapNotes, ['SHAP values explain the Model 1 prediction.']);
      expect(output.calibration?.status, 'uncalibrated');
      expect(output.calibration?.applied, isFalse);
    });

    test('feature names are not treated as verified importance', () {
      final output = ApiModelOutput.fromJson({
        'status': 'available',
        'value_c': 30.5,
        'features': ['ndvi', 'ndbi'],
        'feature_values': {'ndvi': 0.3, 'ndbi': 0.05},
      });

      expect(output.hasVerifiedFeatureImportance, isFalse);
      expect(output.shapFactors, isEmpty);
      expect(output.shapBaseValueC, isNull);
      expect(output.shapNotes, isEmpty);
    });

    test('unavailable output without a value is not available', () {
      final output = ApiModelOutput.fromJson({
        'status': 'not_available',
        'source_table': 'weekly_lst_prediction_point',
      });

      expect(output.isAvailable, isFalse);
      expect(output.valueC, isNull);
      expect(output.sourceTable, 'weekly_lst_prediction_point');
    });
  });

  group('ApiPrediction', () {
    test('parses a weekly-point fallback prediction', () {
      final prediction = ApiPrediction.fromJson({
        'point_id': 102,
        'week_start': '2026-12-21',
        'latitude': -7.95,
        'longitude': 112.63,
        'model1': {
          'status': 'available',
          'value_c': 35.6,
          'model_version': 'urbanheat_extratrees_lst_v1_fixed',
          'target': 'weekly_lst_prediction_point.predicted_lst_c',
          'source_table': 'weekly_lst_prediction_point',
          'features': ['latitude', 'longitude', 'ndvi', 'ndbi'],
          'shap_factors': [],
          'shap_notes': ['SHAP unavailable: test double has no tree model.'],
          'notes': ['Weekly prediction computed by Model 1 v1.'],
        },
        'model2': {
          'status': 'not_available',
          'value_c': null,
          'source_table': 'weekly_lst_prediction_point',
        },
        'prediction_persisted': false,
        'warnings': [
          'This point/week uses weekly_lst_prediction_point; Model 2 is not available.',
        ],
        'dataset_version': {
          'id': 'version-1',
          'version_code': 'training_v3_multiyear_2021_2026',
          'status': 'active',
          'grid_count': 116,
        },
        'quality': {
          'week': '2026-12-21',
          'status': 'no_source',
          'evaluation': {
            'status': 'outside_evaluated_holdout',
            'period_start': '2026-05-04',
            'period_end': '2026-09-28',
          },
        },
      });

      expect(prediction.pointId, 102);
      expect(prediction.weekStart, DateTime(2026, 12, 21));
      expect(prediction.model1.isAvailable, isTrue);
      expect(prediction.model1.valueC, 35.6);
      expect(prediction.model1.sourceTable, 'weekly_lst_prediction_point');
      expect(prediction.model1.shapFactors, isEmpty);
      expect(prediction.model1.shapNotes, isNotEmpty);
      expect(prediction.model2.isAvailable, isFalse);
      expect(prediction.predictionPersisted, isFalse);
      expect(prediction.quality?.status, 'no_source');
      expect(
        prediction.quality?.datasetVersionCode,
        'training_v3_multiyear_2021_2026',
      );
    });

    test('defaults missing prediction fields safely', () {
      final prediction = ApiPrediction.fromJson({
        'point_id': '7',
        'week_start': 'not-a-date',
      });

      expect(prediction.pointId, 7);
      expect(prediction.weekStart, isNull);
      expect(prediction.model1.status, 'unknown');
      expect(prediction.model1.isAvailable, isFalse);
      expect(prediction.model2.isAvailable, isFalse);
      expect(prediction.warnings, isEmpty);
      expect(prediction.predictionPersisted, isFalse);
    });
  });

  group('ApiHeatmapData', () {
    test('parses weekly-point fallback layers, quality and calibration', () {
      final heatmap = ApiHeatmapData.fromJson({
        'week': '2026-12-21',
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
            'lst_calibration_status': 'uncalibrated',
            'observed_lst_c': 29.5,
            'is_full_week': true,
            'label_valid': true,
            'n_real_days': 7,
          },
          {
            'point_id': 103,
            'latitude': -7.98,
            'longitude': 112.66,
            'lst_status': 'no_source_row',
            'anomaly_status': 'no_source_row',
          },
        ],
        'layers': {
          'model1': {
            'source_table': 'weekly_lst_prediction_point',
            'week_column': 'week_start',
            'available_points': 1,
            'missing_points': 1,
            'notes': ['Model 1 computed from stored ndvi/ndbi.'],
          },
          'model2': {
            'source_table': 'weekly_lst_prediction_point',
            'week_column': 'week_start',
            'available_points': 0,
            'missing_points': 2,
            'notes': ['Model 2 anomaly is not available.'],
          },
        },
        'model1_calibration': {
          'status': 'uncalibrated',
          'applied': false,
          'surface_category': 'unknown',
          'calibration_version': 'uncalibrated-v1',
          'provenance': 'no surface calibration',
          'explanation': 'Uncalibrated Model 1 satellite-derived LST prediction.',
        },
        'warnings': [
          'This week uses weekly_lst_prediction_point: Model 2 anomaly is not available.',
        ],
        'dataset_version': {
          'id': 'version-1',
          'version_code': 'training_v3_multiyear_2021_2026',
          'status': 'active',
          'grid_count': 116,
        },
        'quality': {
          'week': '2026-12-21',
          'status': 'complete',
          'evaluation': {
            'status': 'outside_evaluated_holdout',
            'period_start': '2026-05-04',
            'period_end': '2026-09-28',
          },
        },
      });

      expect(heatmap.week, DateTime(2026, 12, 21));
      expect(heatmap.gridPoints, 3);
      expect(heatmap.predictedPoints.map((point) => point.pointId), [102]);
      final point = heatmap.points.first;
      expect(point.predictedLstC, 35.6);
      expect(point.predictedAnomalyC, isNull);
      expect(point.lstStatus, 'available');
      expect(point.anomalyStatus, 'not_available');
      expect(point.lstCalibrationStatus, 'uncalibrated');
      expect(point.observedLstC, 29.5);
      expect(point.isFullWeek, isTrue);
      expect(point.labelValid, isTrue);
      expect(point.nRealDays, 7);
      expect(
        heatmap.layers['model1']?.sourceTable,
        'weekly_lst_prediction_point',
      );
      expect(heatmap.layers['model1']?.availablePoints, 1);
      expect(heatmap.layers['model2']?.missingPoints, 2);
      expect(heatmap.model1Calibration?.status, 'uncalibrated');
      expect(heatmap.model1Calibration?.applied, isFalse);
      expect(heatmap.quality?.status, 'complete');
      expect(heatmap.warnings, hasLength(1));
    });
  });

  group('ApiWeeklyLstData', () {
    test('parses districts, available weeks and drops invalid dates', () {
      final data = ApiWeeklyLstData.fromJson({
        'week': '2026-12-21',
        'source_table': 'weekly_lst_prediction',
        'districts': [
          {
            'kecamatan': 'Blimbing',
            'week_start': '2026-12-21',
            'n_points': 16,
            'predicted_lst_c': 31.55,
            'model_version': 'urbanheat_extratrees_lst_v1_fixed',
          },
          {
            'kecamatan': 'Klojen',
            'week_start': 'invalid-date',
            'predicted_lst_c': null,
          },
        ],
        'available_weeks': ['not-a-date', '2026-12-14', '2026-12-21'],
        'model_versions': ['urbanheat_extratrees_lst_v1_fixed'],
        'warnings': ['District values are weekly predictions.'],
      });

      expect(data.week, DateTime(2026, 12, 21));
      expect(data.districts, hasLength(2));
      expect(data.districts.first.kecamatan, 'Blimbing');
      expect(data.districts.first.nPoints, 16);
      expect(data.districts.first.predictedLstC, 31.55);
      expect(
        data.districts.first.modelVersion,
        'urbanheat_extratrees_lst_v1_fixed',
      );
      expect(data.districts.last.weekStart, isNull);
      expect(data.districts.last.nPoints, isNull);
      expect(
        data.availableWeeks.map((week) => week.toIso8601String().substring(0, 10)),
        ['2026-12-14', '2026-12-21'],
      );
      expect(data.modelVersions, ['urbanheat_extratrees_lst_v1_fixed']);
      expect(data.warnings, ['District values are weekly predictions.']);
    });

    test('defaults empty weekly data safely', () {
      final data = ApiWeeklyLstData.fromJson(const {});

      expect(data.week, isNull);
      expect(data.districts, isEmpty);
      expect(data.availableWeeks, isEmpty);
      expect(data.modelVersions, isEmpty);
      expect(data.warnings, isEmpty);
    });
  });

  group('ApiMitigationsData', () {
    Map<String, dynamic> payload() => {
      'point_id': 80,
      'week_start': '2026-10-12',
      'latitude': -7.95,
      'longitude': 112.63,
      'model1_status': 'available',
      'model2_status': 'available',
      'model1_predicted_lst_c': 33.4,
      'model2_predicted_anomaly_c': 0.8,
      'model1_calibration': {
        'status': 'uncalibrated',
        'applied': false,
        'calibration_version': 'uncalibrated-v1',
      },
      'heat_context': {
        'lst_category': 'moderate',
        'anomaly_category': 'warmer_than_city',
        'lst_c': 33.4,
        'anomaly_c': 0.8,
        'summary': 'Model 1 satellite LST estimate is 33.40 °C (moderate).',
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
          'target': 'Pedestrian walkways',
          'impact': 'Not quantified',
          'description': 'Preventive shade structures.',
          'badge': 'Contextual prevention',
          'details': 'Prioritize exposed entrances.',
          'origin': 'contextual',
        },
        {
          'id': 'personal-hydration',
          'category': 'Personal Heat Protection',
          'title': 'Drink water regularly throughout the day',
          'target': 'Daily personal routine',
          'impact': 'General preventive guidance',
          'description': 'Stay hydrated.',
          'badge': 'Personal protection',
          'details': 'Carry a reusable water bottle.',
          'origin': 'personal_protection',
          'planning_eligible': false,
        },
      ],
      'missing_inputs': ['Road density / surface-material feature'],
      'notes': ['High-LST rule not triggered.'],
      'warnings': ['Recommendations are rule-based planning options.'],
      'dataset_version': {
        'id': 'version-1',
        'version_code': 'training_v3_test',
        'status': 'active',
        'grid_count': 116,
      },
      'quality': {
        'week': '2026-10-12',
        'status': 'complete',
        'evaluation': {
          'status': 'outside_evaluated_holdout',
          'period_start': '2026-05-04',
          'period_end': '2026-09-28',
        },
      },
    };

    test('parses develop-contract recommendations and defaults', () {
      final data = ApiMitigationsData.fromJson(payload());

      expect(data.pointId, 80);
      expect(data.weekStart, DateTime(2026, 10, 12));
      expect(data.model1Status, 'available');
      expect(data.model2Status, 'available');
      expect(data.model1PredictedLstC, 33.4);
      expect(data.model2PredictedAnomalyC, 0.8);
      expect(data.model1Calibration?.status, 'uncalibrated');
      expect(data.heatContext?.lstCategory, 'moderate');
      expect(data.heatContext?.anomalyCategory, 'warmer_than_city');
      expect(data.heatContext?.lstC, 33.4);
      expect(data.missingInputs, ['Road density / surface-material feature']);
      expect(data.notes, ['High-LST rule not triggered.']);
      expect(data.warnings, ['Recommendations are rule-based planning options.']);
      expect(data.quality?.status, 'complete');
      expect(data.recommendations, hasLength(3));

      final dataDriven = data.recommendations.first;
      expect(dataDriven.origin, 'data_driven');
      expect(dataDriven.priority, 'high');
      expect(dataDriven.planningEligible, isTrue);
      expect(dataDriven.dataStatus, 'sufficient');
      expect(dataDriven.implementationSteps, ['Identify unshaded sidewalks.']);
      expect(dataDriven.evidence.single.feature, 'ndvi');
      expect(dataDriven.evidence.single.value, 0.22);

      final contextual = data.recommendations[1];
      expect(contextual.priority, 'medium');
      expect(contextual.planningEligible, isTrue);
      expect(contextual.dataStatus, 'sufficient');
      expect(contextual.implementationSteps, isEmpty);
      expect(contextual.evidence, isEmpty);

      final personal = data.recommendations[2];
      expect(personal.origin, 'personal_protection');
      expect(personal.planningEligible, isFalse);
    });

    test('defaults missing mitigation fields safely', () {
      final data = ApiMitigationsData.fromJson({
        'point_id': 'not-a-number',
        'recommendations': [
          {'id': 'ctx-only', 'title': 'Contextual only'},
        ],
      });

      expect(data.pointId, 0);
      expect(data.weekStart, isNull);
      expect(data.model1Status, 'unknown');
      expect(data.model2Status, 'unknown');
      expect(data.heatContext, isNull);
      expect(data.quality, isNull);
      expect(data.missingInputs, isEmpty);
      expect(data.recommendations.single.origin, 'data_driven');
      expect(data.recommendations.single.priority, 'medium');
      expect(data.recommendations.single.planningEligible, isTrue);
    });
  });

  group('ApiHotspotsData', () {
    test('parses ranking, relation, provenance and calibration', () {
      final data = ApiHotspotsData.fromJson({
        'week': '2026-11-02',
        'model': ['model1', 'model2'],
        'grid_points': 116,
        'ranked_points': 116,
        'city_mean_lst_c': 32.5,
        'points': [
          {
            'rank': 1,
            'point_id': 103,
            'latitude': -7.98,
            'longitude': 112.66,
            'predicted_lst_c': 38.48,
            'predicted_anomaly_c': -0.55,
            'relation_to_city_mean': 'above_city_mean',
            'source_table': 'urban_heat_ml_weekly_model1_v1_fixed',
          },
        ],
        'model1_calibration': {
          'status': 'uncalibrated',
          'applied': false,
          'calibration_version': 'uncalibrated-v1',
        },
        'quality': {
          'week': '2026-11-02',
          'status': 'complete',
          'evaluation': {
            'status': 'outside_evaluated_holdout',
            'period_start': '2026-05-04',
            'period_end': '2026-09-28',
          },
        },
        'warnings': [],
      });

      expect(data.week, DateTime(2026, 11, 2));
      expect(data.rankedPoints, 116);
      expect(data.cityMeanLstC, 32.5);
      expect(data.points.single.rank, 1);
      expect(data.points.single.pointId, 103);
      expect(data.points.single.relationToCityMean, 'above_city_mean');
      expect(
        data.points.single.sourceTable,
        'urban_heat_ml_weekly_model1_v1_fixed',
      );
      expect(data.model1Calibration?.status, 'uncalibrated');
      expect(data.quality?.status, 'complete');
    });
  });
}
