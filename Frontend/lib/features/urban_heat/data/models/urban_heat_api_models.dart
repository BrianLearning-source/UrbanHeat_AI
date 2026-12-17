Map<String, dynamic> _asMap(Object? value) =>
    value is Map ? Map<String, dynamic>.from(value) : <String, dynamic>{};

List<Object?> _asList(Object? value) =>
    value is List ? value : const <Object?>[];

DateTime? _asDate(Object? value) {
  if (value == null) return null;
  final text = value.toString();
  return DateTime.tryParse(text.length >= 10 ? text.substring(0, 10) : text);
}

double? _asDouble(Object? value) =>
    value is num ? value.toDouble() : double.tryParse(value?.toString() ?? '');

int? _asInt(Object? value) =>
    value is int ? value : int.tryParse(value?.toString() ?? '');

String _asString(Object? value, [String fallback = '']) =>
    value == null ? fallback : value.toString();

class ApiCalibrationMetadata {
  const ApiCalibrationMetadata({
    required this.status,
    required this.applied,
    this.rawValueC,
    this.calibratedValueC,
    this.surfaceCategory = 'unknown',
    this.calibrationVersion = 'uncalibrated-v1',
    this.provenance = '',
    this.explanation = '',
    this.referenceSampleCount,
    this.minRequiredSamples,
  });

  final String status;
  final bool applied;
  final double? rawValueC;
  final double? calibratedValueC;
  final String surfaceCategory;
  final String calibrationVersion;
  final String provenance;
  final String explanation;
  final int? referenceSampleCount;
  final int? minRequiredSamples;

  bool get isCalibrated => status == 'calibrated' && applied;

  factory ApiCalibrationMetadata.fromJson(Map<String, dynamic> json) =>
      ApiCalibrationMetadata(
        status: _asString(json['status'], 'uncalibrated'),
        applied: json['applied'] == true,
        rawValueC: _asDouble(json['raw_value_c']),
        calibratedValueC: _asDouble(json['calibrated_value_c']),
        surfaceCategory: _asString(json['surface_category'], 'unknown'),
        calibrationVersion: _asString(
          json['calibration_version'],
          'uncalibrated-v1',
        ),
        provenance: _asString(json['provenance']),
        explanation: _asString(json['explanation']),
        referenceSampleCount: _asInt(json['reference_sample_count']),
        minRequiredSamples: _asInt(json['min_required_samples']),
      );
}

class ApiGridPoint {
  const ApiGridPoint({
    required this.pointId,
    required this.latitude,
    required this.longitude,
  });

  final int pointId;
  final double latitude;
  final double longitude;

  factory ApiGridPoint.fromJson(Map<String, dynamic> json) => ApiGridPoint(
    pointId: _asInt(json['point_id']) ?? 0,
    latitude: _asDouble(json['latitude']) ?? 0,
    longitude: _asDouble(json['longitude']) ?? 0,
  );
}

class ApiHeatmapPoint {
  const ApiHeatmapPoint({
    required this.pointId,
    required this.latitude,
    required this.longitude,
    this.predictedLstC,
    this.predictedAnomalyC,
    this.lstStatus = 'unknown',
    this.anomalyStatus = 'unknown',
    this.lstCalibrationStatus,
    this.lstSurfaceCategory,
    this.observedLstC,
    this.isFullWeek,
    this.labelValid,
    this.nRealDays,
  });

  final int pointId;
  final double latitude;
  final double longitude;
  final double? predictedLstC;
  final double? predictedAnomalyC;
  final String lstStatus;
  final String anomalyStatus;
  final String? lstCalibrationStatus;
  final String? lstSurfaceCategory;
  final double? observedLstC;
  final bool? isFullWeek;
  final bool? labelValid;
  final int? nRealDays;

