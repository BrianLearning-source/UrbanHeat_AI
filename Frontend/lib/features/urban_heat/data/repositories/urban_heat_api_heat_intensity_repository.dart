import '../../../../core/failures.dart';
import '../../domain/entities/heat_intensity_summary.dart';
import '../../domain/repositories/heat_intensity_repository.dart';
import 'urban_heat_api_repository.dart';

/// Computes citywide Surface Heat Intensity from the live UrbanHeat AI backend
/// (`Backend/api/` `/weeks/available` and `/heatmap` endpoints).
class UrbanHeatApiHeatIntensityRepository implements HeatIntensityRepository {
  const UrbanHeatApiHeatIntensityRepository(this._apiRepository);

  final UrbanHeatApiRepository _apiRepository;

  static const double _lowerThresholdCelsius = 28.0;
  static const double _higherThresholdCelsius = 34.0;
  static const double _scaleMinCelsius = 24.0;
  static const double _scaleMaxCelsius = 40.0;

  @override
  Future<HeatIntensityResult> getSummary() async {
    try {
      final weeks = await _apiRepository.availableWeeks();
      if (weeks.isEmpty) {
        return (data: null, failure: const UnexpectedFailure());
      }
      weeks.sort();
      final latestWeek = weeks.last;
      final heatmap = await _apiRepository.heatmap(week: latestWeek);
      final validValues = heatmap.points
          .map((point) => point.predictedLstC)
          .whereType<double>()
          .where((value) => value.isFinite)
          .toList();
      if (validValues.isEmpty) {
        return (data: null, failure: const UnexpectedFailure());
      }
      final meanLst =
          validValues.reduce((a, b) => a + b) / validValues.length;
      if (!meanLst.isFinite) {
        return (data: null, failure: const UnexpectedFailure());
      }

      final level = meanLst < _lowerThresholdCelsius
          ? HeatIntensityLevel.lower
          : (meanLst >= _higherThresholdCelsius
                ? HeatIntensityLevel.higher
                : HeatIntensityLevel.moderate);

      return (
        data: HeatIntensitySummary(
          scope: 'CITY_WIDE',
          areaName: 'Kota Malang',
          lstCelsius: meanLst,
          intensityLevel: level,
          lowerThresholdCelsius: _lowerThresholdCelsius,
          higherThresholdCelsius: _higherThresholdCelsius,
          scaleMinCelsius: _scaleMinCelsius,
          scaleMaxCelsius: _scaleMaxCelsius,
          modelVersion: 'urbanheat_extratrees_lst_v1_fixed',
          source: 'Backend/api/heatmap ($latestWeek)',
          isDummy: false,
          generatedAt: DateTime.now().toUtc(),
        ),
        failure: null,
      );
    } on Exception {
      return (data: null, failure: const NetworkFailure());
    }
  }
}
