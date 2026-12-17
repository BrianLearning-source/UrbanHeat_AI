import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/data/services/urban_heat_pdf_report_service.dart';

DateTime _mondayOf(DateTime value) {
  final day = DateTime(value.year, value.month, value.day);
  return day.subtract(Duration(days: day.weekday - DateTime.monday));
}

void main() {
  const service = UrbanHeatPdfReportService();
  final prediction = ApiPrediction(
    pointId: 1,
    weekStart: DateTime(2026, 9, 28),
    latitude: -7.93883,
    longitude: 112.57348,
    model1: const ApiModelOutput(
      status: 'available',
      modelVersion: 'urbanheat_extratrees_lst_v1_fixed',
      target: 'lst_weekly_train',
      unit: 'degree_Celsius',
      valueC: 31.32,
      sourceTable: 'urban_heat_ml_weekly_model1_v1_fixed',
      features: [
        'latitude',
        'longitude',
        'ndvi',
        'ndbi',
        'aqua_share',
        'doy_sin',
        'doy_cos',
      ],
      featureValues: {
        'latitude': -7.93883,
        'longitude': 112.57348,
        'ndvi': 0.38883,
        'ndbi': -0.01033,
        'aqua_share': 0.28571,
        'doy_sin': -0.99872,
        'doy_cos': -0.05051,
      },
      notes: [],
    ),
    model2: const ApiModelOutput(
      status: 'available',
      modelVersion: 'urbanheat_spatial_anomaly_hgb_v1_fixed',
      target: 'target_anomaly',
      unit: 'degree_Celsius',
      valueC: -0.45,
      sourceTable: 'urban_heat_ml_weekly_model2_v1_fixed',
      features: ['longitude', 'latitude'],
      featureValues: {'longitude': 112.57348, 'latitude': -7.93883},
      notes: [],
    ),
    warnings: const ['Hindcast-style reconstruction, not a forecast.'],
    predictionPersisted: false,
  );

  test(
    'UrbanHeatPdfReportService includes all available mitigation recommendations and 4 input fields',
    () async {
      final client = MockClient((request) async {
        if (request.url.path == '/weeks/available') {
          return http.Response(
            jsonEncode({
              'requested_model': 'both',
              'weeks': {},
              'shared_weeks': ['2026-09-28'],
            }),
            200,
          );
        }
        if (request.url.path == '/mitigations') {
          return http.Response(
            jsonEncode({
              'point_id': 1,
              'week_start': '2026-09-28',
              'model1_status': 'available',
              'model2_status': 'available',
              'recommendations': [
                {
                  'id': 'greening-low-ndvi',
                  'category': 'Vegetation & Tree Canopy',
                  'title': 'Increase shaded vegetation',
                  'priority': 'high',
                  'target': 'Selected area',
                  'impact': 'Not quantified',
                  'description': 'Rule-based planning option; no measured relief is claimed.',
                  'badge': 'Data-driven recommendation',
                  'details': 'Applies to areas with low NDVI.',
                },
                {
                  'id': 'cool-surfaces-builtup',
                  'category': 'Buildings & Rooftops',
                  'title': 'Use reflective or cool roofing',
                  'priority': 'medium',
                  'target': 'Selected area',
                  'impact': 'Not quantified',
                  'description': 'Rule-based planning option; no measured relief is claimed.',
                  'badge': 'Data-driven recommendation',
                  'details': 'Applies to built-up areas with elevated LST.',
                },
                {
                  'id': 'ctx-pedestrian-canopies',
                  'category': 'Shade Canopies & Awnings',
                  'title': 'Add shade along walking routes',
                  'priority': 'medium',
                  'target': 'Selected area',
                  'impact': 'Not quantified',
                  'description': 'Contextual prevention option; no measured relief is claimed.',
                  'badge': 'Contextual prevention',
                  'details': 'Applies to exposed pedestrian corridors.',
                  'origin': 'contextual',
                },
              ],
              'dataset_version': {
                'id': 'v1',
                'version_code': 'v1',
                'status': 'active',
                'grid_count': 116,
              },
              'quality': {
                'week': '2026-09-28',
                'status': 'complete',
                'evaluation': {
                  'status': 'evaluated_holdout',
                  'period_start': '2026-05-04',
                  'period_end': '2026-09-28',
                },
              },
            }),
            200,
          );
        }
        return http.Response('Not found', 404);
      });
      final mitigationsResult = await UrbanHeatApiRepository(
        client: client,
        uriBuilder: (path) => Uri.parse('http://localhost$path'),
      ).getMitigations('1');
      final mitigations = mitigationsResult.data ?? const [];
      expect(mitigations, hasLength(3));

      final displayedFeatures = UrbanHeatPdfReportService.displayFeatureEntries(
        prediction.model1.featureValues,
      );
      expect(
        displayedFeatures.map((e) => e.key).toList(),
        ['latitude', 'longitude', 'ndvi', 'ndbi'],
      );

      final renderedLines = mitigations
          .expand(
            (item) => UrbanHeatPdfReportService.buildMitigationReportLines(
              prediction,
              item,
            ),
          )
          .join('\n');
      expect(renderedLines, contains('Increase shaded vegetation'));
      expect(renderedLines, contains('Use reflective or cool roofing'));
      expect(renderedLines, contains('Add shade along walking routes'));
      expect(renderedLines, contains('Grid #1, Kota Malang'));
      expect(renderedLines, contains('Rule-based planning proposal - not yet implemented'));
      expect(renderedLines, contains('no measured temperature reduction is claimed'));

      final bytes = await service.buildReportBytes(
        prediction: prediction,
        mitigations: mitigations,
        compress: false,
      );

      expect(bytes.length, greaterThan(1000));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      final rawPdf = latin1.decode(bytes);
      expect(rawPdf, contains('/Count 2'));
    },
  );

  test(
    'UrbanHeatPdfReportService handles empty mitigation recommendations clearly',
    () async {
      expect(
        UrbanHeatPdfReportService.emptyMitigationMessage(prediction.pointId),
        'No mitigation recommendations were returned for Grid #1.',
      );

      final bytes = await service.buildReportBytes(
        prediction: prediction,
        mitigations: const [],
        compress: false,
      );

      expect(bytes.length, greaterThan(1000));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    },
  );

  test(
    'UrbanHeatPdfReportService distinguishes backend mitigation failure',
    () async {
      expect(
        UrbanHeatPdfReportService.mitigationFailedMessage(prediction.pointId),
        'Unable to load mitigation recommendations for Grid #1 because the backend request failed.',
      );

      final bytes = await service.buildReportBytes(
        prediction: prediction,
        mitigations: const [],
        mitigationLoadFailed: true,
        compress: false,
      );

      expect(bytes.length, greaterThan(1000));
      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
    },
  );

  test(
    'UrbanHeatPdfReportService includes SHAP attributions and forecast notes',
    () async {
      final futureWeek = _mondayOf(
        DateTime.now().add(const Duration(days: 14)),
      );
      final forecastPrediction = ApiPrediction(
        pointId: 102,
        weekStart: futureWeek,
        latitude: -7.95,
        longitude: 112.63,
        model1: const ApiModelOutput(
          status: 'available',
          valueC: 35.6,
          modelVersion: 'urbanheat_extratrees_lst_v1_fixed',
          target: 'lst_weekly_real',
          unit: 'degree_Celsius',
          sourceTable: 'urban_heat_ml_weekly_model1_v1_fixed',
          features: ['ndvi', 'ndbi'],
          featureValues: {'ndvi': 0.3, 'ndbi': 0.05},
          shapBaseValueC: 34.4,
          shapFactors: [
            ApiShapFactor(
              feature: 'ndvi',
              title: 'Low Canopy Deficit (NDVI)',
              contributionCelsius: 2.1,
              percentage: 70,
              direction: 'increase',
              impactLabel: '+70% impact',
            ),
            ApiShapFactor(
              feature: 'ndbi',
              title: 'Built-up Surface (NDBI)',
              contributionCelsius: -0.9,
              percentage: 30,
              direction: 'decrease',
              impactLabel: '-30% impact',
            ),
          ],
          shapNotes: [
            'SHAP values explain the Model 1 prediction; they are attributions, not causal effects.',
          ],
        ),
        model2: const ApiModelOutput(
          status: 'not_available',
          sourceTable: 'weekly_lst_prediction_point',
        ),
        predictionPersisted: false,
      );

      final bytes = await service.buildReportBytes(
        prediction: forecastPrediction,
        mitigations: const [],
        compress: false,
      );
      final rawPdf = latin1.decode(bytes);

      expect(ascii.decode(bytes.sublist(0, 5)), '%PDF-');
      // PDF text is written as one TJ chunk per word.
      expect(rawPdf, contains('[(Attributions)]'));
      expect(rawPdf, contains('[(34.40)]'));
      expect(rawPdf, contains('[(+2.10)]'));
      expect(rawPdf, contains('[(70%)]'));
      expect(rawPdf, contains('[(attributions,)]'));
      expect(rawPdf, contains('[(forecast)]'));
      expect(rawPdf, isNot(contains('[(hindcast)]')));
    },
  );

  test(
    'UrbanHeatPdfReportService labels past weeks as hindcast and shows SHAP notes',
    () async {
      final pastWeek = _mondayOf(
        DateTime.now().subtract(const Duration(days: 28)),
      );
      final hindcastPrediction = ApiPrediction(
        pointId: 102,
        weekStart: pastWeek,
        latitude: -7.95,
        longitude: 112.63,
        model1: const ApiModelOutput(
          status: 'available',
          valueC: 35.6,
          sourceTable: 'urban_heat_ml_weekly_model1_v1_fixed',
          features: ['ndvi'],
          featureValues: {'ndvi': 0.3},
          shapNotes: ['SHAP unavailable: test double has no tree model.'],
        ),
        model2: const ApiModelOutput(status: 'not_available'),
      );

      final bytes = await service.buildReportBytes(
        prediction: hindcastPrediction,
        mitigations: const [],
        compress: false,
      );
      final rawPdf = latin1.decode(bytes);

      expect(rawPdf, contains('[(hindcast)]'));
      expect(rawPdf, contains('[(unavailable:)]'));
      expect(rawPdf, contains('[(double)]'));
      expect(rawPdf, isNot(contains('[(Attributions)]')));
      expect(rawPdf, isNot(contains('[(+2.10)]')));
    },
  );
}