  factory ApiHeatmapPoint.fromJson(Map<String, dynamic> json) =>
      ApiHeatmapPoint(
        pointId: _asInt(json['point_id']) ?? 0,
        latitude: _asDouble(json['latitude']) ?? 0,
        longitude: _asDouble(json['longitude']) ?? 0,
        predictedLstC: _asDouble(json['predicted_lst_c']),
        predictedAnomalyC: _asDouble(json['predicted_anomaly_c']),
        lstStatus: _asString(json['lst_status'], 'unknown'),
        anomalyStatus: _asString(json['anomaly_status'], 'unknown'),
        lstCalibrationStatus: json['lst_calibration_status']?.toString(),
        lstSurfaceCategory: json['lst_surface_category']?.toString(),
        observedLstC: _asDouble(json['observed_lst_c']),
        isFullWeek: json['is_full_week'] as bool?,
        labelValid: json['label_valid'] as bool?,
        nRealDays: _asInt(json['n_real_days']),
      );

  bool get hasPrediction => predictedLstC != null || predictedAnomalyC != null;
}

class ApiHeatmapLayer {
  const ApiHeatmapLayer({
    required this.sourceTable,
    required this.availablePoints,
    required this.missingPoints,
    this.notes = const [],
    this.completePoints = 0,
    this.incompletePoints = 0,
    this.validLabelPoints = 0,
    this.invalidLabelPoints = 0,
    this.isFullWeek,
    this.labelValid,
    this.nRealDaysMin,
  });

  final String sourceTable;
  final int availablePoints;
  final int missingPoints;
  final List<String> notes;
  final int completePoints;
  final int incompletePoints;
  final int validLabelPoints;
  final int invalidLabelPoints;
  final bool? isFullWeek;
  final bool? labelValid;
  final int? nRealDaysMin;

  factory ApiHeatmapLayer.fromJson(Map<String, dynamic> json) =>
      ApiHeatmapLayer(
        sourceTable: _asString(json['source_table']),
        availablePoints: _asInt(json['available_points']) ?? 0,
        missingPoints: _asInt(json['missing_points']) ?? 0,
        notes: _asList(json['notes']).map(_asString).toList(),
        completePoints: _asInt(json['complete_points']) ?? 0,
        incompletePoints: _asInt(json['incomplete_points']) ?? 0,
        validLabelPoints: _asInt(json['valid_label_points']) ?? 0,
        invalidLabelPoints: _asInt(json['invalid_label_points']) ?? 0,
        isFullWeek: json['is_full_week'] as bool?,
        labelValid: json['label_valid'] as bool?,
        nRealDaysMin: _asInt(json['n_real_days_min']),
      );
}

class ApiQualityMetadata {
      const ApiQualityMetadata({
        required this.status,
        required this.evaluationStatus,
        required this.periodStart,
        required this.periodEnd,
        this.week,
        this.isFullWeek,
        this.labelValid,
        this.nRealDays,
        this.datasetVersionId,
        this.datasetVersionCode,
      });

      final String status;
      final String evaluationStatus;
      final DateTime? periodStart;
      final DateTime? periodEnd;
      final DateTime? week;
      final bool? isFullWeek;
      final bool? labelValid;
      final int? nRealDays;
      final String? datasetVersionId;
      final String? datasetVersionCode;

      factory ApiQualityMetadata.fromJson(Map<String, dynamic> json) {
        final evaluation = _asMap(json['evaluation']);
        final version = _asMap(json['dataset_version']);
        final quality = _asMap(json['quality']);
        return ApiQualityMetadata(
          status: _asString(quality['status'], 'unknown'),
          evaluationStatus: _asString(
            evaluation['status'],
            'outside_evaluated_holdout',
          ),
          periodStart: _asDate(evaluation['period_start']),
          periodEnd: _asDate(evaluation['period_end']),
          week: _asDate(quality['week']),
          isFullWeek: quality['is_full_week'] as bool?,
          labelValid: quality['label_valid'] as bool?,
          nRealDays: _asInt(quality['n_real_days']),
          datasetVersionId: version['id']?.toString(),
          datasetVersionCode: version['version_code']?.toString(),
        );
      }
}

class ApiHeatmapData {
  const ApiHeatmapData({
    required this.week,
    required this.points,
    this.requestedModels = const [],
    this.gridPoints = 0,
    this.layers = const {},
    this.warnings = const [],
    this.quality,
    this.model1Calibration,
  });

