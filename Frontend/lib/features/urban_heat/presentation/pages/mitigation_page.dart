import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../domain/entities/mitigation.dart';
import '../../domain/repositories/urban_heat_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/services/urban_heat_pdf_report_service.dart';
import '../../../profile/domain/repositories/profile_repository.dart';

class MitigationPage extends StatefulWidget {
  final String gridId;
  final UrbanHeatRepository repository;
  final HeatmapObservationRepository? observationsRepository;
  final UrbanHeatApiRepository? apiRepository;
  final DateTime? selectedWeek;
  final ProfileRepository? profileRepository;

  const MitigationPage({
    super.key,
    required this.gridId,
    required this.repository,
    this.observationsRepository,
    this.apiRepository,
    this.selectedWeek,
    this.profileRepository,
  });

  @override
  State<MitigationPage> createState() => _MitigationPageState();
}

class _MitigationPageState extends State<MitigationPage> {
  late final Stream<UserProfile?> _profileStream;
  List<Mitigation> _mitigations = const [];
  bool _loading = true;
  bool _failed = false;
  bool _exportingPdf = false;
  static const _pdfService = UrbanHeatPdfReportService();

  Future<void> _exportPdf(ApiPrediction prediction) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      var mitigations = _mitigations;
      final pending = _mitigationsFuture;
      if (mitigations.isEmpty && pending != null) {
        try {
          mitigations = await pending;
        } catch (_) {
          mitigations = const [];
        }
      }
      final savedTarget = await _pdfService.exportAndDownload(
        prediction: prediction,
        mitigations: mitigations,
        mitigationLoadFailed: _failed,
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

  Future<_LiveMitigationData>? _liveFuture;
  Future<List<Mitigation>>? _mitigationsFuture;

  @override
  void initState() {
    super.initState();

    _profileStream =
        widget.profileRepository?.watchProfile() ??
        Stream<UserProfile?>.value(null);

    if (widget.apiRepository != null) {
      _liveFuture = _loadLive();
      _mitigationsFuture = _loadLiveMitigations();
    } else {
      _loadMitigations();
    }
  }

  Future<List<Mitigation>> _loadLiveMitigations() async {
    final repository = widget.apiRepository!;
    final pointId = int.tryParse(widget.gridId);
    if (pointId == null) return const <Mitigation>[];
    try {
      final weeks = await repository.availableWeeks();
      final sorted = [...weeks]..sort();
      final week = widget.selectedWeek ?? (sorted.isEmpty ? null : sorted.last);
      if (week != null) {
        final result = await repository.mitigations(
          pointId: pointId,
          week: week,
        );
        if (result.data != null && result.data!.isNotEmpty) {
          return result.data!;
        }
      }
    } catch (_) {
      // Fall through to the general options below.
    }
    final fallback = await repository.getMitigations(widget.gridId);
    return fallback.data ?? const <Mitigation>[];
  }

  Future<_LiveMitigationData> _loadLive() async {
    final repository = widget.apiRepository!;
    final pointId = int.tryParse(widget.gridId);
    if (pointId == null) {
      throw StateError(
        'Grid ${widget.gridId} cannot be resolved to a point ID.',
      );
    }
    final weeks = await repository.availableWeeks();
    var week = widget.selectedWeek;
    if (week == null) {
      weeks.sort();
      if (weeks.isEmpty) {
        throw StateError('No week with data for both models is available.');
      }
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
    return _LiveMitigationData(
      prediction: prediction,
      mitigations: const [],
      failure: null,
    );
  }

  Future<void> _loadMitigations() async {
    final result = await widget.repository.getMitigations(widget.gridId);
    if (!mounted) return;

    setState(() {
      _mitigations = result.data ?? const [];
      _failed = result.failure != null;
      _loading = false;
    });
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
                    const _MitigationInfoNotice(),
                    const SizedBox(height: AppSpacing.md),
                    const SectionTitle(title: 'Area Context'),
                    const SizedBox(height: AppSpacing.xs),
                    UrbanHeatMap(
                      observationsRepository: widget.observationsRepository,
                      height: 280,
                      infoMessage: 'Historical observation context only. Recommendations are proposed options, not implemented or geographically located interventions.',
                      emptyMessage:
                          'Grid ${widget.gridId} has no verified coordinate or polygon mapping. Recommendations are not mapped to intervention locations.',
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (_loading)
                      const Center(child: CircularProgressIndicator())
                    else if (_failed)
                      const Text('Unable to load mitigation recommendations.')
                    else
                      ..._mitigations.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.md),
                          child: _MitigationItemCard(item: item),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.md),
                    DarkButton(
                      label: 'PDF export unavailable',
                      icon: Icons.picture_as_pdf_outlined,
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'PDF export is not implemented in this app.',
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    SoftButton(
                      label: 'Back to Heatmap',
                      icon: Icons.map_outlined,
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
                    _buildHeader(context),
                    const SizedBox(height: AppSpacing.md),
                    const _MitigationInfoNotice(),
                    const SizedBox(height: AppSpacing.md),
                    FutureBuilder<List<Mitigation>>(
                      future: _mitigationsFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const SizedBox(
                            height: 56,
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        if (snapshot.hasError ||
                            !snapshot.hasData ||
                            snapshot.data!.isEmpty) {
                          return const Text(
                            'No general planning recommendations are available.',
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Suggested Mitigation Options',
                              style: AppTextStyles.sectionTitle,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            for (final item in snapshot.data!)
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.md,
                                ),
                                child: _MitigationItemCard(item: item),
                              ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: AppSpacing.md),
                    FutureBuilder<_LiveMitigationData>(
                      future: _liveFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        if (snapshot.hasError ||
                            !snapshot.hasData ||
                            snapshot.data!.failure != null) {
                          return const Text(
                            'Unable to load mitigation recommendations.',
                          );
                        }
                        final data = snapshot.data!;
                        final prediction = data.prediction;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Area Context',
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
                                    title: 'Grid #${widget.gridId}',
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
                              infoMessage:
                                  'The marker is the real grid '
                                  'associated with these recommendations.',
                              emptyMessage:
                                  'No coordinate was returned for '
                                  'grid ${widget.gridId}.',
                            ),
                            const SizedBox(height: AppSpacing.md),
                            InfoCard(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Text(
                                'Model 1 LST for this grid: '
                                '${prediction.model1.valueC?.toStringAsFixed(2) ?? 'N/A'} °C · '
                                'Model 2 anomaly: '
                                '${prediction.model2.valueC?.toStringAsFixed(2) ?? 'N/A'} °C. '
                                'No relief amount is claimed.',
                                style: AppTextStyles.caption,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.md),
                            const SizedBox(height: AppSpacing.md),
                            DarkButton(
                              label: _exportingPdf
                                  ? 'Generating PDF Report...'
                                  : 'Export PDF Report',
                              icon: Icons.picture_as_pdf_outlined,
                              onPressed: _exportingPdf
                                  ? null
                                  : () => _exportPdf(prediction),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            SoftButton(
                              label: 'Back to Heatmap',
                              icon: Icons.map_outlined,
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
                  context.go('/hotspots/area/${widget.gridId}');
                }
              },
              borderRadius: AppSpacing.roundedSm,
              child: const Padding(
                padding: EdgeInsets.all(AppSpacing.xs),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.arrow_back_rounded,
                      color: AppColors.primary,
                      size: AppSpacing.md,
                    ),
                    SizedBox(width: AppSpacing.xs),
                    Text('Back', style: TextStyle(fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        Text('Suggested Mitigation\nMeasures', style: AppTextStyles.pageTitle),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Informational strategies for areas with higher predicted Land Surface Temperature across Kota Malang.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ],
    );
  }
}

class _LiveMitigationData {
  const _LiveMitigationData({
    required this.prediction,
    required this.mitigations,
    this.failure,
  });

  final ApiPrediction prediction;
  final List<Mitigation> mitigations;
  final Object? failure;
}

class _MitigationInfoNotice extends StatelessWidget {
  const _MitigationInfoNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.sm),
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.08),
        borderRadius: AppSpacing.roundedSm,
        border: Border.all(
          color: AppColors.accent.withValues(alpha: 0.25),
          width: 1,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.lightbulb_outline_rounded,
            color: AppColors.accent,
            size: AppSpacing.md,
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Mitigation Information',
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.accent,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Recommendations are proposed planning options only. They are not confirmed as implemented, not mapped to locations, and no temperature relief is claimed.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MitigationItemCard extends StatelessWidget {
  final Mitigation item;

  const _MitigationItemCard({required this.item});

  @override
  Widget build(BuildContext context) {
    final isGreening = item.category.contains('Greening');
    final isRoofing = item.category.contains('Roofing');

    return InfoCard(
      padding: AppSpacing.cardPaddingAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Icon(
                isGreening
                    ? Icons.park_rounded
                    : isRoofing
                    ? Icons.roofing_rounded
                    : Icons.layers_outlined,
                color: isGreening ? AppColors.mitigation : AppColors.primary,
                size: AppSpacing.lg,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  item.title,
                  style: AppTextStyles.bodyLarge.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              const Icon(
                Icons.navigation_outlined,
                size: AppSpacing.sm,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Target: ${item.target}',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              const Icon(
                Icons.trending_down_rounded,
                size: AppSpacing.sm,
                color: AppColors.mitigation,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Indicative impact: ${item.impact} (not measured)',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.mitigation,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            item.description,
            style: AppTextStyles.body.copyWith(color: AppColors.primary),
          ),
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: AppSpacing.roundedSm,
              border: Border.all(color: AppColors.border, width: 1),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  isGreening
                      ? Icons.park_outlined
                      : isRoofing
                      ? Icons.roofing_outlined
                      : Icons.assignment_outlined,
                  color: AppColors.textSecondary,
                  size: AppSpacing.md,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    'Proposed option · ${item.badge}. No implementation status or geographic placement is available.',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Theme(
            data: ThemeData(dividerColor: Colors.transparent),
            child: Material(
              color: Colors.transparent,
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(top: AppSpacing.xs),
                leading: Icon(
                  Icons.check_circle_outline_rounded,
                  color: AppColors.mitigation,
                  size: AppSpacing.md,
                ),
                title: Text(
                  item.badge,
                  style: AppTextStyles.caption.copyWith(
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Details',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.textSecondary,
                      size: AppSpacing.md,
                    ),
                  ],
                ),
                children: [
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: AppSpacing.roundedSm,
                    ),
                    child: Text(
                      item.details,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
