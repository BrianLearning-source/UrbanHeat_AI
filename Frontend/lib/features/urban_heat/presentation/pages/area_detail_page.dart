import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/auth_widgets.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/services/urban_heat_pdf_report_service.dart';

class AreaDetailPage extends StatefulWidget {
  const AreaDetailPage({
    super.key,
    required this.gridId,
    this.observationsRepository,
    this.apiRepository,
    this.selectedWeek,
  });

  final String gridId;
  final HeatmapObservationRepository? observationsRepository;
  final UrbanHeatApiRepository? apiRepository;
  final DateTime? selectedWeek;

  @override
  State<AreaDetailPage> createState() => _AreaDetailPageState();
}

class _AreaDetailPageState extends State<AreaDetailPage> {
  Future<_LiveAreaData>? _liveFuture;
  bool _exportingPdf = false;
  static const _pdfService = UrbanHeatPdfReportService();

  Future<void> _exportPdf(_LiveAreaData data) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final mitigationsResult = await widget.apiRepository!.getMitigations(
        widget.gridId,
      );
      final savedTarget = await _pdfService.exportAndDownload(
        prediction: data.prediction,
        mitigations: mitigationsResult.data ?? const [],
        mitigationLoadFailed: mitigationsResult.failure != null,
        observations: data.observations,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('PDF report exported: $savedTarget')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('PDF export failed: $error')));
    } finally {
      if (mounted) {
        setState(() => _exportingPdf = false);
      }
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.apiRepository != null) {
      _liveFuture = _loadLive();
    }
  }

  Future<_LiveAreaData> _loadLive() async {
    final repository = widget.apiRepository!;
    final pointId = int.tryParse(widget.gridId);
    if (pointId == null) {
      throw StateError('Point ID ${widget.gridId} is not numeric.');
    }
    final weeks = await repository.availableWeeks();
    weeks.sort();
    final week = widget.selectedWeek ?? (weeks.isEmpty ? null : weeks.last);
    if (week == null) {
      throw StateError('No week with data for both models is available.');
    }
    final prediction = await repository.predict(
      pointId: pointId,
      weekStart: week,
    );
    if (!predictionMatchesPointId(prediction, pointId)) {
      throw StateError(
        'Prediction point_id ${prediction.pointId} does not match requested point_id $pointId.',
      );
    }
    List<ApiObservation> observations = const [];
    try {
      observations = await repository.observations(pointId: pointId);
    } catch (_) {
      observations = const [];
    }
    return _LiveAreaData(prediction: prediction, observations: observations);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.apiRepository != null) return _buildLive(context);
    final gridId = widget.gridId;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Padding(
            padding: AppSpacing.screenPaddingH,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.md),
                _buildHeader(context),
                const SizedBox(height: AppSpacing.lg),
                const SectionTitle(title: 'Geographic Context'),
                const SizedBox(height: AppSpacing.xs),
                UrbanHeatMap(
                  observationsRepository: widget.observationsRepository,
                  height: 280,
                  infoMessage: 'Historical satellite observation context only; no prediction is placed on this map.',
                  emptyMessage:
                      'Grid $gridId has no verified coordinate or polygon mapping. The map shows the study-area context only.',
                ),
                const SizedBox(height: AppSpacing.lg),
                _AreaDetailHeroCard(gridId: gridId),
                const SizedBox(height: AppSpacing.lg),
                const _AreaDetailSpectrumSection(),
                const SizedBox(height: AppSpacing.lg),
                const _AreaDetailIndicatorsSection(),
                const SizedBox(height: AppSpacing.lg),
                _AreaDetailModelInfoSection(
                  onTap: () => context.go('/hotspots/area/$gridId/factors'),
                ),
                const SizedBox(height: AppSpacing.lg),
                AuthPrimaryButton(
                  label: 'View Suggested Mitigation Measures',
                  onPressed: () =>
                      context.go('/hotspots/area/$gridId/mitigation'),
                ),
              ],
            ),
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
          child: Padding(
            padding: AppSpacing.screenPaddingH,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: AppSpacing.md),
                _buildLiveHeader(context),
                const SizedBox(height: AppSpacing.lg),
                FutureBuilder<_LiveAreaData>(
                  future: _liveFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      debugPrint(
                        'AreaDetailPage load error: ${snapshot.error}',
                      );
                      return InfoCard(
                        child: Text(
                          'Unable to load area details right now. Please check your connection and try again.',
                          style: AppTextStyles.caption,
                        ),
                      );
                    }
                    final data = snapshot.data!;
                    final prediction = data.prediction;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Geographic Context',
                          style: AppTextStyles.sectionTitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        UrbanHeatMap(
                          markers:
                              prediction.latitude != null &&
                                  prediction.longitude != null
                              ? [
                                  UrbanHeatMapMarker(
                                    point: LatLng(
                                      prediction.latitude!,
                                      prediction.longitude!,
                                    ),
                                    label: '#',
                                    title: 'Point ID #${widget.gridId}',
                                    description:
                                        'Model 1 predicted LST: '
                                        '${prediction.model1.valueC?.toStringAsFixed(2) ?? 'N/A'} °C',
                                    color: AppColors.accent,
                                    value: prediction.model1.valueC,
                                  ),
                                ]
                              : const [],
                          height: 280,
                          showHeatSurface: false,
                          colorScaleLabel: 'Model 1 predicted LST (°C)',
                          infoMessage:
                              'The marker is the real grid '
                              'coordinate returned by the prediction API.',
                          emptyMessage:
                              'The API did not return coordinates '
                              'for point ID ${widget.gridId}.',
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        _LiveAreaHeroCard(
                          gridId: widget.gridId,
                          prediction: prediction,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          'Environmental Indicators',
                          style: AppTextStyles.sectionTitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        InfoCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (final feature
                                  in prediction.model1.features) ...[
                                _IndicatorRow(
                                  icon: Icons.eco_rounded,
                                  title: feature,
                                  subtitle: 'Model 1 input feature',
                                  value:
                                      prediction.model1.featureValues[feature]
                                          ?.toStringAsFixed(4) ??
                                      'Not available',
                                ),
                                const _InsetDivider(),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text(
                          'Historical Observations',
                          style: AppTextStyles.sectionTitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        InfoCard(
                          child: data.observations.isEmpty
                              ? Text(
                                  'No accessible observation rows for this grid. Historical values are not invented.',
                                  style: AppTextStyles.caption,
                                )
                              : Column(
                                  children: [
                                    for (final observation
                                        in data.observations.take(5)) ...[
                                      _liveDetailRow(
                                        _formatApiDate(observation.date),
                                        observation.valueC?.toStringAsFixed(
                                              2,
                                            ) ??
                                            'Not available',
                                      ),
                                      const SizedBox(height: AppSpacing.xs),
                                    ],
                                  ],
                                ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Text('Model info', style: AppTextStyles.sectionTitle),
                        const SizedBox(height: AppSpacing.xs),
                        InfoCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _ModelInfoRow(
                                label: 'Model 1 target',
                                value: prediction.model1.target ?? 'LST (°C)',
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              _ModelInfoRow(
                                label: 'Model 1 version',
                                value:
                                    prediction.model1.modelVersion ??
                                    'Not reported',
                              ),
                              const SizedBox(height: AppSpacing.sm),
                              _ModelInfoRow(
                                label: 'Model 2 anomaly',
                                value:
                                    prediction.model2.valueC?.toStringAsFixed(
                                      2,
                                    ) ??
                                    'Not available',
                              ),
                              const SizedBox(height: AppSpacing.md),
                              Align(
                                alignment: Alignment.centerRight,
                                child: InkWell(
                                  onTap: () => context.go(
                                    '/hotspots/area/${widget.gridId}/factors',
                                    extra: {
                                      'week':
                                          prediction.weekStart ??
                                          widget.selectedWeek,
                                    },
                                  ),
                                  child: Text(
                                    'Tap to view feature values →',
                                    style: AppTextStyles.caption.copyWith(
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        AuthPrimaryButton(
                          label: 'View Suggested Mitigation Measures',
                          onPressed: () => context.go(
                            '/hotspots/area/${widget.gridId}/mitigation',
                            extra: {
                              'week':
                                  prediction.weekStart ?? widget.selectedWeek,
                            },
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        DarkButton(
                          label: _exportingPdf
                              ? 'Generating PDF Report...'
                              : 'Export PDF Report',
                          icon: Icons.picture_as_pdf_outlined,
                          onPressed: _exportingPdf
                              ? null
                              : () => _exportPdf(data),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Material(
            color: AppColors.surface,
            borderRadius: AppSpacing.roundedSm,
            child: InkWell(
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/hotspots');
                }
              },
              borderRadius: AppSpacing.roundedSm,
              child: const SizedBox(
                width: AppSpacing.xl + AppSpacing.xs,
                height: AppSpacing.xl + AppSpacing.xs,
                child: Icon(Icons.arrow_back_rounded, color: AppColors.primary),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Area Detail', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Point ID #${widget.gridId} with model outputs from the backend.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }

  Widget _liveDetailRow(String label, String value) => Row(
    children: [
      SizedBox(
        width: 110,
        child: Text(
          label,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ),
      Expanded(child: Text(value, style: AppTextStyles.body)),
    ],
  );

  String _formatApiDate(DateTime? value) {
    if (value == null) return 'Not available';
    return '${value.day.toString().padLeft(2, '0')}/${value.month.toString().padLeft(2, '0')}/${value.year}';
  }

  Widget _buildHeader(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Material(
            color: AppColors.surface,
            borderRadius: AppSpacing.roundedSm,
            child: InkWell(
              onTap: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/hotspots');
                }
              },
              borderRadius: AppSpacing.roundedSm,
              child: const SizedBox(
                width: AppSpacing.xl + AppSpacing.xs,
                height: AppSpacing.xl + AppSpacing.xs,
                child: Icon(Icons.arrow_back_rounded, color: AppColors.primary),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Area Detail', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Prototype analysis for the selected grid; no linked observation or geometry is available.',
          style: AppTextStyles.body.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

@visibleForTesting
bool predictionMatchesPointId(ApiPrediction prediction, int pointId) =>
    prediction.pointId == pointId;

class _LiveAreaData {
  const _LiveAreaData({required this.prediction, required this.observations});

  final ApiPrediction prediction;
  final List<ApiObservation> observations;
}

class _LiveAreaHeroCard extends StatelessWidget {
  const _LiveAreaHeroCard({required this.gridId, required this.prediction});

  final String gridId;
  final ApiPrediction prediction;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      backgroundColor: AppColors.primary,
      borderColor: AppColors.primaryLight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: AppColors.accent,
                size: AppSpacing.md,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Point ID #$gridId',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.surface,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            prediction.model1.isAvailable
                ? '${prediction.model1.valueC!.toStringAsFixed(2)}°C'
                : 'Not available',
            style: AppTextStyles.display.copyWith(color: AppColors.surface),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Model 1 predicted LST · ${prediction.model1.unit ?? '°C'}',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.surface.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                child: _HeroMetric(
                  icon: Icons.calendar_today_rounded,
                  caption: 'Target week',
                  value: prediction.weekStart == null
                      ? 'N/A'
                      : '${prediction.weekStart!.day.toString().padLeft(2, '0')}/${prediction.weekStart!.month.toString().padLeft(2, '0')}/${prediction.weekStart!.year}',
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: _HeroMetric(
                  icon: Icons.trending_up_rounded,
                  caption: 'Model 2 anomaly',
                  value: prediction.model2.isAvailable
                      ? '${prediction.model2.valueC!.toStringAsFixed(2)}°C'
                      : 'N/A',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AreaDetailHeroCard extends StatelessWidget {
  const _AreaDetailHeroCard({required this.gridId});

  final String gridId;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      backgroundColor: AppColors.primary,
      borderColor: AppColors.primaryLight,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: AppColors.accent,
                size: AppSpacing.md,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Grid #$gridId',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.surface,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Unavailable',
            style: AppTextStyles.display.copyWith(color: AppColors.surface),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Live Model 1 output unavailable',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.surface.withValues(alpha: 0.72),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              const Expanded(
                child: _HeroMetric(
                  icon: Icons.satellite_alt_rounded,
                  caption: 'Satellite pass',
                  value: 'Sentinel-2',
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              const Expanded(
                child: _HeroMetric(
                  icon: Icons.trending_up_rounded,
                  caption: 'vs baseline',
                  value: '+3.8°C',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({
    required this.icon,
    required this.caption,
    required this.value,
  });

  final IconData icon;
  final String caption;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: AppSpacing.cardPaddingAll,
      decoration: BoxDecoration(
        color: AppColors.surface.withValues(alpha: 0.08),
        borderRadius: AppSpacing.roundedSm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.surface, size: AppSpacing.md),
          const SizedBox(height: AppSpacing.xs),
          Text(
            caption,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.surface.withValues(alpha: 0.72),
            ),
            maxLines: 1,
          ),
          Text(
            value,
            style: AppTextStyles.body.copyWith(
              color: AppColors.surface,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
          ),
        ],
      ),
    );
  }
}

class _AreaDetailSpectrumSection extends StatelessWidget {
  const _AreaDetailSpectrumSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Heat Intensity Spectrum'),
        const SizedBox(height: AppSpacing.xs),
        const InfoCard(child: _SpectrumContent()),
      ],
    );
  }
}

class _SpectrumContent extends StatelessWidget {
  const _SpectrumContent();

  static const double _markerPosition = 0.77;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: const Alignment(-1 + _markerPosition * 2, 0),
          child: Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.sm,
              vertical: AppSpacing.xs,
            ),
            decoration: const BoxDecoration(
              color: AppColors.primary,
              borderRadius: AppSpacing.roundedFull,
            ),
            child: Text(
              'Predicted LST: not available',
              style: AppTextStyles.caption.copyWith(color: AppColors.surface),
              maxLines: 1,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          height: AppSpacing.xs,
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.heatLow,
                AppColors.heatMedium,
                AppColors.accent,
                AppColors.heatHigh,
              ],
            ),
            borderRadius: AppSpacing.roundedFull,
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        const Row(
          children: [
            Expanded(
              child: _SpectrumLegend(label: 'Lower', range: '<28°C'),
            ),
            Expanded(
              child: _SpectrumLegend(label: 'Moderate', range: '28-32°C'),
            ),
            Expanded(
              child: _SpectrumLegend(label: 'Higher', range: '>36°C'),
            ),
          ],
        ),
      ],
    );
  }
}

class _SpectrumLegend extends StatelessWidget {
  const _SpectrumLegend({required this.label, required this.range});

  final String label;
  final String range;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          maxLines: 1,
        ),
        Text(
          range,
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          maxLines: 1,
        ),
      ],
    );
  }
}

class _AreaDetailIndicatorsSection extends StatelessWidget {
  const _AreaDetailIndicatorsSection();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Environmental Indicators'),
        const SizedBox(height: AppSpacing.xs),
        const InfoCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _IndicatorRow(
                icon: Icons.eco_rounded,
                title: 'NDVI',
                subtitle: 'Vegetation index',
                value: '0.19',
              ),
              _InsetDivider(),
              _IndicatorRow(
                icon: Icons.apartment_rounded,
                title: 'NDBI',
                subtitle: 'Built-up index',
                value: '0.74',
              ),
              _InsetDivider(),
              _IndicatorRow(
                icon: Icons.layers_rounded,
                title: 'Land cover',
                subtitle: 'High density area',
                value: 'Urban',
              ),
              _InsetDivider(),
              _IndicatorRow(
                icon: Icons.alt_route_rounded,
                title: 'Impervious',
                subtitle: 'Road surface',
                value: '72%',
                valueColor: AppColors.accent,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _IndicatorRow extends StatelessWidget {
  const _IndicatorRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    this.valueColor = AppColors.primary,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: AppSpacing.xl + AppSpacing.xs,
            height: AppSpacing.xl + AppSpacing.xs,
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: AppSpacing.roundedSm,
            ),
            child: Icon(icon, color: AppColors.primary, size: AppSpacing.md),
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
                  maxLines: 1,
                ),
                Text(
                  subtitle,
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          SizedBox(
            width: AppSpacing.xl * 2,
            child: Text(
              value,
              style: AppTextStyles.body.copyWith(
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
              textAlign: TextAlign.end,
              maxLines: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _InsetDivider extends StatelessWidget {
  const _InsetDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md + AppSpacing.xl + AppSpacing.xs + AppSpacing.sm,
        right: AppSpacing.md,
      ),
      child: Divider(height: 1, thickness: 1, color: AppColors.border),
    );
  }
}

class _AreaDetailModelInfoSection extends StatelessWidget {
  const _AreaDetailModelInfoSection({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Model info'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          child: Column(
            children: [
              const _ModelInfoRow(label: 'Target', value: 'LST'),
              const SizedBox(height: AppSpacing.sm),
              const _ModelInfoRow(
                label: 'Approach',
                value: 'Supervised regression',
              ),
              const SizedBox(height: AppSpacing.sm),
              const _ModelInfoRow(label: 'Data', value: 'Sentinel-2 / Landsat'),
              const SizedBox(height: AppSpacing.md),
              Align(
                alignment: Alignment.centerRight,
                child: InkWell(
                  onTap: onTap,
                  child: Text(
                    'View model input features →',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.accent,
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ModelInfoRow extends StatelessWidget {
  const _ModelInfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
            maxLines: 1,
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          flex: 2,
          child: Text(
            value,
            style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            textAlign: TextAlign.end,
            maxLines: 1,
          ),
        ),
      ],
    );
  }
}