  final DateTime? week;
  final List<ApiHeatmapPoint> points;
  final List<String> requestedModels;
  final int gridPoints;
  final Map<String, ApiHeatmapLayer> layers;
  final List<String> warnings;
  final ApiQualityMetadata? quality;
  final ApiCalibrationMetadata? model1Calibration;

  List<ApiHeatmapPoint> get predictedPoints =>
      points.where((point) => point.hasPrediction).toList();

  factory ApiHeatmapData.fromJson(Map<String, dynamic> json) {
    final layers = <String, ApiHeatmapLayer>{};
    _asMap(json['layers']).forEach((key, value) {
      layers[key] = ApiHeatmapLayer.fromJson(_asMap(value));
    });
    return ApiHeatmapData(
      week: _asDate(json['week']),
      requestedModels: _asList(json['requested_models'])
          .map(_asString)
          .toList(),
      gridPoints: _asInt(json['grid_points']) ?? 0,
      points: _asList(json['points'])
          .whereType<Map>()
          .map(
            (point) =>
                ApiHeatmapPoint.fromJson(Map<String, dynamic>.from(point)),
          )
          .toList(),
      layers: layers,
      warnings: _asList(json['warnings']).map(_asString).toList(),
      quality: ApiQualityMetadata.fromJson(json),
      model1Calibration: json['model1_calibration'] is Map
          ? ApiCalibrationMetadata.fromJson(_asMap(json['model1_calibration']))
          : null,
    );
  }
}

class ApiHotspotPoint {
  const ApiHotspotPoint({
    required this.rank,
    required this.pointId,
    required this.latitude,
    required this.longitude,
    required this.predictedLstC,
    this.predictedAnomalyC,
    this.relationToCityMean = '',
    this.sourceTable = '',
  });

  final int rank;
  final int pointId;
  final double latitude;
  final double longitude;
  final double predictedLstC;
  final double? predictedAnomalyC;
  final String relationToCityMean;
  final String sourceTable;

  factory ApiHotspotPoint.fromJson(Map<String, dynamic> json) =>
      ApiHotspotPoint(
        rank: _asInt(json['rank']) ?? 0,
        pointId: _asInt(json['point_id']) ?? 0,
        latitude: _asDouble(json['latitude']) ?? 0,
        longitude: _asDouble(json['longitude']) ?? 0,
        predictedLstC: _asDouble(json['predicted_lst_c']) ?? 0,
        predictedAnomalyC: _asDouble(json['predicted_anomaly_c']),
        relationToCityMean: _asString(json['relation_to_city_mean']),
        sourceTable: _asString(json['source_table']),
      );
}

class ApiHotspotsData {
  const ApiHotspotsData({
    required this.week,
    required this.points,
    this.model = const [],
    this.gridPoints = 0,
    this.rankedPoints = 0,
    this.cityMeanLstC,
    this.warnings = const [],
    this.quality,
    this.model1Calibration,
  });

  final DateTime? week;
  final List<ApiHotspotPoint> points;
  final List<String> model;
  final int gridPoints;
  final int rankedPoints;
  final double? cityMeanLstC;
  final List<String> warnings;
  final ApiQualityMetadata? quality;
  final ApiCalibrationMetadata? model1Calibration;

  factory ApiHotspotsData.fromJson(Map<String, dynamic> json) =>
      ApiHotspotsData(
        week: _asDate(json['week']),
        points: _asList(json['points'])
            .whereType<Map>()
            .map(
              (point) =>
                  ApiHotspotPoint.fromJson(Map<String, dynamic>.from(point)),
            )
            .toList(),
        model: _asList(json['model']).map(_asString).toList(),
        gridPoints: _asInt(json['grid_points']) ?? 0,
        rankedPoints: _asInt(json['ranked_points']) ?? 0,
        cityMeanLstC: _asDouble(json['city_mean_lst_c']),
        warnings: _asList(json['warnings']).map(_asString).toList(),
        quality: ApiQualityMetadata.fromJson(json),
        model1Calibration: json['model1_calibration'] is Map
            ? ApiCalibrationMetadata.fromJson(_asMap(json['model1_calibration']))
            : null,
      );
}

