import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../app/theme/app_colors.dart';
import '../../../../app/theme/app_spacing.dart';
import '../../../../app/theme/app_text_styles.dart';
import '../../../../core/notifications/logout_flow.dart';
import '../../../../core/notifications/push_notification_service.dart';
import '../../../../data/repositories/notification_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../../auth/domain/repositories/auth_repository.dart';
import '../../../../shared/widgets/app_top_bar.dart';
import '../../../../shared/widgets/info_card.dart';
import '../../../../shared/widgets/profile_action_menu.dart';
import 'edit_profile_page.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({
    super.key,
    required this.repository,
    required this.authRepository,
  });

  final ProfileRepository repository;
  final AuthRepository authRepository;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late String _profileName;
  String? _avatarUrl;
  bool _isSigningOut = false;

  @override
  void initState() {
    super.initState();
    final profile = widget.repository.getProfile().data;
    _profileName = profile?.name ?? '';
    _avatarUrl = profile?.avatarUrl;
  }

  Future<void> _openEditProfile() async {
    final result = await context.push<EditProfileResult>(
      '/edit-profile',
      extra: EditProfileArguments(name: _profileName, avatarUrl: _avatarUrl),
    );
    if (!mounted || result == null) return;
    setState(() {
      _profileName = result.name;
      _avatarUrl = result.avatarUrl;
    });
  }

  Future<void> _signOut() async {
    if (_isSigningOut) return;

    final router = GoRouter.of(context);

    setState(() => _isSigningOut = true);

    try {
      await performAuthenticatedLogout(widget.authRepository);
      if (!widget.authRepository.isAuthenticated) {
        router.go(
          Uri(path: '/login', queryParameters: {'from': '/home'}).toString(),
        );
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Sign out did not complete. Please try again.'),
        ),
      );
    } on AuthException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } catch (error) {
      debugPrint('Sign out failed (${error.runtimeType}).');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sign out failed. Please try again.')),
      );
    } finally {
      if (mounted) setState(() => _isSigningOut = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xl),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AppTopBar(
                avatarUrl: _avatarUrl,
                onProfileTap: () => showProfileActionMenu(
                  context: context,
                  authRepository: widget.authRepository,
                ),
              ),
              Padding(
                padding: AppSpacing.screenPaddingH,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: AppSpacing.xs),
                    _UserProfileHeaderCard(
                      name: _profileName,
                      avatarUrl: _avatarUrl,
                      onTap: _openEditProfile,
                    ),
                    const SizedBox(height: AppSpacing.lg),
                    const _ProfileSettingsCard(),
                    const SizedBox(height: AppSpacing.lg),
                    _SignOutButton(
                      onPressed: () => unawaited(_signOut()),
                      isLoading: _isSigningOut,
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
}

class _UserProfileHeaderCard extends StatelessWidget {
  const _UserProfileHeaderCard({
    required this.name,
    required this.avatarUrl,
    required this.onTap,
  });

  final String name;
  final String? avatarUrl;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: AppSpacing.roundedSm,
              border: Border.all(color: AppColors.border, width: 1.5),
            ),
            child: ClipRRect(
              borderRadius: AppSpacing.roundedSm,
              child: avatarUrl == null || avatarUrl!.isEmpty
                  ? const Icon(
                      Icons.person_rounded,
                      size: AppSpacing.xl,
                      color: AppColors.primary,
                    )
                  : Image.network(
                      avatarUrl!,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(
                        Icons.person_rounded,
                        size: AppSpacing.xl,
                        color: AppColors.primary,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Text(
              name,
              style: AppTextStyles.sectionTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: AppSpacing.xs),
          const Icon(
            Icons.chevron_right_rounded,
            color: AppColors.textSecondary,
            size: AppSpacing.md,
          ),
        ],
      ),
    );
  }
}

class _ProfileSettingsCard extends StatefulWidget {
  const _ProfileSettingsCard();

  @override
  State<_ProfileSettingsCard> createState() => _ProfileSettingsCardState();
}

class _ProfileSettingsCardState extends State<_ProfileSettingsCard> {
  bool _inAppEnabled = true;
  bool _pushEnabled = true;
  bool _loadingPreferences = true;
  bool _savingInApp = false;
  bool _savingPush = false;
  bool _systemPermissionGranted = true;

  @override
  void initState() {
    super.initState();
    unawaited(_loadPreferences());
  }

  Future<void> _loadPreferences() async {
    NotificationPreferences? preferences;
    try {
      preferences = await notificationRepository.loadPreferences(
        forceRefresh: true,
      );
    } catch (error) {
      debugPrint('Unable to load notification preferences: $error');
    }
    if (!mounted) return;
    setState(() {
      if (preferences != null) {
        _inAppEnabled = preferences.inAppEnabled;
        _pushEnabled = preferences.pushEnabled;
      }
      _systemPermissionGranted =
          pushNotificationService.isSystemPermissionGranted;
      _loadingPreferences = false;
    });
  }

  Future<void> _setInAppEnabled(bool enabled) async {
    setState(() {
      _inAppEnabled = enabled;
      _savingInApp = true;
    });
    try {
      await notificationRepository.setInAppNotificationsEnabled(enabled);
    } finally {
      if (mounted) setState(() => _savingInApp = false);
    }
  }

