import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/theme/app_colors.dart';
import '../../app/theme/app_spacing.dart';
import '../../app/theme/app_text_styles.dart';
import '../../core/notifications/logout_flow.dart';
import '../../features/auth/domain/repositories/auth_repository.dart';

/// Opens a compact anchored popover near the top-right profile avatar.
Future<void> showProfileActionMenu({
  required BuildContext context,
  AuthRepository? authRepository,
}) async {
  final overlay =
      Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
  final screenSize = overlay?.size ?? MediaQuery.sizeOf(context);
  final safeTop = MediaQuery.paddingOf(context).top;
  final anchorTop = (safeTop + 56.0).clamp(16.0, screenSize.height - 80.0);
  const rightPadding = AppSpacing.screenPadding;

  final selection = await showMenu<String>(
    context: context,
    color: AppColors.surface,
    elevation: 6,
    shape: RoundedRectangleBorder(
      borderRadius: AppSpacing.roundedSm,
      side: const BorderSide(color: AppColors.border),
    ),
    position: RelativeRect.fromLTRB(
      (screenSize.width - 170.0 - rightPadding).clamp(16.0, screenSize.width),
      anchorTop,
      rightPadding,
      screenSize.height - anchorTop,
    ),
    items: [
      PopupMenuItem<String>(
        value: 'logout',
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.logout_rounded,
              color: AppColors.heatHigh,
              size: 18,
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              'Log Out',
              style: AppTextStyles.body.copyWith(
                color: AppColors.heatHigh,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    ],
  );

  if (selection != 'logout' || !context.mounted) return;
  await _performLogout(context: context, authRepository: authRepository);
}

Future<void> _performLogout({
  required BuildContext context,
  AuthRepository? authRepository,
}) async {
  final router = GoRouter.of(context);
  final messenger = ScaffoldMessenger.of(context);

  if (authRepository == null) {
    messenger.showSnackBar(
      const SnackBar(content: Text('Unable to log out. Please try again.')),
    );
    return;
  }

  try {
    await performAuthenticatedLogout(authRepository);
    if (!authRepository.isAuthenticated) {
      router.go(
        Uri(path: '/login', queryParameters: {'from': '/home'}).toString(),
      );
      return;
    }
    messenger.showSnackBar(
      const SnackBar(
        content: Text('Sign out did not complete. Please try again.'),
      ),
    );
  } on AuthException catch (error) {
    messenger.showSnackBar(SnackBar(content: Text(error.message)));
  } catch (error) {
    debugPrint('Sign out failed (${error.runtimeType}).');
    messenger.showSnackBar(
      const SnackBar(content: Text('Sign out failed. Please try again.')),
    );
  }
}
