import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/pill_badge.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../data/models/urban_heat_api_models.dart';

class PredictionResultPage extends StatefulWidget {
  const PredictionResultPage({
    super.key,
    this.observationsRepository,
    this.apiRepository,
    this.predictionArgs,
    this.profileRepository,
  });

  final HeatmapObservationRepository? observationsRepository;
  final UrbanHeatApiRepository? apiRepository;
  final Map<String, dynamic>? predictionArgs;
  final ProfileRepository? profileRepository;

  @override
  State<PredictionResultPage> createState() => _PredictionResultPageState();
}

class _PredictionResultPageState extends State<PredictionResultPage> {
  Future<ApiPrediction>? _apiFuture;
  late final Stream<UserProfile?> _profileStream;

  @override
  void initState() {
    super.initState();
    _profileStream =
        widget.profileRepository?.watchProfile() ??
        Stream<UserProfile?>.value(null);

    if (widget.apiRepository != null) {
      _apiFuture = _loadPrediction();
    }
  }

  Future<ApiPrediction> _loadPrediction() async {
    final repository = widget.apiRepository!;
    final args = widget.predictionArgs ?? const {};
    var week = args['week'] as DateTime?;
    var pointId = args['pointId'] as int?;
    if (pointId == null) {
      final raw = args['pointId']?.toString();
      pointId = raw == null ? null : int.tryParse(raw);
    }
    var weeks = await repository.availableWeeks();
    weeks.sort();
    week ??= weeks.isEmpty ? null : weeks.last;
    if (week == null) {
      throw StateError('No week with data for both models is available.');
    }
    if (pointId == null) {
      final heatmap = await repository.heatmap(week: week);
      if (heatmap.predictedPoints.isEmpty) {
        throw StateError('No grid point has a model output for $week.');
      }
      pointId = heatmap.predictedPoints.first.pointId;
    }
    return repository.predict(pointId: pointId, weekStart: week);
  }

