import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/failures.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../data/services/urban_heat_pdf_report_service.dart';
import '../../domain/entities/mitigation.dart';
import '../../domain/repositories/urban_heat_repository.dart';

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

  Future<_LiveMitigationData>? _liveFuture;

  @override
  void initState() {
    super.initState();
    _profileStream = widget.profileRepository?.watchProfile() ?? Stream<UserProfile?>.value(null);
    if (widget.apiRepository != null) {
      _liveFuture = _loadLive();
    } else {
      _loadMitigations();
    }
  }

  void _retryLive() {
    setState(() {
      _liveFuture = _loadLive();
    });
  }

  Future<_LiveMitigationData> _loadLive() async {
    final repository = widget.apiRepository!;
    final pointId = int.tryParse(widget.gridId);
    if (pointId == null || pointId <= 0) {
      return _LiveMitigationData.error(
        'Grid ${widget.gridId} is not a valid numeric point ID.',
      );
    }

    DateTime? week = widget.selectedWeek;
    if (week == null) {
      try {
        final weeks = await repository.availableWeeks();
        weeks.sort();
        if (weeks.isEmpty) {
          return _LiveMitigationData.demo(
            selectedWeek: null,
            prediction: null,
            reason: 'No shared week with data for both models is currently available.',
          );
        }
        week = weeks.last;
      } catch (_) {
        return _LiveMitigationData.demo(
          selectedWeek: null,
          prediction: null,
          reason: 'Unable to reach the backend to load available weeks.',
        );
      }
    }
    if (week.weekday != DateTime.monday) {
      return _LiveMitigationData.error(
        'Selected week must be a Monday-based model week.',
      );
    }

    ApiPrediction? prediction;
    try {
      prediction = await repository.predict(pointId: pointId, weekStart: week);
    } catch (_) {
      prediction = null;
    }

    final mitigationsResult = await repository.getMitigationsData(
      widget.gridId,
      weekStart: week,
    );
    if (mitigationsResult.failure != null || mitigationsResult.data == null) {
      final failure = mitigationsResult.failure;
      final reason = switch (failure) {
        NetworkFailure() =>
          'The backend mitigation endpoint could not be reached or returned an unavailable-data error.',
        LocalFailure() => 'Unable to read local mitigation data.',
        UnexpectedFailure() || null =>
          'Live mitigation data is currently unavailable for this grid and week.',
      };
      return _LiveMitigationData.demo(
        selectedWeek: week,
        prediction: prediction,
        reason: reason,
      );
    }

    final data = mitigationsResult.data!;
    final mitigations = data.recommendations
        .map((r) => Mitigation(
              id: r.id,
              category: r.category,
              title: r.title,
              target: r.target,
              impact: r.impact,
              description: r.description,
              badge: r.badge,
              details: r.details,
              priority: r.priority,
              dataStatus: r.dataStatus,
              implementationSteps: r.implementationSteps,
              reason: r.reason,
              origin: r.origin,
              planningEligible: r.planningEligible,
              evidence: r.evidence
                  .map((e) => MitigationEvidence(
                        source: e.source,
                        label: e.label,
                        feature: e.feature,
                        value: e.value,
                        unit: e.unit,
                        note: e.note,
                      ))
                  .toList(),
            ))
        .toList();

    return _LiveMitigationData(
      prediction: prediction,
      mitigations: mitigations,
      api: data,
      selectedWeek: week,
    );
  }

  Future<void> _loadMitigations() async {
    final result = await widget.repository.getMitigations(widget.gridId, weekStart: widget.selectedWeek);
    if (!mounted) return;
    setState(() {
      _mitigations = result.data ?? const [];
      _failed = result.failure != null;
      _loading = false;
    });
  }

  Future<void> _exportPdf(ApiPrediction prediction, List<Mitigation> mitigations) async {
    if (_exportingPdf) return;
    setState(() => _exportingPdf = true);
    try {
      final savedTarget = await _pdfService.exportAndDownload(
        prediction: prediction,
        mitigations: mitigations,
        mitigationLoadFailed: false,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('PDF report exported: $savedTarget')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('PDF export failed: $error')));
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  void _addToPlanning(
    BuildContext context,
    Mitigation item, {
    required int pointId,
    DateTime? weekStart,
    double? latitude,
    double? longitude,
  }) {
    if (!item.planningEligible || item.origin == 'demo') return;

    final weekText = weekStart == null ? 'selected week unavailable' : _fmtDate(weekStart);
    final locationText = (latitude != null && longitude != null)
        ? 'Grid #$pointId (${latitude.toStringAsFixed(4)}, ${longitude.toStringAsFixed(4)})'
        : 'Grid #$pointId';
    final sourceType = switch (item.origin) {
      'contextual' => 'mitigation_contextual',
      'personal_protection' => 'mitigation_personal',
      _ => 'mitigation_rule',
    };
    final originLabel = switch (item.origin) {
      'contextual' => 'Contextual prevention',
      'personal_protection' => 'Personal protection',
      _ => 'Data-driven',
    };

    final lines = <String>[
      item.description,
      if (item.implementationSteps.isNotEmpty) ...[
        '',
        'Action steps:',
        for (final step in item.implementationSteps) '- $step',
      ],
      '',
      'Target: ${item.target}',
      if (item.reason.isNotEmpty) 'Why it matters: ${item.reason}',
      if (item.origin == 'data_driven')
        'Evidence: ${item.evidenceSummary.isEmpty ? 'Derived from available model inputs.' : item.evidenceSummary}'
      else
        'Source note: $originLabel guidance (not a measured cooling outcome).',
      'Context: $locationText, week $weekText.',
    ];

    context.go('/planning', extra: {
      'prefill': true,
      'title': item.title,
      'description': lines.join('\n'),
      'source_type': sourceType,
      'source_point_id': pointId,
      'source_week_start': weekStart?.toIso8601String().substring(0, 10),
      'source_recommendation_id': item.id ?? item.title,
      'source_latitude': latitude,
      'source_longitude': longitude,
      'source_label': '${item.category} • $originLabel • Grid #$pointId • $weekText',
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.apiRepository != null) return _buildLive(context);
    return _buildMock(context);
  }

  Widget _buildMock(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            StreamBuilder<UserProfile?>(
              stream: _profileStream,
              builder: (context, snapshot) => AppTopBar(avatarUrl: snapshot.data?.avatarUrl, onProfileTap: () => context.go('/profile')),
            ),
            Padding(
              padding: AppSpacing.screenPaddingH,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: AppSpacing.xs),
                _buildHeader(context),
                const SizedBox(height: AppSpacing.md),
                const _MitigationInfoNotice(),
                const SizedBox(height: AppSpacing.md),
                if (_loading)
                  const Center(child: CircularProgressIndicator())
                else if (_failed)
                  const Text('Unable to load mitigation recommendations.')
                else if (_mitigations.isEmpty)
                  const Text('No mitigation recommendations are available for this grid.')
                else
                  ..._mitigations.map((item) => Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.md),
                        child: _MitigationItemCard(
                          item: item,
                          onAddToPlanning: () => _addToPlanning(
                            context,
                            item,
                            pointId: int.tryParse(widget.gridId) ?? 0,
                            weekStart: widget.selectedWeek,
                          ),
                        ),
                      )),
              ]),
            ),
          ]),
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
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            StreamBuilder<UserProfile?>(
              stream: _profileStream,
              builder: (context, snapshot) => AppTopBar(avatarUrl: snapshot.data?.avatarUrl, onProfileTap: () => context.go('/profile')),
            ),
            Padding(
              padding: AppSpacing.screenPaddingH,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: AppSpacing.xs),
                _buildHeader(context),
                const SizedBox(height: AppSpacing.md),
                const _MitigationInfoNotice(),
                const SizedBox(height: AppSpacing.md),
                FutureBuilder<_LiveMitigationData>(
                  future: _liveFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
                        child: Column(
                          children: [
                            CircularProgressIndicator(),
                            SizedBox(height: AppSpacing.sm),
                            Text('Loading heat mitigation & protection guidance...'),
                          ],
                        ),
                      );
                    }
                    if (snapshot.hasError || !snapshot.hasData) {
                      return InfoCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Unable to load mitigation recommendations right now.',
                              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              'Please check your backend connection and try again.',
                              style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            OutlinedButton.icon(
                              onPressed: _retryLive,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      );
                    }

                    final data = snapshot.data!;
                    if (data.errorMessage != null) {
                      return InfoCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              data.errorMessage!,
                              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            OutlinedButton.icon(
                              onPressed: _retryLive,
                              icon: const Icon(Icons.refresh_rounded, size: 18),
                              label: const Text('Retry'),
                            ),
                          ],
                        ),
                      );
                    }

                    final prediction = data.prediction;
                    final api = data.api;
                    final week = data.selectedWeek;
                    if (data.isDemoFallback) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _DemoFallbackBanner(
                            reason: data.fallbackReason ??
                                'Live backend mitigation data is unavailable.',
                            onRetry: _retryLive,
                          ),
                          if (prediction != null && week != null) ...[
                            const SizedBox(height: AppSpacing.md),
                            _buildHeatOverviewCard(
                              week: week,
                              lstC: prediction.model1.valueC,
                              lstStatus: prediction.model1.status,
                              lstCalibrated: prediction.model1.calibration?.applied == true,
                              anomalyC: prediction.model2.valueC,
                              anomalyStatus: prediction.model2.status,
                              heatContext: null,
                            ),
                          ],
                          const SizedBox(height: AppSpacing.lg),
                          const SectionTitle(title: 'Demo Recommendations'),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Illustrative planning examples only. These are not actual ML predictions or validated recommendations for Grid #${widget.gridId}.',
                            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          ..._demoRecommendations.map(
                            (item) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _MitigationItemCard(
                                item: item,
                                onAddToPlanning: null,
                              ),
                            ),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          SoftButton(
                            label: 'Back to Heatmap',
                            icon: Icons.map_outlined,
                            onPressed: () => context.go('/heatmap'),
                          ),
                        ],
                      );
                    }

                    final pointId = prediction?.pointId ?? api?.pointId ?? (int.tryParse(widget.gridId) ?? 0);
                    final lat = prediction?.latitude ?? api?.latitude;
                    final lon = prediction?.longitude ?? api?.longitude;

                    final dataDriven = data.mitigations.where((m) => m.origin == 'data_driven').toList();
                    final contextual = data.mitigations.where((m) => m.origin == 'contextual').toList();
                    final personal = data.mitigations.where((m) => m.origin == 'personal_protection').toList();

                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      // 1. Selected Area & Week + 2. Heat Condition Overview
                      if (week != null)
                        _buildHeatOverviewCard(
                          week: week,
                          lstC: prediction?.model1.valueC ?? api?.model1PredictedLstC,
                          lstStatus: prediction?.model1.status ?? api?.model1Status ?? 'unavailable',
                          lstCalibrated: (prediction?.model1.calibration?.applied ?? api?.model1Calibration?.applied) == true,
                          anomalyC: prediction?.model2.valueC ?? api?.model2PredictedAnomalyC,
                          anomalyStatus: prediction?.model2.status ?? api?.model2Status ?? 'unavailable',
                          heatContext: api?.heatContext,
                        ),
                      if (lat != null && lon != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        UrbanHeatMap(
                          markers: [
                            UrbanHeatMapMarker(
                              point: LatLng(lat, lon),
                              label: '#',
                              title: 'Grid #${widget.gridId}',
                              description: 'Model 1 predicted LST: ${(prediction?.model1.valueC ?? api?.model1PredictedLstC)?.toStringAsFixed(2) ?? 'N/A'} °C',
                              color: AppColors.accent,
                              value: prediction?.model1.valueC ?? api?.model1PredictedLstC,
                            ),
                          ],
                          height: 240,
                          showHeatSurface: false,
                          colorScaleLabel: 'Model 1 predicted LST (°C)',
                          infoMessage: 'Selected grid location for these recommendations.',
                          emptyMessage: 'No coordinate was returned for grid ${widget.gridId}.',
                        ),
                      ],

                      // 3. Data-driven Environmental Recommendations
                      const SizedBox(height: AppSpacing.lg),
                      const SectionTitle(title: 'Data-driven Environmental Recommendations'),
                      const SizedBox(height: AppSpacing.xs),
                      if (dataDriven.isEmpty) ...[
                        InfoCard(
                          child: Text(
                            'No specific data threshold was triggered for this grid and week. Practical environmental prevention and personal heat-protection guidance are shown below.',
                            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                          ),
                        ),
                      ] else ...[
                        ...dataDriven.map((item) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _MitigationItemCard(
                                item: item,
                                onAddToPlanning: item.planningEligible
                                    ? () => _addToPlanning(
                                          context,
                                          item,
                                          pointId: pointId,
                                          weekStart: week,
                                          latitude: lat,
                                          longitude: lon,
                                        )
                                    : null,
                              ),
                            )),
                      ],

                      // 4. Additional Environmental Prevention
                      if (contextual.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        const SectionTitle(title: 'Additional Environmental Prevention'),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'Practical urban-heat solutions for buildings, walkways, and public spaces. These are general preventive options, not triggered by missing grid measurements.',
                          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...contextual.map((item) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _MitigationItemCard(
                                item: item,
                                onAddToPlanning: item.planningEligible
                                    ? () => _addToPlanning(
                                          context,
                                          item,
                                          pointId: pointId,
                                          weekStart: week,
                                          latitude: lat,
                                          longitude: lon,
                                        )
                                    : null,
                              ),
                            )),
                      ],

                      // 5. Personal Heat Protection
                      if (personal.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.lg),
                        const SectionTitle(title: 'Personal Heat Protection'),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          'General preventive health and sun-protection advice. These are everyday safety practices, not predictions from satellite land surface temperature.',
                          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        ...personal.map((item) => Padding(
                              padding: const EdgeInsets.only(bottom: AppSpacing.md),
                              child: _MitigationItemCard(
                                item: item,
                                onAddToPlanning: item.planningEligible
                                    ? () => _addToPlanning(
                                          context,
                                          item,
                                          pointId: pointId,
                                          weekStart: week,
                                          latitude: lat,
                                          longitude: lon,
                                        )
                                    : null,
                              ),
                            )),
                      ],

                      // 6. Missing Data / Data Limitations (compact & secondary)
                      if (api != null && (api.missingInputs.isNotEmpty || api.notes.isNotEmpty || api.warnings.isNotEmpty)) ...[
                        const SizedBox(height: AppSpacing.md),
                        InfoCard(
                          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.xs),
                          child: Material(
                            type: MaterialType.transparency,
                            child: Theme(
                              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                              child: ExpansionTile(
                                tilePadding: EdgeInsets.zero,
                                title: Text(
                                  'Data availability & limitations',
                                  style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
                                ),
                                subtitle: Text(
                                  'View missing inputs and model scope notes',
                                  style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
                                ),
                                children: [
                                  if (api.missingInputs.isNotEmpty) ...[
                                    _CompactNoteGroup(title: 'Unavailable inputs', items: api.missingInputs),
                                    const SizedBox(height: AppSpacing.xs),
                                  ],
                                  if (api.notes.isNotEmpty) ...[
                                    _CompactNoteGroup(title: 'Evaluation notes', items: api.notes),
                                    const SizedBox(height: AppSpacing.xs),
                                  ],
                                  if (api.warnings.isNotEmpty)
                                    _CompactNoteGroup(title: 'Scope & warnings', items: api.warnings),
                                  const SizedBox(height: AppSpacing.xs),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],

                      if (prediction != null) ...[
                        const SizedBox(height: AppSpacing.md),
                        DarkButton(
                          label: _exportingPdf ? 'Generating PDF Report...' : 'Export PDF Report',
                          icon: Icons.picture_as_pdf_outlined,
                          onPressed: _exportingPdf ? null : () => _exportPdf(prediction, data.mitigations),
                        ),
                      ],
                      const SizedBox(height: AppSpacing.sm),
                      SoftButton(label: 'Back to Heatmap', icon: Icons.map_outlined, onPressed: () => context.go('/heatmap')),
                    ]);
                  },
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _buildHeatOverviewCard({
    required DateTime week,
    required double? lstC,
    required String lstStatus,
    required bool lstCalibrated,
    required double? anomalyC,
    required String anomalyStatus,
    required ApiHeatContextSummary? heatContext,
  }) {
    final lstCat = heatContext?.lstCategory ?? 'unavailable';
    final anomCat = heatContext?.anomalyCategory ?? 'unavailable';
    return InfoCard(
      padding: AppSpacing.cardPaddingAll,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          children: [
            Text('Selected Area & Heat Overview', style: AppTextStyles.bodyLarge.copyWith(fontWeight: FontWeight.w700)),
            if (lstCat != 'unavailable')
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: AppSpacing.roundedSm,
                  border: Border.all(color: AppColors.border),
                ),
                child: Text(
                  'LST: ${lstCat.toUpperCase()}',
                  style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text('Grid #${widget.gridId} • Week ${_fmtDate(week)}', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: AppSpacing.sm),
        Text(
          'Model 1 satellite LST: ${lstC?.toStringAsFixed(2) ?? 'Unavailable'} °C ($lstStatus)'
          '${lstC == null ? '' : (lstCalibrated ? ' • calibrated' : ' • uncalibrated')}',
          style: AppTextStyles.caption,
        ),
        const SizedBox(height: 2),
        Text(
          'Model 2 spatial anomaly: ${anomalyC == null ? 'Unavailable' : '${anomalyC >= 0 ? '+' : ''}${anomalyC.toStringAsFixed(2)} °C (${anomCat.replaceAll('_', ' ')})'} ($anomalyStatus)',
          style: AppTextStyles.caption,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Model 1 (surface temperature) and Model 2 (relative anomaly) are independent layers. Satellite LST is not air temperature or human heat index.',
          style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
        ),
      ]),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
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
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.arrow_back_rounded, color: AppColors.primary, size: AppSpacing.md),
              SizedBox(width: AppSpacing.xs),
              Text('Back', style: TextStyle(fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      ]),
      const SizedBox(height: AppSpacing.sm),
      Text('Heat Mitigation &\nProtection', style: AppTextStyles.pageTitle),
      const SizedBox(height: AppSpacing.xs),
      Text(
        'Actionable environmental solutions and personal heat-protection guidance for the selected area and week.',
        style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
      ),
    ]);
  }

  static const List<Mitigation> _demoRecommendations = [
    Mitigation(
      id: 'demo-shade-trees',
      category: 'Vegetation & Tree Canopy',
      title: 'Add shade trees along exposed corridors',
      priority: 'medium',
      target: 'Illustrative urban corridor (demo example)',
      impact: 'Not quantified (illustrative demo only)',
      description:
          'General heat-mitigation example: planting shade-providing trees can help reduce direct solar exposure on sidewalks and public spaces.',
      badge: 'Demo example',
      details:
          'This is an illustrative planning example shown because live mitigation data could not be loaded. It does not reflect measured values or ML outputs for this grid.',
      implementationSteps: [
        'Identify unshaded sidewalks and gathering spots.',
        'Select native shade trees suited to local root space.',
      ],
      reason: 'Shown as an illustrative fallback while the live mitigation endpoint is unreachable.',
      origin: 'demo',
      planningEligible: false,
    ),
    Mitigation(
      id: 'demo-permeable-surfaces',
      category: 'Roads & Paved Surfaces',
      title: 'Improve permeable and lighter-colored surfaces',
      priority: 'medium',
      target: 'Illustrative paved surfaces (demo example)',
      impact: 'Not quantified (illustrative demo only)',
      description:
          'General heat-mitigation example: replacing dark impervious paving with permeable or higher-reflectivity materials can help limit surface heat retention.',
      badge: 'Demo example',
      details:
          'This is an illustrative planning example shown because live mitigation data could not be loaded. Assess local site feasibility before planning.',
      implementationSteps: [
        'Audit dark paved courtyards or parking bays.',
        'Evaluate permeable pavers or lighter-colored coatings.',
      ],
      reason: 'Shown as an illustrative fallback while the live mitigation endpoint is unreachable.',
      origin: 'demo',
      planningEligible: false,
    ),
    Mitigation(
      id: 'demo-pedestrian-shade',
      category: 'Shade Canopies & Awnings',
      title: 'Provide shaded pedestrian waiting and walking areas',
      priority: 'low',
      target: 'Illustrative pedestrian routes (demo example)',
      impact: 'Not quantified (illustrative demo only)',
      description:
          'General heat-mitigation example: canopies, pergolas, and vegetated buffers along walkways support daytime pedestrian comfort.',
      badge: 'Demo example',
      details:
          'This is an illustrative planning example shown because live mitigation data could not be loaded. No cooling magnitude is claimed.',
      implementationSteps: [
        'Add awnings or canopies at exposed transit stops and entrances.',
      ],
      reason: 'Shown as an illustrative fallback while the live mitigation endpoint is unreachable.',
      origin: 'demo',
      planningEligible: false,
    ),
  ];

  static String _fmtDate(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

class _LiveMitigationData {
  const _LiveMitigationData({
    required this.prediction,
    required this.mitigations,
    required this.api,
    required this.selectedWeek,
    this.isDemoFallback = false,
    this.fallbackReason,
    this.errorMessage,
  });

  factory _LiveMitigationData.demo({
    required DateTime? selectedWeek,
    required ApiPrediction? prediction,
    required String reason,
  }) =>
      _LiveMitigationData(
        prediction: prediction,
        mitigations: const [],
        api: null,
        selectedWeek: selectedWeek,
        isDemoFallback: true,
        fallbackReason: reason,
      );

  factory _LiveMitigationData.error(String message) => _LiveMitigationData(
        prediction: null,
        mitigations: const [],
        api: null,
        selectedWeek: null,
        errorMessage: message,
      );

  final ApiPrediction? prediction;
  final List<Mitigation> mitigations;
  final ApiMitigationsData? api;
  final DateTime? selectedWeek;
  final bool isDemoFallback;
  final String? fallbackReason;
  final String? errorMessage;
}

class _DemoFallbackBanner extends StatelessWidget {
  const _DemoFallbackBanner({required this.reason, required this.onRetry});

  final String reason;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(AppSpacing.md),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: AppSpacing.roundedSm,
        border: Border.all(color: AppColors.border, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.info_outline_rounded, color: AppColors.primary, size: AppSpacing.md),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Demo Recommendations (Fallback)',
                style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            '$reason Showing general illustrative examples instead. These are not actual ML predictions or validated recommendations for the selected grid.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
          ),
          const SizedBox(height: AppSpacing.sm),
          OutlinedButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded, size: 18),
            label: const Text('Retry Live Data'),
          ),
        ],
      ),
    );
  }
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
        border: Border.all(color: AppColors.accent.withValues(alpha: 0.25), width: 1),
      ),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Icon(Icons.lightbulb_outline_rounded, color: AppColors.accent, size: AppSpacing.md),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('How Recommendations Work', style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600, color: AppColors.accent)),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Data-driven items come from available model inputs, while contextual and personal-protection items provide practical preventive guidance. No measured cooling outcome is claimed.',
              style: AppTextStyles.caption.copyWith(color: AppColors.primary),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _CompactNoteGroup extends StatelessWidget {
  const _CompactNoteGroup({required this.title, required this.items});

  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.primary)),
        const SizedBox(height: 2),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 3),
            child: Text('• $item', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
          ),
      ],
    );
  }
}

