import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_text_styles.dart';
import '../../features/urban_heat/data/models/heatmap_observation.dart';
import '../../features/urban_heat/data/models/urban_heat_api_models.dart';
import '../../features/urban_heat/data/repositories/supabase_heatmap_repository.dart';

const _malangCenter = LatLng(-7.9666, 112.6326);

class UrbanHeatMapPointDetail {
  const UrbanHeatMapPointDetail({
    required this.pointId,
    required this.latitude,
    required this.longitude,
    this.areaName,
    this.model1LstC,
    this.model2AnomalyC,
  });

  final int pointId;
  final double latitude;
  final double longitude;
  final String? areaName;
  final double? model1LstC;
  final double? model2AnomalyC;
}

class UrbanHeatMapMarker {
  const UrbanHeatMapMarker({
    required this.point,
    required this.label,
    required this.title,
    this.description,
    this.color = AppColors.heatHigh,
    this.value,
    this.minimum,
    this.maximum,
    this.pointId,
    this.areaName,
    this.model1LstC,
    this.model2AnomalyC,
  });

  final LatLng point;
  final String label;
  final String title;
  final String? description;
  final Color color;
  final double? value;
  final double? minimum;
  final double? maximum;
  final int? pointId;
  final String? areaName;
  final double? model1LstC;
  final double? model2AnomalyC;
}

/// A numeric model layer value at an exact grid-point coordinate.
/// The map interpolates only this value; it never combines model outputs.
class HeatSurfaceSample {
  const HeatSurfaceSample({
    required this.pointId,
    required this.latitude,
    required this.longitude,
    required this.value,
  });

  final int pointId;
  final double latitude;
  final double longitude;
  final double value;
}

/// Selects one model layer for rasterization and discards invalid records.
List<HeatSurfaceSample> buildHeatSurfaceSamples(
  Iterable<ApiHeatmapPoint> points,
  double? Function(ApiHeatmapPoint point) selectValue,
) => points
    .map((point) {
      final value = selectValue(point);
      if (value == null ||
          !value.isFinite ||
          !UrbanHeatMap.hasValidCoordinate(point.latitude, point.longitude)) {
        return null;
      }
      return HeatSurfaceSample(
        pointId: point.pointId,
        latitude: point.latitude,
        longitude: point.longitude,
        value: value,
      );
    })
    .whereType<HeatSurfaceSample>()
    .toList(growable: false);

class UrbanHeatMap extends StatefulWidget {
  const UrbanHeatMap({
    super.key,
    this.observations = const [],
    this.heatSurfaceSamples,
    this.observationsRepository,
    this.markers = const [],
    this.userLocation,
    this.polygons = const [],
    this.height = 360,
    this.initialCenter,
    this.initialZoom = 12,
    this.minZoom = 10.5,
    this.maxFitZoom = 15,
    this.selectedObservationId,
    this.onObservationSelected,
    this.onMarkerSelected,
    this.pointDetailsById,
    this.selectedLocationInfo,
    this.isLoading = false,
    this.error,
    this.onRetry,
    this.emptyMessage =
        'No verified geographic data is available for this area.',
    this.infoMessage,
    this.gradientColors = const [
      Color(0xFF2563EB),
      Color(0xFF06B6D4),
      Color(0xFF22C55E),
      Color(0xFFFACC15),
      Color(0xFFF97316),
      Color(0xFFEF4444),
    ],
    this.showHeatSurface = true,
    this.compactGridDots = false,
    this.divergingZeroCentered = false,
    this.markerLegend,
    this.colorScaleLabel = 'Stored numeric lst value (unit unknown)',
    this.surfaceDescription,
    this.attribution = '© OpenStreetMap contributors',
    this.polygonFillColor = const Color(0x553B82F6),
    this.polygonBorderColor = const Color(0xFF2563EB),
    this.tileProvider,
    this.tileUrlTemplate = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
  }) : assert(height > 0),
       assert(gradientColors.length >= 2);

  final List<HeatmapObservation> observations;
  /// Optional selected model layer for the heat raster and its legend.
  final List<HeatSurfaceSample>? heatSurfaceSamples;
  final HeatmapObservationRepository? observationsRepository;
  final List<UrbanHeatMapMarker> markers;
  /// Optional device location, drawn as a blue dot separate from grid markers.
  final LatLng? userLocation;
  final List<List<LatLng>> polygons;
  final double height;
  final LatLng? initialCenter;
  final double initialZoom;
  final double minZoom;
  final double maxFitZoom;
  final int? selectedObservationId;
  final ValueChanged<HeatmapObservation>? onObservationSelected;
  final ValueChanged<UrbanHeatMapMarker>? onMarkerSelected;
  final Map<int, UrbanHeatMapPointDetail>? pointDetailsById;
  final Widget? selectedLocationInfo;
  final bool isLoading;
  final Object? error;
  final VoidCallback? onRetry;
  final String emptyMessage;
  final String? infoMessage;
  final List<Color> gradientColors;
  final bool showHeatSurface;
  final bool compactGridDots;
  final bool divergingZeroCentered;
  final Widget? markerLegend;
  final String colorScaleLabel;
  final String? surfaceDescription;
  final String attribution;
  final Color polygonFillColor;
  final Color polygonBorderColor;
  /// Optional tile provider for tests; production uses [NetworkTileProvider].
  final TileProvider? tileProvider;
  final String tileUrlTemplate;

