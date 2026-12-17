import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../data/repositories/notification_repository.dart';
import '../../../../shared/services/nearest_point.dart';
import '../../../../shared/services/user_location_service.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/profile_action_menu.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
// import '../../../../shared/widgets/heat_spectrum_bar.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../domain/entities/heat_intensity_summary.dart';
import '../../domain/repositories/heat_intensity_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.userName,
    this.avatarUrl,
    this.authRepository,
    this.apiRepository,
    this.heatIntensityRepository,
  });

  final String userName;
  final String? avatarUrl;
  final AuthRepository? authRepository;
  final UrbanHeatApiRepository? apiRepository;
  final HeatIntensityRepository? heatIntensityRepository;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Future<_CityOutlook>? _outlookFuture;

  @override
  void initState() {
    super.initState();
    if (widget.apiRepository != null) {
      _outlookFuture = _loadOutlook();
    }
  }

  Future<_CityOutlook> _loadOutlook() async {
    final repository = widget.apiRepository!;
    final weeks = await repository.availableWeeks();
    if (weeks.isEmpty) {
      throw StateError('No week with data for both models is available.');
    }
    weeks.sort();
    DateTime selectedWeek = weeks.last;
    ApiHeatmapData selectedHeatmap = await repository.heatmap(
      week: selectedWeek,
    );
    var values = validPredictedLstValues(selectedHeatmap.points);
    if (values.isEmpty && weeks.length > 1) {
      for (var i = weeks.length - 2; i >= 0; i--) {
        final candidateWeek = weeks[i];
        final candidateHeatmap = await repository.heatmap(week: candidateWeek);
        final candidateValues = validPredictedLstValues(
          candidateHeatmap.points,
        );
        if (candidateValues.isNotEmpty) {
          selectedWeek = candidateWeek;
          selectedHeatmap = candidateHeatmap;
          values = candidateValues;
          break;
        }
      }
    }
    final mean = meanPredictedLstC(selectedHeatmap.points);
    if (values.isNotEmpty) {
      final weekKey =
          '${selectedWeek.year.toString().padLeft(4, '0')}-'
          '${selectedWeek.month.toString().padLeft(2, '0')}-'
          '${selectedWeek.day.toString().padLeft(2, '0')}';
      unawaited(
        notificationRepository.recordEventNotificationIfNew(
          type: 'prediction_update',
          title: 'Weekly Model Data Updated',
          message:
              'Model 1 & Model 2 predictions for Kota Malang are available for week $weekKey.',
          targetWeek: weekKey,
          targetRoute: '/heatmap',
        ),
      );
    }
    return _CityOutlook(
      week: selectedWeek,
      meanLstC: mean,
      heatmap: selectedHeatmap,
    );
  }

  void _retryOutlook() {
    if (widget.apiRepository == null) return;
    setState(() {
      _outlookFuture = _loadOutlook();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTopBar(
                avatarUrl: widget.avatarUrl,
                onProfileTap: () => showProfileActionMenu(
                  context: context,
                  authRepository: widget.authRepository,
                ),
              ),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xs),
                    _HomeGreetingHeader(userName: widget.userName),
                    const SizedBox(height: AppSpacing.md),
                    _HeroOutlookCard(
                      outlookFuture: _outlookFuture,
                      onRetry: _retryOutlook,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.heatIntensityRepository != null)
                      _SurfaceHeatIntensityCard(
                        repository: widget.heatIntensityRepository!,
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    if (widget.apiRepository != null)
                      _DistrictPredictionCard(
                        repository: widget.apiRepository!,
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    _LatestObservationCard(
                      apiRepository: widget.apiRepository,
                      outlookFuture: _outlookFuture,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _QuickActionsSection(
                      useLiveApi: widget.apiRepository != null,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
//   Widget build(BuildContext context) {
//     return Scaffold(
//       backgroundColor: AppColors.background,
//       body: SafeArea(
//         child: SingleChildScrollView(
//           padding: const EdgeInsets.only(bottom: AppSpacing.xl),
//           child: Column(
//             crossAxisAlignment: CrossAxisAlignment.stretch,
//             children: [
//               const AppTopBar(),
//               Padding(
//                 padding: AppSpacing.screenPaddingH,
//                 child: Column(
//                   crossAxisAlignment: CrossAxisAlignment.stretch,
//                   children: [
//                     const SizedBox(height: AppSpacing.xs),
//                     _HomeGreetingHeader(userName: userName),
//                     const SizedBox(height: AppSpacing.md),
//                     const _HeroOutlookCard(),
//                     const SizedBox(height: AppSpacing.lg),
//                     const _SurfaceHeatIntensityCard(),
//                     const SizedBox(height: AppSpacing.lg),
//                     const _LatestObservationCard(),
//                     const SizedBox(height: AppSpacing.lg),
//                     const _QuickActionsSection(),
//                     const SizedBox(height: AppSpacing.md),
//                     const _CanopyImpactBanner(),
//                   ],
//                 ),
//               ),
//             ],
//           ),
//         ),
//       ),
//     );
//   }
// }

class _CityOutlook {
  const _CityOutlook({
    required this.week,
    required this.meanLstC,
    this.heatmap,
  });

  final DateTime week;
  final double? meanLstC;
  final ApiHeatmapData? heatmap;
}

String _qualitySummary(ApiQualityMetadata quality) {
  if (quality.evaluationStatus == 'outside_evaluated_holdout') {
    return 'This period is outside the model evaluation range.';
  }
  if (quality.status == 'incomplete' ||
      quality.status == 'partial' ||
      quality.isFullWeek == false) {
    return 'Data for this period is incomplete.';
  }
  if (quality.status == 'invalid_label' || quality.labelValid == false) {
    return 'Historical values for this period are not eligible for evaluation.';
  }
  if (quality.status == 'no_source') {
    return 'No historical model data is available for this period.';
  }
  if (quality.status == 'complete') {
    return 'Historical data is available for this period.';
  }
  return 'Data quality details are not available for this period.';
}

@visibleForTesting
List<ApiHeatmapPoint> validHindcastPoints(ApiHeatmapData? heatmap) {
  final points = heatmap?.predictedPoints ?? const <ApiHeatmapPoint>[];
  return points
      .where(
        (item) =>
            item.pointId > 0 &&
            item.predictedLstC != null &&
            item.predictedLstC!.isFinite &&
            UrbanHeatMap.hasValidCoordinate(item.latitude, item.longitude),
      )
      .toList(growable: false);
}

class NearestHindcastPoint {
  const NearestHindcastPoint({
    required this.point,
    required this.distanceMeters,
  });

  final ApiHeatmapPoint point;
  final double distanceMeters;
}

@visibleForTesting
NearestHindcastPoint? findNearestHindcastPoint(
  Iterable<ApiHeatmapPoint> points,
  LatLng location,
) {
  final nearest = findNearestByLocation(
    points,
    location,
    latitude: (point) => point.latitude,
    longitude: (point) => point.longitude,
  );
  if (nearest == null) return null;
  return NearestHindcastPoint(
    point: nearest.item,
    distanceMeters: nearest.distanceMeters,
  );
}

@visibleForTesting
String formatNearestDistance(double meters) {
  if (!meters.isFinite) return 'N/A';
  if (meters < 1000) return '${meters.round()} m';
  final kilometers = meters / 1000;
  return kilometers < 10
      ? '${kilometers.toStringAsFixed(1)} km'
      : '${kilometers.round()} km';
}

@visibleForTesting
List<double> validPredictedLstValues(Iterable<ApiHeatmapPoint> points) => points
    .map((point) => point.predictedLstC)
    .whereType<double>()
    .where((value) => value.isFinite)
    .toList(growable: false);

@visibleForTesting
double? meanPredictedLstC(Iterable<ApiHeatmapPoint> points) {
  final values = validPredictedLstValues(points);
  if (values.isEmpty) return null;
  return values.fold<double>(0, (sum, value) => sum + value) / values.length;
}

String _formatDate(DateTime value) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${value.day.toString().padLeft(2, '0')} ${months[value.month - 1]} ${value.year}';
}

class _HomeGreetingHeader extends StatefulWidget {
  const _HomeGreetingHeader({required this.userName});

  final String userName;

  @override
  State<_HomeGreetingHeader> createState() => _HomeGreetingHeaderState();
}

class _HomeGreetingHeaderState extends State<_HomeGreetingHeader> {
  Timer? _greetingTimer;

  @override
  void initState() {
    super.initState();
    unawaited(notificationRepository.getUnreadCount());

    // Periksa waktu setiap satu menit.
    _greetingTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _greetingTimer?.cancel();
    super.dispose();
  }

  String get _timeGreeting {
    final hour = DateTime.now().hour;

    if (hour >= 5 && hour < 11) {
      return 'Good morning';
    } else if (hour >= 11 && hour < 15) {
      return 'Good afternoon';
    } else if (hour >= 15 && hour < 18) {
      return 'Good evening';
    } else {
      return 'Good night';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$_timeGreeting, ${widget.userName}',
                style: AppTextStyles.pageTitle,
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () async {
              await context.push('/notifications');
              if (mounted) {
                unawaited(notificationRepository.getUnreadCount());
              }
            },
            borderRadius: AppSpacing.roundedSm,
            child: ValueListenableBuilder<int>(
              valueListenable: notificationRepository.unreadCountNotifier,
              builder: (context, unreadCount, _) {
                return SizedBox(
                  width: AppSpacing.xl,
                  height: AppSpacing.xl,
                  child: Stack(
                    children: [
                      Container(
                        width: AppSpacing.xl,
                        height: AppSpacing.xl,
                        decoration: BoxDecoration(
                          color: AppColors.surface,
                          borderRadius: AppSpacing.roundedSm,
                          border: Border.all(color: AppColors.border, width: 1),
                        ),
                        child: const Icon(
                          Icons.notifications_outlined,
                          color: AppColors.primary,
                          size: AppSpacing.md,
                        ),
                      ),
                      if (unreadCount > 0)
                        Positioned(
                          key: const Key('home_notification_unread_badge'),
                          right: AppSpacing.xs,
                          top: AppSpacing.xs,
                          child: Container(
                            width: AppSpacing.xs,
                            height: AppSpacing.xs,
                            decoration: const BoxDecoration(
                              color: AppColors.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroOutlookCard extends StatelessWidget {
  const _HeroOutlookCard({this.outlookFuture, this.onRetry});

  final Future<_CityOutlook>? outlookFuture;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      backgroundColor: AppColors.primary,
      borderColor: AppColors.primaryLight,
      gradient: const LinearGradient(
        colors: [AppColors.primary, AppColors.primaryLight],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpacing.md),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              'City-wide Heat Outlook\n(Kota Malang)',
              maxLines: 2,
              softWrap: false,
              style: AppTextStyles.pageTitle.copyWith(color: AppColors.surface),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Weekly forecast of Model 1 surface temperature across Kota Malang.',
            style: AppTextStyles.body.copyWith(
              color: AppColors.surface.withValues(alpha: 0.8),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          if (outlookFuture == null)
            Text(
              'Connect the backend to load the city-wide model outlook.',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.surface.withValues(alpha: 0.7),
              ),
            )
          else
            FutureBuilder<_CityOutlook>(
              future: outlookFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return SizedBox(
                    height: 40,
                    child: Row(
                      children: [
                        SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: AppColors.surface.withValues(alpha: 0.9),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'Loading city outlook...',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.surface.withValues(alpha: 0.8),
                          ),
                        ),
                      ],
                    ),
                  );
                }
                if (snapshot.hasError || !snapshot.hasData) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'City-wide outlook unavailable. Please check the backend connection and try again.',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.surface.withValues(alpha: 0.8),
                        ),
                      ),
                      if (onRetry != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        TextButton.icon(
                          onPressed: onRetry,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.surface,
                            padding: EdgeInsets.zero,
                          ),
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Retry'),
                        ),
                      ],
                    ],
                  );
                }
                final outlook = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      outlook.meanLstC == null
                          ? 'Unavailable'
                          : '${outlook.meanLstC!.toStringAsFixed(2)}°C',
                      style: AppTextStyles.tabular(
                        fontSize: 32,
                        fontWeight: FontWeight.w700,
                        color: AppColors.surface,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Mean predicted LST',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.surface.withValues(alpha: 0.7),
                      ),
                    ),
                    if (outlook.heatmap?.quality != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        _qualitySummary(outlook.heatmap!.quality!),
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.surface.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      outlook.meanLstC == null
                          ? 'No valid finite Model 1 LST values · data week ${_formatDate(outlook.week)}'
                          : 'Data week ${_formatDate(outlook.week)}',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.surface.withValues(alpha: 0.7),
                      ),
                    ),
                  ],
                );
              },
            ),
          const SizedBox(height: AppSpacing.md),
          GradientButton(
            label: 'Explore City Heatmap →',
            onPressed: () => context.go('/heatmap'),
          ),
        ],
      ),
    );
  }
}

