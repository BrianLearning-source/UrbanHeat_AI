import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/urban_heat_api_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/data/services/urban_heat_pdf_report_service.dart';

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
      final mitigationsResult = await UrbanHeatApiRepository().getMitigations('1');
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
      expect(renderedLines, contains('General planning proposal - not yet implemented'));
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
}