  @visibleForTesting
  static TileProvider? testTileProvider;
  @visibleForTesting
  static String? testTileUrlTemplate;
  @visibleForTesting
  static bool disableMarkerPulseForTests = false;

  static bool hasValidCoordinate(double latitude, double longitude) =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;

  @override
  State<UrbanHeatMap> createState() => _UrbanHeatMapState();
}

class _UrbanHeatMapState extends State<UrbanHeatMap>
    with SingleTickerProviderStateMixin {
  late Future<MemoryImage?> _heatImageFuture;
  late String _heatImageKey;
  List<HeatmapObservation> _loadedObservations = const [];
  Object? _contextError;
  bool _contextLoading = false;
  UrbanHeatMapMarker? _selectedMarker;
  UrbanHeatMapPointDetail? _activePopupDetail;
  late final AnimationController _pulseController;
  final MapController _mapController = MapController();
  double _cameraZoom = 12;

  List<HeatmapObservation> get _validObservations {
    final supplied = widget.observations.isNotEmpty
        ? widget.observations
        : _loadedObservations;
    final valid = supplied.where(
      (observation) =>
          observation.lst.isFinite &&
          UrbanHeatMap.hasValidCoordinate(
            observation.latitude,
            observation.longitude,
          ),
    );
    if (widget.observations.isNotEmpty || valid.isEmpty) {
      return valid.toList(growable: false);
    }

    final latestDate = valid
        .map((item) => item.dateKey)
        .reduce(
          (first, second) => first.compareTo(second) >= 0 ? first : second,
        );
    return valid
        .where((observation) => observation.dateKey == latestDate)
        .toList(growable: false);
  }

  List<HeatSurfaceSample> get _validHeatSurfaceSamples {
    final samples = widget.heatSurfaceSamples ??
        _validObservations
            .map(
              (observation) => HeatSurfaceSample(
                pointId: observation.id,
                latitude: observation.latitude,
                longitude: observation.longitude,
                value: observation.lst,
              ),
            )
            .toList(growable: false);
    return samples
        .where(
          (sample) =>
              sample.value.isFinite &&
              UrbanHeatMap.hasValidCoordinate(
                sample.latitude,
                sample.longitude,
              ),
        )
        .toList(growable: false);
  }

  List<UrbanHeatMapMarker> get _validMarkers => widget.markers
      .where(
        (marker) => UrbanHeatMap.hasValidCoordinate(
          marker.point.latitude,
          marker.point.longitude,
        ),
      )
      .toList(growable: false);

  double get _currentZoom => _cameraZoom;

  Map<String, List<HeatmapObservation>> get _observationGroups {
    final grouped = <String, List<HeatmapObservation>>{};
    for (final observation in _validObservations) {
      final key = '${observation.latitude},${observation.longitude}';
      grouped.putIfAbsent(key, () => []).add(observation);
    }
    return grouped;
  }

  List<List<LatLng>> get _validPolygons => widget.polygons
      .where(
        (polygon) =>
            polygon.length >= 3 &&
            polygon.every(
              (point) => UrbanHeatMap.hasValidCoordinate(
                point.latitude,
                point.longitude,
              ),
            ),
      )
      .toList(growable: false);

  @override
  void initState() {
    super.initState();
    _cameraZoom = widget.initialZoom;
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    );
    if (!UrbanHeatMap.disableMarkerPulseForTests) {
      _pulseController.repeat();
    }
    _contextLoading =
        widget.observations.isEmpty && widget.observationsRepository != null;
    _updateHeatImage();
    if (_contextLoading) _loadContextObservations();
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant UrbanHeatMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.observationsRepository != widget.observationsRepository) {
      _loadedObservations = const [];
      _contextLoading =
          widget.observations.isEmpty && widget.observationsRepository != null;
      _contextError = null;
      if (_contextLoading) _loadContextObservations();
    }
    final nextKey = _imageKey;
    if (nextKey != _heatImageKey) _updateHeatImage();
  }

  Future<void> _loadContextObservations() async {
    try {
      final observations = await widget.observationsRepository!
          .getObservations();
      if (!mounted) return;
      setState(() {
        _loadedObservations = observations;
        _contextLoading = false;
        _contextError = null;
        _updateHeatImage();
      });
    } catch (error) {
      debugPrint('Unable to load contextual heatmap observations: $error');
      if (!mounted) return;
      setState(() {
        _contextLoading = false;
        _contextError = error;
      });
    }
  }

  void _retryContextObservations() {
    final repository = widget.observationsRepository;
    if (repository is CachedHeatmapObservationRepository) {
      repository.invalidate();
    }
    setState(() {
      _contextLoading = repository != null;
      _contextError = null;
      _loadedObservations = const [];
      _updateHeatImage();
    });
    if (repository != null) _loadContextObservations();
  }

  String get _imageKey {
    final samples = _validHeatSurfaceSamples;
    return '${widget.showHeatSurface}|'
        '${widget.gradientColors.map((color) => color.toARGB32()).join(',')}|'
        '${samples.map((item) => '${item.latitude},${item.longitude},${item.value}').join(';')}';
  }

  void _updateHeatImage() {
    _heatImageKey = _imageKey;
    _heatImageFuture = _createHeatImage();
  }

  Future<MemoryImage?> _createHeatImage() async {
    final samples = _validHeatSurfaceSamples;
    final uniqueLocations = samples
        .map((item) => '${item.latitude},${item.longitude}')
        .toSet();
    if (!widget.showHeatSurface || uniqueLocations.length < 2) return null;

    final bounds = _expandedBounds(
      samples
          .map((item) => LatLng(item.latitude, item.longitude))
          .toList(),
    );
    final rasterSamples = _sampleHeatSurfaceSamples(samples, 180);
    final rawMinimum = samples
        .map((item) => item.value)
        .reduce(math.min)
        .toDouble();
    final rawMaximum = samples
        .map((item) => item.value)
        .reduce(math.max)
        .toDouble();
    final (minimum, maximum) = _effectiveRange(rawMinimum, rawMaximum);
    final pixels = await compute(renderUrbanHeatSurfacePixels, {
      'samples': rasterSamples,
      'bounds': [bounds.west, bounds.east, bounds.south, bounds.north],
      'range': [minimum, maximum],
      'colors': widget.gradientColors.map((color) => color.toARGB32()).toList(),
    });
    final height = _rasterHeight(bounds, 180);
    final image = await _decodePixels(pixels, 180, height);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (bytes == null) {
      throw StateError('Unable to encode the estimated heat surface.');
    }
    return MemoryImage(bytes.buffer.asUint8List());
  }

  Future<ui.Image> _decodePixels(
    Uint8List pixels,
    int width,
    int height,
  ) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: width,
      height: height,
      pixelFormat: ui.PixelFormat.rgba8888,
    );
    final codec = await descriptor.instantiateCodec();
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final observations = _validObservations;
    final heatSurfaceSamples = _validHeatSurfaceSamples;
    final markers = _validMarkers;
    final polygons = _validPolygons;
    final coordinates = <LatLng>[
      ...observations.map((item) => LatLng(item.latitude, item.longitude)),
      ...markers.map((item) => item.point),
      ...polygons.expand((polygon) => polygon),
    ];
    final cameraBounds = coordinates.isEmpty
        ? null
        : _expandedBounds(coordinates);
    final heatBounds = heatSurfaceSamples.length < 2
        ? null
        : _expandedBounds(
            heatSurfaceSamples
                .map((item) => LatLng(item.latitude, item.longitude))
                .toList(),
          );
    final cameraKey = cameraBounds == null
        ? 'malang'
        : '${cameraBounds.southWest.latitude},${cameraBounds.southWest.longitude},'
              '${cameraBounds.northEast.latitude},${cameraBounds.northEast.longitude}';
    final rawMinimum = heatSurfaceSamples.isEmpty
        ? null
        : heatSurfaceSamples.map((item) => item.value).reduce(math.min);
    final rawMaximum = heatSurfaceSamples.isEmpty
        ? null
        : heatSurfaceSamples.map((item) => item.value).reduce(math.max);
    final effectiveRange = (rawMinimum != null && rawMaximum != null)
        ? _effectiveRange(rawMinimum, rawMaximum)
        : null;
    final minimum = effectiveRange?.$1;
    final maximum = effectiveRange?.$2;
    final selectedObservation = observations
        .cast<HeatmapObservation?>()
        .firstWhere(
          (item) => item?.id == widget.selectedObservationId,
          orElse: () => null,
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: AppSpacing.roundedMd,
          child: SizedBox(
            height: widget.height,
            child: FutureBuilder<MemoryImage?>(
              future: _heatImageFuture,
              builder: (context, snapshot) {
                return Stack(
                  children: [
                    FlutterMap(
                      key: ValueKey(cameraKey),
                      mapController: _mapController,
                      options: MapOptions(
                        initialCenter:
                            widget.initialCenter ??
                            cameraBounds?.center ??
                            _malangCenter,
                        initialZoom: widget.initialZoom,
                        initialCameraFit:
                            widget.initialCenter == null && cameraBounds != null
                            ? CameraFit.bounds(
                                bounds: cameraBounds,
                                padding: const EdgeInsets.all(16),
                                maxZoom: widget.maxFitZoom,
                              )
                            : null,
                        maxZoom: 19,
                        minZoom: widget.minZoom,
                        onTap: (_, _) {
                          if (_activePopupDetail != null ||
                              _selectedMarker != null) {
                            setState(() {
                              _activePopupDetail = null;
                              _selectedMarker = null;
                            });
                          }
                        },
                        onMapEvent: (event) {
                          final zoom = event.camera.zoom;
                          if (_cameraZoom == zoom) return;
                          if (!mounted) return;
                          setState(() => _cameraZoom = zoom);
                        },
                      ),
                      children: [
                        TileLayer(
                          urlTemplate: UrbanHeatMap.testTileUrlTemplate ??
                              widget.tileUrlTemplate,
                          userAgentPackageName: 'com.example.urbanheat_ai',
                          tileProvider: widget.tileProvider ??
                              UrbanHeatMap.testTileProvider ??
                              NetworkTileProvider(
                                cachingProvider:
                                    const DisabledMapCachingProvider(),
                              ),
                        ),
                        if (snapshot.data != null)
                          OverlayImageLayer(
                            overlayImages: [
                              OverlayImage(
                                imageProvider: snapshot.data!,
                                bounds: heatBounds!,
                                opacity: 0.92,
                                filterQuality: FilterQuality.high,
                              ),
                            ],
                          ),
                        if (polygons.isNotEmpty)
                          PolygonLayer(
                            polygons: [
                              for (final points in polygons)
                                Polygon(
                                  points: points,
                                  color: widget.polygonFillColor,
                                  borderColor: widget.polygonBorderColor,
                                  borderStrokeWidth: 2,
                                ),
                            ],
                          ),
                        if (widget.userLocation != null &&
                            UrbanHeatMap.hasValidCoordinate(
                              widget.userLocation!.latitude,
                              widget.userLocation!.longitude,
                            ))
                          MarkerLayer(
                            markers: [
                              _userLocationMarker(widget.userLocation!),
                            ],
                          ),
                        if (observations.isNotEmpty)
                          MarkerLayer(
                            markers: [
                              for (final group in _observationGroups.values)
                                _observationMarker(group, minimum!, maximum!),
                            ],
                          ),
                        if (markers.isNotEmpty)
                          MarkerLayer(
                            markers: markers.map(_customMarker).toList(),
                          ),
                        RichAttributionWidget(
                          attributions: [
                            TextSourceAttribution(widget.attribution),
                          ],
                        ),
                      ],
                    ),
                    if (_activePopupDetail != null)
                      Positioned(
                        left: AppSpacing.xs,
                        right: AppSpacing.xs,
                        bottom: AppSpacing.xs,
                        child: Align(
                          alignment: Alignment.bottomLeft,
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: _GridPointPopupCard(
                              detail: _activePopupDetail!,
                              onClose: () =>
                                  setState(() => _activePopupDetail = null),
                            ),
                          ),
                        ),
                      ),
                    if (snapshot.hasError)
                      Positioned(
                        left: AppSpacing.xs,
                        right: AppSpacing.xs,
                        bottom: AppSpacing.xs,
                        child: _buildNotice(
                          'The estimated heat surface could not be generated. The geographic map and observation markers remain available.',
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        if (_noticeMessage() != null) _buildNotice(_noticeMessage()!),
        if (minimum != null && maximum != null) ...[
          const SizedBox(height: AppSpacing.md),
          _buildLegend(minimum, maximum),
          if (widget.showHeatSurface) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              snapshotSurfaceLabel,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
        if (widget.markerLegend != null) ...[
          const SizedBox(height: AppSpacing.md),
          widget.markerLegend!,
        ],
        if (widget.selectedLocationInfo != null) ...[
          const SizedBox(height: AppSpacing.md),
          widget.selectedLocationInfo!,
        ] else if (selectedObservation != null) ...[
          const SizedBox(height: AppSpacing.md),
          _defaultObservationInfo(selectedObservation),
        ] else if (_selectedMarker != null) ...[
          const SizedBox(height: AppSpacing.md),
          _markerInfo(_selectedMarker!),
        ],
      ],
    );
  }

  String get snapshotSurfaceLabel {
    if (_validHeatSurfaceSamples
            .map((item) => '${item.latitude},${item.longitude}')
            .toSet()
            .length <
        2) {
      return 'A surface estimate needs at least two distinct recorded locations.';
    }
    return widget.surfaceDescription ??
        'Estimated IDW surface from recorded points; colors use the exact visible numeric range. Pixels are estimates, not measurements; units and provenance are unverified.';
  }

  static const Color _unifiedMarkerNavy = Color(0xFF00004D);

  Marker _userLocationMarker(LatLng location) => Marker(
    point: location,
    width: 28,
    height: 28,
    alignment: Alignment.center,
    child: Semantics(
      label: 'Your location',
      child: IgnorePointer(
        child: Center(
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: const Color(0xFF2563EB),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.5),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x552563EB),
                  blurRadius: 8,
                  spreadRadius: 2,
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Marker _observationMarker(
    List<HeatmapObservation> locationRecords,
    double minimum,
    double maximum,
  ) {
    final observation = locationRecords.firstWhere(
      (item) => item.id == widget.selectedObservationId,
      orElse: () => locationRecords.first,
    );
    final selected = observation.id == widget.selectedObservationId;
    final zoom = _currentZoom;
    if (widget.compactGridDots) {
      final dotSize = (7.0 + (zoom - 11.0) * 1.6).clamp(6.5, 13.0);
      final hitSize = math.max(dotSize + 10.0, 22.0);
      return Marker(
        point: LatLng(observation.latitude, observation.longitude),
        width: hitSize,
        height: hitSize,
        alignment: Alignment.center,
        child: Semantics(
          button: true,
          label:
              '${locationRecords.length} observation record(s) at this location',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              final detail = widget.pointDetailsById?[observation.id] ??
                  UrbanHeatMapPointDetail(
                    pointId: observation.id,
                    latitude: observation.latitude,
                    longitude: observation.longitude,
                    model1LstC: widget.divergingZeroCentered
                        ? null
                        : observation.lst,
                    model2AnomalyC: widget.divergingZeroCentered
                        ? observation.lst
                        : null,
                  );
              setState(() => _activePopupDetail = detail);
              widget.onObservationSelected?.call(observation);
            },
            child: Center(
              child: Container(
                width: selected ? dotSize + 4 : dotSize,
                height: selected ? dotSize + 4 : dotSize,
                decoration: BoxDecoration(
                  color: _unifiedMarkerNavy.withValues(
                    alpha: selected ? 0.96 : 0.72,
                  ),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white.withValues(alpha: selected ? 1.0 : 0.85),
                    width: selected ? 2.0 : 1.2,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final pinSize = (18 + (zoom - 10) * 0.9).clamp(14.0, 24.0);
    final pulseSize = (pinSize * 2.6).clamp(30.0, 62.0);
    final label = locationRecords.length > 1 ? '${locationRecords.length}' : '';
    return Marker(
      point: LatLng(observation.latitude, observation.longitude),
      width: pulseSize,
      height: pulseSize + pinSize * 1.5,
      alignment: Alignment.bottomCenter,
      child: Semantics(
        button: true,
        label:
            '${locationRecords.length} observation record(s) at this location',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onObservationSelected == null
              ? null
              : () => widget.onObservationSelected!(observation),
          child: AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) => _PinMarkerGraphic(
              color: _unifiedMarkerNavy,
              label: label,
              showLabel: label.isNotEmpty,
              pinSize: pinSize,
              labelFontSize: 8,
              pulseSize: pulseSize,
              progress: _pulseController.value,
              selected: selected,
            ),
          ),
        ),
      ),
    );
  }

  Marker _customMarker(UrbanHeatMapMarker marker) {
    final zoom = _currentZoom;
    final pinSize = (20 + (zoom - 10) * 1.1).clamp(16.0, 28.0);
    final labelFont = (9 + (zoom - 10) * 0.4).clamp(8.0, 11.0);
    final pulseSize = (pinSize * 2.8).clamp(34.0, 72.0);
    final showLabel =
        marker.label.isNotEmpty && (zoom >= 12.5 || marker.label.length <= 2);
    return Marker(
      point: marker.point,
      width: pulseSize,
      height: pulseSize + pinSize * 1.5,
      alignment: Alignment.bottomCenter,
      child: Semantics(
        button: true,
        label: marker.title,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            final pid = marker.pointId;
            final mappedDetail = pid == null ? null : widget.pointDetailsById?[pid];
            final detail = mappedDetail ??
                UrbanHeatMapPointDetail(
                  pointId: pid ?? 0,
                  latitude: marker.point.latitude,
                  longitude: marker.point.longitude,
                  areaName: marker.areaName,
                  model1LstC: marker.model1LstC ?? marker.value,
                  model2AnomalyC: marker.model2AnomalyC,
                );
            setState(() {
              _selectedMarker = marker;
              _activePopupDetail = detail;
            });
            widget.onMarkerSelected?.call(marker);
          },
          child: AnimatedBuilder(
            animation: _pulseController,
            builder: (context, _) => _PinMarkerGraphic(
              color: _unifiedMarkerNavy,
              label: marker.label,
              showLabel: showLabel,
              pinSize: pinSize,
              labelFontSize: labelFont,
              pulseSize: pulseSize,
              progress: _pulseController.value,
              selected: _selectedMarker == marker,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLegend(double minimum, double maximum) {
    final colorCount = widget.gradientColors.length;
    final stops = [
      for (var i = 0; i < colorCount; i++) i / (colorCount - 1),
    ];
    final unitSuffix = widget.colorScaleLabel.contains('°C') ? ' °C' : '';
    final minimumLabel = widget.divergingZeroCentered
        ? '${minimum.toStringAsFixed(2)}$unitSuffix · Cooler'
        : '${minimum.toStringAsFixed(2)}$unitSuffix · Lower';
    final meanLabel = '0.00$unitSuffix · Mean';
    final maximumLabel = widget.divergingZeroCentered
        ? '+${maximum.toStringAsFixed(2)}$unitSuffix · Warmer'
        : '${maximum.toStringAsFixed(2)}$unitSuffix · Higher';
    final tickStyle = AppTextStyles.caption.copyWith(
      color: AppColors.textSecondary,
      fontSize: 11,
      height: 1.3,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.colorScaleLabel,
          style: AppTextStyles.caption,
          softWrap: true,
        ),
        const SizedBox(height: AppSpacing.xs),
        ClipRRect(
          borderRadius: BorderRadius.circular(7),
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                stops: stops,
                colors: widget.gradientColors,
              ),
            ),
            child: const SizedBox(width: double.infinity, height: 14),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        LayoutBuilder(
          builder: (context, constraints) {
            final narrow = constraints.maxWidth < 360;

            if (widget.divergingZeroCentered && narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Text(
                          minimumLabel,
                          style: tickStyle,
                          softWrap: true,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Expanded(
                        child: Text(
                          maximumLabel,
                          style: tickStyle,
                          textAlign: TextAlign.end,
                          softWrap: true,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    meanLabel,
                    style: tickStyle,
                    textAlign: TextAlign.center,
                    softWrap: true,
                  ),
                ],
              );
            }

            if (widget.divergingZeroCentered) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      minimumLabel,
                      style: tickStyle,
                      softWrap: true,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      meanLabel,
                      style: tickStyle,
                      textAlign: TextAlign.center,
                      softWrap: true,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      maximumLabel,
                      style: tickStyle,
                      textAlign: TextAlign.end,
                      softWrap: true,
                    ),
                  ),
                ],
              );
            }

            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(minimumLabel, style: tickStyle, softWrap: true),
                  const SizedBox(height: 2),
                  Text(
                    maximumLabel,
                    style: tickStyle,
                    textAlign: TextAlign.right,
                    softWrap: true,
                  ),
                ],
              );
            }

            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    minimumLabel,
                    style: tickStyle,
                    softWrap: true,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    maximumLabel,
                    style: tickStyle,
                    textAlign: TextAlign.end,
                    softWrap: true,
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  (double, double) _effectiveRange(double rawMinimum, double rawMaximum) {
    if (!widget.divergingZeroCentered) {
      return (rawMinimum, rawMaximum);
    }
    final maxAbs = math.max(rawMinimum.abs(), rawMaximum.abs());
    final bound = maxAbs == 0 ? 1.0 : maxAbs;
    return (-bound, bound);
  }

  Widget _defaultObservationInfo(HeatmapObservation observation) => Container(
    padding: AppSpacing.cardPaddingAll,
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: AppSpacing.roundedSm,
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Selected observation', style: AppTextStyles.body),
        const SizedBox(height: AppSpacing.xs),
        Text(
          'Record ${observation.id} · ${observation.lst.toStringAsFixed(2)} (unit unknown)',
          style: AppTextStyles.caption,
        ),
        Text(
          '${observation.latitude.toStringAsFixed(5)}, ${observation.longitude.toStringAsFixed(5)}',
          style: AppTextStyles.caption,
        ),
      ],
    ),
  );

  Widget _markerInfo(UrbanHeatMapMarker marker) => Container(
    padding: AppSpacing.cardPaddingAll,
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: AppSpacing.roundedSm,
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(marker.title, style: AppTextStyles.body),
        if (marker.description != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text(marker.description!, style: AppTextStyles.caption),
        ],
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${marker.point.latitude.toStringAsFixed(5)}, ${marker.point.longitude.toStringAsFixed(5)}',
          style: AppTextStyles.caption,
        ),
      ],
    ),
  );

  String? _noticeMessage() {
    final observations = _validObservations;
    if (widget.error != null || _contextError != null) {
      return 'Observation context could not be loaded.';
    }
    if (widget.isLoading || _contextLoading) {
      return 'Loading recorded observation context…';
    }
    if (observations.isEmpty &&
        widget.markers.isEmpty &&
        widget.polygons.isEmpty) {
      return widget.emptyMessage;
    }
    return widget.infoMessage;
  }

  Widget _buildNotice(String message) => Container(
    margin: const EdgeInsets.only(top: AppSpacing.sm),
    padding: const EdgeInsets.symmetric(
      horizontal: AppSpacing.sm,
      vertical: AppSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: AppSpacing.roundedSm,
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.isLoading || _contextLoading)
          const SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        else
          Icon(
            widget.error != null || _contextError != null
                ? Icons.cloud_off_outlined
                : Icons.info_outline_rounded,
            size: 18,
            color: widget.error != null || _contextError != null
                ? AppColors.heatHigh
                : AppColors.textSecondary,
          ),
        const SizedBox(width: AppSpacing.xs),
        Expanded(child: Text(message, style: AppTextStyles.caption)),
        if ((widget.error != null || _contextError != null) &&
            (widget.onRetry != null || widget.observationsRepository != null))
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Retry',
            onPressed:
                widget.onRetry ??
                (widget.observationsRepository == null
                    ? null
                    : _retryContextObservations),
            icon: const Icon(Icons.refresh_rounded, size: 18),
          ),
      ],
    ),
  );

}

