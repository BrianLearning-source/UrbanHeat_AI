import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/heat_spectrum_bar.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/pill_badge.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/repositories/urban_heat_api_repository.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.userName, this.apiRepository});

  final String userName;
  final UrbanHeatApiRepository? apiRepository;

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
    final week = weeks.last;
    final heatmap = await repository.heatmap(week: week);
    final values = validPredictedLstValues(heatmap.points);
    final mean = meanPredictedLstC(heatmap.points);
    return _CityOutlook(
      week: week,
      meanLstC: mean,
      pointCount: values.length,
      heatmap: heatmap,
    );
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
              const AppTopBar(),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xs),
                    _HomeGreetingHeader(userName: widget.userName),
                    const SizedBox(height: AppSpacing.md),
                    _HeroOutlookCard(outlookFuture: _outlookFuture),
                    const SizedBox(height: AppSpacing.lg),
                    const _SurfaceHeatIntensityCard(),
                    const SizedBox(height: AppSpacing.lg),
                    _LatestObservationCard(
                      apiRepository: widget.apiRepository,
                      outlookFuture: _outlookFuture,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    _QuickActionsSection(useLiveApi: widget.apiRepository != null),
                    const SizedBox(height: AppSpacing.md),
                    const _CanopyImpactBanner(),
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

class _CityOutlook {
  const _CityOutlook({
    required this.week,
    required this.meanLstC,
    required this.pointCount,
    this.heatmap,
  });

  final DateTime week;
  final double? meanLstC;
  final int pointCount;
  final ApiHeatmapData? heatmap;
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

class _HomeGreetingHeader extends StatelessWidget {
  const _HomeGreetingHeader({required this.userName});

  final String userName;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Good morning, $userName', style: AppTextStyles.pageTitle),
              const SizedBox(height: AppSpacing.xs),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => context.push('/notifications'),
            borderRadius: AppSpacing.roundedSm,
            child: SizedBox(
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
                  Positioned(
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
            ),
          ),
        ),
      ],
    );
  }
}

class _HeroOutlookCard extends StatelessWidget {
  const _HeroOutlookCard({this.outlookFuture});

  final Future<_CityOutlook>? outlookFuture;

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
          Text(
            'City-wide Heat\nOutlook (Kota\nMalang)',
            style: AppTextStyles.pageTitle.copyWith(color: AppColors.surface),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Historical weekly hindcast of Model 1 surface temperature across Kota Malang.',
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
                  return Text(
                    'City-wide outlook unavailable.',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.surface.withValues(alpha: 0.7),
                    ),
                  );
                }
                final outlook = snapshot.data!;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: AppSpacing.sm,
                      runSpacing: AppSpacing.xs,
                      crossAxisAlignment: WrapCrossAlignment.center,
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
                        const SizedBox(width: AppSpacing.sm),
                        const PillBadge(
                          label: 'MODEL 1',
                          showDot: true,
                          color: AppColors.accent,
                          isDark: true,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Text(
                          'Mean predicted LST',
                          style: AppTextStyles.caption.copyWith(
                            color: AppColors.surface.withValues(alpha: 0.7),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      outlook.meanLstC == null
                          ? 'No valid finite Model 1 LST values · data week ${_formatDate(outlook.week)}'
                          : '${outlook.pointCount} valid grid points · data week ${_formatDate(outlook.week)}',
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

class _SurfaceHeatIntensityCard extends StatelessWidget {
  const _SurfaceHeatIntensityCard();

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
          const HeatSpectrumBar(),
        ],
      ),
    );
  }
}

class _LatestObservationCard extends StatelessWidget {
  const _LatestObservationCard({this.apiRepository, this.outlookFuture});

