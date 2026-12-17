import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../data/models/urban_heat_api_models.dart';

class ApiQualityBanner extends StatelessWidget {
  const ApiQualityBanner({super.key, required this.quality});

  final ApiQualityMetadata quality;

  @override
  Widget build(BuildContext context) {
    final outsideHoldout =
        quality.evaluationStatus == 'outside_evaluated_holdout';
    final incomplete =
        quality.status == 'incomplete' ||
        quality.status == 'partial' ||
        quality.isFullWeek == false;
    final invalid = quality.status == 'invalid_label';
    final noSource = quality.status == 'no_source';
    final hasWarning = outsideHoldout ||
        incomplete ||
        invalid ||
        noSource ||
        quality.labelValid == false;
    final messages = <String>[];
    if (incomplete) {
      messages.add('Data for this period is incomplete.');
    }
    if (invalid || quality.labelValid == false) {
      messages.add('Historical values for this period are not eligible for evaluation.');
    }
    if (outsideHoldout) {
      messages.add('This period is outside the model evaluation range.');
    }
    if (noSource) {
      messages.add('No historical model data is available for this period.');
    }
    final text = messages.isNotEmpty
        ? messages.join(' ')
        : quality.status == 'complete'
        ? 'Historical data is available for this period.'
        : 'Data quality details are not available for this period.';

    return Container(
      padding: AppSpacing.cardPaddingAll,
      decoration: BoxDecoration(
        color: hasWarning
            ? AppColors.heatMedium.withValues(alpha: 0.10)
            : AppColors.surface,
        borderRadius: AppSpacing.roundedSm,
        border: Border.all(
          color: hasWarning ? AppColors.heatMedium : AppColors.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Data for this period',
            style: AppTextStyles.caption.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(text, style: AppTextStyles.caption),
          if (quality.week != null) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Week of ${quality.week!.year.toString().padLeft(4, '0')}-'
              '${quality.week!.month.toString().padLeft(2, '0')}-'
              '${quality.week!.day.toString().padLeft(2, '0')}',
              style: AppTextStyles.caption.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
