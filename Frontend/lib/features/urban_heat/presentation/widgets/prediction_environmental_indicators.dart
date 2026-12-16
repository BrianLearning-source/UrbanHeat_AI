import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/section_title.dart';

class PredictionEnvironmentalIndicators extends StatelessWidget {
  const PredictionEnvironmentalIndicators({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.featureValues,
  });

  final double? latitude;
  final double? longitude;
  final Map<String, double?> featureValues;

  @override
  Widget build(BuildContext context) {
    final normalizedValues = {
      for (final entry in featureValues.entries) entry.key.toLowerCase(): entry.value,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle(title: 'Environmental Indicators'),
        const SizedBox(height: AppSpacing.xs),
        InfoCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              _IndicatorRow(
                icon: Icons.location_on_outlined,
                title: 'Latitude',
                value: _format(latitude, 5),
              ),
              const _InsetDivider(),
              _IndicatorRow(
                icon: Icons.location_on_outlined,
                title: 'Longitude',
                value: _format(longitude, 5),
              ),
              const _InsetDivider(),
              _IndicatorRow(
                icon: Icons.eco_rounded,
                title: 'NDVI',
                value: _format(normalizedValues['ndvi'], 4),
              ),
              const _InsetDivider(),
              _IndicatorRow(
                icon: Icons.apartment_rounded,
                title: 'NDBI',
                value: _format(normalizedValues['ndbi'], 4),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _format(double? value, int fractionDigits) {
    if (value == null || !value.isFinite) return 'Not available';
    return value.toStringAsFixed(fractionDigits);
  }
}

class _IndicatorRow extends StatelessWidget {
  const _IndicatorRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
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
            child: Text(
              title,
              style: AppTextStyles.body.copyWith(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          Text(
            value,
            style: AppTextStyles.body.copyWith(
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
            textAlign: TextAlign.end,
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
