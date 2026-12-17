import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../domain/repositories/urban_heat_repository.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../data/models/urban_heat_api_models.dart';

class ContributingFactorsPage extends StatefulWidget {
  final String gridId;
  final UrbanHeatRepository repository;
  final HeatmapObservationRepository? observationsRepository;
  final UrbanHeatApiRepository? apiRepository;
  final DateTime? selectedWeek;
  final ProfileRepository? profileRepository;

  const ContributingFactorsPage({
    super.key,
    required this.gridId,
    required this.repository,
    this.observationsRepository,
    this.apiRepository,
    this.selectedWeek,
    this.profileRepository,
  });

  @override
  State<ContributingFactorsPage> createState() =>
      _ContributingFactorsPageState();
}

class _ContributingFactorsPageState extends State<ContributingFactorsPage> {
  Future<ApiPrediction>? _apiFuture;
  late final Stream<UserProfile?> _profileStream;

  @override
  void initState() {
    super.initState();
    _profileStream =
        widget.profileRepository?.watchProfile() ??
        Stream<UserProfile?>.value(null);

    if (widget.apiRepository != null) {
      _apiFuture = _loadApiPrediction();
    }
  }

  Future<ApiPrediction> _loadApiPrediction() async {
    final repository = widget.apiRepository!;
    final pointId = int.tryParse(widget.gridId);
    if (pointId == null || pointId <= 0) {
      throw StateError('Point ID ${widget.gridId} is not numeric.');
    }
    final weeks = await repository.availableWeeks();
    var week = widget.selectedWeek;
    if (week == null) {
      if (weeks.isEmpty) {
        throw StateError('No week with data for both models is available.');
      }
      weeks.sort();
      week = weeks.last;
    }
    if (week.weekday != DateTime.monday) {
      throw StateError('Selected week must be a Monday.');
    }
    final selectedWeek = week;
    if (weeks.isNotEmpty &&
        !weeks.any(
          (item) =>
              item.year == selectedWeek.year &&
              item.month == selectedWeek.month &&
              item.day == selectedWeek.day,
        )) {
      throw StateError(
        'Selected Monday $selectedWeek is not in the available shared weeks.',
      );
    }
    final prediction = await repository.predict(
      pointId: pointId,
      weekStart: week,
    );
    if (prediction.pointId != pointId) {
      throw StateError(
        'Backend returned point ${prediction.pointId}, expected $pointId.',
      );
    }
    return prediction;
  }

  void _retryApi() {
    setState(() {
      _apiFuture = _loadApiPrediction();
    });
  }

