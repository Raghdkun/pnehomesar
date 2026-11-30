import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:pnehomesar/core/widgets/state_views.dart';
import 'package:pnehomesar/features/auth/presentation/auth_controller.dart';
import 'package:pnehomesar/features/auth/presentation/sign_in_screen.dart';
import 'package:pnehomesar/features/models/presentation/model_detail_screen.dart';
import 'package:pnehomesar/features/models/presentation/models_screen.dart';
import 'package:pnehomesar/features/settings/presentation/settings_screen.dart';
import 'package:pnehomesar/features/viewer/presentation/ar_screen.dart';
import 'package:pnehomesar/features/viewer/presentation/viewer_screen.dart';

abstract final class AppRoutes {
  static const splash = '/';
  static const signIn = '/sign-in';
  static const models = '/models';
  static const settings = '/settings';

  static String model(int id) => '/models/$id';

  static String viewer(int id) => '/models/$id/view';

  static String ar(int id, {required bool lifeSize}) =>
      '/models/$id/ar/${lifeSize ? 'life-size' : 'tabletop'}';
}

final routerProvider = Provider<GoRouter>((ref) {
  // Re-run the redirect whenever the signed-in user changes.
  final authChanges = ValueNotifier<int>(0);
  ref
    ..listen(authControllerProvider, (_, _) => authChanges.value++)
    ..onDispose(authChanges.dispose);

  final router = GoRouter(
    initialLocation: AppRoutes.splash,
    refreshListenable: authChanges,
    // The auth guard. Every navigation passes through here, so no screen
    // has to check for itself.
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      // Still reading the saved session: stay on the splash.
      if (auth.isLoading && !auth.hasValue) {
        return location == AppRoutes.splash ? null : AppRoutes.splash;
      }

      final signedIn = auth.value != null;

      if (!signedIn) {
        return location == AppRoutes.signIn ? null : AppRoutes.signIn;
      }

      if (location == AppRoutes.signIn || location == AppRoutes.splash) {
        return AppRoutes.models;
      }

      return null;
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        builder: (_, _) => const Scaffold(body: LoadingView(label: 'Starting')),
      ),
      GoRoute(path: AppRoutes.signIn, builder: (_, _) => const SignInScreen()),
      GoRoute(
        path: AppRoutes.models,
        builder: (_, _) => const ModelsScreen(),
        routes: [
          GoRoute(
            path: ':id',
            builder: (_, state) {
              final id = int.tryParse(state.pathParameters['id'] ?? '');

              return id == null
                  ? const ModelsScreen()
                  : ModelDetailScreen(modelId: id);
            },
            routes: [
              GoRoute(
                path: 'ar/:mode',
                builder: (_, state) => ArScreen(
                  modelId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
                  mode: state.pathParameters['mode'] == 'life-size'
                      ? ArMode.lifeSize
                      : ArMode.tabletop,
                  title: state.extra as String?,
                ),
              ),
              GoRoute(
                path: 'view',
                builder: (_, state) => ViewerScreen(
                  modelId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
                  title: state.extra as String?,
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: AppRoutes.settings,
        builder: (_, _) => const SettingsScreen(),
      ),
    ],
  );

  ref.onDispose(router.dispose);

  return router;
});
