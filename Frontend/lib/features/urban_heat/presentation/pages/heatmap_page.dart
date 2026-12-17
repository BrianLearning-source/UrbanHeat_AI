import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/services/nearest_point.dart';
import '../../../../shared/services/user_location_service.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/buttons.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/urban_heat_map.dart';
import '../../data/models/heatmap_observation.dart';
import '../../data/models/urban_heat_api_models.dart';
import '../../data/repositories/supabase_heatmap_repository.dart';
import '../../data/repositories/urban_heat_api_repository.dart';
import '../../../profile/domain/entities/user_profile.dart';
import '../../../profile/domain/repositories/profile_repository.dart';

enum ApiHeatLayer { lst, anomaly }

@visibleForTesting
HeatmapObservation? selectHeatmapObservation(
  List<HeatmapObservation> observations, {
  int? selectedId,
  LatLng? userLocation,
}) {
  if (observations.isEmpty) return null;
  if (selectedId != null) {
    for (final item in observations) {
      if (item.id == selectedId) return item;
    }
  }
  if (userLocation != null) {
    final nearest = findNearestByLocation(
      observations,
      userLocation,
      latitude: (item) => item.latitude,
      longitude: (item) => item.longitude,
    );
    if (nearest != null) return nearest.item;
  }
  return observations.first;
}

class HeatmapPage extends StatefulWidget {
  const HeatmapPage({
    super.key,
    this.repository,
    this.apiRepository,
    this.profileRepository,
  });

  final HeatmapObservationRepository? repository;
  final UrbanHeatApiRepository? apiRepository;
  final ProfileRepository? profileRepository;

  @override
  State<HeatmapPage> createState() => _HeatmapPageState();
}

class _HeatmapPageState extends State<HeatmapPage> with WidgetsBindingObserver {
  late Future<List<HeatmapObservation>> _observationsFuture;
  Future<ApiHeatmapData?>? _apiFuture;
  List<DateTime> _apiWeeks = const [];
  DateTime? _selectedWeek;
  ApiHeatLayer _apiLayer = ApiHeatLayer.lst;
  int? _selectedApiPointId;
  String? _selectedDate;
  int? _selectedObservationId;
  ApiHeatmapData? _lastApiData;
  Object? _apiError;
  bool _apiLoading = false;
  late final Stream<UserProfile?> _profileStream;
  LatLng? _userLocation;
  bool _locationLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _profileStream =
        widget.profileRepository?.watchProfile() ??
        Stream<UserProfile?>.value(null);
    _loadUserLocation();

    if (widget.apiRepository != null) {
      _apiFuture = _loadApiHeatmap();
    } else {
      _observationsFuture = _loadObservations();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (_userLocation != null) return;
    _loadUserLocation(notify: true);
  }

  void _loadUserLocation({bool notify = false}) {
    if (_locationLoading) return;
    _locationLoading = true;
    if (notify) setState(() {});
    unawaited(
      const UserLocationService()
          .currentLocation(requestPermission: false)
          .then(
            (result) {
              if (!mounted) return;
              setState(() {
                _locationLoading = false;
                _userLocation = result.location;
              });
            },
            onError: (Object _) {
              if (!mounted) return;
              setState(() => _locationLoading = false);
            },
          ),
    );
  }

  int? _currentSelectedPointId() {
    final data = _lastApiData;
    if (data != null) {
      final week = _selectedWeek ?? data.week ?? DateTime.now();
      final selected = selectHeatmapObservation(
        _apiObservations(data, week),
        selectedId: _selectedApiPointId,
        userLocation: _userLocation,
      );
      if (selected != null) return selected.id;
    }
    return _selectedApiPointId ?? _lastApiData?.predictedPoints.first.pointId;
  }

  void _retry() {
    final repository = widget.repository;
    if (repository is CachedHeatmapObservationRepository) {
      repository.invalidate();
    }
    setState(() {
      _observationsFuture = _loadObservations();
      if (widget.apiRepository != null) _apiFuture = _loadApiHeatmap();
    });
  }

