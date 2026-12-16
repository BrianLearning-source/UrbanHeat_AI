import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../../../core/config/api_config.dart';
import '../../../../core/failures.dart';
import '../../domain/entities/environmental_indicator.dart';
import '../../domain/entities/hotspot.dart';
import '../../domain/entities/mitigation.dart';
import '../../domain/entities/shap_dimension.dart';
import '../../domain/entities/shap_factor.dart';
import '../../domain/repositories/urban_heat_repository.dart';
import '../models/urban_heat_api_models.dart';

class ApiException implements Exception {
  const ApiException(this.statusCode, this.message);

  final int? statusCode;
  final String message;

  @override
  String toString() => message;
}

class UrbanHeatApiService {
  UrbanHeatApiService(this._client, this._uriBuilder);

  final http.Client _client;
  final Uri Function(String path) _uriBuilder;

  Future<Map<String, dynamic>> get(String path) async {
    try {
      final response = await _client
          .get(_uriBuilder(path))
          .timeout(const Duration(seconds: 20));
      return _decode(response);
    } on TimeoutException {
      throw const ApiException(
        null,
        'The backend request timed out. Check the API connection and retry.',
      );
    } on http.ClientException catch (error) {
      throw ApiException(null, 'Could not reach the backend: ${error.message}');
    }
  }

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final response = await _client
          .post(
            _uriBuilder(path),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 20));
      return _decode(response);
    } on TimeoutException {
      throw const ApiException(
        null,
        'The prediction request timed out. Check the API connection and retry.',
      );
    } on http.ClientException catch (error) {
      throw ApiException(null, 'Could not reach the backend: ${error.message}');
    }
  }

  Map<String, dynamic> _decode(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(response.statusCode, _errorMessage(response.body));
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      throw const ApiException(null, 'Unexpected API response shape.');
    }
    return decoded;
  }

  String _errorMessage(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['detail'] is String) {
        return decoded['detail'] as String;
      }
      if (decoded is Map && decoded['detail'] is List) {
        return (decoded['detail'] as List)
            .map((item) => item.toString())
            .join('; ');
      }
    } catch (_) {
      return body.isEmpty ? 'API request failed.' : body;
    }
    return body.isEmpty ? 'API request failed.' : body;
  }
}

class UrbanHeatApiRepository implements UrbanHeatRepository {
  UrbanHeatApiRepository({
    http.Client? client,
    Uri Function(String path)? uriBuilder,
  }) : _service = UrbanHeatApiService(
         client ?? http.Client(),
         uriBuilder ?? ApiConfig.uri,
       );

  final UrbanHeatApiService _service;
  Future<List<DateTime>>? _availableWeeksFuture;
  final Map<String, Future<ApiPrediction>> _predictionCache = {};

  Future<ApiHeatmapData> heatmap({
    required DateTime week,
    String model = 'both',
  }) async {
    final json = await _service.get(
      '/heatmap?week=${_date(week)}&model=$model',
    );
    return ApiHeatmapData.fromJson(json);
  }

  Future<ApiWeeklyLstData> weeklyLst({DateTime? week}) async {
    final json = await _service.get(
      week == null ? '/weekly-lst' : '/weekly-lst?week=${_date(week)}',
    );
    return ApiWeeklyLstData.fromJson(json);
  }

  Future<ApiPrediction> predict({
    required int pointId,
    required DateTime weekStart,
  }) async {
    final key = '$pointId|${_date(weekStart)}';
    final cached = _predictionCache[key];
    if (cached != null) return cached;
    final future = _fetchPrediction(pointId: pointId, weekStart: weekStart);
    _predictionCache[key] = future;
    try {
      return await future;
    } catch (_) {
      _predictionCache.remove(key);
      rethrow;
    }
  }

  Future<ApiPrediction> _fetchPrediction({
    required int pointId,
    required DateTime weekStart,
  }) async {
    final json = await _service.post('/predict', {
      'point_id': pointId,
      'week_start': _date(weekStart),
    });
    return ApiPrediction.fromJson(json);
  }

  Future<ApiGridPoint> point(int pointId) async {
    final json = await _service.get('/points/$pointId');
    return ApiGridPoint.fromJson(json);
  }

