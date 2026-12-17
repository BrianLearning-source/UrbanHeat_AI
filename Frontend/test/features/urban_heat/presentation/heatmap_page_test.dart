import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/heatmap_observation.dart';
import 'package:urbanheat_ai/features/urban_heat/data/repositories/supabase_heatmap_repository.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/pages/heatmap_page.dart';
import 'package:urbanheat_ai/shared/widgets/urban_heat_map.dart';

import '../../../support/test_blank_tile_provider.dart';

void main() {
  setUp(() { UrbanHeatMap.testTileProvider = TestBlankTileProvider(); UrbanHeatMap.testTileUrlTemplate = testBlankTileUrlTemplate; });
  tearDown(() { UrbanHeatMap.testTileProvider = null; UrbanHeatMap.testTileUrlTemplate = null; });
  testWidgets('shows an honest point map for stored Supabase observations', (
    tester,
  ) async {
    final repository = _FakeHeatmapRepository([
      HeatmapObservation(
        id: 1,
        date: DateTime.utc(2024, 6, 8),
        latitude: -7.95,
        longitude: 112.63,
        lst: 31.7,
      ),
    ]);

    await tester.pumpWidget(
      MaterialApp(home: HeatmapPage(repository: repository)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Stored observation points'), findsOneWidget);
    expect(find.text('Recorded value'), findsOneWidget);
    expect(find.text('31.70 (unit not provided)'), findsOneWidget);
    expect(find.textContaining('malang_climate_pilot'), findsNothing);
    expect(find.text('Observation, not prediction'), findsOneWidget);
    expect(
      find.textContaining('Last observation date: 08 Jun 2024.'),
      findsOneWidget,
    );
    expect(find.textContaining('°C'), findsNothing);
  });

  testWidgets('keeps the geographic base map when no rows are available', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: HeatmapPage(repository: _FakeHeatmapRepository([]))),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      find.textContaining(
        'No recorded observations with a valid date and location are available.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('malang_climate_pilot'), findsNothing);
    expect(find.byType(FlutterMap), findsOneWidget);
  });
}

class _FakeHeatmapRepository implements HeatmapObservationRepository {
  const _FakeHeatmapRepository(this.observations);

  final List<HeatmapObservation> observations;

  @override
  Future<List<HeatmapObservation>> getObservations() async => observations;
}