  Future<void> _setPushEnabled(bool enabled) async {
    if (enabled && !_systemPermissionGranted) {
      final granted = await pushNotificationService.requestSystemPermission();
      if (!mounted) return;
      setState(() => _systemPermissionGranted = granted);
      if (!granted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Enable notifications in Android system settings to receive '
              'push alerts.',
            ),
          ),
        );
        return;
      }
    }

    setState(() {
      _pushEnabled = enabled;
      _savingPush = true;
    });
    try {
      await notificationRepository.setPushNotificationsEnabled(enabled);
      if (enabled) {
        unawaited(pushNotificationService.registerTokenForCurrentUser());
      }
    } finally {
      if (mounted) setState(() => _savingPush = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return InfoCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          _SettingsRow(
            icon: Icons.notifications_active_outlined,
            title: 'In-App Notifications',
            subtitle: _loadingPreferences
                ? 'Loading preferences...'
                : 'Alerts shown inside the application',
            trailing: _PreferenceSwitch(
              value: _inAppEnabled,
              isBusy: _loadingPreferences || _savingInApp,
              onChanged: _loadingPreferences || _savingInApp
                  ? null
                  : (enabled) => unawaited(_setInAppEnabled(enabled)),
            ),
          ),
          const _SettingsDivider(),
          _SettingsRow(
            icon: Icons.campaign_outlined,
            title: 'Push Notifications',
            subtitle: _loadingPreferences
                ? 'Loading preferences...'
                : _systemPermissionGranted
                ? 'FCM alerts delivered to this device'
                : 'Disabled in Android system settings',
            trailing: _PreferenceSwitch(
              value: _pushEnabled && _systemPermissionGranted,
              isBusy: _loadingPreferences || _savingPush,
              onChanged: _loadingPreferences || _savingPush
                  ? null
                  : (enabled) => unawaited(_setPushEnabled(enabled)),
            ),
          ),
          const _SettingsDivider(),
          _SettingsRow(
            icon: Icons.lock_outline_rounded,
            title: 'Change Password',
            subtitle: 'Update your account password',
            trailing: const _SettingsChevron(),
            onTap: () => context.push('/change-password'),
          ),
          const _SettingsDivider(),
          _SettingsRow(
            icon: Icons.description_outlined,
            title: 'Project Information',
            subtitle: 'Detail information & FAQ about UrbanHeat AI',
            trailing: const _SettingsChevron(),
            onTap: () => context.push('/project-info'),
          ),
          const _SettingsDivider(),
          _SettingsRow(
            icon: Icons.shield_outlined,
            title: 'Privacy Policy',
            subtitle: 'How your data is handled',
            trailing: const _SettingsChevron(),
            onTap: () => context.push('/privacy-policy'),
          ),
          const _SettingsDivider(),
          const _SettingsRow(
            icon: Icons.info_outline_rounded,
            title: 'App version',
            subtitle: 'UrbanHeat AI',
            trailing: _AppVersionLabel(),
          ),
        ],
      ),
    );
  }
}

class _PreferenceSwitch extends StatelessWidget {
  const _PreferenceSwitch({
    required this.value,
    required this.isBusy,
    required this.onChanged,
  });

  final bool value;
  final bool isBusy;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    if (isBusy) {
      return const SizedBox(
        width: AppSpacing.md,
        height: AppSpacing.md,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    return Transform.scale(
      scale: 0.85,
      child: Switch(
        value: value,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        activeTrackColor: AppColors.accent,
        activeThumbColor: AppColors.surface,
        inactiveTrackColor: AppColors.border,
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
        onChanged: onChanged,
      ),
    );
  }
}

class _ProfileIcon extends StatelessWidget {
  const _ProfileIcon({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: AppSpacing.roundedSm,
      ),
      child: Icon(icon, size: AppSpacing.md, color: AppColors.primary),
    );
  }
}

class _SettingsDivider extends StatelessWidget {
  const _SettingsDivider();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.only(
        left: AppSpacing.md + 40 + AppSpacing.sm,
        right: AppSpacing.md,
      ),
      child: Divider(height: 1, thickness: 1, color: AppColors.border),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              _ProfileIcon(icon: icon),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppTextStyles.body.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: AppTextStyles.caption.copyWith(
                        color: AppColors.textSecondary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              trailing,
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingsChevron extends StatelessWidget {
  const _SettingsChevron();

  @override
  Widget build(BuildContext context) {
    return const Icon(
      Icons.chevron_right_rounded,
      color: AppColors.textSecondary,
      size: AppSpacing.md,
    );
  }
}

class _AppVersionLabel extends StatelessWidget {
  const _AppVersionLabel();

  @override
  Widget build(BuildContext context) {
    // TODO: Read the app version from pubspec metadata.
    return Text(
      '1.0.0',
      style: AppTextStyles.caption.copyWith(color: AppColors.textSecondary),
    );
  }
}

class _SignOutButton extends StatelessWidget {
  const _SignOutButton({required this.onPressed, required this.isLoading});

  final VoidCallback onPressed;
  final bool isLoading;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: AppSpacing.roundedSm,
      child: InkWell(
        onTap: isLoading ? null : onPressed,
        borderRadius: AppSpacing.roundedSm,
        child: Container(
          height: 54,
          decoration: BoxDecoration(
            borderRadius: AppSpacing.roundedSm,
            border: Border.all(color: AppColors.border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (isLoading)
                const SizedBox(
                  width: AppSpacing.md,
                  height: AppSpacing.md,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                const Icon(
                  Icons.logout_rounded,
                  color: AppColors.heatHigh,
                  size: AppSpacing.md,
                ),
              const SizedBox(width: AppSpacing.xs),
              Text(
                'Sign Out',
                style: AppTextStyles.body.copyWith(
                  color: AppColors.heatHigh,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