  Future<List<HeatmapObservation>> _loadObservations() async {
    final repository = widget.repository;
    if (repository == null) {
      throw StateError('HeatmapObservationRepository is required');
    }
    return repository.getObservations();
  }

  Future<ApiHeatmapData?> _loadApiHeatmap() async {
    final repository = widget.apiRepository;
    if (repository == null) return null;
    setState(() => _apiLoading = true);
    try {
      if (_apiWeeks.isEmpty) {
        _apiWeeks = await repository.availableWeeks();
        if (_apiWeeks.isNotEmpty) _apiWeeks.sort();
      }
      if (_apiWeeks.isEmpty) {
        throw StateError('No weeks with data for both models are available.');
      }
      _selectedWeek ??= _apiWeeks.last;
      final data = await repository.heatmap(week: _selectedWeek!);
      _lastApiData = data;
      _apiError = null;
      return data;
    } catch (error) {
      _apiError = error;
      return null;
    } finally {
      if (mounted) {
        setState(() {
          _apiLoading = false;
        });
      }
    }
  }

  void _selectWeek(DateTime week) {
    setState(() {
      _selectedWeek = week;
      _selectedApiPointId = null;
      _apiFuture = _loadApiHeatmap();
    });
  }

  @override
  Widget build(BuildContext context) {
    final apiRepository = widget.apiRepository;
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
                    Text('City Heatmap', style: AppTextStyles.pageTitle),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      apiRepository == null
                          ? 'Recorded observation locations. The surface is '
                                'IDW-interpolated from stored lst values; '
                                'its units and measurement provenance are unverified.'
                          : 'Model outputs on the real Kota Malang grid. '
                                'Model 1 shows absolute LST (°C); Model 2 shows an '
                                'independent spatial anomaly (°C).',
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    if (apiRepository == null)
                      FutureBuilder<List<HeatmapObservation>>(
                        future: _observationsFuture,
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                              ConnectionState.waiting) {
                            return _buildLoadingState();
                          }
                          if (snapshot.hasError) {
                            return _buildErrorState(snapshot.error!);
                          }
                          final observations = snapshot.data ?? const [];
                          if (observations.isEmpty) {
                            return _buildEmptyState();
                          }
                          return _buildHeatmap(observations);
                        },
                      )
                    else
                      FutureBuilder<ApiHeatmapData?>(
                        future: _apiFuture,
                        builder: (context, snapshot) {
                          if (_apiLoading ||
                              snapshot.connectionState ==
                                  ConnectionState.waiting) {
                            return _buildApiLoading();
                          }
                          if (_apiError != null || snapshot.hasError) {
                            return _buildApiError(_apiError ?? snapshot.error!);
                          }
                          final data = snapshot.data ?? _lastApiData;
                          if (data == null || data.predictedPoints.isEmpty) {
                            return _buildApiEmpty(data);
                          }
                          return _buildApiHeatmap(data);
                        },
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    SoftButton(
                      label: 'Run Grid Prediction →',
                      icon: Icons.analytics_outlined,
                      onPressed: () => context.go(
                        '/heatmap/prediction',
                        extra: {
                          'pointId': _currentSelectedPointId(),
                          'week': _selectedWeek,
                        },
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

  Widget _buildApiLoading() => UrbanHeatMap(
    height: 360,
    isLoading: true,
    emptyMessage: 'No model output is available for the selected week.',
  );

  Widget _buildApiError(Object error) => UrbanHeatMap(
    height: 360,
    error: error,
    onRetry: _retry,
    emptyMessage: 'No model output is available for the selected week.',
  );

  Widget _buildApiEmpty(ApiHeatmapData? data) => UrbanHeatMap(
    height: 360,
    emptyMessage: data == null
        ? 'The backend did not return heatmap data.'
        : 'No grid point has a model output for ${_formatApiDate(data.week)}. '
              'Missing values are not filled with estimates.',
  );

  Widget _buildApiHeatmap(ApiHeatmapData data) {
    final week = _selectedWeek ?? data.week ?? DateTime.now();
    final anomalyAvailable = data.points.any(
      (point) => point.predictedAnomalyC != null,
    );
    final isAnomaly = _apiLayer == ApiHeatLayer.anomaly && anomalyAvailable;
    final observations = _apiObservations(data, week);
    final heatSurfaceSamples = buildHeatSurfaceSamples(
      data.points,
      isAnomaly
          ? (point) => point.predictedAnomalyC
          : (point) => point.predictedLstC,
    );
    if (observations.isEmpty) return _buildApiEmpty(data);
    final selected = selectHeatmapObservation(
      observations,
      selectedId: _selectedApiPointId,
      userLocation: _userLocation,
    )!;
    final apiPoint = data.points.firstWhere(
      (point) => point.pointId == selected.id,
      orElse: () => data.points.first,
    );
    final missing = data.gridPoints - data.predictedPoints.length;
    final mapHeight = (MediaQuery.sizeOf(context).height * 0.48).clamp(
      280.0,
      420.0,
    );
    return InfoCard(
      padding: AppSpacing.cardPaddingAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: AppColors.accent,
                size: 21,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Model output on grid points',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
              Text(
                '${observations.length} points',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Target week (Monday)',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          DropdownButton<DateTime>(
            isExpanded: true,
            value: week,
            items: [
              for (final item in _apiWeeks)
                DropdownMenuItem(
                  value: item,
                  child: Text(_formatApiDate(item), style: AppTextStyles.body),
                ),
            ],
            onChanged: (value) {
              if (value != null) _selectWeek(value);
            },
          ),
          Wrap(
            spacing: AppSpacing.xs,
            children: [
              ChoiceChip(
                label: const Text('Model 1 · LST (°C)'),
                selected: !isAnomaly,
                onSelected: (_) => setState(() => _apiLayer = ApiHeatLayer.lst),
              ),
              ChoiceChip(
                label: Text(
                  anomalyAvailable
                      ? 'Model 2 · anomaly (°C)'
                      : 'Model 2 · anomaly (not available)',
                ),
                selected: isAnomaly,
                onSelected: anomalyAvailable
                    ? (_) => setState(() => _apiLayer = ApiHeatLayer.anomaly)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          UrbanHeatMap(
            key: ValueKey(
              '${_formatApiDate(week)}-${isAnomaly ? 'anomaly' : 'lst'}',
            ),
            observations: observations,
            userLocation: _userLocation,
            heatSurfaceSamples: heatSurfaceSamples,
            height: mapHeight,
            minZoom: 11.0,
            maxFitZoom: 14.0,
            compactGridDots: true,
            divergingZeroCentered: isAnomaly,
            gradientColors: isAnomaly
                ? const [
                    Color(0xFF1E88E5),
                    Color(0xFF90CAF9),
                    Color(0xFFF5F5F5),
                    Color(0xFFFFB74D),
                    Color(0xFFE53935),
                  ]
                : const [
                    Color(0xFF2563EB),
                    Color(0xFF06B6D4),
                    Color(0xFF22C55E),
                    Color(0xFFFACC15),
                    Color(0xFFF97316),
                    Color(0xFFEF4444),
                  ],
            selectedObservationId: selected.id,
            pointDetailsById: {
              for (final pt in data.points)
                pt.pointId: UrbanHeatMapPointDetail(
                  pointId: pt.pointId,
                  latitude: pt.latitude,
                  longitude: pt.longitude,
                  model1LstC: pt.predictedLstC,
                  model2AnomalyC: pt.predictedAnomalyC,
                ),
            },
            onObservationSelected: (observation) {
              setState(() => _selectedApiPointId = observation.id);
            },
            colorScaleLabel: isAnomaly
                ? 'Model 2 spatial anomaly (°C), independent layer'
                : 'Model 1 predicted LST (°C)',
            surfaceDescription: isAnomaly
                ? 'Estimated anomaly surface from Model 2 grid outputs; values are relative to the city weekly mean, not absolute temperature.'
                : 'Estimated LST surface from Model 1 grid outputs; values are model predictions, not observations.',
            selectedLocationInfo: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (isAnomaly) ...[
                  const _SpatialAnomalyExplainerCard(),
                  const SizedBox(height: AppSpacing.sm),
                ],
                Container(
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
                        'Grid point #${apiPoint.pointId}',
                        style: AppTextStyles.body.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      _observationDetail('Target week', _formatApiDate(week)),
                      _observationDetail(
                        'Model 1 LST',
                        apiPoint.predictedLstC?.toStringAsFixed(2) ??
                            'Not available (${apiPoint.lstStatus})',
                      ),
                      _observationDetail(
                        'Model 2 anomaly',
                        apiPoint.predictedAnomalyC?.toStringAsFixed(2) ??
                            'Not available (${apiPoint.anomalyStatus})',
                      ),
                      _observationDetail(
                        'Historical observed LST',
                        apiPoint.observedLstC?.toStringAsFixed(2) ??
                            'Not available',
                      ),
                      _observationDetail(
                        'Coordinates',
                        '${apiPoint.latitude.toStringAsFixed(5)}, '
                            '${apiPoint.longitude.toStringAsFixed(5)}',
                      ),
                      _observationDetail(
                        'Record type',
                        'Model prediction; observed LST shown separately when available',
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Data status: ${observations.length} of ${data.gridPoints} grid points '
            'have a value for the selected layer; $missing have no output for at '
            'least one model and are not filled with estimates. ${data.warnings.join(' ')}',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  List<HeatmapObservation> _apiObservations(
    ApiHeatmapData data,
    DateTime week,
  ) {
    final anomalyAvailable = data.points.any(
      (point) => point.predictedAnomalyC != null,
    );
    final anomaly = _apiLayer == ApiHeatLayer.anomaly && anomalyAvailable;
    return data.points
        .where(
          (point) => anomaly
              ? point.predictedAnomalyC != null
              : point.predictedLstC != null,
        )
        .map(
          (point) => HeatmapObservation(
            id: point.pointId,
            date: week,
            latitude: point.latitude,
            longitude: point.longitude,
            lst: (anomaly ? point.predictedAnomalyC : point.predictedLstC) ?? 0,
          ),
        )
        .toList();
  }

  Widget _buildLoadingState() {
    return UrbanHeatMap(
      height: 360,
      isLoading: true,
      emptyMessage: 'No valid recorded observation locations are available.',
    );
  }

  Widget _buildErrorState(Object error) {
    return UrbanHeatMap(
      height: 360,
      error: error,
      onRetry: _retry,
      emptyMessage: 'No valid recorded observation locations are available.',
    );
  }

  Widget _buildEmptyState() {
    return UrbanHeatMap(
      height: 360,
      emptyMessage: 'No rows with a valid date, coordinate, and numeric lst value are available from malang_climate_pilot.',
    );
  }

  Widget _buildHeatmap(List<HeatmapObservation> observations) {
    final dates =
        observations.map((observation) => observation.dateKey).toSet().toList()
          ..sort((first, second) => second.compareTo(first));
    final selectedDate = dates.contains(_selectedDate)
        ? _selectedDate!
        : dates.first;
    final dateObservations = observations
        .where((observation) => observation.dateKey == selectedDate)
        .toList();
    final selectedObservation = selectHeatmapObservation(
      dateObservations,
      selectedId: _selectedObservationId,
      userLocation: _userLocation,
    )!;
    final earliestDate = dates.last;
    final latestDate = dates.first;
    final mapHeight = (MediaQuery.sizeOf(context).height * 0.48).clamp(
      280.0,
      420.0,
    );

    return InfoCard(
      padding: AppSpacing.cardPaddingAll,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                color: AppColors.accent,
                size: 21,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Stored observation points',
                  style: AppTextStyles.sectionTitle,
                ),
              ),
              Text(
                '${dateObservations.length} points',
                style: AppTextStyles.caption.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Filter by observation date',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          DropdownButton<String>(
            isExpanded: true,
            value: selectedDate,
            items: [
              for (final date in dates)
                DropdownMenuItem(
                  value: date,
                  child: Text(_formatDate(date), style: AppTextStyles.body),
                ),
            ],
            onChanged: (date) {
              if (date == null) return;
              setState(() {
                _selectedDate = date;
                _selectedObservationId = null;
              });
            },
          ),
          const SizedBox(height: AppSpacing.xs),
          UrbanHeatMap(
            key: ValueKey(selectedDate),
            observations: dateObservations,
            userLocation: _userLocation,
            height: mapHeight,
            selectedObservationId: selectedObservation.id,
            onObservationSelected: (observation) {
              setState(() {
                _selectedObservationId = observation.id;
              });
            },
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
                    'Selected observation',
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  _observationDetail(
                    'Date',
                    _formatDate(selectedObservation.dateKey),
                  ),
                  _observationDetail(
                    'Numeric label',
                    '${selectedObservation.lst.toStringAsFixed(2)} (unit unknown)',
                  ),
                  _observationDetail(
                    'NDVI',
                    selectedObservation.ndvi?.toStringAsFixed(3) ??
                        'Not available',
                  ),
                  _observationDetail(
                    'Coordinates',
                    '${selectedObservation.latitude.toStringAsFixed(5)}, '
                        '${selectedObservation.longitude.toStringAsFixed(5)}',
                  ),
                  _observationDetail(
                    'Data source',
                    'Supabase · malang_climate_pilot.lst',
                  ),
                  _observationDetail(
                    'Data status',
                    'Stored observation; unit and provenance unverified',
                  ),
                  _observationDetail(
                    'Record type',
                    'Observation, not prediction',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.md),
          Text(
            'Last observation date: ${_formatDate(latestDate)}. '
            'Available date range: ${_formatDate(earliestDate)} – '
            '${_formatDate(latestDate)}. The surface estimates values between '
            'valid observations using inverse-distance weighting; it is not '
            'directly measured or a prediction.',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _observationDetail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 94,
            child: Text(
              label,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(child: Text(value, style: AppTextStyles.body)),
        ],
      ),
    );
  }

  String _formatDate(String value) {
    final date = DateTime.parse(value);
    return _formatApiDate(date);
  }

  String _formatApiDate(DateTime? value) {
    if (value == null) return 'Not available';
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
    return '${value.day.toString().padLeft(2, '0')} '
        '${months[value.month - 1]} ${value.year}';
  }
}

class _SpatialAnomalyExplainerCard extends StatelessWidget {
  const _SpatialAnomalyExplainerCard();

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: AppSpacing.roundedSm,
        border: Border.all(color: AppColors.border),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.xs,
          ),
          childrenPadding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            0,
            AppSpacing.md,
            AppSpacing.md,
          ),
          leading: const Icon(
            Icons.info_outline_rounded,
            color: Color(0xFF00004D),
            size: 20,
          ),
          title: Text(
            'Understanding Spatial Anomaly',
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          subtitle: Text(
            'Relative difference from the Kota Malang weekly average (°C)',
            style: AppTextStyles.caption.copyWith(
              color: AppColors.textSecondary,
            ),
          ),
          children: [
            Text(
              'Spatial anomaly shows how much the predicted surface temperature '
              'at a grid point differs from the city\'s weekly average.',
              style: AppTextStyles.caption.copyWith(color: AppColors.primary),
            ),
            const SizedBox(height: AppSpacing.xs),
            _anomalyBullet(
              const Color(0xFF1E88E5),
              'Negative anomaly (< 0 °C): cooler than the city weekly average.',
            ),
            _anomalyBullet(
              const Color(0xFF9CA3AF),
              'Zero anomaly (~ 0 °C): approximately equal to the city weekly average.',
            ),
            _anomalyBullet(
              const Color(0xFFE53935),
              'Positive anomaly (> 0 °C): warmer than the city weekly average.',
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'It helps identify locations that are relatively warmer or cooler '
              'than other areas in Kota Malang, even when their absolute '
              'temperatures are similar.',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _anomalyBullet(Color color, String text) {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: AppTextStyles.caption.copyWith(color: AppColors.primary),
            ),
          ),
        ],
      ),
    );
  }
}
