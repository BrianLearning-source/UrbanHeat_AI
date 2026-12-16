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
import '../widgets/api_quality_banner.dart';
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
                          ? 'Recorded observation locations are unavailable.'
                          : 'No valid recorded observation locations are available.',
                      infoMessage: 'Historical satellite observations only. Prototype hotspot cards below have no verified coordinates and are not mapped.',
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'This map shows historical stored observations only. '
                      'Illustrative hotspot estimates are not plotted because '
                      'verified locations are unavailable. District labels '
                      'are not available for these points.',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Illustrative ranking; these are not confirmed satellite detections.',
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StreamBuilder<UserProfile?>(
                stream: _profileStream,
                builder: (context, snapshot) => AppTopBar(
                  avatarUrl: snapshot.data?.avatarUrl,
                  onProfileTap: () => context.go('/profile'),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                    if (widget.apiRepository?.lastHotspotsQuality != null) ...[
                      ApiQualityBanner(
                        quality: widget.apiRepository!.lastHotspotsQuality!,
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    FutureBuilder<UrbanHeatResult<List<Hotspot>>>(
                      future: _apiFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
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
                        final temps = hotspots
                            .map((item) => item.temp)
                            .where((value) => value.isFinite)
                            .toList();
                        final minTemp = temps.isEmpty
                            ? 0.0
                            : temps.reduce((a, b) => a < b ? a : b);
                        final maxTemp = temps.isEmpty
                            ? 0.0
                            : temps.reduce((a, b) => a > b ? a : b);
                        const unifiedNavy = Color(0xFF00004D);
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              'Model 1 hotspot map',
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
                                      pointId: int.tryParse(hotspot.gridId),
                                      model1LstC: hotspot.temp,
                                      title:
                                          'Rank #${hotspot.rank} · Point ID #${hotspot.gridId}',
                                      description:
                                          'Model 1 predicted LST: '
                                          '${hotspot.temp.toStringAsFixed(2)} °C',
                                      color: unifiedNavy,
                                      value: hotspot.temp,
                                      minimum: minTemp,
                                      maximum: maxTemp,
                                    ),
                              ],
                              height: 280,
                              minZoom: 10.5,
                              maxFitZoom: 13.5,
                              showHeatSurface: false,
                              colorScaleLabel: 'Model 1 predicted LST (°C)',
                              markerLegend: _HotspotsMarkerLegend(
                                minTemp: minTemp,
                                maxTemp: maxTemp,
                                count: hotspots.length,
                              ),
                              infoMessage:
                                  'Grid points show estimated weekly land-surface '
                                  'temperature. District labels are not available.',
                              emptyMessage: 'The API returned hotspots without '
                                  'grid coordinates.',
                            ),
                            const SizedBox(height: AppSpacing.lg),
                            ...hotspots.map(
                              (item) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSpacing.sm,
                                ),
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
            ],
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
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFF00004D),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x2400004D),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    '#${item.rank}',
                    style: AppTextStyles.caption.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                    ),
                    maxLines: 1,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _title,
                      style: AppTextStyles.bodyLarge.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _subtitle,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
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
              const SizedBox(width: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: AppSpacing.roundedSm,
                  border: Border.all(color: AppColors.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${item.temp.toStringAsFixed(2)} °C',
                      style: AppTextStyles.tabular(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: AppColors.primary,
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
          const Divider(height: 1, color: AppColors.border),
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
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              TextButton.icon(
                onPressed: onInspect,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.accent,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs,
                  ),
                ),
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text(
                  'Inspect Area',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}


class _HotspotsMarkerLegend extends StatelessWidget {
  const _HotspotsMarkerLegend({
    required this.minTemp,
    required this.maxTemp,
    required this.count,
  });

  final double minTemp;
  final double maxTemp;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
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
            'Hotspot Marker Legend',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: const Color(0xFF00004D),
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 1.5),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Text(
                  'Navy pin indicates a ranked Kota Malang hotspot grid point. '
                  'The white number shows rank (#1 = highest Model 1 predicted LST; '
                  'top $count range: ${minTemp.toStringAsFixed(2)}–${maxTemp.toStringAsFixed(2)} °C). '
                  'Exact °C values are shown in the ranking list below.',
                  style: AppTextStyles.caption.copyWith(
                    color: AppColors.textSecondary,
                  ),
                  softWrap: true,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
