import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';

void main() {
  test('quality metadata parses API status and evaluation period', () {
    final data = ApiHeatmapData.fromJson({
      'week': '2026-10-05',
      'points': <Object?>[],
      'dataset_version': {
        'id': 'version-1',
        'version_code': 'v1',
        'status': 'active',
        'grid_count': 116,
      },
      'evaluation': {
        'status': 'outside_evaluated_holdout',
        'period_start': '2026-05-04',
        'period_end': '2026-09-28',
      },
      'quality': {
        'status': 'incomplete',
        'week': '2026-10-05',
        'is_full_week': false,
        'label_valid': true,
        'n_real_days': 5,
      },
    });

    expect(data.quality?.status, 'incomplete');
    expect(data.quality?.isFullWeek, isFalse);
    expect(data.quality?.labelValid, isTrue);
    expect(data.quality?.nRealDays, 5);
    expect(data.quality?.week, DateTime(2026, 10, 5));
    expect(
      data.quality?.evaluationStatus,
      'outside_evaluated_holdout',
    );
    expect(data.quality?.datasetVersionCode, 'v1');
  });
}
