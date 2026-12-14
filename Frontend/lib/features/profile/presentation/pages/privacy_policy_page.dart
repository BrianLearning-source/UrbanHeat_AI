import 'package:flutter/material.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../shared/widgets/info_card.dart';

class PrivacyPolicyPage extends StatelessWidget {
  const PrivacyPolicyPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        foregroundColor: AppColors.primary,
        elevation: 0,
        title: const Text('Privacy Policy'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.md),
        children: [
          _policyCard(
            '1. Account & Authentication',
            'UrbanHeat AI uses Supabase Authentication for sign-up, email/password '
            'sign-in, Google sign-in, and password recovery. Your active session '
            'is managed by Supabase Auth on your device or browser.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _policyCard(
            '2. Profile & Avatar Data',
            'When you update your profile name or upload a profile photo, your '
            'display name and avatar URL are stored in Supabase user metadata, '
            'and uploaded avatar images are stored in the Supabase "avatars" '
            'storage bucket.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _policyCard(
            '3. Notifications & Local Preferences',
            'Notification preferences and offline notification caches are stored '
            'locally on your device using SharedPreferences, scoped to your '
            'account ID (or guest mode). When remote notifications are enabled in '
            'Supabase, rows are scoped to your authenticated user ID.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _policyCard(
            '4. Environmental & Model Data Usage',
            'Heat predictions, grid coordinates, and observations cover the Kota '
            'Malang study area. The backend performs read-only queries on environmental '
            'tables and does not persist your personal location.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _policyCard(
            '5. Data Security & Limitations',
            'Access to authenticated data relies on Supabase session tokens and '
            'Row Level Security (RLS) policies. Service-role credentials are '
            'restricted to backend environments and are never included in the '
            'Flutter client.',
          ),
          const SizedBox(height: AppSpacing.sm),
          _policyCard(
            '6. Signing Out & Clearing Session Cache',
            'You can sign out at any time using the Log Out action in the avatar '
            'menu on Home or Profile, or the Sign Out button on the Profile page. '
            'Signing out ends your Supabase session and clears your account-scoped '
            'local notification cache.',
          ),
        ],
      ),
    );
  }

  Widget _policyCard(String title, String body) => InfoCard(
    padding: AppSpacing.cardPaddingAll,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: AppTextStyles.bodyLarge.copyWith(
            fontWeight: FontWeight.w700,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          body,
          style: AppTextStyles.caption.copyWith(
            color: AppColors.primary,
            height: 1.45,
          ),
        ),
      ],
    ),
  );
}