  final UrbanHeatApiRepository? apiRepository;
  final Future<_CityOutlook>? outlookFuture;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(
          title: 'Latest Hindcast Grid',
          action: InkWell(
            onTap: () async {
              if (outlookFuture == null) return;
              try {
                final outlook = await outlookFuture!;
                final points = outlook.heatmap?.predictedPoints
                        .where((item) =>
                            item.pointId > 0 &&
                            UrbanHeatMap.hasValidCoordinate(
                              item.latitude,
                              item.longitude,
                            ) &&
                            item.predictedLstC != null)
                        .toList(growable: false) ??
                    const <ApiHeatmapPoint>[];
                final point = points.isEmpty ? null : points.first;
                if (point == null) return;
                if (!context.mounted) return;
                context.go(
                  '/heatmap/prediction',
                  extra: {'pointId': point.pointId, 'week': outlook.week},
                );
              } catch (_) {
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No selected hindcast point is available.'),
                  ),
                );
              }
            },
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
                  Expanded(
                    child: Row(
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
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                apiRepository == null
                                    ? 'Model output not connected'
                                    : 'Model 1 LST · hindcast',
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Text(
                    'Confidence:\nNot reported',
                    textAlign: TextAlign.end,
                    style: AppTextStyles.tabular(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              if (outlookFuture == null)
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
                  future: outlookFuture,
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
                            'No hindcast grid available.',
                            style: AppTextStyles.caption,
                          ),
                        ),
                      );
                    }
                    final heatmap = snapshot.data!.heatmap;
                    final points = heatmap?.predictedPoints
                        .where((item) =>
                            item.predictedLstC != null &&
                            UrbanHeatMap.hasValidCoordinate(
                              item.latitude,
                              item.longitude,
                            ))
                        .toList(growable: false) ??
                        const <ApiHeatmapPoint>[];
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
                    final point = points.first;
                    final samples = buildHeatSurfaceSamples(
                      points,
                      (item) => item.predictedLstC,
                    );
                    return UrbanHeatMap(
                      height: 140,
                      initialCenter: LatLng(point.latitude, point.longitude),
                      initialZoom: 11,
                      heatSurfaceSamples: samples,
                      showHeatSurface: samples.length >= 2,
                      colorScaleLabel: 'Model 1 predicted LST (°C)',
                      markers: [
                        UrbanHeatMapMarker(
                          point: LatLng(point.latitude, point.longitude),
                          label: '#',
                          title: 'Grid #${point.pointId}',
                          description:
                              'Model 1 predicted LST: ${point.predictedLstC?.toStringAsFixed(2) ?? 'N/A'} °C',
                          value: point.predictedLstC,
                        ),
                      ],
                      emptyMessage: 'No valid hindcast grid is available.',
                    );
                  },
                ),
              const SizedBox(height: AppSpacing.md),
              if (outlookFuture == null)
                Text(
                  'No selected grid.',
                  style: AppTextStyles.caption,
                )
              else
                FutureBuilder<_CityOutlook>(
                  future: outlookFuture,
                  builder: (context, snapshot) {
                    final data = snapshot.data;
                    final points = data?.heatmap?.predictedPoints
                        .where((item) =>
                            item.predictedLstC != null &&
                            UrbanHeatMap.hasValidCoordinate(
                              item.latitude,
                              item.longitude,
                            ))
                        .toList(growable: false) ??
                        const <ApiHeatmapPoint>[];
                    final point = points.isEmpty ? null : points.first;
                    if (point == null) {
                      return Text(
                        'No selected grid.',
                        style: AppTextStyles.caption,
                      );
                    }
                    return Row(
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          size: AppSpacing.md,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Grid #${point.pointId} · ${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}',
                            style: AppTextStyles.body.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 2,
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
          onTap: () => context.go(
            useLiveApi ? '/hotspots' : '/hotspots/area/MC-204',
          ),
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

class _CanopyImpactBanner extends StatelessWidget {
  const _CanopyImpactBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.mitigation.withValues(alpha: 0.1),
        borderRadius: AppSpacing.roundedMd,
        border: Border.all(
          color: AppColors.mitigation.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: AppSpacing.xl,
            height: AppSpacing.xl,
            decoration: BoxDecoration(
              color: AppColors.mitigation.withValues(alpha: 0.2),
              borderRadius: AppSpacing.roundedSm,
            ),
            child: const Icon(
              Icons.park_rounded,
              color: AppColors.mitigation,
              size: AppSpacing.md,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Urban Canopy & High Albedo Impact',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
                Text(
                  'Building albedo & sparse canopy density',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.info_outline_rounded,
            color: AppColors.textSecondary,
            size: AppSpacing.md,
          ),
        ],
      ),
    );
  }
}