class ApiShapFactor {
  const ApiShapFactor({
    required this.feature,
    required this.title,
    required this.contributionCelsius,
    required this.percentage,
    this.value,
    this.direction = '',
    this.impactLabel = '',
  });

  final String feature;
  final String title;
  final double? value;
  final double contributionCelsius;
  final int percentage;
  final String direction;
  final String impactLabel;

  factory ApiShapFactor.fromJson(Map<String, dynamic> json) => ApiShapFactor(
    feature: _asString(json['feature']),
    title: _asString(json['title'], _asString(json['feature'])),
    value: _asDouble(json['value']),
    contributionCelsius: _asDouble(json['contribution_celsius']) ?? 0,
    percentage: _asInt(json['percentage']) ?? 0,
    direction: _asString(json['direction']),
    impactLabel: _asString(json['impact_label']),
  );
}

class ApiModelOutput {
  const ApiModelOutput({
    required this.status,
    this.valueC,
    this.target,
    this.unit,
    this.modelVersion,
    this.sourceTable,
    this.features = const [],
    this.featureValues = const {},
    this.shapFactors = const [],
    this.shapBaseValueC,
    this.shapNotes = const [],
    this.notes = const [],
    this.calibration,
  });

  final String status;
  final double? valueC;
  final String? target;
  final String? unit;
  final String? modelVersion;
  final String? sourceTable;
  final List<String> features;
  final Map<String, double?> featureValues;
  final List<ApiShapFactor> shapFactors;
  final double? shapBaseValueC;
  final List<String> shapNotes;
  final List<String> notes;
  final ApiCalibrationMetadata? calibration;

  bool get isAvailable => status == 'available' && valueC != null;

  bool get hasVerifiedFeatureImportance => shapFactors.isNotEmpty;

  factory ApiModelOutput.fromJson(Map<String, dynamic> json) {
    final values = <String, double?>{};
    _asMap(json['feature_values']).forEach((key, value) {
      values[key] = _asDouble(value);
    });
    return ApiModelOutput(
      status: _asString(json['status'], 'unknown'),
      valueC: _asDouble(json['value_c']),
      target: json['target']?.toString(),
      unit: json['unit']?.toString(),
      modelVersion: json['model_version']?.toString(),
      sourceTable: json['source_table']?.toString(),
      features: _asList(json['features']).map(_asString).toList(),
      featureValues: values,
      shapFactors: _asList(json['shap_factors'])
          .whereType<Map>()
          .map(
            (item) => ApiShapFactor.fromJson(Map<String, dynamic>.from(item)),
          )
          .toList(),
      shapBaseValueC: _asDouble(json['shap_base_value_c']),
      shapNotes: _asList(json['shap_notes']).map(_asString).toList(),
      notes: _asList(json['notes']).map(_asString).toList(),
      calibration: json['calibration'] is Map
          ? ApiCalibrationMetadata.fromJson(_asMap(json['calibration']))
          : null,
    );
  }
}

class ApiPrediction {
  const ApiPrediction({
    required this.pointId,
    required this.weekStart,
    required this.model1,
    required this.model2,
    this.latitude,
    this.longitude,
    this.warnings = const [],
    this.predictionPersisted = false,
    this.quality,
  });

  final int pointId;
  final DateTime? weekStart;
  final ApiModelOutput model1;
  final ApiModelOutput model2;
  final double? latitude;
  final double? longitude;
  final List<String> warnings;
  final bool predictionPersisted;
  final ApiQualityMetadata? quality;

  factory ApiPrediction.fromJson(Map<String, dynamic> json) => ApiPrediction(
    pointId: _asInt(json['point_id']) ?? 0,
    weekStart: _asDate(json['week_start']),
    latitude: _asDouble(json['latitude']),
    longitude: _asDouble(json['longitude']),
    model1: ApiModelOutput.fromJson(_asMap(json['model1'])),
    model2: ApiModelOutput.fromJson(_asMap(json['model2'])),
    warnings: _asList(json['warnings']).map(_asString).toList(),
    predictionPersisted: json['prediction_persisted'] == true,
    quality: ApiQualityMetadata.fromJson(json),
  );
}