//============= SURFACE HEAT INTENSITY INDEX ===========
// nilai _temporaryHeatIntensityLstCelcius adalah sementara, nanti diganti dengan nilai dari model ML

class _SurfaceHeatIntensityCard extends StatefulWidget {
  const _SurfaceHeatIntensityCard({required this.repository});

  final HeatIntensityRepository repository;

  @override
  State<_SurfaceHeatIntensityCard> createState() =>
      _SurfaceHeatIntensityCardState();
}

class _SurfaceHeatIntensityCardState extends State<_SurfaceHeatIntensityCard> {
  late Future<HeatIntensityResult> _summaryFuture;

  @override
  void initState() {
    super.initState();
    _summaryFuture = widget.repository.getSummary();
  }

  @override
  void didUpdateWidget(covariant _SurfaceHeatIntensityCard oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.repository != widget.repository) {
      _summaryFuture = widget.repository.getSummary();
    }
  }

  void _retry() {
    setState(() {
      _summaryFuture = widget.repository.getSummary();
    });
  }

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'SURFACE HEAT INTENSITY INDEX',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),

          const SizedBox(height: AppSpacing.md),

          FutureBuilder<HeatIntensityResult>(
            future: _summaryFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }

              if (snapshot.hasError ||
                  snapshot.data == null ||
                  snapshot.data!.failure != null ||
                  snapshot.data!.data == null) {
                return _buildErrorState();
              }

              final summary = snapshot.data!.data!;

              return _buildHeatIntensityContent(summary);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Unable to load heat intensity data.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    );
  }

  Widget _buildHeatIntensityContent(HeatIntensitySummary summary) {
    final levelColor = _getLevelColor(summary.intensityLevel);
    final levelLabel = _getLevelLabel(summary.intensityLevel);

    final scaleRange = summary.scaleMaxCelsius - summary.scaleMinCelsius;

    final indicatorPosition = scaleRange <= 0
        ? 0.0
        : ((summary.lstCelsius - summary.scaleMinCelsius) / scaleRange)
              .clamp(0.0, 1.0)
              .toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Category badge. Numeric LST is not displayed here
        // because it is already shown in the observation section.
        Align(
          alignment: Alignment.centerRight,
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: BoxDecoration(
              color: levelColor.withValues(alpha: 0.12),
              borderRadius: AppSpacing.roundedFull,
            ),
            child: Text(
              levelLabel,
              style: AppTextStyles.caption.copyWith(
                color: levelColor,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),

        const SizedBox(height: AppSpacing.md),

        // Gradient bar and dynamic indicator position.
        LayoutBuilder(
          builder: (context, constraints) {
            const markerSize = 18.0;

            final availableWidth = (constraints.maxWidth - markerSize).clamp(
              0.0,
              double.infinity,
            );

            final markerLeft = availableWidth * indicatorPosition;

            return SizedBox(
              height: 22,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 6,
                    child: Container(
                      height: 10,
                      decoration: const BoxDecoration(
                        borderRadius: BorderRadius.all(Radius.circular(100)),
                        gradient: LinearGradient(
                          colors: [
                            Color(0xFF20C5D0),
                            Color(0xFF8BAF83),
                            Color(0xFFFFB21B),
                            Color(0xFFFF7A1A),
                            Color(0xFFF5424A),
                          ],
                          stops: [0.0, 0.30, 0.55, 0.78, 1.0],
                        ),
                      ),
                    ),
                  ),

                  Positioned(
                    left: markerLeft,
                    top: 2,
                    child: Container(
                      width: markerSize,
                      height: markerSize,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(color: levelColor, width: 3),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x26000000),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),

        const SizedBox(height: AppSpacing.sm),

        // Classification legend using threshold values
        // returned by FastAPI.
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _HeatIntensityLegendItem(
                  label:
                      'Lower LST (<${_formatThreshold(summary.lowerThresholdCelsius)}°C)',
                  color: const Color(0xFF20C5D0),
                  isActive: summary.intensityLevel == HeatIntensityLevel.lower,
                ),
              ),
            ),

            Expanded(
              child: Center(
                child: _HeatIntensityLegendItem(
                  label:
                      'Moderate (${_formatThreshold(summary.lowerThresholdCelsius)}–${_formatThreshold(summary.higherThresholdCelsius)}°C)',
                  color: const Color(0xFFFFA000),
                  isActive:
                      summary.intensityLevel == HeatIntensityLevel.moderate,
                ),
              ),
            ),

            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: _HeatIntensityLegendItem(
                  label:
                      'Higher LST (>${_formatThreshold(summary.higherThresholdCelsius)}°C)',
                  color: const Color(0xFFF5424A),
                  isActive: summary.intensityLevel == HeatIntensityLevel.higher,
                ),
              ),
            ),
          ],
        ),

        // Explicitly disclose temporary backend data.
        if (summary.isDummy) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Simulated outlook data; this is not a live prediction.',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    );
  }

  Color _getLevelColor(HeatIntensityLevel level) {
    switch (level) {
      case HeatIntensityLevel.lower:
        return const Color(0xFF20C5D0);

      case HeatIntensityLevel.moderate:
        return const Color(0xFFFFA000);

      case HeatIntensityLevel.higher:
        return const Color(0xFFF5424A);
    }
  }

  String _getLevelLabel(HeatIntensityLevel level) {
    switch (level) {
      case HeatIntensityLevel.lower:
        return 'LOWER';

      case HeatIntensityLevel.moderate:
        return 'MODERATE';

      case HeatIntensityLevel.higher:
        return 'HIGHER';
    }
  }

  String _formatThreshold(double value) {
    return value % 1 == 0 ? value.toStringAsFixed(0) : value.toStringAsFixed(1);
  }
}