LatLngBounds _expandedBounds(List<LatLng> coordinates) {
  var south = coordinates.map((point) => point.latitude).reduce(math.min);
  var north = coordinates.map((point) => point.latitude).reduce(math.max);
  var west = coordinates.map((point) => point.longitude).reduce(math.min);
  var east = coordinates.map((point) => point.longitude).reduce(math.max);
  final latitudePadding = math.max((north - south) * 0.06, 0.002);
  final longitudePadding = math.max((east - west) * 0.06, 0.002);
  south = (south - latitudePadding).clamp(-85.0, 85.0);
  north = (north + latitudePadding).clamp(-85.0, 85.0);
  west = (west - longitudePadding).clamp(-180.0, 180.0);
  east = (east + longitudePadding).clamp(-180.0, 180.0);
  return LatLngBounds(LatLng(south, west), LatLng(north, east));
}

double _mercatorY(double latitude) {
  final radians = latitude * math.pi / 180;
  return math.log(math.tan(math.pi / 4 + radians / 2));
}

List<List<double>> _sampleHeatSurfaceSamples(
  List<HeatSurfaceSample> samples,
  int limit,
) {
  final points = samples
      .map((sample) => [sample.latitude, sample.longitude, sample.value])
      .toList(growable: false);
  if (points.length <= limit) return points;
  final step = (points.length - 1) / (limit - 1);
  final sampled = List.generate(limit, (index) => points[(index * step).round()]);
  for (final extreme in [
    points.reduce((a, b) => a[2] <= b[2] ? a : b),
    points.reduce((a, b) => a[2] >= b[2] ? a : b),
  ]) {
    if (!sampled.contains(extreme)) sampled.add(extreme);
  }
  return sampled;
}