class _CategoryStyle {
  const _CategoryStyle({required this.icon, required this.accent, required this.tint});
  final IconData icon;
  final Color accent;
  final Color tint;
}

class _MitigationItemCard extends StatelessWidget {
  final Mitigation item;
  final VoidCallback? onAddToPlanning;
  const _MitigationItemCard({required this.item, this.onAddToPlanning});

  _CategoryStyle _categoryStyle() {
    final c = item.category.toLowerCase();
    final origin = item.origin.toLowerCase();
    if (origin == 'personal_protection' || c.contains('personal')) {
      return const _CategoryStyle(
        icon: Icons.health_and_safety_rounded,
        accent: Color(0xFFE58A2A),
        tint: Color(0xFFFFF6EE),
      );
    }
    if (c.contains('vegetation') || c.contains('green') || c.contains('tree') || c.contains('canopy')) {
      return const _CategoryStyle(
        icon: Icons.park_rounded,
        accent: Color(0xFF3D8B5A),
        tint: Color(0xFFF1F8F4),
      );
    }
    if (c.contains('shade') || c.contains('awning') || c.contains('canop')) {
      return const _CategoryStyle(
        icon: Icons.umbrella_rounded,
        accent: Color(0xFFD98A2B),
        tint: Color(0xFFFFF8EF),
      );
    }
    if (c.contains('building') || c.contains('rooftop') || c.contains('roof')) {
      return const _CategoryStyle(
        icon: Icons.apartment_rounded,
        accent: Color(0xFF4A7DB8),
        tint: Color(0xFFF3F7FC),
      );
    }
    if (c.contains('road') || c.contains('paved') || c.contains('surface')) {
      return const _CategoryStyle(
        icon: Icons.add_road_rounded,
        accent: Color(0xFF4C8D8A),
        tint: Color(0xFFF2F8F8),
      );
    }
    if (c.contains('anomaly') || c.contains('spatial heat') || c.contains('hotspot')) {
      return const _CategoryStyle(
        icon: Icons.device_thermostat_rounded,
        accent: Color(0xFFD96C5A),
        tint: Color(0xFFFFF5F3),
      );
    }
    return const _CategoryStyle(
      icon: Icons.tips_and_updates_outlined,
      accent: AppColors.accent,
      tint: AppColors.background,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isPersonal = item.origin == 'personal_protection';
    final style = _categoryStyle();

    return InfoCard(
      padding: AppSpacing.cardPaddingAll,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: style.tint,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: style.accent.withValues(alpha: 0.18)),
            ),
            child: Icon(style.icon, color: style.accent, size: 20),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: AppTextStyles.body.copyWith(
                    fontWeight: FontWeight.w600,
                    fontSize: 15,
                    height: 1.3,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${item.category} • ${item.badge}',
                  style: AppTextStyles.caption.copyWith(
                    color: style.accent,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ]),
        if (isPersonal) ...[
          const SizedBox(height: 2),
          Text(
            'General safety guidance for hot weather; not tied to this grid\'s model output.',
            style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, fontSize: 11),
          ),
        ],
        const SizedBox(height: AppSpacing.xs),
        Text('Target: ${item.target}', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary)),
        if (item.evidence.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.sm),
          Container(
            padding: const EdgeInsets.all(AppSpacing.sm),
            decoration: BoxDecoration(color: AppColors.background, borderRadius: AppSpacing.roundedSm, border: Border.all(color: AppColors.border, width: 1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Data basis', style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w700, color: AppColors.primary)),
              const SizedBox(height: 4),
                            for (final e in item.evidence)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text('• ${e.label}: ${e.displayValue}${e.note.isEmpty ? '' : ' • ${e.note}'}', style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary, height: 1.35)),
                ),            ]),
          ),
        ],
        if (onAddToPlanning != null) ...[
          const SizedBox(height: AppSpacing.sm),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: onAddToPlanning,
              icon: const Icon(Icons.add_task_rounded, size: 18),
              label: const Text('Add to Planning'),
            ),
          ),
        ],
      ]),
    );
  }
}