  Future<List<ApiObservation>> observations({
    String source = 'malang_climate_pilot',
    int limit = 200,
    int? pointId,
  }) async {
    final buffer = StringBuffer('/observations?source=$source&limit=$limit');
    if (pointId != null) buffer.write('&point_id=$pointId');
    final json = await _service.get(buffer.toString());
    final rows = json['rows'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => ApiObservation.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<DateTime>> availableWeeks() {
    return _availableWeeksFuture ??= _fetchAvailableWeeks();
  }

  Future<List<DateTime>> _fetchAvailableWeeks() async {
    try {
      final json = await _service.get('/weeks/available?model=both');
      final shared = json['shared_weeks'];
      if (shared is List && shared.isNotEmpty) {
        final weeks =
            shared
                .map(
                  (value) =>
                      DateTime.tryParse(value.toString().substring(0, 10)),
                )
                .whereType<DateTime>()
                .toList()
              ..sort();
        return weeks;
      }
      final weeks = json['weeks'];
      if (weeks is Map) {
        final model1 = (weeks['model1'] as List? ?? const [])
            .map((row) => DateTime.tryParse(row['week']?.toString() ?? ''))
            .whereType<DateTime>()
            .toSet();
        final model2 = (weeks['model2'] as List? ?? const [])
            .map(
              (row) => DateTime.tryParse(row['week_start']?.toString() ?? ''),
            )
            .whereType<DateTime>()
            .toSet();
        return model1.intersection(model2).toList()..sort();
      }
      return const [];
    } catch (_) {
      _availableWeeksFuture = null;
      rethrow;
    }
  }

  Future<ApiHotspotsData> hotspots({
    required DateTime week,
    int limit = 5,
  }) async {
    final json = await _service.get(
      '/hotspots?week=${_date(week)}&limit=$limit&model=both',
    );
    return ApiHotspotsData.fromJson(json);
  }

  @override
  Future<UrbanHeatResult<List<Hotspot>>> getHotspots() async {
    try {
      final weeks = await availableWeeks();
      if (weeks.isEmpty) return (data: <Hotspot>[], failure: null);
      weeks.sort();
      try {
        final data = await hotspots(week: weeks.last);
        return (
          data: data.points
              .map(
                (point) => Hotspot(
                  rank: point.rank,
                  gridId: '${point.pointId}',
                  title: 'Grid #${point.pointId}',
                  district: '',
                  tag: point.relationToCityMean == 'above_city_mean'
                      ? 'Above city mean LST'
                      : point.relationToCityMean == 'below_city_mean'
                      ? 'Below city mean LST'
                      : 'LST rank ${point.rank}',
                  temp: point.predictedLstC,
                  status: 'Model 1 predicted LST',
                  riskLevel: point.relationToCityMean == 'below_city_mean'
                      ? 'LOW'
                      : 'HIGH',
                  latitude: point.latitude,
                  longitude: point.longitude,
                ),
              )
              .toList(),
          failure: null,
        );
      } on ApiException catch (error) {
        if (error.statusCode != 404 && error.statusCode != 405) rethrow;
        return await _hotspotsFromHeatmap(week: weeks.last);
      }
    } on ApiException {
      return (data: null, failure: const NetworkFailure());
    } catch (_) {
      return (data: null, failure: const UnexpectedFailure());
    }
  }

  Future<UrbanHeatResult<List<Hotspot>>> _hotspotsFromHeatmap({
    required DateTime week,
  }) async {
    final data = await heatmap(week: week);
    final ranked = data.predictedPoints
      ..sort((a, b) => (b.predictedLstC ?? 0).compareTo(a.predictedLstC ?? 0));
    final mean = ranked.isEmpty
        ? 0.0
        : ranked.fold<double>(
                0,
                (sum, item) => sum + (item.predictedLstC ?? 0),
              ) /
              ranked.length;
    return (
      data: ranked.take(5).map((point) {
        final above = (point.predictedLstC ?? 0) >= mean;
        return Hotspot(
          rank: ranked.indexOf(point) + 1,
          gridId: '${point.pointId}',
          title: 'Grid #${point.pointId}',
          district: '',
          tag: above ? 'Above city mean LST' : 'Below city mean LST',
          temp: point.predictedLstC ?? 0,
          status: 'Model 1 predicted LST',
          riskLevel: above ? 'HIGH' : 'LOW',
          latitude: point.latitude,
          longitude: point.longitude,
        );
      }).toList(),
      failure: null,
    );
  }

  @override
  Future<UrbanHeatResult<List<EnvironmentalIndicator>>> getAreaIndicators(
    String gridId,
  ) async {
    final pointId = int.tryParse(gridId);
    if (pointId == null) {
      return (data: <EnvironmentalIndicator>[], failure: null);
    }
    try {
      final weeks = await availableWeeks();
      if (weeks.isEmpty) {
        return (data: <EnvironmentalIndicator>[], failure: null);
      }
      weeks.sort();
      final prediction = await predict(pointId: pointId, weekStart: weeks.last);
      final indicators = prediction.model1.features.map((feature) {
        final value = prediction.model1.featureValues[feature];
        return EnvironmentalIndicator(
          title: feature,
          subtitle: 'Model 1 input feature',
          value: value?.toStringAsFixed(4) ?? 'Not available',
        );
      }).toList();
      return (data: indicators, failure: null);
    } on ApiException {
      return (data: null, failure: const NetworkFailure());
    } catch (_) {
      return (data: null, failure: const UnexpectedFailure());
    }
  }

  @override
  Future<UrbanHeatResult<List<ShapFactor>>> getShapFactors(
    String gridId,
  ) async {
    return (data: <ShapFactor>[], failure: null);
  }

  @override
  Future<UrbanHeatResult<List<ShapDimension>>> getShapDimensions(
    String gridId,
  ) async {
    return (data: <ShapDimension>[], failure: null);
  }

  Future<UrbanHeatResult<List<Mitigation>>> mitigations({
    required int pointId,
    required DateTime week,
  }) async {
    try {
      final json = await _service.get(
        '/mitigations?point_id=$pointId&week=${_date(week)}',
      );
      final rows = json['mitigations'];
      if (rows is! List) {
        return (data: const <Mitigation>[], failure: null);
      }
      return (
        data: rows.whereType<Map>().map((row) {
          final map = Map<String, dynamic>.from(row);
          return Mitigation(
            category: map['category']?.toString() ?? '',
            title: map['title']?.toString() ?? '',
            target: map['target']?.toString() ?? '',
            impact: map['impact']?.toString() ?? '',
            description: map['description']?.toString() ?? '',
            badge: map['badge']?.toString() ?? '',
            details: map['details']?.toString() ?? '',
          );
        }).toList(),
        failure: null,
      );
    } on ApiException {
      return (data: null, failure: const NetworkFailure());
    } catch (_) {
      return (data: null, failure: const UnexpectedFailure());
    }
  }

  @override
  Future<UrbanHeatResult<List<Mitigation>>> getMitigations(
    String gridId,
  ) async {
    return (
      data: const [
        Mitigation(
          category: 'Greening',
          title: 'Increase shaded vegetation',
          target: 'Selected area',
          impact: 'Not quantified',
          description:
              'General planning option; no measured relief is claimed.',
          badge: 'General recommendation',
          details: 'Applies to hot areas identified by Model 1 LST.',
        ),
        Mitigation(
          category: 'Roofing',
          title: 'Use reflective or cool roofing',
          target: 'Selected area',
          impact: 'Not quantified',
          description:
              'General planning option; no measured relief is claimed.',
          badge: 'General recommendation',
          details: 'Applies to built-up areas with elevated LST.',
        ),
        Mitigation(
          category: 'Shading',
          title: 'Add shade along walking routes',
          target: 'Selected area',
          impact: 'Not quantified',
          description:
              'General planning option; no measured relief is claimed.',
          badge: 'General recommendation',
          details:
              'Applies where model anomaly indicates above-city-mean heat.',
        ),
      ],
      failure: null,
    );
  }

  static String _date(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}

@visibleForTesting
String formatApiDate(DateTime value) => UrbanHeatApiRepository._date(value);