int _rasterHeight(LatLngBounds bounds, int width) {
  final westX = bounds.west * math.pi / 180;
  final eastX = bounds.east * math.pi / 180;
  final verticalSpan = (_mercatorY(bounds.north) - _mercatorY(bounds.south))
      .abs();
  return (width * verticalSpan / (eastX - westX)).round().clamp(72, 360);
}

@visibleForTesting
Uint8List renderUrbanHeatSurfacePixels(Map<String, Object> input) {
  final samples = (input['samples']! as List)
      .cast<List>()
      .map(
        (sample) =>
            sample.cast<num>().map((value) => value.toDouble()).toList(),
      )
      .toList(growable: false);
  if (samples.length < 2) return Uint8List(180 * 72 * 4);
  final bounds = (input['bounds']! as List)
      .cast<num>()
      .map((value) => value.toDouble())
      .toList(growable: false);
  final colorValues = (input['colors']! as List).cast<int>();
  const width = 180;
  const earthRadiusMeters = 6371008.8;
  final west = bounds[0];
  final east = bounds[1];
  final southY = _mercatorY(bounds[2]);
  final northY = _mercatorY(bounds[3]);
  final westX = west * math.pi / 180;
  final eastX = east * math.pi / 180;
  final height = (width * (northY - southY).abs() / (eastX - westX))
      .round()
      .clamp(72, 360);
  final referenceLatitude =
      samples
          .map((sample) => sample[0])
          .reduce((first, second) => first + second) /
      samples.length;
  final groundScale =
      earthRadiusMeters * math.cos(referenceLatitude * math.pi / 180);
  final projectedSamples = samples
      .map((sample) {
        final latitude = sample[0].clamp(-85.0, 85.0);
        final longitude = sample[1];
        return [
          longitude * math.pi / 180 * groundScale,
          _mercatorY(latitude) * groundScale,
          sample[2],
        ];
      })
      .toList(growable: false);
  final nearestNeighborDistances = <double>[];
  for (var index = 0; index < projectedSamples.length; index++) {
    var nearest = double.infinity;
    for (var other = 0; other < projectedSamples.length; other++) {
      if (other == index) continue;
      final dx = projectedSamples[index][0] - projectedSamples[other][0];
      final dy = projectedSamples[index][1] - projectedSamples[other][1];
      nearest = math.min(nearest, math.sqrt(dx * dx + dy * dy));
    }
    if (nearest.isFinite) nearestNeighborDistances.add(nearest);
  }
  nearestNeighborDistances.sort();
  final medianNearestNeighborDistance =
      nearestNeighborDistances[nearestNeighborDistances.length ~/ 2];
  final supportRadius = medianNearestNeighborDistance * 2;
  if (!supportRadius.isFinite || supportRadius <= 0) {
    return Uint8List(width * height * 4);
  }
  final range = (input['range']! as List).cast<num>();
  final minimum = range[0].toDouble();
  final maximum = range[1].toDouble();
  final pixels = Uint8List(width * height * 4);

  for (var y = 0; y < height; y++) {
    final normalizedY = y / (height - 1);
    final projectedY = (northY - normalizedY * (northY - southY)) * groundScale;
    for (var x = 0; x < width; x++) {
      final normalizedX = x / (width - 1);
      final projectedX = (westX + normalizedX * (eastX - westX)) * groundScale;
      var weightedValue = 0.0;
      var totalWeight = 0.0;
      var nearestDistance = double.infinity;
      for (final sample in projectedSamples) {
        final dx = projectedX - sample[0];
        final dy = projectedY - sample[1];
        final distanceSquared = dx * dx + dy * dy;
        final distance = math.sqrt(distanceSquared);
        nearestDistance = math.min(nearestDistance, distance);
        if (distance < 1) {
          weightedValue = sample[2];
          totalWeight = 1;
          break;
        }
        final weight = 1 / math.max(distanceSquared, 1);
        weightedValue += sample[2] * weight;
        totalWeight += weight;
      }
      if (nearestDistance >= supportRadius) continue;
      final value = weightedValue / totalWeight;
      final fraction = maximum == minimum
          ? 0.5
          : ((value - minimum) / (maximum - minimum)).clamp(0.0, 1.0);
      final colorPosition = fraction * (colorValues.length - 1);
      final colorIndex = colorPosition.floor().clamp(0, colorValues.length - 2);
      final color = Color.lerp(
        Color(colorValues[colorIndex]),
        Color(colorValues[colorIndex + 1]),
        colorPosition - colorIndex,
      )!;
      final offset = (y * width + x) * 4;
      final argb = color.toARGB32();
      pixels[offset] = (argb >> 16) & 0xFF;
      pixels[offset + 1] = (argb >> 8) & 0xFF;
      pixels[offset + 2] = argb & 0xFF;
      final fadeStart = supportRadius * 0.65;
      final fade =
          ((supportRadius - nearestDistance) / (supportRadius - fadeStart))
              .clamp(0.0, 1.0);
      final smoothFade = fade * fade * (3 - 2 * fade);
      pixels[offset + 3] = (190 * smoothFade).round();
    }
  }
  return pixels;
}
class _PinMarkerGraphic extends StatelessWidget {
  const _PinMarkerGraphic({
    required this.color,
    required this.label,
    required this.showLabel,
    required this.pinSize,
    required this.labelFontSize,
    required this.pulseSize,
    required this.progress,
    required this.selected,
  });

