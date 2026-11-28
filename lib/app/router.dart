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

/// Creates a [GoRouter] configured with auth routes and a global 401 handler.
///
/// The [on401] callback is called when the API returns a 401 UNAUTHORIZED response.
/// Implementations should clear the user's session (e.g., call [Supabase.instance.client.auth.signOut]).
GoRouter appRouter({
  required VoidCallback on401,
}) {
  return GoRouter(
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
      GoRoute(
        path: AppRoutes.login,
        builder: (BuildContext context, GoRouterState state) =>
            const LoginScreen(),
      ),
      GoRoute(
        path: AppRoutes.signup,
        builder: (BuildContext context, GoRouterState state) =>
            const SignupScreen(),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        builder: (BuildContext context, GoRouterState state) =>
            const OnboardingScreen(),
      ),
    ],
    redirect: (BuildContext context, GoRouterState state) {
      // If the user is not trying to go to an auth screen and is not authenticated,
      // redirect to the login page.
      final isAuthRoute =
          state.matchedLocation == AppRoutes.login ||
              state.matchedLocation == AppRoutes.signup ||
              state.matchedLocation == AppRoutes.onboarding;

      if (!isAuthRoute && !_isUserAuthenticated(context)) {
        return AppRoutes.login;
      }

      return null; // allow navigation
    },
    errorBuilder: (BuildContext context, GoRouterState state) =>
        _RouteErrorScreen(uri: state.uri, error: state.error),
  );
}

bool _isUserAuthenticated(BuildContext context) {
  final session = Supabase.instance.client.auth.currentSession;
  return session != null;
}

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

// ---------------------------------------------------------------------------
// Branch route definitions (shell routes).
// ---------------------------------------------------------------------------

// Requester shell routes.
final GoRouter requesterRouter = GoRouter(
  initialLocation: AppRoutes.requesterHome,
  routes: <RouteBase>[
    GoRoute(
      path: AppRoutes.requesterHome,
      builder: (BuildContext context, GoRouterState state) =>
          const RequesterHomeScreen(),
    ),
    GoRoute(
      path: AppRoutes.requesterRequests,
      builder: (BuildContext context, GoRouterState state) =>
          const MyRequestsScreen(),
    ),
    GoRoute(
      path: AppRoutes.requesterExplore,
      builder: (BuildContext context, GoRouterState state) =>
          const ExploreLoadsScreen(),
    ),
    GoRoute(
      path: AppRoutes.requesterAlerts,
      builder: (BuildContext context, GoRouterState state) =>
          const NotificationsScreen(role: UserRole.requester, showBack: false),
    ),
    GoRoute(
      path: AppRoutes.requesterProfile,
      builder: (BuildContext context, GoRouterState state) =>
          const RequesterProfileScreen(),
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
    // Dynamic routes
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
  ],
);

// Porter shell routes.
final GoRouter porterRouter = GoRouter(
  initialLocation: AppRoutes.porterHome,
  routes: <RouteBase>[
    GoRoute(
      path: AppRoutes.porterHome,
      builder: (BuildContext context, GoRouterState state) =>
          const PorterDashboardScreen(),
    ),
    GoRoute(
      path: AppRoutes.porterFind,
      builder: (BuildContext context, GoRouterState state) =>
          const PorterFindLoadsScreen(),
    ),
    GoRoute(
      path: AppRoutes.porterTrips,
      builder: (BuildContext context, GoRouterState state) =>
          const PorterTripsScreen(),
    ),
    GoRoute(
      path: AppRoutes.porterEarnings,
      builder: (BuildContext context, GoRouterState state) =>
          const PorterEarningsScreen(),
    ),
    GoRoute(
      path: AppRoutes.porterProfile,
      builder: (BuildContext context, GoRouterState state) =>
          const PorterProfileScreen(),
    ),
    // Dynamic routes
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
  ],
];

// Top-level app router wired with auth and 401 handling.
final GoRouter appRouter = appRouter(
  on401: () => Supabase.instance.client.auth.signOut(),
);