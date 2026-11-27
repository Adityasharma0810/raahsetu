import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/constants/app_colors.dart';
import '../models/user_model.dart';
import '../screens/porter/deviation_alert_screen.dart';
import '../screens/porter/journey_setup_screen.dart';
import '../screens/porter/optimiser_screen.dart';
import '../screens/porter/porter_dashboard_screen.dart';
import '../screens/porter/porter_earnings_screen.dart';
import '../screens/porter/porter_find_loads_screen.dart';
import '../screens/porter/porter_profile_screen.dart';
import '../screens/porter/porter_trip_detail_screen.dart';
import '../screens/porter/porter_trips_screen.dart';
import '../screens/porter/return_loads_screen.dart';
import '../screens/porter/route_control_screen.dart';
import '../screens/requester/edit_request_screen.dart';
import '../screens/requester/explore_loads_screen.dart';
import '../screens/requester/matching_porters_screen.dart';
import '../screens/requester/my_requests_screen.dart';
import '../screens/requester/post_request_screen.dart';
import '../screens/requester/price_breakdown_screen.dart';
import '../screens/requester/requester_home_screen.dart';
import '../screens/requester/requester_profile_screen.dart';
import '../screens/requester/request_detail_screen.dart';
import '../screens/requester/tracking_screen.dart';
import '../screens/shared/edit_profile_screen.dart';
import '../screens/shared/notifications_screen.dart';
import '../screens/splash/splash_screen.dart';
import '../screens/welcome/welcome_screen.dart';
import '../widgets/app_logo.dart';
import '../widgets/common.dart';
import 'shells.dart';

abstract final class AppRoutes {
  static const String splash = '/splash';
  static const String welcome = '/welcome';

  static const String requesterHome = '/requester/home';
  static const String requesterRequests = '/requester/requests';
  static const String requesterExplore = '/requester/explore';
  static const String requesterAlerts = '/requester/alerts';
  static const String requesterProfile = '/requester/profile';

  static const String porterHome = '/porter/home';
  static const String porterFind = '/porter/find';
  static const String porterTrips = '/porter/trips';
  static const String porterEarnings = '/porter/earnings';
  static const String porterProfile = '/porter/profile';

  static const String notifications = '/notifications';
  static const String editProfile = '/profile/edit';
}

