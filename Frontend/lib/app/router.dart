import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/profile/data/repositories/mock_profile_repository.dart';
import '../features/profile/data/repositories/supabase_profile_repository.dart';
import '../features/auth/presentation/pages/forgot_password_page.dart';
import '../features/auth/presentation/pages/reset_password_page.dart';
import '../features/urban_heat/presentation/pages/heatmap_page.dart';
import '../features/urban_heat/presentation/pages/prediction_result_page.dart';
import '../features/urban_heat/presentation/pages/home_page.dart';
import '../features/urban_heat/presentation/pages/area_detail_page.dart';
import '../features/urban_heat/presentation/pages/contributing_factors_page.dart';
import '../features/urban_heat/presentation/pages/hotspots_page.dart';
import '../features/urban_heat/presentation/pages/mitigation_page.dart';
import '../features/urban_heat/presentation/pages/notification_center_page.dart';
import '../features/urban_heat/presentation/pages/planning_page.dart';
import '../features/profile/presentation/pages/profile_page.dart';
import '../features/auth/presentation/pages/login_page.dart';
import '../features/auth/presentation/pages/register_page.dart';
import '../features/auth/domain/entities/app_user.dart';
import '../features/profile/presentation/pages/edit_profile_page.dart';
import '../features/profile/presentation/pages/privacy_policy_page.dart';
import '../features/profile/presentation/pages/project_info_page.dart';
import '../features/auth/presentation/pages/change_password_page.dart';
import '../features/onboarding/presentation/pages/splash_pages.dart';
import '../features/onboarding/presentation/pages/onboarding_pages.dart';
import '../features/onboarding/data/repositories/shared_preferences_onboarding_repository.dart';
import '../features/onboarding/domain/repositories/onboarding_repository.dart';
import '../features/profile/domain/repositories/profile_repository.dart';
import '../features/urban_heat/data/repositories/mock_urban_heat_repository.dart';
import '../features/urban_heat/data/repositories/supabase_heatmap_repository.dart';
import '../features/urban_heat/data/repositories/urban_heat_api_heat_intensity_repository.dart';
import '../features/urban_heat/data/repositories/urban_heat_api_repository.dart';
import '../features/urban_heat/domain/repositories/heat_intensity_repository.dart';
import '../features/urban_heat/domain/repositories/urban_heat_repository.dart';
import '../shared/widgets/app_bottom_nav.dart';
import '../features/auth/domain/repositories/auth_repository.dart';
import '../features/auth/data/repositories/supabase_auth_repository.dart';

final AuthRepository authRepository = SupabaseAuthRepository(
  Supabase.instance.client,
);

// Feature dependencies are constructed here and passed into pages.
final UrbanHeatRepository urbanHeatFeatureRepository =
    const MockUrbanHeatRepository();
final HeatmapObservationRepository heatmapObservationRepository =
    CachedHeatmapObservationRepository(const SupabaseHeatmapRepository());
final UrbanHeatApiRepository urbanHeatApiRepository = UrbanHeatApiRepository();
final ProfileRepository profileRepository = SupabaseProfileRepository(
  Supabase.instance.client,
);
final OnboardingRepository onboardingRepository =
    const SharedPreferencesOnboardingRepository();

final GoRouter appRouter = createAppRouter(
  authRepository: authRepository,
  profile: profileRepository,
  useLiveApi: true,
);

@visibleForTesting
int? pointIdFromRouteParameter(String? value) {
  final pointId = int.tryParse(value ?? '');
  return pointId != null && pointId > 0 ? pointId : null;
}

