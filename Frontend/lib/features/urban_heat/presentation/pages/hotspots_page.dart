import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/domain/repositories/profile_repository.dart';
import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../features/urban_heat/data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../domain/entities/hotspot.dart';
import '../../domain/repositories/urban_heat_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/urban_heat_map.dart';

class HotspotsPage extends StatefulWidget {
  const HotspotsPage({
    super.key,
    required this.repository,
    this.observationsRepository,
    this.apiRepository,
    this.profileRepository,
  });

  final UrbanHeatRepository repository;
  final HeatmapObservationRepository? observationsRepository;
  final UrbanHeatApiRepository? apiRepository;
  final ProfileRepository? profileRepository;

  @override
  State<HotspotsPage> createState() => _HotspotsPageState();
}

class _HotspotsPageState extends State<HotspotsPage> {
  late final Stream<UserProfile?> _profileStream;
  List<Hotspot> _hotspots = const [];
  bool _loading = true;
  bool _failed = false;
  int? _selectedObservationId;
  Future<UrbanHeatResult<List<Hotspot>>>? _apiFuture;

  @override
  void initState() {
    super.initState();
    _profileStream = widget.profileRepository?.watchProfile() ??
    Stream<UserProfile?>.value(null);

    final apiRepository = widget.apiRepository;
    if (apiRepository != null) {
      _apiFuture = apiRepository.getHotspots();
    } else {
      _loadHotspots();
    }
  }