  final Color color;
  final String label;
  final bool showLabel;
  final double pinSize;
  final double labelFontSize;
  final double pulseSize;
  final double progress;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final pin = Icons.location_pin;
    return SizedBox(
      width: pulseSize,
      height: pulseSize + pinSize * 1.5,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned(
            bottom: pinSize * 0.2,
            width: pulseSize,
            height: pulseSize,
            child: IgnorePointer(
              child: CustomPaint(
                painter: _PulseRingPainter(color: color, progress: progress),
              ),
            ),
          ),
          Positioned(
            bottom: 0,
            child: Container(
              decoration: selected
                  ? BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: color.withValues(alpha: 0.35),
                          blurRadius: 10,
                          spreadRadius: 1,
                        ),
                      ],
                    )
                  : null,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Icon(
                    pin,
                    size: pinSize * 1.62,
                    color: Colors.white,
                    shadows: const [
                      Shadow(
                        color: Colors.black38,
                        blurRadius: 6,
                        offset: Offset(0, 2),
                      ),
                    ],
                  ),
                  Icon(
                    pin,
                    size: pinSize * 1.46,
                    color: color,
                  ),
                  Padding(
                    padding: EdgeInsets.only(bottom: pinSize * 0.34),
                    child: showLabel
                        ? Text(
                            label,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: labelFontSize,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          )
                        : Container(
                            width: (pinSize * 0.34).clamp(5.0, 9.0),
                            height: (pinSize * 0.34).clamp(5.0, 9.0),
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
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

class _PulseRingPainter extends CustomPainter {
  const _PulseRingPainter({required this.color, required this.progress});
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final maxRadius = size.width / 2;
    for (var i = 0; i < 2; i++) {
      final t = (progress + i * 0.5) % 1.0;
      final radius = maxRadius * (0.25 + t * 0.75);
      final alpha = (1 - t) * 0.28;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: alpha.clamp(0.0, 0.35));
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _PulseRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}


class _GridPointPopupCard extends StatelessWidget {
  const _GridPointPopupCard({required this.detail, required this.onClose});

  final UrbanHeatMapPointDetail detail;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final areaLabel =
        (detail.areaName != null && detail.areaName!.trim().isNotEmpty)
        ? detail.areaName!
        : 'Area name unavailable';
    final lstText =
        (detail.model1LstC != null && detail.model1LstC!.isFinite)
        ? '${detail.model1LstC!.toStringAsFixed(2)} °C'
        : 'Data unavailable';
    final anomalyText =
        (detail.model2AnomalyC != null && detail.model2AnomalyC!.isFinite)
        ? '${detail.model2AnomalyC! >= 0 ? '+' : ''}${detail.model2AnomalyC!.toStringAsFixed(2)} °C'
        : 'Data unavailable';

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surface.withValues(alpha: 0.96),
          borderRadius: AppSpacing.roundedSm,
          border: Border.all(color: AppColors.border),
          boxShadow: const [
            BoxShadow(
              color: Color(0x2600004D),
              blurRadius: 10,
              offset: Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    detail.pointId > 0
                        ? 'Grid Point #${detail.pointId}'
                        : 'Selected Grid Point',
                    style: AppTextStyles.body.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                InkWell(
                  onTap: onClose,
                  borderRadius: AppSpacing.roundedFull,
                  child: const Padding(
                    padding: EdgeInsets.all(2),
                    child: Icon(
                      Icons.close_rounded,
                      size: 16,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            Text(
              areaLabel,
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Text(
              'Coords: ${detail.latitude.toStringAsFixed(5)}, ${detail.longitude.toStringAsFixed(5)}',
              style: AppTextStyles.caption,
            ),
            Text(
              'Model 1 LST (Absolute): $lstText',
              style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
            ),
            Text(
              'Model 2 Anomaly (Relative): $anomalyText',
              style: AppTextStyles.caption.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
