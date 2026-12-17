import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/mock_urban_heat_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/domain/repositories/urban_heat_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/contributing_factors_page.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/mitigation_page.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/prediction_result_page.dart';
import 'package:urbanheat_ai/shared/widgets/urban_heat_map.dart';

import '../../../support/test_blank_tile_provider.dart';

String _iso(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

DateTime _mondayOf(DateTime value) {
  final day = DateTime(value.year, value.month, value.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

ApiPrediction _prediction({
  required DateTime week,
  bool withShap = true,
  String qualityStatus = 'complete',
  bool? isFullWeek = true,
  int? nRealDays = 7,
}) {
  return ApiPrediction.fromJson({
    'point_id': 102,
    'week_start': _iso(week),
    'latitude': -7.95,
    'longitude': 112.63,
    'model1': {
      'status': 'available',
      'value_c': 35.6,
      'model_version': 'urbanheat_extratrees_lst_v1_fixed',
      'target': 'lst_weekly_real',
      'unit': 'degree_Celsius',
      'source_table': 'urban_heat_ml_weekly_model1_v1_fixed',
      'features': [
        'latitude',
        'longitude',
        'ndvi',
        'ndbi',
        'aqua_share',
        'doy_sin',
        'doy_cos',
      ],
      'feature_values': {
        'latitude': -7.95,
        'longitude': 112.63,
        'ndvi': 0.3,
        'ndbi': 0.05,
        'aqua_share': 0.5,
        'doy_sin': -0.7,
        'doy_cos': 0.7,
      },
      if (withShap) ...{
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
      } else ...{
        'shap_factors': [],
        'shap_notes': ['SHAP unavailable: test double has no tree model.'],
      },
      'notes': [],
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
      'status': 'evaluated_holdout',
      'period_start': '2026-05-04',
      'period_end': '2026-09-28',
    },
    'quality': {
      'week': _iso(week),
      'status': qualityStatus,
      'is_full_week': isFullWeek,
      'label_valid': true,
      'n_real_days': nRealDays,
      'evaluation': {
        'status': 'evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
  });
}

ApiMitigationsData _mitigations({
  required DateTime week,
  bool includeDataDriven = true,
  String anomalyCategory = 'near_city_average',
  double anomalyC = -0.25,
}) {
  return ApiMitigationsData.fromJson({
    'point_id': 102,
    'week_start': _iso(week),
    'latitude': -7.95,
    'longitude': 112.63,
    'model1_status': 'available',
    'model2_status': 'available',
    'model1_predicted_lst_c': 35.6,
    'model2_predicted_anomaly_c': anomalyC,
    'model1_calibration': {
      'status': 'uncalibrated',
      'applied': false,
      'calibration_version': 'uncalibrated-v1',
    },
    'heat_context': {
      'lst_category': 'elevated',
      'anomaly_category': anomalyCategory,
      'lst_c': 35.6,
      'anomaly_c': anomalyC,
      'summary': 'Model 1 satellite LST estimate is 35.60 °C (elevated).',
    },
    'recommendations': [
      if (includeDataDriven)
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
        'planning_eligible': true,
      },
      {
        'id': 'personal-hydration',
        'category': 'Personal Heat Protection',
        'title': 'Drink water regularly throughout the day',
        'priority': 'medium',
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
    'notes': ['High-LST rule evaluated.'],
    'warnings': ['Recommendations are rule-based planning options.'],
    'quality': {
      'week': _iso(week),
      'status': 'complete',
      'evaluation': {
        'status': 'evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
    },
  });
}

class _FakeApiRepository extends UrbanHeatApiRepository {
  _FakeApiRepository({
    required this.weeks,
    this.prediction,
    this.predictionError,
    this.mitigations,
  });

  final List<DateTime> weeks;
  final ApiPrediction? prediction;
  final Object? predictionError;
  final ApiMitigationsData? mitigations;

  @override
  Future<List<DateTime>> availableWeeks() async => weeks;

  @override
  Future<ApiPrediction> predict({
    required int pointId,
    required DateTime weekStart,
  }) async {
    if (predictionError != null) throw predictionError!;
    return prediction!;
  }

  @override
  Future<UrbanHeatResult<ApiMitigationsData>> getMitigationsData(
    String gridId, {
    DateTime? weekStart,
  }) async {
    return (data: mitigations, failure: null);
  }
}

Future<void> _pumpPage(WidgetTester tester, Widget page) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(MaterialApp(home: page));
  await tester.pump();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  setUp(() {
    UrbanHeatMap.testTileProvider = TestBlankTileProvider();
    UrbanHeatMap.testTileUrlTemplate = testBlankTileUrlTemplate;
    UrbanHeatMap.disableMarkerPulseForTests = true;
  });
  tearDown(() {
    UrbanHeatMap.testTileProvider = null;
    UrbanHeatMap.testTileUrlTemplate = null;
    UrbanHeatMap.disableMarkerPulseForTests = false;
  });

  final now = DateTime.now();
  final futureWeek = _mondayOf(now.add(const Duration(days: 14)));
  final pastWeek = _mondayOf(now.subtract(const Duration(days: 28)));

  group('PredictionResultPage weekly v1', () {
    testWidgets('renders SHAP contributions for a forecast week', (
      tester,
    ) async {
      final repository = _FakeApiRepository(
        weeks: [pastWeek, futureWeek],
        prediction: _prediction(week: futureWeek),
      );

      await _pumpPage(
        tester,
        PredictionResultPage(
          apiRepository: repository,
          predictionArgs: {'pointId': 102, 'week': futureWeek},
        ),
      );

      expect(find.text('Prediction Result'), findsOneWidget);
      expect(find.text('Model output · forecast'), findsOneWidget);
      expect(find.text('Model output · hindcast'), findsNothing);
      expect(
        find.text('Forecast from archived weekly features.'),
        findsOneWidget,
      );
      expect(find.text('35.60 °C'), findsOneWidget);
      expect(find.text('SHAP Contributions (Model 1)'), findsOneWidget);
      expect(
        find.text('Base value (offset-adjusted)'),
        findsOneWidget,
      );
      expect(find.text('34.40 °C'), findsOneWidget);
      expect(find.text('Low Canopy Deficit (NDVI)'), findsOneWidget);
      expect(find.text('+2.10 °C'), findsOneWidget);
      expect(find.text('+70% impact · ndvi'), findsOneWidget);
      expect(find.text('Built-up Surface (NDBI)'), findsOneWidget);
      expect(find.text('-0.90 °C'), findsOneWidget);
      expect(find.text('-30% impact · ndbi'), findsOneWidget);
      expect(
        find.textContaining('attributions, not causal effects'),
        findsOneWidget,
      );
      expect(find.text('Historical data is available for this period.'),
          findsOneWidget);
    });

    testWidgets('renders hindcast label, quality warning and hides SHAP card', (
      tester,
    ) async {
      final repository = _FakeApiRepository(
        weeks: [pastWeek],
        prediction: _prediction(
          week: pastWeek,
          withShap: false,
          qualityStatus: 'incomplete',
          isFullWeek: false,
          nRealDays: 5,
        ),
      );

      await _pumpPage(
        tester,
        PredictionResultPage(
          apiRepository: repository,
          predictionArgs: {'pointId': 102, 'week': pastWeek},
        ),
      );

      expect(find.text('Model output · hindcast'), findsOneWidget);
      expect(find.text('Model output · forecast'), findsNothing);
      expect(
        find.text('Hindcast reconstruction from archived weekly features.'),
        findsOneWidget,
      );
      expect(find.text('SHAP Contributions (Model 1)'), findsNothing);
      expect(
        find.text('Data for this period is incomplete.'),
        findsOneWidget,
      );
      expect(find.text('Week of ${_iso(pastWeek)}'), findsOneWidget);
    });

    testWidgets('shows a friendly error when the prediction cannot load', (
      tester,
    ) async {
      final repository = _FakeApiRepository(
        weeks: [pastWeek],
        predictionError: StateError('backend unavailable'),
      );

      await _pumpPage(
        tester,
        PredictionResultPage(
          apiRepository: repository,
          predictionArgs: {'pointId': 102, 'week': pastWeek},
        ),
      );

      expect(
        find.text("We couldn't load this prediction. Please try again later."),
        findsOneWidget,
      );
    });
  });

  group('ContributingFactorsPage weekly v1', () {
    testWidgets('renders SHAP factors and Model 1 input values', (
      tester,
    ) async {
      final week = _mondayOf(now.subtract(const Duration(days: 28)));
      final repository = _FakeApiRepository(
        weeks: [week],
        prediction: _prediction(week: week),
      );

      await _pumpPage(
        tester,
        ContributingFactorsPage(
          gridId: '102',
          repository: const MockUrbanHeatRepository(),
          apiRepository: repository,
          selectedWeek: week,
        ),
      );

      expect(find.text('Contributing Factors'), findsOneWidget);
      expect(find.text('SHAP Contributions (Model 1)'), findsOneWidget);
      expect(find.text('Base value (offset-adjusted)'), findsOneWidget);
      expect(find.text('34.40 °C'), findsOneWidget);
      expect(find.text('Low Canopy Deficit (NDVI)'), findsOneWidget);
      expect(find.text('+2.10 °C'), findsOneWidget);
      expect(find.text('+70% impact'), findsOneWidget);
      expect(find.text('Built-up Surface (NDBI)'), findsOneWidget);
      expect(find.text('-0.90 °C'), findsOneWidget);
      expect(
        find.textContaining('attributions, not causal effects'),
        findsOneWidget,
      );
      expect(find.text('These are the exact transformed input values sent to '
          'Model 1. They are model inputs, not causal explanations.'),
          findsOneWidget);
      expect(find.text('0.300000'), findsOneWidget);
    });

    testWidgets('shows the unavailable card with the backend note', (
      tester,
    ) async {
      final week = _mondayOf(now.subtract(const Duration(days: 28)));
      final repository = _FakeApiRepository(
        weeks: [week],
        prediction: _prediction(week: week, withShap: false),
      );

      await _pumpPage(
        tester,
        ContributingFactorsPage(
          gridId: '102',
          repository: const MockUrbanHeatRepository(),
          apiRepository: repository,
          selectedWeek: week,
        ),
      );

      expect(find.text('Feature importance unavailable'), findsOneWidget);
      expect(
        find.text('SHAP unavailable: test double has no tree model.'),
        findsOneWidget,
      );
      expect(find.text('SHAP Contributions (Model 1)'), findsNothing);
    });
  });

  group('MitigationPage weekly v1', () {
    testWidgets('renders develop-contract recommendations and heat context', (
      tester,
    ) async {
      final week = _mondayOf(now.subtract(const Duration(days: 28)));
      final repository = _FakeApiRepository(
        weeks: [week],
        prediction: _prediction(week: week),
        mitigations: _mitigations(week: week),
      );

      await _pumpPage(
        tester,
        MitigationPage(
          gridId: '102',
          repository: const MockUrbanHeatRepository(),
          apiRepository: repository,
          selectedWeek: week,
        ),
      );

      expect(find.textContaining('Heat Mitigation'), findsOneWidget);
      expect(find.text('Selected Area & Heat Overview'), findsOneWidget);
      expect(
        find.text(
          'Model 1 satellite LST: 35.60 °C (available) • uncalibrated',
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Model 2 spatial anomaly: -0.25 °C (near city average) (available)',
        ),
        findsOneWidget,
      );
      expect(find.text('LST: ELEVATED'), findsOneWidget);
      expect(
        find.text('Data-driven Environmental Recommendations'),
        findsOneWidget,
      );
      expect(find.text('Additional Environmental Prevention'), findsOneWidget);
      expect(find.text('Personal Heat Protection'), findsOneWidget);
      expect(
        find.text('Plant shade trees and increase tree canopy cover'),
        findsOneWidget,
      );
      expect(find.text('Install shade canopies along walkways'), findsOneWidget);
      expect(
        find.text('Drink water regularly throughout the day'),
        findsOneWidget,
      );
      expect(find.text('Data basis'), findsOneWidget);
      expect(
        find.textContaining('NDVI (vegetation index)'),
        findsOneWidget,
      );
      // Only planning-eligible recommendations show the action button.
      expect(find.text('Add to Planning'), findsNWidgets(2));
      expect(find.text('Data availability & limitations'), findsOneWidget);
      expect(find.text('Export PDF Report'), findsOneWidget);
    });

    testWidgets('explains when no data-driven threshold is triggered', (
      tester,
    ) async {
      final week = _mondayOf(now.subtract(const Duration(days: 28)));
      final repository = _FakeApiRepository(
        weeks: [week],
        prediction: _prediction(week: week),
        mitigations: _mitigations(week: week, includeDataDriven: false),
      );

      await _pumpPage(
        tester,
        MitigationPage(
          gridId: '102',
          repository: const MockUrbanHeatRepository(),
          apiRepository: repository,
          selectedWeek: week,
        ),
      );

      expect(
        find.textContaining(
          'No specific data threshold was triggered for this grid and week.',
        ),
        findsOneWidget,
      );
      expect(find.text('Additional Environmental Prevention'), findsOneWidget);
      expect(find.text('Personal Heat Protection'), findsOneWidget);
      expect(
        find.text('Plant shade trees and increase tree canopy cover'),
        findsNothing,
      );
      expect(find.text('Add to Planning'), findsOneWidget);
    });
  });
}