  Future<void> _loadHotspots() async {
    final result = await widget.repository.getHotspots();
    if (!mounted) return;

    setState(() {
      _hotspots = result.data ?? const [];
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
              const SizedBox(height: AppSpacing.md),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      'Historical observation context',
                      style: AppTextStyles.sectionTitle,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    UrbanHeatMap(
                      observationsRepository: widget.observationsRepository,
                      height: 280,
                      selectedObservationId: _selectedObservationId,
                      onObservationSelected: (observation) {
                        setState(() => _selectedObservationId = observation.id);
                      },
                      emptyMessage: widget.observationsRepository == null
                          ? 'Stored observation locations are not connected on this page.'
                          : 'No valid recorded observation locations are available.',
                      infoMessage: 'Historical satellite observations only. Prototype hotspot cards below have no verified coordinates and are not mapped.',
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'This map shows historical stored observations only. '
                      'Hotspot cards contain prototype predictions without '
                      'verified coordinates or grid mapping, so they are not '
                      'placed on the map. No district mapping is shown because '
                      'the source records do not provide one.',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Prototype hotspot ranking · not detected satellite hotspots',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (_loading)
                      const Center(child: CircularProgressIndicator())
                    else if (_failed)
                      const Text('Unable to load hotspots.')
                    else
                      ..._hotspots.map(
                        (item) => Padding(
                          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                          child: _HotspotClusterCard(
                            item: item,
                            onInspect: () => context.go(
                              hotspotAreaDetailPath(item),
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: AppSpacing.sm),
                    SizedBox(
                      height: AppSpacing.xl + AppSpacing.lg,
                      child: ElevatedButton.icon(
                        onPressed: () => context.go('/heatmap'),
                        icon: const Icon(Icons.map_outlined),
                        label: Text(
                          'View on Heatmap',
                          style: AppTextStyles.body.copyWith(
                            color: AppColors.surface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.accent,
                          foregroundColor: AppColors.surface,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: AppSpacing.roundedSm,
                          ),
                        ),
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
          child: Padding(
            padding: AppSpacing.screenPaddingH,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AppTopBar(onProfileTap: () => context.go('/profile')),
                const SizedBox(height: AppSpacing.md),
                Text('Potential Hotspots', style: AppTextStyles.pageTitle),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Top grid points ranked by Model 1 predicted LST for the '
                  'latest week available from both models.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: AppSpacing.lg),
                FutureBuilder<UrbanHeatResult<List<Hotspot>>>(
                  future: _apiFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError ||
                        snapshot.data?.failure != null ||
                        snapshot.data == null) {
                      return const Text('Unable to load hotspots.');
                    }
                    final hotspots = snapshot.data!.data ?? const [];
                    if (hotspots.isEmpty) {
                      return const Text(
                        'No model output is available for the shared weeks.',
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Model-1 hotspot map',
                          style: AppTextStyles.sectionTitle,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        UrbanHeatMap(
                          markers: [
                            for (final hotspot in hotspots)
                              if (hotspot.latitude != null &&
                                  hotspot.longitude != null)
                                UrbanHeatMapMarker(
                                  point: LatLng(
                                    hotspot.latitude!,
                                    hotspot.longitude!,
                                  ),
                                  label: '${hotspot.rank}',
                                  title: 'Point ID #${hotspot.gridId}',
                                  description:
                                      'Model 1 predicted LST: '
                                      '${hotspot.temp.toStringAsFixed(2)} °C',
                                  color: hotspot.rank == 1
                                      ? AppColors.heatHigh
                                      : AppColors.accent,
                                  value: hotspot.temp,
                                  minimum: hotspots.map((item) => item.temp).reduce((a, b) => a < b ? a : b),
                                  maximum: hotspots.map((item) => item.temp).reduce((a, b) => a > b ? a : b),
                                ),
                          ],
                          height: 280,
                          showHeatSurface: false,
                          colorScaleLabel: 'Model 1 predicted LST (°C)',
                          infoMessage: 'Grid points are real model outputs; '
                              'district labels are not supplied by the API.',
                          emptyMessage: 'The API returned hotspots without '
                              'grid coordinates.',
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        ...hotspots.map(
                          (item) => Padding(
                            padding:
                                const EdgeInsets.only(bottom: AppSpacing.sm),
                            child: _LiveHotspotCard(
                              item: item,
                              onInspect: () => context.go(
                                hotspotAreaDetailPath(item),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        SizedBox(
                          height: AppSpacing.xl + AppSpacing.lg,
                          child: ElevatedButton.icon(
                            onPressed: () => context.go('/heatmap'),
                            icon: const Icon(Icons.map_outlined),
                            label: Text(
                              'View on Heatmap',
                              style: AppTextStyles.body.copyWith(
                                color: AppColors.surface,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.accent,
                              foregroundColor: AppColors.surface,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: AppSpacing.roundedSm,
                              ),
                            ),
                          ),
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

  Widget _buildHeader() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Potential Hotspots', style: AppTextStyles.pageTitle),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Areas with the highest predicted LST.',
                style: AppTextStyles.body.copyWith(
                  color: AppColors.textSecondary,
                ),
                maxLines: 1,
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.xs),
        Container(
          width: AppSpacing.xl + AppSpacing.xs,
          height: AppSpacing.xl + AppSpacing.xs,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: AppSpacing.roundedSm,
            border: Border.all(color: AppColors.border),
          ),
          child: const Icon(
            Icons.tune_rounded,
            color: AppColors.primary,
            size: AppSpacing.md,
          ),
        ),
      ],
    );
  }

}

@visibleForTesting
String hotspotAreaDetailPath(Hotspot hotspot) {
  final pointId = int.tryParse(hotspot.gridId);
  if (pointId == null || pointId <= 0) {
    throw ArgumentError.value(hotspot.gridId, 'gridId', 'Expected point ID');
  }
  return '/hotspots/area/$pointId';
}

class _LiveHotspotCard extends StatelessWidget {
  const _LiveHotspotCard({required this.item, required this.onInspect});

  final Hotspot item;
  final VoidCallback onInspect;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: AppSpacing.lg + AppSpacing.xs / 2,
                height: AppSpacing.lg + AppSpacing.xs / 2,
                decoration: BoxDecoration(
                  color: item.rank == 1 ? AppColors.heatHigh : AppColors.accent,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '${item.rank}',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.surface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Point ID #${item.gridId}',
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      item.tag,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              SizedBox(
                width: AppSpacing.xl * 2 + AppSpacing.sm,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${item.temp.toStringAsFixed(2)}°C',
                      style: AppTextStyles.tabular(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                    ),
                    Text(
                      'Model 1 LST',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          InkWell(
            onTap: onInspect,
            borderRadius: AppSpacing.roundedSm,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Text(
                'Inspect area →',
                style: AppTextStyles.body.copyWith(
                  color: AppColors.accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HotspotClusterCard extends StatelessWidget {
  const _HotspotClusterCard({required this.item, required this.onInspect});

  final Hotspot item;
  final VoidCallback onInspect;

  String get _title => 'Point ID #${item.gridId}';

  String get _subtitle => item.tag;

  String get _status =>
      item.riskLevel == 'HIGH' ? 'Potential hotspot' : 'Elevated risk';

  Color get _rankColor => switch (item.rank) {
    1 => AppColors.heatHigh,
    2 => AppColors.accent,
    _ => AppColors.heatMedium,
  };

  Color get _statusColor =>
      item.riskLevel == 'HIGH' ? AppColors.heatHigh : AppColors.heatMedium;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: AppSpacing.lg + AppSpacing.xs / 2,
                height: AppSpacing.lg + AppSpacing.xs / 2,
                decoration: BoxDecoration(
                  color: _rankColor,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '${item.rank}',
                    style: AppTextStyles.caption.copyWith(
                      color: AppColors.surface,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      _subtitle,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                    ),
                    if (item.latitude != null && item.longitude != null)
                      Text(
                        '${item.latitude!.toStringAsFixed(5)}, '
                        '${item.longitude!.toStringAsFixed(5)}',
                        style: AppTextStyles.caption.copyWith(
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                      ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              SizedBox(
                width: AppSpacing.xl * 2 + AppSpacing.sm,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${item.temp.toStringAsFixed(1)}°C',
                      style: AppTextStyles.tabular(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                    ),
                    Text(
                      'Predicted LST',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: AppSpacing.xs,
                      height: AppSpacing.xs,
                      decoration: BoxDecoration(
                        color: _statusColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        _status,
                        style: AppTextStyles.caption.copyWith(
                          color: _statusColor,
                        ),
                        maxLines: 1,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              InkWell(
                onTap: onInspect,
                borderRadius: AppSpacing.roundedSm,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Text(
                    'Inspect area →',
                    style: AppTextStyles.body.copyWith(
                      color: AppColors.accent,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