  @override
  Widget build(BuildContext context) {
    final gridId = widget.gridId;
    if (widget.apiRepository != null) return _buildLive(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StreamBuilder<UserProfile?>(
                stream: _profileStream,
                builder: (context, snapshot) {
                  return AppTopBar(
                    avatarUrl: snapshot.data?.avatarUrl,
                    onProfileTap: () => context.go('/profile'),
                  );
                },
              ),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xs),
                    _buildHeader(context),
                    const SizedBox(height: AppSpacing.md),
                    _LegacyTargetSummaryCard(gridId: gridId),
                    const SizedBox(height: AppSpacing.lg),
                    const SectionTitle(title: 'Spatial Context'),
                    const SizedBox(height: AppSpacing.xs),
                    UrbanHeatMap(
                      observationsRepository: widget.observationsRepository,
                      height: 280,
                      infoMessage: 'Historical observations shown for geographic context only; no SHAP values are spatially mapped.',
                      emptyMessage:
                          'Grid $gridId has no verified geographic mapping. The base map remains visible; no spatial SHAP distribution is available.',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    const _FeatureImportanceUnavailableCard(),
                    const SizedBox(height: AppSpacing.lg),
                    GradientButton(
                      label: 'Explore Mitigation Insights →',
                      onPressed: () =>
                          context.go('/hotspots/area/$gridId/mitigation'),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Educational content only. No verified feature-importance or SHAP analysis is available for point ID $gridId.',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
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

  Widget _buildLive(BuildContext context) {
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
                    _buildHeader(context),
                    const SizedBox(height: AppSpacing.md),
                    FutureBuilder<ApiPrediction>(
                      future: _apiFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError || !snapshot.hasData) {
                          return InfoCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Live feature values unavailable.',
                                  style: AppTextStyles.body.copyWith(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                Text(
                                  '${snapshot.error ?? 'Unknown error'}',
                                  style: AppTextStyles.caption,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                SoftButton(
                                  label: 'Retry',
                                  icon: Icons.refresh_rounded,
                                  onPressed: _retryApi,
                                ),
                              ],
                            ),
                          );
                        }
                        final prediction = snapshot.data!;
                        final features = prediction.model1.features;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _LiveFactorSummaryCard(
                              gridId: widget.gridId,
                              prediction: prediction,
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            _buildShapSection(prediction),
                            const SizedBox(height: AppSpacing.lg),
                            Text(
                              'Spatial Context',
                              style: AppTextStyles.sectionTitle,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            UrbanHeatMap(
                              markers: [
                                if (prediction.latitude != null &&
                                    prediction.longitude != null)
                                  UrbanHeatMapMarker(
                                    point: LatLng(
                                      prediction.latitude!,
                                      prediction.longitude!,
                                    ),
                                    label: '#',
                                    title: 'Point ID #${widget.gridId}',
                                    description: 'Inference grid point',
                                    color: AppColors.accent,
                                    value: prediction.model1.valueC,
                                  ),
                              ],
                              height: 280,
                              showHeatSurface: false,
                              infoMessage:
                                  'The marker is the real grid used '
                                  'for inference; no SHAP spatial map is available.',
                              emptyMessage:
                                  'No coordinate was returned for '
                                  'point ID ${widget.gridId}.',
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            Text(
                              'Model Input Values',
                              style: AppTextStyles.sectionTitle,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            InfoCard(
                              padding: AppSpacing.cardPaddingAll,
                              child: _visibleModelInputs(features).isEmpty
                                  ? Text(
                                      prediction.model1.isAvailable
                                          ? 'No model input features were returned for this prediction.'
                                          : 'Model 1 input features are unavailable for this point/week: ${prediction.model1.status}.',
                                      style: AppTextStyles.caption,
                                    )
                                  : Column(
                                      children: [
                                        for (final feature
                                            in _visibleModelInputs(
                                              features,
                                            )) ...[
                                          _liveFeatureRow(
                                            feature,
                                            prediction
                                                .model1
                                                .featureValues[feature],
                                          ),
                                          const SizedBox(height: AppSpacing.xs),
                                        ],
                                      ],
                                    ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            Text(
                              'These are the exact transformed input values sent to '
                              'Model 1. They are model inputs, not causal explanations.',
                              style: AppTextStyles.caption.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            GradientButton(
                              label: 'Explore Mitigation Insights →',
                              onPressed: () => context.go(
                                '/hotspots/area/${widget.gridId}/mitigation',
                                extra: {
                                  'week':
                                      prediction.weekStart ??
                                      widget.selectedWeek,
                                },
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
          ),
        ),
      ),
    );
  }

  static const List<String> _displayedInputKeys = [
    'latitude',
    'longitude',
    'ndvi',
    'ndbi',
  ];

  List<String> _visibleModelInputs(List<String> features) => [
    for (final key in _displayedInputKeys)
      if (features.contains(key)) key,
  ];

  Widget _liveFeatureRow(String feature, double? value) => Row(
    children: [
      Expanded(child: Text(feature, style: AppTextStyles.body)),
      Text(
        value?.toStringAsFixed(6) ?? 'Not available',
        style: AppTextStyles.tabular(fontWeight: FontWeight.w600),
      ),
    ],
  );

  Widget _buildShapSection(ApiPrediction prediction) {
    final factors = prediction.model1.shapFactors;
    if (factors.isEmpty) {
      final notes = prediction.model1.shapNotes;
      return _FeatureImportanceUnavailableCard(
        detail: notes.isEmpty ? null : notes.join(' '),
      );
    }
    final base = prediction.model1.shapBaseValueC;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('SHAP Contributions (Model 1)', style: AppTextStyles.sectionTitle),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            children: [
              if (base != null) ...[
                _baseValueRow(base),
                const SizedBox(height: AppSpacing.xs),
              ],
              for (final factor in factors) ...[
                _shapFactorRow(factor),
                const SizedBox(height: AppSpacing.xs),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'SHAP values explain how each Model 1 input shifts the prediction. '
          'They are attributions, not causal effects.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _baseValueRow(double value) => Row(
    children: [
      Expanded(
        child: Text('Base value (offset-adjusted)', style: AppTextStyles.body),
      ),
      Text(
        '${value.toStringAsFixed(2)} °C',
        style: AppTextStyles.tabular(fontWeight: FontWeight.w600),
      ),
    ],
  );

  Widget _shapFactorRow(ApiShapFactor factor) {
    final sign = factor.contributionCelsius >= 0 ? '+' : '';
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(factor.title, style: AppTextStyles.body),
              Text(
                factor.feature,
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '$sign${factor.contributionCelsius.toStringAsFixed(2)} °C',
              style: AppTextStyles.tabular(fontWeight: FontWeight.w600),
            ),
            Text(
              factor.impactLabel.isNotEmpty
                  ? factor.impactLabel
                  : '${factor.percentage}% impact',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            InkWell(
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/hotspots');
                }
              },
              borderRadius: AppSpacing.roundedSm,
              child: const Padding(
                padding: EdgeInsets.all(AppSpacing.xs),
                child: Icon(
                  Icons.arrow_back_rounded,
                  color: AppColors.primary,
                  size: AppSpacing.lg,
                ),
              ),
            ),
            const Icon(
              Icons.info_outline_rounded,
              color: AppColors.textSecondary,
              size: AppSpacing.lg,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Contributing Factors', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Environmental characteristics associated with the model prediction.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _FeatureImportanceUnavailableCard extends StatelessWidget {
  const _FeatureImportanceUnavailableCard({this.detail});

  final String? detail;

  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Feature importance unavailable',
          style: AppTextStyles.sectionTitle,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          detail ??
              'The backend response contains input feature names and values only. '
                  'It does not return verified feature importance, SHAP values, or causal explanations.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        if (detail == null) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Educational content: general heat-risk explanations below are not an explanation of this prediction.',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ],
    ),
  );
}

class _LiveFactorSummaryCard extends StatelessWidget {
  const _LiveFactorSummaryCard({
    required this.gridId,
    required this.prediction,
  });

  final String gridId;
  final ApiPrediction prediction;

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
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: AppSpacing.xl,
                  height: AppSpacing.xl,
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.15),
                    borderRadius: AppSpacing.roundedSm,
                  ),
                  child: const Icon(
                    Icons.grid_view_rounded,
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
                        'Spatial Target Grid',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.surface.withValues(alpha: 0.7),
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        'Point ID #$gridId',
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.surface,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Model 1 LST',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.surface.withValues(alpha: 0.7),
                  fontSize: 10,
                ),
              ),
              Text(
                prediction.model1.isAvailable
                    ? '${prediction.model1.valueC!.toStringAsFixed(2)}°C'
                    : 'Not available',
                style: AppTextStyles.tabular(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.surface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegacyTargetSummaryCard extends StatelessWidget {
  final String gridId;

  const _LegacyTargetSummaryCard({required this.gridId});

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
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Container(
                  width: AppSpacing.xl,
                  height: AppSpacing.xl,
                  decoration: BoxDecoration(
                    color: AppColors.accent.withValues(alpha: 0.15),
                    borderRadius: AppSpacing.roundedSm,
                  ),
                  child: const Icon(
                    Icons.grid_view_rounded,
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
                        'Spatial Target Grid',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.surface.withValues(alpha: 0.7),
                          fontSize: 10,
                        ),
                      ),
                      Text(
                        'Point ID #$gridId • educational context',
                        style: AppTextStyles.body.copyWith(
                          color: AppColors.surface,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Predicted LST',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.surface.withValues(alpha: 0.7),
                  fontSize: 10,
                ),
              ),
              Text(
                'Not available',
                style: AppTextStyles.tabular(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: AppColors.surface,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
