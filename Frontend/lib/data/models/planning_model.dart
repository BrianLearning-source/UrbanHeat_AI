
import 'dart:math';

enum PlanningStatus {
  upcoming('upcoming', 'Upcoming'),
  completed('completed', 'Completed');

  const PlanningStatus(this.value, this.label);

  final String value;
  final String label;

  static PlanningStatus fromValue(String? value) {
    return PlanningStatus.values.firstWhere(
      (status) => status.value == value,
      orElse: () => PlanningStatus.upcoming,
    );
  }
}

class PlanningItem {
  const PlanningItem({
    required this.id,
    required this.userId,
    required this.title,
    required this.description,
    required this.scheduledAt,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.sourceType,
    this.sourcePointId,
    this.sourceWeekStart,
    this.sourceRecommendationId,
    this.sourceLatitude,
    this.sourceLongitude,
    this.sourceLabel,
  });

  final String id;
  final String userId;
  final String title;
  final String description;
  final DateTime scheduledAt;
  final PlanningStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? sourceType;
  final int? sourcePointId;
  final DateTime? sourceWeekStart;
  final String? sourceRecommendationId;
  final double? sourceLatitude;
  final double? sourceLongitude;
  final String? sourceLabel;

  static String newId() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes
        .map((value) => value.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  PlanningItem copyWith({
    String? id,
    String? userId,
    String? title,
    String? description,
    DateTime? scheduledAt,
    PlanningStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    Object? sourceType = _unset,
    Object? sourcePointId = _unset,
    Object? sourceWeekStart = _unset,
    Object? sourceRecommendationId = _unset,
    Object? sourceLatitude = _unset,
    Object? sourceLongitude = _unset,
    Object? sourceLabel = _unset,
  }) {
    return PlanningItem(
      id: id ?? this.id,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      description: description ?? this.description,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      sourceType: identical(sourceType, _unset) ? this.sourceType : sourceType as String?,
      sourcePointId: identical(sourcePointId, _unset) ? this.sourcePointId : sourcePointId as int?,
      sourceWeekStart: identical(sourceWeekStart, _unset) ? this.sourceWeekStart : sourceWeekStart as DateTime?,
      sourceRecommendationId: identical(sourceRecommendationId, _unset) ? this.sourceRecommendationId : sourceRecommendationId as String?,
      sourceLatitude: identical(sourceLatitude, _unset) ? this.sourceLatitude : sourceLatitude as double?,
      sourceLongitude: identical(sourceLongitude, _unset) ? this.sourceLongitude : sourceLongitude as double?,
      sourceLabel: identical(sourceLabel, _unset) ? this.sourceLabel : sourceLabel as String?,
    );
  }

  static const Object _unset = Object();

  Map<String, dynamic> toJson() => {
    'id': id,
    'user_id': userId,
    'title': title,
    'description': description,
    'scheduled_at': scheduledAt.toUtc().toIso8601String(),
    'status': status.value,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'source_type': sourceType,
    'source_point_id': sourcePointId,
    'source_week_start': sourceWeekStart?.toIso8601String(),
    'source_recommendation_id': sourceRecommendationId,
    'source_latitude': sourceLatitude,
    'source_longitude': sourceLongitude,
    'source_label': sourceLabel,
  };

  factory PlanningItem.fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? PlanningItem.newId();
    final userId = json['user_id']?.toString() ?? 'local-user';

    return PlanningItem(
      id: id,
      userId: userId,
      title: json['title']?.toString() ?? 'Untitled plan',
      description: json['description']?.toString() ?? '',
      scheduledAt:
          DateTime.tryParse(json['scheduled_at']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      status: PlanningStatus.fromValue(json['status']?.toString()),
      createdAt:
          DateTime.tryParse(json['created_at']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      updatedAt:
          DateTime.tryParse(json['updated_at']?.toString() ?? '')?.toLocal() ??
          DateTime.now(),
      sourceType: json['source_type']?.toString(),
      sourcePointId: json['source_point_id'] is int
          ? json['source_point_id'] as int
          : int.tryParse(json['source_point_id']?.toString() ?? ''),
      sourceWeekStart: DateTime.tryParse(json['source_week_start']?.toString() ?? ''),
      sourceRecommendationId: json['source_recommendation_id']?.toString(),
      sourceLatitude: (json['source_latitude'] as num?)?.toDouble() ?? double.tryParse(json['source_latitude']?.toString() ?? ''),
      sourceLongitude: (json['source_longitude'] as num?)?.toDouble() ?? double.tryParse(json['source_longitude']?.toString() ?? ''),
      sourceLabel: json['source_label']?.toString(),
    );
  }

  String get sourceKey {
    final week = sourceWeekStart?.toIso8601String().substring(0, 10) ?? '';
    return [sourceType ?? '', sourcePointId?.toString() ?? '', week, sourceRecommendationId ?? ''].join('|');
  }

  bool get hasSourceContext => sourceType != null || sourcePointId != null || sourceRecommendationId != null;
}
