import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';

void main() {
  group('ApiCalibrationMetadata', () {
    test('parses uncalibrated Model 1 output and never marks calibrated', () {
      final prediction = ApiPrediction.fromJson({
        'point_id': 12,
        'week_start': '2026-05-04',
        'model1': {
          'status': 'available',
          'value_c': 31.0,
          'calibration': {
            'status': 'uncalibrated',
            'applied': false,
            'raw_value_c': 31.0,
            'calibrated_value_c': 31.0,
            'surface_category': 'urban_builtup',
            'calibration_version': 'uncalibrated-v1',
            'provenance': 'No independent ground-truth reference dataset.',
            'explanation':
                'Uncalibrated Model 1 satellite-derived LST prediction.',
          },
        },
        'model2': {
          'status': 'available',
          'value_c': 1.75,
        },
      });

      final cal = prediction.model1.calibration;
      expect(cal, isNotNull);
      expect(cal!.status, 'uncalibrated');
      expect(cal.applied, isFalse);
      expect(cal.isCalibrated, isFalse);
      expect(cal.surfaceCategory, 'urban_builtup');
      expect(cal.calibrationVersion, 'uncalibrated-v1');
      expect(prediction.model2.calibration, isNull);
    });

    test('parses synthetic calibrated test fixture only when applied is true', () {
      // SYNTHETIC_TEST_FIXTURE: for unit testing only, not production data.
      final unapplied = ApiCalibrationMetadata.fromJson({
        'status': 'calibrated',
        'applied': false,
      });
      expect(unapplied.isCalibrated, isFalse);

      final applied = ApiCalibrationMetadata.fromJson({
        'status': 'calibrated',
        'applied': true,
        'raw_value_c': 31.0,
        'calibrated_value_c': 30.25,
        'surface_category': 'urban_builtup',
        'calibration_version': 'synthetic-test-v1',
        'reference_sample_count': 45,
        'min_required_samples': 30,
      });
      expect(applied.isCalibrated, isTrue);
      expect(applied.calibratedValueC, 30.25);
      expect(applied.referenceSampleCount, 45);
    });
  });
}