final GoRouter appRouter = GoRouter(
  initialLocation: AppRoutes.splash,
  routes: <RouteBase>[
    GoRoute(
      path: AppRoutes.splash,
      builder: (BuildContext context, GoRouterState state) =>
          const SplashScreen(),
    ),
    GoRoute(
      path: AppRoutes.welcome,
      builder: (BuildContext context, GoRouterState state) =>
          const WelcomeScreen(),
    ),
    StatefulShellRoute.indexedStack(
      builder: (
        BuildContext context,
        GoRouterState state,
        StatefulNavigationShell navigationShell,
      ) => RequesterShell(navigationShell: navigationShell),
      branches: <StatefulShellBranch>[
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.requesterHome,
              builder: (BuildContext context, GoRouterState state) =>
                  const RequesterHomeScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.requesterRequests,
              builder: (BuildContext context, GoRouterState state) =>
                  const MyRequestsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.requesterExplore,
              builder: (BuildContext context, GoRouterState state) =>
                  const ExploreLoadsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.requesterAlerts,
              builder: (BuildContext context, GoRouterState state) =>
                  const NotificationsScreen(
                    role: UserRole.requester,
                    showBack: false,
                  ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.requesterProfile,
              builder: (BuildContext context, GoRouterState state) =>
                  const RequesterProfileScreen(),
            ),
          ],
        ),
      ],
    ),
    StatefulShellRoute.indexedStack(
      builder: (
        BuildContext context,
        GoRouterState state,
        StatefulNavigationShell navigationShell,
      ) => PorterShell(navigationShell: navigationShell),
      branches: <StatefulShellBranch>[
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.porterHome,
              builder: (BuildContext context, GoRouterState state) =>
                  const PorterDashboardScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.porterFind,
              builder: (BuildContext context, GoRouterState state) =>
                  const PorterFindLoadsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.porterTrips,
              builder: (BuildContext context, GoRouterState state) =>
                  const PorterTripsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.porterEarnings,
              builder: (BuildContext context, GoRouterState state) =>
                  const PorterEarningsScreen(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: <RouteBase>[
            GoRoute(
              path: AppRoutes.porterProfile,
              builder: (BuildContext context, GoRouterState state) =>
                  const PorterProfileScreen(),
            ),
          ],
        ),
      ],
    ),
    GoRoute(
      path: '/requester/post',
      builder: (BuildContext context, GoRouterState state) =>
          const PostRequestScreen(),
    ),
    GoRoute(
      path: '/requester/request/:id',
      builder: (BuildContext context, GoRouterState state) =>
          RequestDetailScreen(requestId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/requester/request/:id/edit',
      builder: (BuildContext context, GoRouterState state) =>
          EditRequestScreen(requestId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/requester/matches/:id',
      builder: (BuildContext context, GoRouterState state) =>
          MatchingPortersScreen(requestId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/requester/tracking/:id',
      builder: (BuildContext context, GoRouterState state) =>
          TrackingScreen(requestId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/requester/price/:id',
      builder: (BuildContext context, GoRouterState state) =>
          PriceBreakdownScreen(requestId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: '/porter/journey-setup',
      builder: (BuildContext context, GoRouterState state) =>
          const JourneySetupScreen(),
    ),
    GoRoute(
      path: '/porter/optimiser',
      builder: (BuildContext context, GoRouterState state) =>
          const OptimiserScreen(),
    ),
    GoRoute(
      path: '/porter/route-control/:tripId',
      builder: (BuildContext context, GoRouterState state) =>
          RouteControlScreen(tripId: state.pathParameters['tripId']!),
    ),
    GoRoute(
      path: '/porter/deviation/:tripId',
      builder: (BuildContext context, GoRouterState state) =>
          DeviationAlertScreen(tripId: state.pathParameters['tripId']!),
    ),
    GoRoute(
      path: '/porter/return-loads',
      builder: (BuildContext context, GoRouterState state) =>
          const ReturnLoadsScreen(),
    ),
    GoRoute(
      path: '/porter/trips/:id',
      builder: (BuildContext context, GoRouterState state) =>
          PorterTripDetailScreen(tripId: state.pathParameters['id']!),
    ),
    GoRoute(
      path: AppRoutes.notifications,
      builder: (BuildContext context, GoRouterState state) =>
          const NotificationsScreen(),
    ),
    GoRoute(
      path: AppRoutes.editProfile,
      builder: (BuildContext context, GoRouterState state) =>
          const EditProfileScreen(),
    ),
  ],
  errorBuilder: (BuildContext context, GoRouterState state) =>
      _RouteErrorScreen(uri: state.uri, error: state.error),
);

class _RouteErrorScreen extends StatelessWidget {
  const _RouteErrorScreen({required this.uri, this.error});

  final Uri uri;
  final Object? error;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const RaahSetuLockup(size: 38),
                  const SizedBox(height: 28),
                  ErrorState(
                    title: 'This road leads nowhere',
                    message:
                        'The demo could not find "${uri.path}". It may have moved, or the link may be incomplete.\n\nAll RaahSetu data stays on this device.',
                    onRetry: () => context.go(AppRoutes.welcome),
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => context.go(AppRoutes.requesterHome),
                    icon: const Icon(Icons.home_outlined, size: 18),
                    label: const Text('Go to requester home'),
                  ),
                  if (error != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      error.toString(),
                      textAlign: TextAlign.center,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: AppColors.textMuted, fontSize: 10),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
