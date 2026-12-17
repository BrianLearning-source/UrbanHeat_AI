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
    this.observedLstC,
  });

  final int pointId;
  final double latitude;
  final double longitude;
  final double? predictedLstC;
  final double? predictedAnomalyC;
  final String lstStatus;
  final String anomalyStatus;
  final double? observedLstC;

  factory ApiHeatmapPoint.fromJson(Map<String, dynamic> json) =>
      ApiHeatmapPoint(
        pointId: _asInt(json['point_id']) ?? 0,
        latitude: _asDouble(json['latitude']) ?? 0,
        longitude: _asDouble(json['longitude']) ?? 0,
        predictedLstC: _asDouble(json['predicted_lst_c']),
        predictedAnomalyC: _asDouble(json['predicted_anomaly_c']),
        lstStatus: _asString(json['lst_status'], 'unknown'),
        anomalyStatus: _asString(json['anomaly_status'], 'unknown'),
        observedLstC: _asDouble(json['observed_lst_c']),
      );

  bool get hasPrediction => predictedLstC != null || predictedAnomalyC != null;
}

class ApiHeatmapLayer {
  const ApiHeatmapLayer({
    required this.sourceTable,
    required this.availablePoints,
    required this.missingPoints,
    this.notes = const [],
  });

  final String sourceTable;
  final int availablePoints;
  final int missingPoints;
  final List<String> notes;

  factory ApiHeatmapLayer.fromJson(Map<String, dynamic> json) =>
      ApiHeatmapLayer(
        sourceTable: _asString(json['source_table']),
        availablePoints: _asInt(json['available_points']) ?? 0,
        missingPoints: _asInt(json['missing_points']) ?? 0,
        notes: _asList(json['notes']).map(_asString).toList(),
      );
}

class ApiHeatmapData {
  const ApiHeatmapData({
    required this.week,
    required this.points,
    this.requestedModels = const [],
    this.gridPoints = 0,
    this.layers = const {},
    this.warnings = const [],
  });

  final DateTime? week;
  final List<ApiHeatmapPoint> points;
  final List<String> requestedModels;
  final int gridPoints;
  final Map<String, ApiHeatmapLayer> layers;
  final List<String> warnings;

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
  });

  final DateTime? week;
  final List<ApiHotspotPoint> points;
  final List<String> model;
  final int gridPoints;
  final int rankedPoints;
  final double? cityMeanLstC;
  final List<String> warnings;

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
  });

  final int pointId;
  final DateTime? weekStart;
  final ApiModelOutput model1;
  final ApiModelOutput model2;
  final double? latitude;
  final double? longitude;
  final List<String> warnings;
  final bool predictionPersisted;

  factory ApiPrediction.fromJson(Map<String, dynamic> json) => ApiPrediction(
    pointId: _asInt(json['point_id']) ?? 0,
    weekStart: _asDate(json['week_start']),
    latitude: _asDouble(json['latitude']),
    longitude: _asDouble(json['longitude']),
    model1: ApiModelOutput.fromJson(_asMap(json['model1'])),
    model2: ApiModelOutput.fromJson(_asMap(json['model2'])),
    warnings: _asList(json['warnings']).map(_asString).toList(),
    predictionPersisted: json['prediction_persisted'] == true,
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