class _HeatIntensityLegendItem extends StatelessWidget {
  const _HeatIntensityLegendItem({
    required this.label,
    required this.color,
    required this.isActive,
  });

  final String label;
  final Color color;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: AppSpacing.xs,
          height: AppSpacing.xs,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),

        const SizedBox(width: AppSpacing.xs),

        Flexible(
          child: Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.caption.copyWith(
              color: isActive ? color : AppColors.textSecondary,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}

// class _SurfaceHeatIntensityCard extends StatelessWidget {
//   const _SurfaceHeatIntensityCard();

//   @override
//   Widget build(BuildContext context) {
//     return InfoCard(
//       child: Column(
//         crossAxisAlignment: CrossAxisAlignment.stretch,
//         children: [
//           Text(
//             'SURFACE HEAT INTENSITY INDEX',
//             style: AppTextStyles.caption.copyWith(
//               fontWeight: FontWeight.w700,
//               color: AppColors.primary,
//             ),
//             maxLines: 2,
//             overflow: TextOverflow.ellipsis,
//           ),
//           const SizedBox(height: AppSpacing.md),
//           const HeatSpectrumBar(),
//         ],
//       ),
//     );
//   }
// }

class _LatestObservationCard extends StatefulWidget {
  const _LatestObservationCard({this.apiRepository, this.outlookFuture});

  final UrbanHeatApiRepository? apiRepository;
  final Future<_CityOutlook>? outlookFuture;

  @override
  State<_LatestObservationCard> createState() => _LatestObservationCardState();
}

class _LatestObservationCardState extends State<_LatestObservationCard>
    with WidgetsBindingObserver {
  UserLocationResult? _locationResult;
  bool _locationLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final result = _locationResult;
    if (result == null || result.isAvailable) return;
    if (result.status == UserLocationStatus.serviceDisabled ||
        result.status == UserLocationStatus.permissionDeniedForever ||
        result.status == UserLocationStatus.unavailable) {
      _loadLocation(notify: true);
    }
  }

  void _loadLocation({bool notify = false}) {
    if (_locationLoading) return;
    _locationLoading = true;
    _locationResult = null;
    if (notify) setState(() {});
    const service = UserLocationService();
    unawaited(
      service.currentLocation().then(
        (result) {
          if (!mounted) return;
          setState(() {
            _locationLoading = false;
            _locationResult = result;
          });
        },
        onError: (Object _) {
          if (!mounted) return;
          setState(() {
            _locationLoading = false;
            _locationResult = const UserLocationResult.unavailable(
              UserLocationStatus.unavailable,
            );
          });
        },
      ),
    );
  }

  void _openLocationAction() {
    final result = _locationResult;
    if (result == null) return;
    const service = UserLocationService();
    switch (result.status) {
      case UserLocationStatus.permissionDeniedForever:
        unawaited(service.openAppSettings());
        break;
      case UserLocationStatus.serviceDisabled:
        unawaited(service.openLocationSettings());
        break;
      case UserLocationStatus.permissionDenied:
      case UserLocationStatus.unavailable:
        _loadLocation(notify: true);
        break;
      case UserLocationStatus.available:
        break;
    }
  }

  String? _locationActionLabel() {
    final result = _locationResult;
    if (result == null) return null;
    switch (result.status) {
      case UserLocationStatus.permissionDenied:
        return 'Allow location';
      case UserLocationStatus.permissionDeniedForever:
        return 'Open app settings';
      case UserLocationStatus.serviceDisabled:
        return 'Turn on location';
      case UserLocationStatus.unavailable:
        return 'Try again';
      case UserLocationStatus.available:
        return null;
    }
  }

  _HindcastSelection _selectionFor(List<ApiHeatmapPoint> points) {
    final userLocation = _locationResult?.location;
    if (userLocation != null) {
      final nearest = findNearestHindcastPoint(points, userLocation);
      if (nearest != null) {
        return _HindcastSelection(
          point: nearest.point,
          distanceMeters: nearest.distanceMeters,
          userLocation: userLocation,
        );
      }
    }
    return _HindcastSelection(point: points.isEmpty ? null : points.first);
  }

  Future<void> _openSelectedPoint() async {
    final outlookFuture = widget.outlookFuture;
    if (outlookFuture == null) return;
    try {
      final outlook = await outlookFuture;
      final selection = _selectionFor(validHindcastPoints(outlook.heatmap));
      final point = selection.point;
      if (!mounted) return;
      if (point == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No selected grid point is available.')),
        );
        return;
      }
      context.go(
        '/heatmap/prediction',
        extra: {'pointId': point.pointId, 'week': outlook.week},
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No selected grid point is available.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title: 'Latest Forecast Grid',
          action: InkWell(
            onTap: _openSelectedPoint,
            borderRadius: AppSpacing.roundedSm,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.xs,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'View Details',
                    style: AppTextStyles.body.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: AppSpacing.md,
                    color: AppColors.accent,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: AppSpacing.xl,
                    height: AppSpacing.xl,
                    decoration: BoxDecoration(
                      color: AppColors.accent.withValues(alpha: 0.12),
                      borderRadius: AppSpacing.roundedSm,
                    ),
                    child: const Icon(
                      Icons.satellite_alt_rounded,
                      color: AppColors.accent,
                      size: AppSpacing.md,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      widget.apiRepository == null
                          ? 'Model output not connected'
                          : 'Model 1 LST · forecast',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.outlookFuture == null)
                Container(
                  height: 140,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: AppColors.surface,
                    borderRadius: AppSpacing.roundedSm,
                    border: Border.all(color: AppColors.border),
                  ),
                  child: Text(
                    'Backend not connected.',
                    style: AppTextStyles.caption,
                  ),
                )
              else
                FutureBuilder<_CityOutlook>(
                  future: widget.outlookFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SizedBox(
                        height: 140,
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      return SizedBox(
                        height: 140,
                        child: Center(
                          child: Text(
                            'No forecast grid available.',
                            style: AppTextStyles.caption,
                          ),
                        ),
                      );
                    }
                    final points = validHindcastPoints(snapshot.data!.heatmap);
                    if (points.isEmpty) {
                      return SizedBox(
                        height: 140,
                        child: Center(
                          child: Text(
                            'No valid grid coordinates or Model 1 values.',
                            style: AppTextStyles.caption,
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    }
                    final selection = _selectionFor(points);
                    final point = selection.point!;
                    final hasNearest = selection.distanceMeters != null;
                    final centerLat =
                        points.map((p) => p.latitude).reduce((a, b) => a + b) /
                        points.length;
                    final centerLon =
                        points.map((p) => p.longitude).reduce((a, b) => a + b) /
                        points.length;
                    final samples = buildHeatSurfaceSamples(
                      points,
                      (item) => item.predictedLstC,
                    );
                    return UrbanHeatMap(
                      key: ValueKey(
                        'latest-grid-${point.pointId}-'
                        '${hasNearest ? 'nearest' : 'city'}',
                      ),
                      height: 140,
                      initialCenter: hasNearest
                          ? LatLng(point.latitude, point.longitude)
                          : LatLng(centerLat, centerLon),
                      initialZoom: hasNearest ? 13.0 : 11.8,
                      minZoom: 11.0,
                      userLocation: selection.userLocation,
                      heatSurfaceSamples: samples,
                      showHeatSurface: samples.length >= 2,
                      colorScaleLabel: 'Model 1 predicted LST (°C)',
                      markers: [
                        UrbanHeatMapMarker(
                          point: LatLng(point.latitude, point.longitude),
                          label: '',
                          title: 'Grid #${point.pointId}',
                          pointId: point.pointId,
                          model1LstC: point.predictedLstC,
                          model2AnomalyC: point.predictedAnomalyC,
                          description:
                              'Model 1 predicted LST: ${point.predictedLstC?.toStringAsFixed(2) ?? 'N/A'} °C',
                          value: point.predictedLstC,
                        ),
                      ],
                      emptyMessage: 'No valid forecast grid is available.',
                    );
                  },
                ),
              const SizedBox(height: AppSpacing.md),
              if (widget.outlookFuture == null)
                Text('No selected grid.', style: AppTextStyles.caption)
              else
                FutureBuilder<_CityOutlook>(
                  future: widget.outlookFuture,
                  builder: (context, snapshot) {
                    final selection = _selectionFor(
                      validHindcastPoints(snapshot.data?.heatmap),
                    );
                    final point = selection.point;
                    if (point == null) {
                      return Text(
                        'No selected grid.',
                        style: AppTextStyles.caption,
                      );
                    }
                    final actionLabel = _locationActionLabel();
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: AppSpacing.md,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Grid #${point.pointId} · ${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
                                style: AppTextStyles.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                overflow: TextOverflow.ellipsis,
                                maxLines: 2,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _selectionCaption(selection),
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                              ),
                              if (actionLabel != null) ...[
                                const SizedBox(height: AppSpacing.xs),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: InkWell(
                                    onTap: _openLocationAction,
                                    borderRadius: AppSpacing.roundedSm,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        actionLabel,
                                        style: AppTextStyles.caption.copyWith(
                                          color: AppColors.accent,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }

  String _selectionCaption(_HindcastSelection selection) {
    final distanceMeters = selection.distanceMeters;
    if (distanceMeters != null) {
      return 'Nearest to your location · '
          '${formatNearestDistance(distanceMeters)} away';
    }
    final result = _locationResult;
    if (result == null) return 'Locating you to find the nearest grid…';
    switch (result.status) {
      case UserLocationStatus.serviceDisabled:
        return 'Location services are off — showing the first grid point.';
      case UserLocationStatus.permissionDenied:
        return 'Location permission denied — showing the first grid point.';
      case UserLocationStatus.permissionDeniedForever:
        return 'Location permission blocked — showing the first grid point.';
      case UserLocationStatus.unavailable:
      case UserLocationStatus.available:
        return 'Location unavailable — showing the first grid point.';
    }
  }
}

class _HindcastSelection {
  const _HindcastSelection({
    required this.point,
    this.distanceMeters,
    this.userLocation,
  });

  final ApiHeatmapPoint? point;
  final double? distanceMeters;
  final LatLng? userLocation;
}

class _QuickActionsSection extends StatelessWidget {
  const _QuickActionsSection({required this.useLiveApi});

  final bool useLiveApi;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Quick Actions'),
        const SizedBox(height: AppSpacing.xs),
        _QuickActionTile(
          icon: Icons.map_outlined,
          title: 'City Heatmap',
          subtitle: 'Explore predicted LST across Kota Malang.',
          onTap: () => context.go('/heatmap'),
        ),
        const SizedBox(height: AppSpacing.xs),
        _QuickActionTile(
          icon: Icons.local_fire_department_outlined,
          title: 'Potential Hotspots',
          subtitle: 'View high heat intensity areas.',
          onTap: () => context.go('/hotspots'),
        ),
        const SizedBox(height: AppSpacing.xs),
        _QuickActionTile(
          icon: Icons.grid_view_rounded,
          title: 'Area Detail',
          subtitle: useLiveApi
              ? 'Choose a live grid point from Potential Hotspots.'
              : 'Inspect selected grid & indicators.',
          onTap: () =>
              context.go(useLiveApi ? '/hotspots' : '/hotspots/area/MC-204'),
        ),
        const SizedBox(height: AppSpacing.xs),
        _QuickActionTile(
          icon: Icons.event_note_rounded,
          title: 'Planning',
          subtitle: 'Manage your heat mitigation plans and activities.',
          onTap: () => context.push('/planning'),
        ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      onTap: onTap,
      padding: const EdgeInsets.all(AppSpacing.sm),
      child: Row(
        children: [
          Container(
            width: AppSpacing.xl,
            height: AppSpacing.xl,
            decoration: BoxDecoration(
              color: AppColors.accent.withValues(alpha: 0.12),
              borderRadius: AppSpacing.roundedSm,
            ),
            child: Icon(icon, color: AppColors.accent, size: AppSpacing.md),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
            size: AppSpacing.lg,
          ),
        ],
      ),
    );
  }
}

class _DistrictPredictionCard extends StatefulWidget {
  const _DistrictPredictionCard({required this.repository});

  final UrbanHeatApiRepository repository;

  @override
  State<_DistrictPredictionCard> createState() =>
      _DistrictPredictionCardState();
}

class _DistrictPredictionCardState extends State<_DistrictPredictionCard> {
  late Future<ApiWeeklyLstData> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.repository.weeklyLst();
  }

  @override
  void didUpdateWidget(covariant _DistrictPredictionCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      _future = widget.repository.weeklyLst();
    }
  }

  void _retry() {
    setState(() {
      _future = widget.repository.weeklyLst();
    });
  }

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'WEEKLY LST PREDICTION BY DISTRICT',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: AppSpacing.md),
          FutureBuilder<ApiWeeklyLstData>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting &&
                  !snapshot.hasData) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Center(
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              if (snapshot.hasError || !snapshot.hasData) {
                return _buildMessage('Unable to load district predictions.');
              }
              final data = snapshot.data!;
              if (data.districts.isEmpty) {
                return _buildMessage(
                  data.week == null
                      ? 'No district prediction is available yet.'
                      : 'No district prediction is available for '
                            '${_formatDate(data.week!)}.',
                );
              }
              return _buildContent(data);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildMessage(String message) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          message,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton.icon(
          onPressed: _retry,
          icon: const Icon(Icons.refresh_rounded),
          label: const Text('Retry'),
        ),
      ],
    );
  }

  Widget _buildContent(ApiWeeklyLstData data) {
    final weekLabel = data.week == null
        ? 'week not reported'
        : _formatDate(data.week!);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Week of $weekLabel',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (var index = 0; index < data.districts.length; index++) ...[
          if (index > 0) const Divider(height: 1, color: AppColors.border),
          _DistrictPredictionRow(district: data.districts[index]),
        ],
      ],
    );
  }
}

class _DistrictPredictionRow extends StatelessWidget {
  const _DistrictPredictionRow({required this.district});

  final ApiWeeklyLstDistrict district;

  @override
  Widget build(BuildContext context) {
    final points = district.nPoints;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  district.kecamatan,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (points != null)
                  Text(
                    '$points grid points',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            district.predictedLstC == null
                ? 'N/A'
                : '${district.predictedLstC!.toStringAsFixed(2)} °C',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
