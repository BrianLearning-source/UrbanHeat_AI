import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../domain/entities/mitigation.dart';
import '../models/urban_heat_api_models.dart';
import 'pdf_downloader.dart';

class UrbanHeatPdfReportService {
  const UrbanHeatPdfReportService();

  Future<Uint8List> buildReportBytes({
    required ApiPrediction prediction,
    List<Mitigation> mitigations = const [],
    bool mitigationLoadFailed = false,
    List<ApiObservation> observations = const [],
    DateTime? generatedAt,
    bool compress = true,
  }) async {
    final now = (generatedAt ?? DateTime.now()).toUtc();
    final pdf = pw.Document(
      title: 'UrbanHeat AI — Grid #${prediction.pointId} Analysis Report',
      author: 'UrbanHeat AI',
      compress: compress,
    );

    final weekText = prediction.weekStart != null
        ? _formatDate(prediction.weekStart!)
        : 'Not reported';
    final generatedText =
        '${_formatDate(now)} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} UTC';
    final latText = prediction.latitude?.toStringAsFixed(5) ?? 'Not available';
    final lonText = prediction.longitude?.toStringAsFixed(5) ?? 'Not available';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(32),
        header: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(bottom: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.75),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'UrbanHeat AI | Urban Heat Analysis Report',
                style: pw.TextStyle(
                  fontSize: 9,
                  fontWeight: pw.FontWeight.bold,
                  color: PdfColors.blueGrey700,
                ),
              ),
              pw.Text(
                'Kota Malang | Grid #${prediction.pointId}',
                style: const pw.TextStyle(
                  fontSize: 9,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        footer: (context) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: PdfColors.grey300, width: 0.75),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Generated $generatedText | Data provenance: UrbanHeat AI Backend',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
              pw.Text(
                'Page ${context.pageNumber} of ${context.pagesCount}',
                style: const pw.TextStyle(
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
            ],
          ),
        ),
        build: (context) => [
          // 1. Cover / Report Header
          pw.Container(
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: PdfColor.fromInt(0xFF0F2D37),
              borderRadius: pw.BorderRadius.circular(8),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'UrbanHeat AI',
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromInt(0xFFFF8A34),
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Urban Heat Analysis Report',
                  style: pw.TextStyle(
                    fontSize: 20,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
                pw.SizedBox(height: 6),
                pw.Text(
                  'Study Area: Kota Malang  |  Target Week: $weekText  |  Generated: $generatedText',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColors.grey200,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 16),

          // 2. Analysis Overview
          _sectionHeading('1. Analysis Overview'),
          _keyValueTable([
            ['Grid Point ID', '#${prediction.pointId}'],
            ['Latitude / Longitude', '$latText, $lonText'],
            ['Selected Target Week (Monday)', weekText],
            [
              'Model 1 Version',
              prediction.model1.modelVersion ?? 'Not reported',
            ],
            [
              'Model 2 Version',
              prediction.model2.modelVersion ?? 'Not reported',
            ],
            [
              'Data Source & Provenance',
              '${prediction.model1.sourceTable ?? 'Model 1 table'} / ${prediction.model2.sourceTable ?? 'Model 2 table'} (Prediction persisted: ${prediction.predictionPersisted})',
            ],
          ]),
          pw.SizedBox(height: 14),

          // 3. Prediction Summary
          _sectionHeading('2. Prediction Summary'),
          _keyValueTable([
            [
              'Model 1 | Absolute LST (deg C)',
              prediction.model1.valueC != null
                  ? '${prediction.model1.valueC!.toStringAsFixed(2)} deg C'
                  : 'Unavailable (${prediction.model1.status})',
            ],
            [
              'Model 1 | Target & Status',
              '${prediction.model1.target ?? 'Weekly LST'} | ${_statusText(prediction.model1)}',
            ],
            [
              'Model 2 | Spatial Anomaly (deg C)',
              prediction.model2.valueC != null
                  ? '${prediction.model2.valueC! >= 0 ? '+' : ''}${prediction.model2.valueC!.toStringAsFixed(2)} deg C'
                  : 'Unavailable (${prediction.model2.status})',
            ],
            [
              'Model 2 | Target & Status',
              '${prediction.model2.target ?? 'Spatial anomaly'} | ${_statusText(prediction.model2)}',
            ],
          ]),
          pw.SizedBox(height: 6),
          pw.Text(
            'Note: Model 1 (ExtraTreesRegressor absolute LST) and Model 2 (HistGradientBoostingRegressor spatial anomaly) are independent layers and are never averaged or added together.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 14),

          // 4. Prediction Area Context
          _sectionHeading('3. Prediction Area Context'),
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: PdfColors.grey300),
              borderRadius: pw.BorderRadius.circular(6),
              color: PdfColors.grey50,
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Selected Grid Coordinate: $latText, $lonText (Kota Malang)',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  'Historical Observations Linked to Grid #${prediction.pointId}: ${observations.length} record(s).',
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  'Map Attribution: (c) OpenStreetMap contributors (Interactive map tiles are rendered in the application UI).',
                  style: const pw.TextStyle(
                    fontSize: 8.5,
                    color: PdfColors.grey600,
                  ),
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),

          // 5. Model Diagnostics
          _sectionHeading('4. Model Diagnostics'),
          _keyValueTable([
            [
              'Model 1 Bundle / Output',
              '${prediction.model1.modelVersion != null ? 'Loaded' : 'Not loaded'} | ${_statusText(prediction.model1)}',
            ],
            [
              'Model 2 Bundle / Output',
              '${prediction.model2.modelVersion != null ? 'Loaded' : 'Not loaded'} | ${_statusText(prediction.model2)}',
            ],
            [
              'Input Feature Counts',
              'Model 1: ${prediction.model1.features.length} features | Model 2: ${prediction.model2.features.length} features',
            ],
          ]),
          if (prediction.warnings.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              'Backend Warnings:',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            ...prediction.warnings.map(
              (warning) => pw.Padding(
                padding: const pw.EdgeInsets.only(top: 2),
                child: pw.Text(
                  '- $warning',
                  style: const pw.TextStyle(fontSize: 9),
                ),
              ),
            ),
          ],
          pw.SizedBox(height: 14),

          // 6. Contributing Factors / Model Input Values
          _sectionHeading('5. Contributing Factors / Model Input Values'),
          pw.Text(
            'Disclosure: The table below lists actual archived model input values (latitude, longitude, NDVI, NDBI) used for inference; they are not causal explanations.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 6),
          if (_displayFeatureEntries(prediction.model1.featureValues).isEmpty)
            pw.Text(
              'No input feature values were returned for Model 1.',
              style: const pw.TextStyle(fontSize: 9.5),
            )
          else
            _featureTable(prediction.model1.featureValues),
          if (prediction.model1.shapFactors.isNotEmpty) ...[
            pw.SizedBox(height: 10),
            pw.Text(
              'SHAP Attributions (Model 1):',
              style: pw.TextStyle(
                fontSize: 9.5,
                fontWeight: pw.FontWeight.bold,
              ),
            ),
            pw.SizedBox(height: 4),
            _shapTable(
              prediction.model1.shapFactors,
              prediction.model1.shapBaseValueC,
            ),
            pw.SizedBox(height: 2),
            pw.Text(
              'SHAP values are attributions, not causal effects.',
              style: const pw.TextStyle(
                fontSize: 8.5,
                color: PdfColors.grey700,
              ),
            ),
          ] else if (prediction.model1.shapNotes.isNotEmpty) ...[
            pw.SizedBox(height: 6),
            pw.Text(
              prediction.model1.shapNotes.join(' '),
              style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
            ),
          ],
          pw.SizedBox(height: 14),

          // 7. Mitigation Recommendations
          _sectionHeading('6. Mitigation Recommendations (Proposals)'),
          pw.Text(
            'Disclaimer: Recommendations below are general planning proposals for Grid #${prediction.pointId} (Kota Malang). They are not confirmed implementations and do not represent measured temperature reductions.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
          ),
          pw.SizedBox(height: 6),
          if (mitigationLoadFailed)
            pw.Text(
              mitigationFailedMessage(prediction.pointId),
              style: const pw.TextStyle(fontSize: 9.5),
            )
          else if (mitigations.isEmpty)
            pw.Text(
              emptyMitigationMessage(prediction.pointId),
              style: const pw.TextStyle(fontSize: 9.5),
            )
          else
            ...mitigations.map((item) {
              final lines = buildMitigationReportLines(prediction, item);
              return pw.Container(
                margin: const pw.EdgeInsets.only(bottom: 8),
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(4),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      lines.first,
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.SizedBox(height: 3),
                    for (final line in lines.skip(1))
                      pw.Text(line, style: const pw.TextStyle(fontSize: 9)),
                  ],
                ),
              );
            }),
          pw.SizedBox(height: 14),

          // 8. Data Limitations and Disclaimer
          _sectionHeading('7. Data Limitations and Disclaimer'),
          pw.Text(
            '- Hindcast vs Forecast: Predictions are hindcast-style reconstructions computed from archived weekly satellite and meteorological features for the target week, not future weather forecasts.\n'
            '- Observations vs Predictions: Stored observations (urban_heat_observations) represent historical records and are kept strictly separate from ML model outputs.\n'
            '- Missing Data: Grid points lacking required input features are reported as unavailable and are never filled with synthetic estimates.',
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
          ),
        ],
      ),
    );

    return pdf.save();
  }

  Future<String> exportAndDownload({
    required ApiPrediction prediction,
    List<Mitigation> mitigations = const [],
    bool mitigationLoadFailed = false,
    List<ApiObservation> observations = const [],
  }) async {
    final bytes = await buildReportBytes(
      prediction: prediction,
      mitigations: mitigations,
      mitigationLoadFailed: mitigationLoadFailed,
      observations: observations,
    );
    final weekStr = prediction.weekStart != null
        ? _formatDate(prediction.weekStart!)
        : 'unknown_week';
    final fileName = 'urbanheat_malang_grid_${prediction.pointId}_$weekStr.pdf';
    return downloadPdfBytes(bytes, fileName);
  }

  static String _formatDate(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}-$m-$d';
  }

  static String _statusText(ApiModelOutput model) {
    final normalized = model.status.toLowerCase();
    if (normalized.contains('skip')) return 'Skipped';
    if (model.isAvailable && model.valueC != null && model.valueC!.isFinite) {
      return 'Prediction available';
    }
    return 'Unavailable (${model.status})';
  }

  @visibleForTesting
  static String emptyMitigationMessage(int pointId) =>
      'No mitigation recommendations were returned for Grid #$pointId.';

  @visibleForTesting
  static String mitigationFailedMessage(int pointId) =>
      'Unable to load mitigation recommendations for Grid #$pointId because the backend request failed.';

  static const List<String> _displayedFeatureKeys = [
    'latitude',
    'longitude',
    'ndvi',
    'ndbi',
  ];

  @visibleForTesting
  static List<MapEntry<String, double?>> displayFeatureEntries(
    Map<String, double?> featureValues,
  ) => _displayFeatureEntries(featureValues);

  static List<MapEntry<String, double?>> _displayFeatureEntries(
    Map<String, double?> featureValues,
  ) => [
    for (final key in _displayedFeatureKeys)
      if (featureValues.containsKey(key)) MapEntry(key, featureValues[key]),
  ];

  @visibleForTesting
  static List<String> buildMitigationReportLines(
    ApiPrediction prediction,
    Mitigation item,
  ) => [
    '${item.title} (${item.category} | ${item.badge})',
    'Classification & Status: General planning proposal - not yet implemented.',
    'Description & Purpose: ${item.description}',
    'Target Area: Grid #${prediction.pointId}, Kota Malang (${item.target}).',
    'Area Heat Context Relevance: ${_areaHeatRelevance(prediction)}',
    'Expected Qualitative Benefit: ${item.details} Impact status: ${item.impact} (qualitative only; no measured temperature reduction is claimed).',
    'Practical Considerations: Assess local site feasibility, surface/canopy constraints, and municipal maintenance readiness before implementation.',
  ];

  static String _areaHeatRelevance(ApiPrediction prediction) {
    final m1 = prediction.model1.valueC != null
        ? 'Model 1 predicted LST is ${prediction.model1.valueC!.toStringAsFixed(2)} deg C'
        : 'Model 1 LST is unavailable';
    final m2 = prediction.model2.valueC != null
        ? 'Model 2 spatial anomaly is ${prediction.model2.valueC! >= 0 ? '+' : ''}${prediction.model2.valueC!.toStringAsFixed(2)} deg C'
        : 'Model 2 spatial anomaly is unavailable';
    return '$m1; $m2.';
  }

  static pw.Widget _sectionHeading(String title) => pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 6),
    child: pw.Text(
      title,
      style: pw.TextStyle(
        fontSize: 13,
        fontWeight: pw.FontWeight.bold,
        color: PdfColor.fromInt(0xFF0F2D37),
      ),
    ),
  );

  static pw.Widget _keyValueTable(List<List<String>> rows) =>
      pw.TableHelper.fromTextArray(
        border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
        headerCount: 0,
        cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        columnWidths: {
          0: const pw.FlexColumnWidth(2),
          1: const pw.FlexColumnWidth(3),
        },
        cellStyle: const pw.TextStyle(fontSize: 9.5),
        data: rows,
      );

  static pw.Widget _shapTable(List<ApiShapFactor> factors, double? baseValueC) {
    return pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
      headerStyle: pw.TextStyle(
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(
        color: PdfColor.fromInt(0xFF0F2D37),
      ),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      cellStyle: const pw.TextStyle(fontSize: 9),
      headers: const ['Feature', 'Value', 'Contribution (°C)', 'Share'],
      data: [
        if (baseValueC != null)
          [
            'Base value (offset-adjusted)',
            '',
            baseValueC.toStringAsFixed(2),
            '',
          ],
        for (final factor in factors)
          [
            factor.title,
            factor.value?.toStringAsFixed(3) ?? 'N/A',
            '${factor.contributionCelsius >= 0 ? '+' : ''}'
                '${factor.contributionCelsius.toStringAsFixed(2)}',
            '${factor.percentage}%',
          ],
      ],
    );
  }

  static pw.Widget _featureTable(Map<String, double?> featureValues) {
    final entries = _displayFeatureEntries(featureValues);
    return pw.TableHelper.fromTextArray(
      border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.6),
      headerStyle: pw.TextStyle(
        fontSize: 9.5,
        fontWeight: pw.FontWeight.bold,
        color: PdfColors.white,
      ),
      headerDecoration: const pw.BoxDecoration(
        color: PdfColor.fromInt(0xFF0F2D37),
      ),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      cellStyle: const pw.TextStyle(fontSize: 9),
      headers: const ['Input Feature', 'Archived Value'],
      data: [
        for (final entry in entries)
          [entry.key, entry.value?.toStringAsFixed(5) ?? 'Not available'],
      ],
    );
  }
}
