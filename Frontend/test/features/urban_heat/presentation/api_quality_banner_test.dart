import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:urbanheat_ai/features/urban_heat/data/models/urban_heat_api_models.dart';
import 'package:urbanheat_ai/features/urban_heat/presentation/widgets/api_quality_banner.dart';

void main() {
  testWidgets('renders incomplete week warning', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ApiQualityBanner(
            quality: ApiQualityMetadata(
              status: 'incomplete',
              evaluationStatus: 'outside_evaluated_holdout',
              periodStart: null,
              periodEnd: null,
              week: DateTime(2026, 10, 5),
              isFullWeek: false,
              labelValid: true,
              nRealDays: 5,
              datasetVersionCode: 'v1',
            ),
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Data for this period is incomplete. '
        'This period is outside the model evaluation range.',
      ),
      findsOneWidget,
    );
    expect(find.text('Week of 2026-10-05'), findsOneWidget);
    expect(find.textContaining('v1'), findsNothing);
    expect(find.textContaining('Not Validated'), findsNothing);
  });

  testWidgets('renders invalid label warning', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: ApiQualityBanner(
            quality: ApiQualityMetadata(
              status: 'invalid_label',
              evaluationStatus: 'evaluated_holdout',
              periodStart: null,
              periodEnd: null,
              isFullWeek: true,
              labelValid: false,
              nRealDays: 1,
            ),
          ),
        ),
      ),
    );

    expect(
      find.text(
        'Historical values for this period are not eligible for evaluation.',
      ),
      findsOneWidget,
    );
  });
}