GoRouter createAppRouter({
  required AuthRepository authRepository,
  bool useLiveApi = false,
  HeatmapObservationRepository? heatmapRepository,
  UrbanHeatRepository? urbanHeatRepository,
  ProfileRepository? profile,
  OnboardingRepository? onboarding,
  UrbanHeatApiRepository? apiRepository,
  HeatIntensityRepository? heatIntensityRepository,
}) {
  final liveApi = useLiveApi ? (apiRepository ?? urbanHeatApiRepository) : null;
  final heatIntensityRepo =
      heatIntensityRepository ??
      (liveApi != null ? UrbanHeatApiHeatIntensityRepository(liveApi) : null);
  final heatmapRepo = heatmapRepository ?? heatmapObservationRepository;
  final urbanHeatRepo = urbanHeatRepository ?? liveApi ?? urbanHeatFeatureRepository;
  final profileRepo = profile ?? const MockProfileRepository();
  final onboardingRepo = onboarding ?? onboardingRepository;
  final authRefreshListenable = _AuthStateRefreshListenable(
    authRepository.authStateChanges,
  );

  return GoRouter(
    refreshListenable: authRefreshListenable,
    redirect: (context, state) {
      final location = state.uri.path;
      final isPublicRoute = const {
        '/splash',
        '/onboarding',
        '/login',
        '/register',
        '/forgot-password',
      }.contains(location);

      final isRecoveryRoute = location == '/reset-password';

      if (!authRepository.isAuthenticated &&
          !isPublicRoute &&
          !isRecoveryRoute) {
        return Uri(
          path: '/login',
          queryParameters: {'from': state.uri.toString()},
        ).toString();
      }

      if (authRepository.isAuthenticated && isPublicRoute) {
        final redirectLocation = state.uri.queryParameters['from'];

        if (location == '/login' &&
            redirectLocation != null &&
            redirectLocation.startsWith('/') &&
            !redirectLocation.startsWith('//')) {
          return redirectLocation;
        }
        return '/home';
      }

      return null;
    },
    // Halaman pertama yang ditampilkan ketika aplikasi dibuka.
    initialLocation: '/splash',
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => SplashScreen(repository: onboardingRepo),
      ),
      GoRoute(
        path: '/onboarding',
        builder: (context, state) =>
            OnboardingScreen(repository: onboardingRepo),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => LoginScreen(
          authRepository: authRepository,
          redirectLocation: state.uri.queryParameters['from'],
        ),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) =>
            RegisterScreen(authRepository: authRepository),
      ),
      GoRoute(
        path: '/forgot-password',
        builder: (context, state) => ForgotPasswordScreen(
          authRepository: authRepository,
          initialEmail: state.extra as String?,
        ),
      ),
      GoRoute(
        path: '/reset-password',
        builder: (context, state) =>
            ResetPasswordScreen(authRepository: authRepository),
      ),
      GoRoute(
        path: '/edit-profile',
        builder: (context, state) {
          final arguments = state.extra as EditProfileArguments?;
          return EditProfileScreen(
            repository: profileRepo,
            initialName:
                arguments?.name ??
                profileRepo.getProfile().data?.name ??
                'Nasywa',
            initialAvatarUrl: arguments?.avatarUrl,
          );
        },
      ),
      GoRoute(
        path: '/change-password',
        builder: (context, state) =>
            ChangePasswordScreen(authRepository: authRepository),
      ),
      GoRoute(
        path: '/project-info',
        builder: (context, state) => const ProjectInfoPage(),
      ),
      GoRoute(
        path: '/privacy-policy',
        builder: (context, state) => const PrivacyPolicyPage(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationCenterPage(),
      ),
      GoRoute(
        path: '/planning',
        builder: (context, state) {
          final extra = state.extra is Map
              ? Map<String, dynamic>.from(state.extra as Map)
              : null;
          return PlanningPage(prefill: extra);
        },
      ),
      GoRoute(path: '/', redirect: (_, _) => '/splash'),
      // Tiap tab punya riwayat sendiri; indexedStack menjaga tab lain tetap tersimpan.
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return Scaffold(
            body: navigationShell,
            bottomNavigationBar: AppBottomNav(
              currentIndex: navigationShell.currentIndex,
              onTap: (index) {
                navigationShell.goBranch(
                  index,
                  initialLocation: index == navigationShell.currentIndex,
                );
              },
            ),
          );
        },
        branches: [
          // Tab 0: Home
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => HomePage(
                  userName: profileRepo.getProfile().data?.name ?? 'Nasywa',
                  avatarUrl: profileRepo.getProfile().data?.avatarUrl,
                  authRepository: authRepository,
                  apiRepository: liveApi,
                  heatIntensityRepository: heatIntensityRepo,
                ),
              ),
            ],
          ),
          // Tab 1: Heatmap
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/heatmap',
                builder: (context, state) => HeatmapPage(
                  repository: heatmapRepo,
                  apiRepository: liveApi,
                  profileRepository: profileRepo,
                ),
                routes: [
                  GoRoute(
                    path: 'prediction',
                    builder: (context, state) => PredictionResultPage(
                      observationsRepository: heatmapRepo,
                      apiRepository: liveApi,
                      profileRepository: profileRepo,
                      predictionArgs: state.extra is Map
                          ? Map<String, dynamic>.from(state.extra as Map)
                          : null,
                    ),
                  ),
                ],
              ),
            ],
          ),
          // Tab 2: Hotspots
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/hotspots',
                builder: (context, state) => HotspotsPage(
                  repository: urbanHeatRepo,
                  observationsRepository: heatmapRepo,
                  apiRepository: liveApi,
                  profileRepository: profileRepo,
                ),
                routes: [
                  GoRoute(
                    path: 'area/:gridId',
                    builder: (context, state) {
                      final pointId = pointIdFromRouteParameter(
                        state.pathParameters['gridId'],
                      );
                      if (pointId == null) {
                        return const Scaffold(
                          body: Center(
                            child: Text('A numeric point ID is required.'),
                          ),
                        );
                      }
                      final extra = state.extra is Map
                          ? Map<String, dynamic>.from(state.extra as Map)
                          : null;
                      return AreaDetailPage(
                        gridId: '$pointId',
                        observationsRepository: heatmapRepo,
                        apiRepository: liveApi,
                        selectedWeek: extra?['week'] as DateTime?,
                      );
                    },
                    routes: [
                      GoRoute(
                        path: 'factors',
                        builder: (context, state) {
                          final pointId = pointIdFromRouteParameter(
                            state.pathParameters['gridId'],
                          );
                          if (pointId == null) {
                            return const Scaffold(
                              body: Center(
                                child: Text('A numeric point ID is required.'),
                              ),
                            );
                          }
                          final extra = state.extra is Map
                              ? Map<String, dynamic>.from(state.extra as Map)
                              : null;
                          return ContributingFactorsPage(
                            gridId: '$pointId',
                            repository: urbanHeatRepo,
                            observationsRepository: heatmapRepo,
                            apiRepository: liveApi,
                            selectedWeek: extra?['week'] as DateTime?,
                          );
                        },
                      ),
                      GoRoute(
                        path: 'mitigation',
                        builder: (context, state) {
                          final pointId = pointIdFromRouteParameter(
                            state.pathParameters['gridId'],
                          );
                          if (pointId == null) {
                            return const Scaffold(
                              body: Center(
                                child: Text('A numeric point ID is required.'),
                              ),
                            );
                          }
                          final extra = state.extra is Map
                              ? Map<String, dynamic>.from(state.extra as Map)
                              : null;
                          return MitigationPage(
                            gridId: '$pointId',
                            repository: urbanHeatRepo,
                            observationsRepository: heatmapRepo,
                            apiRepository: liveApi,
                            selectedWeek: extra?['week'] as DateTime?,
                            profileRepository: profileRepo,
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          // Tab 3: Profile
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/profile',
                builder: (context, state) => ProfilePage(
                  repository: profileRepo,
                  authRepository: authRepository,
                ),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

class _AuthStateRefreshListenable extends ChangeNotifier {
  _AuthStateRefreshListenable(Stream<AppUser?> authStateChanges) {
    _subscription = authStateChanges.listen(
      (_) => notifyListeners(),
      onError: (Object error, StackTrace stackTrace) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'authentication route refresh',
          ),
        );
      },
    );
  }

  late final StreamSubscription<AppUser?> _subscription;

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}