class ApiObservation {
  const ApiObservation({
    this.date,
    this.pointId,
    this.latitude,
    this.longitude,
    this.valueC,
    this.valueColumn,
    this.source,
    required this.sourceTable,
  });

  final DateTime? date;
  final int? pointId;
  final double? latitude;
  final double? longitude;
  final double? valueC;
  final String? valueColumn;
  final String? source;
  final String sourceTable;

  factory ApiObservation.fromJson(Map<String, dynamic> json) => ApiObservation(
    date: _asDate(json['date']),
    pointId: _asInt(json['point_id']),
    latitude: _asDouble(json['latitude']),
    longitude: _asDouble(json['longitude']),
    valueC: _asDouble(json['value_c']),
    valueColumn: json['value_column']?.toString(),
    source: json['source']?.toString(),
    sourceTable: _asString(json['source_table']),
  );
}

class ApiWeeklyLstDistrict {
  const ApiWeeklyLstDistrict({
    required this.kecamatan,
    this.weekStart,
    this.nPoints,
    this.predictedLstC,
    this.modelVersion,
  });

  final String kecamatan;
  final DateTime? weekStart;
  final int? nPoints;
  final double? predictedLstC;
  final String? modelVersion;

  factory ApiWeeklyLstDistrict.fromJson(Map<String, dynamic> json) =>
      ApiWeeklyLstDistrict(
        kecamatan: _asString(json['kecamatan']),
        weekStart: _asDate(json['week_start']),
        nPoints: _asInt(json['n_points']),
        predictedLstC: _asDouble(json['predicted_lst_c']),
        modelVersion: json['model_version']?.toString(),
      );
}

class ApiWeeklyLstData {
  const ApiWeeklyLstData({
    this.week,
    this.districts = const [],
    this.availableWeeks = const [],
    this.modelVersions = const [],
    this.warnings = const [],
  });

  final DateTime? week;
  final List<ApiWeeklyLstDistrict> districts;
  final List<DateTime> availableWeeks;
  final List<String> modelVersions;
  final List<String> warnings;

