import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:creative_scan/app/router/app_routes.dart';
import 'package:creative_scan/app/router/app_shell.dart';
import 'package:creative_scan/features/cloud/presentation/cloud_screen.dart';
import 'package:creative_scan/features/cloud/presentation/recovery_key_screen.dart';
import 'package:creative_scan/features/document_library/presentation/document_preview_screen.dart';
import 'package:creative_scan/features/document_library/presentation/documents_screen.dart';
import 'package:creative_scan/features/export/presentation/export_center_screen.dart';
import 'package:creative_scan/features/home/presentation/home_screen.dart';
import 'package:creative_scan/features/onboarding/presentation/onboarding_screen.dart';
import 'package:creative_scan/features/onboarding/presentation/splash_screen.dart';
import 'package:creative_scan/features/scanner/presentation/scanner_screen.dart';
import 'package:creative_scan/features/settings/presentation/settings_screen.dart';
import 'package:creative_scan/features/tools/presentation/tools_screen.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

GoRouter createAppRouter({String initialLocation = AppRoutes.home}) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: initialLocation,
    debugLogDiagnostics: false,
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        name: 'splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        name: 'onboarding',
        builder: (context, state) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '${AppRoutes.documentDetail}/:id',
        name: 'document-detail',
        builder: (context, state) =>
            DocumentPreviewScreen(documentId: state.pathParameters['id'] ?? ''),
      ),
      GoRoute(
        path: AppRoutes.recoveryKey,
        name: 'recovery-key',
        builder: (context, state) => const RecoveryKeyScreen(),
      ),
      GoRoute(
        path: AppRoutes.exportCenter,
        name: 'export-center',
        builder: (context, state) => const ExportCenterScreen(),
      ),
      GoRoute(
        path: AppRoutes.cloud,
        name: 'cloud',
        builder: (context, state) => const CloudScreen(),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.home,
                name: 'home',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: HomeScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.documents,
                name: 'documents',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: DocumentsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.scan,
                name: 'scan',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: ScannerScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.tools,
                name: 'tools',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: ToolsScreen()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: AppRoutes.settings,
                name: 'settings',
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: SettingsScreen()),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter();
  ref.onDispose(router.dispose);
  return router;
});