  @override
  Widget build(BuildContext context) {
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
                    const _PredictionGaugeCard(),
                    const SizedBox(height: AppSpacing.lg),
                    const _SpatioTemporalContextSection(),
                    const SizedBox(height: AppSpacing.lg),
                    const SectionTitle(title: 'Prediction Area'),
                    const SizedBox(height: AppSpacing.xs),
                    UrbanHeatMap(
                      observationsRepository: widget.observationsRepository,
                      height: 280,
                      infoMessage: 'Historical observation context only. This simulated prediction has no verified location or grid geometry and is not mapped.',
                      emptyMessage: 'Historical observation coordinates are unavailable; the base map remains as geographic context. No prediction coordinates are inferred.',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    const _ModelDiagnosticsSection(),
                    const SizedBox(height: AppSpacing.lg),
                    DarkButton(
                      label: 'View Detailed Analysis →',
                      onPressed: () => context.go('/hotspots/area/12/factors'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SoftButton(
                      label: 'Run Another Prediction',
                      icon: Icons.refresh_rounded,
                      onPressed: () => context.go('/heatmap'),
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
                    _buildLiveHeader(context),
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
                            child: Text(
                              'Live prediction unavailable: '
                              '${snapshot.error ?? 'unknown error'}',
                              style: AppTextStyles.caption,
                            ),
                          );
                        }
                        final prediction = snapshot.data!;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _LivePredictionGaugeCard(prediction: prediction),
                            const SizedBox(height: AppSpacing.lg),
                            _LivePredictionContext(prediction: prediction),
                            const SizedBox(height: AppSpacing.lg),
                            Text(
                              'Prediction Area',
                              style: AppTextStyles.sectionTitle,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            UrbanHeatMap(
                              initialCenter:
                                  prediction.latitude != null &&
                                      prediction.longitude != null
                                  ? LatLng(
                                      prediction.latitude!,
                                      prediction.longitude!,
                                    )
                                  : null,
                              initialZoom: 14.5,
                              minZoom: 11.5,
                              markers: [
                                if (prediction.latitude != null &&
                                    prediction.longitude != null)
                                  UrbanHeatMapMarker(
                                    point: LatLng(
                                      prediction.latitude!,
                                      prediction.longitude!,
                                    ),
                                    label: '',
                                    pointId: prediction.pointId,
                                    model1LstC: prediction.model1.valueC,
                                    model2AnomalyC: prediction.model2.valueC,
                                    title: 'Grid #${prediction.pointId}',
                                    description:
                                        'Model 1 predicted LST: '
                                        '${prediction.model1.valueC?.toStringAsFixed(2) ?? 'N/A'} °C',
                                    color: AppColors.accent,
                                    value: prediction.model1.valueC,
                                  ),
                              ],
                              height: 280,
                              showHeatSurface: false,
                              colorScaleLabel: 'Model 1 predicted LST (°C)',
                              selectedLocationInfo: Container(
                                padding: AppSpacing.cardPaddingAll,
                                decoration: BoxDecoration(
                                  color: AppColors.background,
                                  borderRadius: AppSpacing.roundedSm,
                                  border: Border.all(color: AppColors.border),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Grid #${prediction.pointId} · Prediction Summary',
                                      style: AppTextStyles.body.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: AppSpacing.xs),
                                    Text(
                                      'Model 1 (Absolute LST): '
                                      '${prediction.model1.valueC != null ? '${prediction.model1.valueC!.toStringAsFixed(2)} °C' : 'Unavailable (${prediction.model1.status})'}',
                                      style: AppTextStyles.caption,
                                    ),
                                    Text(
                                      'Model 2 (Spatial Anomaly): '
                                      '${prediction.model2.valueC != null ? '${prediction.model2.valueC! >= 0 ? '+' : ''}${prediction.model2.valueC!.toStringAsFixed(2)} °C' : 'Unavailable (${prediction.model2.status})'}',
                                      style: AppTextStyles.caption,
                                    ),
                                  ],
                                ),
                              ),
                              infoMessage:
                                  'The marker is the real grid '
                                  'coordinate used for inference.',
                              emptyMessage:
                                  'No coordinate was returned for '
                                  'grid ${prediction.pointId}.',
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            if (prediction.model1.shapFactors.isNotEmpty) ...[
                              _LiveShapFactorsCard(prediction: prediction),
                              const SizedBox(height: AppSpacing.lg),
                            ],
                            _LiveModelDiagnostics(prediction: prediction),
                            const SizedBox(height: AppSpacing.lg),
                            DarkButton(
                              label: 'View Detailed Analysis →',
                              onPressed: () => context.go(
                                '/hotspots/area/${prediction.pointId}/factors',
                                extra: {'week': prediction.weekStart},
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SoftButton(
                              label: 'Run Another Prediction',
                              icon: Icons.refresh_rounded,
                              onPressed: () => context.go('/heatmap'),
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

  Widget _buildLiveHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            InkWell(
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/heatmap');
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
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: AppSpacing.md,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      'Back',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            PillBadge(
              label: _isForecastWeek(_argWeek())
                  ? 'Model output · forecast'
                  : 'Model output · hindcast',
              showDot: true,
              color: AppColors.accent,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Prediction Result', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Grid #${widget.predictionArgs?['pointId'] ?? 'selected'} · '
          'target week ${_formatApiDate(_argWeek())}',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  DateTime? _argWeek() => widget.predictionArgs?['week'] as DateTime?;

  bool _isForecastWeek(DateTime? week) =>
      week != null && week.isAfter(DateTime.now());

  String _formatApiDate(DateTime? value) {
    if (value == null) return 'to be loaded';
    return '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            InkWell(
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/home');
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
                    const Icon(
                      Icons.arrow_back_rounded,
                      size: AppSpacing.md,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Text(
                      'Back',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const PillBadge(
              label: 'Sample prediction · simulated output',
              showDot: true,
              color: AppColors.accent,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Prediction Result', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Lowokwaru Urban Heat Island Micro-climate Simulation',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _LivePredictionGaugeCard extends StatelessWidget {
  const _LivePredictionGaugeCard({required this.prediction});

  final ApiPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final lst = prediction.model1.valueC;
    final anomaly = prediction.model2.valueC;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  'MODEL 1 PREDICTED LST',
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              PillBadge(
                label: anomaly == null
                    ? 'MODEL 2 UNAVAILABLE'
                    : anomaly >= 0
                    ? 'ABOVE-MEAN ANOMALY'
                    : 'BELOW-MEAN ANOMALY',
                showDot: true,
                color: anomaly != null && anomaly >= 0
                    ? AppColors.heatHigh
                    : AppColors.mitigation,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.lg),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              child: InfoCard(
                backgroundColor: AppColors.surface,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.md,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        lst == null ? 'N/A' : '${lst.toStringAsFixed(2)} °C',
                        style: AppTextStyles.tabular(
                          fontSize: 36,
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      prediction.model1.target ?? 'Model 1 absolute weekly LST',
                      textAlign: TextAlign.center,
                      style: AppTextStyles.caption.copyWith(
                        fontWeight: FontWeight.w600,
                        color: AppColors.accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Wrap(
            alignment: WrapAlignment.spaceAround,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              _GaugeMetricItem(
                label: 'Model 2 anomaly',
                value: anomaly == null
                    ? 'N/A'
                    : '${anomaly.toStringAsFixed(2)}°C',
              ),
              _GaugeMetricItem(
                label: 'Grid point',
                value: '#${prediction.pointId}',
              ),
              _GaugeMetricItem(
                label: 'Persisted',
                value: prediction.predictionPersisted ? 'Yes' : 'No',
              ),
            ],
          ),
          if (prediction.warnings.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.md),
            Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.accent.withValues(alpha: 0.08),
                borderRadius: AppSpacing.roundedSm,
                border: Border.all(
                  color: AppColors.accent.withValues(alpha: 0.25),
                ),
              ),
              child: Text(
                prediction.warnings.join(' '),
                style: AppTextStyles.caption.copyWith(color: AppColors.primary),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _LivePredictionContext extends StatelessWidget {
  const _LivePredictionContext({required this.prediction});

  final ApiPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final week = prediction.weekStart;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Spatio-Temporal Context'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            children: [
              _ContextRow(
                icon: Icons.location_city_rounded,
                label: 'Grid point',
                title: 'Grid #${prediction.pointId} · Kota Malang',
                subtitle:
                    prediction.latitude == null || prediction.longitude == null
                    ? 'No coordinate returned'
                    : '${prediction.latitude!.toStringAsFixed(5)}, '
                          '${prediction.longitude!.toStringAsFixed(5)}',
              ),
              const Divider(color: AppColors.border, height: AppSpacing.lg),
              _ContextRow(
                icon: Icons.calendar_today_rounded,
                label: 'Target week (Monday)',
                title: week == null
                    ? 'Not available'
                    : '${week.day.toString().padLeft(2, '0')}/${week.month.toString().padLeft(2, '0')}/${week.year}',
                subtitle: week != null && week.isAfter(DateTime.now())
                    ? 'Forecast from archived weekly features.'
                    : 'Hindcast reconstruction from archived weekly features.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _LiveShapFactorsCard extends StatelessWidget {
  const _LiveShapFactorsCard({required this.prediction});

  final ApiPrediction prediction;

  @override
  Widget build(BuildContext context) {
    final factors = prediction.model1.shapFactors;
    final base = prediction.model1.shapBaseValueC;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'SHAP Contributions (Model 1)'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (base != null) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Base value (offset-adjusted)',
                        style: AppTextStyles.body,
                      ),
                    ),
                    Text(
                      '${base.toStringAsFixed(2)} °C',
                      style: AppTextStyles.tabular(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
              ],
              for (final factor in factors) ...[
                Row(
                  children: [
                    Expanded(
                      child: Text(factor.title, style: AppTextStyles.body),
                    ),
                    Text(
                      '${factor.contributionCelsius >= 0 ? '+' : ''}'
                      '${factor.contributionCelsius.toStringAsFixed(2)} °C',
                      style: AppTextStyles.tabular(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${factor.impactLabel.isNotEmpty ? factor.impactLabel : '${factor.percentage}% impact'} · ${factor.feature}',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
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
}

class _LiveModelDiagnostics extends StatelessWidget {
  const _LiveModelDiagnostics({required this.prediction});

  final ApiPrediction prediction;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Model Information'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: _DiagnosticMetricBox(
                      label: 'Model 1 (LST)',
                      value: prediction.model1.isAvailable
                          ? 'Available'
                          : 'Unavailable',
                      status: prediction.model1.isAvailable
                          ? 'Loaded'
                          : 'Not loaded',
                      statusColor: prediction.model1.isAvailable
                          ? AppColors.mitigation
                          : AppColors.heatHigh,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _DiagnosticMetricBox(
                      label: 'Model 2 (Anomaly)',
                      value: prediction.model2.isAvailable
                          ? 'Available'
                          : 'Unavailable',
                      status: prediction.model2.isAvailable
                          ? 'Loaded'
                          : 'Not loaded',
                      statusColor: prediction.model2.isAvailable
                          ? AppColors.accent
                          : AppColors.heatHigh,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PredictionGaugeCard extends StatelessWidget {
  const _PredictionGaugeCard();

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Prediction unavailable',
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Connect this page to the live API to show a specific grid, week, and verified model output.',
            style: AppTextStyles.caption,
          ),
        ],
      ),
    );
  }
}

class _GaugeMetricItem extends StatelessWidget {
  final String label;
  final String value;

  const _GaugeMetricItem({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          value,
          style: AppTextStyles.tabular(
            fontSize: 14,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class _SpatioTemporalContextSection extends StatelessWidget {
  const _SpatioTemporalContextSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Spatio-Temporal Context'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            children: [
              _ContextRow(
                icon: Icons.location_city_rounded,
                label: 'Location',
                title: 'Grid not selected',
                subtitle: 'No verified grid ID or coordinate is available.',
              ),
              const Divider(color: AppColors.border, height: AppSpacing.lg),
              _ContextRow(
                icon: Icons.calendar_today_rounded,
                label: 'Target week',
                title: 'Not selected',
                subtitle: 'No archived Monday week was supplied.',
              ),
              const Divider(color: AppColors.border, height: AppSpacing.lg),
              _ContextRow(
                icon: Icons.access_time_rounded,
                label: 'Output status',
                title: 'Unavailable',
                subtitle: 'No live model result is loaded.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ContextRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String title;
  final String subtitle;

  const _ContextRow({
    required this.icon,
    required this.label,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: AppSpacing.xl,
          height: AppSpacing.xl,
          decoration: BoxDecoration(
            color: AppColors.accent.withValues(alpha: 0.1),
            borderRadius: AppSpacing.roundedSm,
          ),
          child: Icon(icon, color: AppColors.accent, size: AppSpacing.md),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                title,
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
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
      ],
    );
  }
}

class _ModelDiagnosticsSection extends StatelessWidget {
  const _ModelDiagnosticsSection();

  @override
  Widget build(BuildContext context) {
    const statusColor = AppColors.heatMedium;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionTitle(title: 'Model Diagnostics'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: AppSpacing.cardPaddingAll,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Model Architecture',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Model metadata unavailable',
                style: AppTextStyles.bodyLarge.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: AppSpacing.md,
                    color: statusColor,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'No verified model status or confidence was returned.',
                      style: AppTextStyles.caption.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Row(
                children: [
                  Expanded(
                    child: _DiagnosticMetricBox(
                      label: 'Model 1',
                      value: 'Unavailable',
                      status: 'Not reported',
                      statusColor: AppColors.mitigation,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _DiagnosticMetricBox(
                      label: 'Model 2',
                      value: 'Unavailable',
                      status: 'Not reported',
                      statusColor: AppColors.heatLow,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: _DiagnosticMetricBox(
                      label: 'Persistence',
                      value: 'Unknown',
                      status: 'No API status',
                      statusColor: AppColors.mitigation,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DiagnosticMetricBox extends StatelessWidget {
  final String label;
  final String value;
  final String status;
  final Color statusColor;

  const _DiagnosticMetricBox({
    required this.label,
    required this.value,
    required this.status,
    required this.statusColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: AppSpacing.roundedSm,
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            value,
            style: AppTextStyles.tabular(
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            status,
            style: AppTextStyles.caption.copyWith(
              color: statusColor,
              fontWeight: FontWeight.w600,
              fontSize: 10,
            ),
          ),
        ],
      ),
    );
  }
}