  factory ApiWeeklyLstData.fromJson(Map<String, dynamic> json) =>
      ApiWeeklyLstData(
        week: _asDate(json['week']),
        districts: _asList(json['districts'])
            .whereType<Map>()
            .map(
              (item) => ApiWeeklyLstDistrict.fromJson(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList(),
        availableWeeks: _asList(json['available_weeks'])
            .map(_asDate)
            .whereType<DateTime>()
            .toList(),
        modelVersions: _asList(json['model_versions']).map(_asString).toList(),
        warnings: _asList(json['warnings']).map(_asString).toList(),
      );
}

class ApiMitigationEvidence {
  const ApiMitigationEvidence({
    required this.source,
    required this.label,
    this.feature,
    this.value,
    this.unit,
    this.note = '',
  });

  final String source;
  final String? feature;
  final String label;
  final double? value;
  final String? unit;
  final String note;

  factory ApiMitigationEvidence.fromJson(Map<String, dynamic> json) =>
      ApiMitigationEvidence(
        source: _asString(json['source']),
        feature: json['feature']?.toString(),
        label: _asString(json['label']),
        value: _asDouble(json['value']),
        unit: json['unit']?.toString(),
        note: _asString(json['note']),
      );
}

class ApiMitigationRecommendation {
  const ApiMitigationRecommendation({
    required this.id,
    required this.category,
    required this.title,
    required this.priority,
    required this.target,
    required this.impact,
    required this.description,
    required this.badge,
    required this.details,
    this.implementationSteps = const [],
    this.reason = '',
    this.origin = 'data_driven',
    this.planningEligible = true,
    this.dataStatus = 'sufficient',
    this.evidence = const [],
  });

  final String id;
  final String category;
  final String title;
  final String priority;
  final String target;
  final String impact;
  final String description;
  final String badge;
  final String details;
  final List<String> implementationSteps;
  final String reason;
  final String origin;
  final bool planningEligible;
  final String dataStatus;
  final List<ApiMitigationEvidence> evidence;

  factory ApiMitigationRecommendation.fromJson(Map<String, dynamic> json) =>
      ApiMitigationRecommendation(
        id: _asString(json['id']),
        category: _asString(json['category']),
        title: _asString(json['title']),
        priority: _asString(json['priority'], 'medium'),
        target: _asString(json['target']),
        impact: _asString(json['impact']),
        description: _asString(json['description']),
        badge: _asString(json['badge']),
        details: _asString(json['details']),
        implementationSteps: _asList(json['implementation_steps']).map(_asString).toList(),
        reason: _asString(json['reason']),
        origin: _asString(json['origin'], 'data_driven'),
        planningEligible: json['planning_eligible'] is bool
            ? json['planning_eligible'] as bool
            : true,
        dataStatus: _asString(json['data_status'], 'sufficient'),
        evidence: _asList(json['evidence'])
            .whereType<Map>()
            .map((e) => ApiMitigationEvidence.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

class ApiHeatContextSummary {
  const ApiHeatContextSummary({
    this.lstCategory = 'unavailable',
    this.anomalyCategory = 'unavailable',
    this.lstC,
    this.anomalyC,
    this.summary = '',
  });

  final String lstCategory;
  final String anomalyCategory;
  final double? lstC;
  final double? anomalyC;
  final String summary;

  factory ApiHeatContextSummary.fromJson(Map<String, dynamic> json) =>
      ApiHeatContextSummary(
        lstCategory: _asString(json['lst_category'], 'unavailable'),
        anomalyCategory: _asString(json['anomaly_category'], 'unavailable'),
        lstC: _asDouble(json['lst_c']),
        anomalyC: _asDouble(json['anomaly_c']),
        summary: _asString(json['summary']),
      );
}

class ApiMitigationsData {
  const ApiMitigationsData({
    required this.pointId,
    required this.weekStart,
    required this.model1Status,
    required this.model2Status,
    this.latitude,
    this.longitude,
    this.model1PredictedLstC,
    this.model2PredictedAnomalyC,
    this.model1Calibration,
    this.heatContext,
    this.recommendations = const [],
    this.missingInputs = const [],
    this.notes = const [],
    this.warnings = const [],
    this.quality,
  });

  final int pointId;
  final DateTime? weekStart;
  final double? latitude;
  final double? longitude;
  final String model1Status;
  final String model2Status;
  final double? model1PredictedLstC;
  final double? model2PredictedAnomalyC;
  final ApiCalibrationMetadata? model1Calibration;
  final ApiHeatContextSummary? heatContext;
  final List<ApiMitigationRecommendation> recommendations;
  final List<String> missingInputs;
  final List<String> notes;
  final List<String> warnings;
  final ApiQualityMetadata? quality;

  factory ApiMitigationsData.fromJson(Map<String, dynamic> json) =>
      ApiMitigationsData(
        pointId: _asInt(json['point_id']) ?? 0,
        weekStart: _asDate(json['week_start']),
        latitude: _asDouble(json['latitude']),
        longitude: _asDouble(json['longitude']),
        model1Status: _asString(json['model1_status'], 'unknown'),
        model2Status: _asString(json['model2_status'], 'unknown'),
        model1PredictedLstC: _asDouble(json['model1_predicted_lst_c']),
        model2PredictedAnomalyC: _asDouble(json['model2_predicted_anomaly_c']),
        model1Calibration: json['model1_calibration'] is Map
            ? ApiCalibrationMetadata.fromJson(_asMap(json['model1_calibration']))
            : null,
        heatContext: json['heat_context'] is Map
            ? ApiHeatContextSummary.fromJson(_asMap(json['heat_context']))
            : null,
        recommendations: _asList(json['recommendations'])
            .whereType<Map>()
            .map((e) => ApiMitigationRecommendation.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        missingInputs: _asList(json['missing_inputs']).map(_asString).toList(),
        notes: _asList(json['notes']).map(_asString).toList(),
        warnings: _asList(json['warnings']).map(_asString).toList(),
        quality: json['quality'] is Map || json['evaluation'] is Map
            ? ApiQualityMetadata.fromJson(json)
            : null,
      );
}
