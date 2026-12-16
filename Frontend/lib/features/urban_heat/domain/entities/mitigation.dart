/// A suggested measure for reducing heat exposure in an area.
class MitigationEvidence {
  const MitigationEvidence({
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

  String get displayValue {
    if (value == null) return 'not available';
    final v = value!;
    final formatted = v.abs() >= 100 ? v.toStringAsFixed(1) : v.toStringAsFixed(v.abs() >= 10 ? 2 : 3);
    final suffix = (unit == null || unit!.isEmpty) ? '' : ' ${unit!}';
    return '$formatted$suffix';
  }
}

class Mitigation {
  const Mitigation({
    required this.category,
    required this.title,
    required this.target,
    required this.impact,
    required this.description,
    required this.badge,
    required this.details,
    this.id,
    this.priority,
    this.dataStatus,
    this.implementationSteps = const [],
    this.reason = '',
    this.origin = 'data_driven',
    this.planningEligible = true,
    this.evidence = const [],
  });

  final String? id;
  final String category;
  final String title;
  final String target;
  final String impact;
  final String description;
  final String badge;
  final String details;
  final String? priority;
  final String? dataStatus;
  final List<String> implementationSteps;
  final String reason;
  final String origin;
  final bool planningEligible;
  final List<MitigationEvidence> evidence;

  String get evidenceSummary => evidence
      .map((e) => '${e.label}: ${e.displayValue}${e.note.isEmpty ? '' : ' (${e.note})'}')
      .join('; ');
}
