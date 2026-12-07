// Screen-level smoke tests: every screen is built at two common Android
// phone sizes. Any layout overflow or build exception fails the test, which
// keeps the demo free of the "yellow and black stripes" bug on small phones.

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/l10n/l10n.dart';
import 'package:raahsetu/screens/porter/deviation_alert_screen.dart';
import 'package:raahsetu/screens/porter/journey_setup_screen.dart';
import 'package:raahsetu/screens/porter/optimiser_screen.dart';
import 'package:raahsetu/screens/porter/porter_dashboard_screen.dart';
import 'package:raahsetu/screens/porter/porter_earnings_screen.dart';
import 'package:raahsetu/screens/porter/porter_find_loads_screen.dart';
import 'package:raahsetu/screens/porter/porter_profile_screen.dart';
import 'package:raahsetu/screens/porter/porter_trip_detail_screen.dart';
import 'package:raahsetu/screens/porter/porter_trips_screen.dart';
import 'package:raahsetu/screens/porter/return_loads_screen.dart';
import 'package:raahsetu/screens/porter/route_control_screen.dart';
import 'package:raahsetu/screens/requester/edit_request_screen.dart';
import 'package:raahsetu/screens/requester/explore_loads_screen.dart';
import 'package:raahsetu/screens/requester/matching_porters_screen.dart';
import 'package:raahsetu/screens/requester/my_requests_screen.dart';
import 'package:raahsetu/screens/requester/post_request_screen.dart';
import 'package:raahsetu/screens/requester/price_breakdown_screen.dart';
import 'package:raahsetu/screens/requester/request_detail_screen.dart';
import 'package:raahsetu/models/user_model.dart';
import 'package:raahsetu/screens/requester/requester_home_screen.dart';
import 'package:raahsetu/screens/requester/requester_profile_screen.dart';
import 'package:raahsetu/screens/requester/tracking_screen.dart';
import 'package:raahsetu/screens/shared/edit_profile_screen.dart';
import 'package:raahsetu/screens/shared/notifications_screen.dart';

typedef ScreenBuilder = Widget Function();

class _ScreenCase {
  const _ScreenCase(this.name, this.builder);

  final String name;
  final ScreenBuilder builder;
}

Future<void> _loadFonts() async {
  for (final String family in <String>[
    'Manrope',
    'NotoSansKannada',
    'NotoSansDevanagari',
  ]) {
    final FontLoader loader = FontLoader(family)
      ..addFont(rootBundle.load('assets/fonts/$family.ttf'));
    await loader.load();
  }
}

void main() {
  setUpAll(_loadFonts);

  const List<_ScreenCase> screens = <_ScreenCase>[
    _ScreenCase('requester home', _requesterHome),
    _ScreenCase('my requests', _myRequests),
    _ScreenCase('explore loads', _exploreLoads),
    _ScreenCase('requester alerts', _requesterAlerts),
    _ScreenCase('requester profile', _requesterProfile),
    _ScreenCase('post request', _postRequest),
    _ScreenCase('request detail', _requestDetail),
    _ScreenCase('edit request', _editRequest),
    _ScreenCase('matching porters', _matchingPorters),
    _ScreenCase('tracking', _tracking),
    _ScreenCase('price breakdown', _priceBreakdown),
    _ScreenCase('porter dashboard', _porterDashboard),
    _ScreenCase('find loads', _findLoads),
    _ScreenCase('journey setup', _journeySetup),
    _ScreenCase('optimiser', _optimiser),
    _ScreenCase('route control', _routeControl),
    _ScreenCase('deviation alert', _deviation),
    _ScreenCase('return loads', _returnLoads),
    _ScreenCase('porter trips', _porterTrips),
    _ScreenCase('porter trip detail', _porterTripDetail),
    _ScreenCase('earnings', _earnings),
    _ScreenCase('porter profile', _porterProfile),
    _ScreenCase('porter alerts', _porterAlerts),
    _ScreenCase('edit profile', _editProfile),
  ];

  const List<Size> sizes = <Size>[Size(360, 780), Size(412, 915)];

  for (final Size size in sizes) {
    for (final _ScreenCase screen in screens) {
      testWidgets('${screen.name} renders at ${size.width.toInt()}px', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = size * 3;
        tester.view.devicePixelRatio = 3.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: AppTheme.light,
              debugShowCheckedModeBanner: false,
              home: screen.builder(),
            ),
          ),
        );
        // Let entrance animations settle without waiting on looping ones.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 400));

        expect(tester.takeException(), isNull);
      });
    }
  }

  // Every translated screen must survive the narrowest phone at a large
  // system font scale in Kannada and Hindi, where words are longer.
  for (final String code in <String>['kn', 'hi']) {
    for (final _ScreenCase screen in <_ScreenCase>[
      _ScreenCase('requester home', _requesterHome),
      _ScreenCase('post request', _postRequest),
      _ScreenCase('request detail', _requestDetail),
      _ScreenCase('porter dashboard', _porterDashboard),
      _ScreenCase('earnings', _earnings),
      _ScreenCase('requester profile', _requesterProfile),
      _ScreenCase('porter profile', _porterProfile),
    ]) {
      testWidgets(
        '${screen.name} renders in $code at 360px with 1.5x text',
        (WidgetTester tester) async {
          tester.view.physicalSize = const Size(360, 780) * 3;
          tester.view.devicePixelRatio = 3.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: AppTheme.light,
                locale: Locale(code),
                supportedLocales: AppLocalizations.supportedLocales,
                localizationsDelegates: appLocalizationsDelegates,
                debugShowCheckedModeBanner: false,
                builder: (BuildContext context, Widget? child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: TextScaler.linear(1.5)),
                  child: child!,
                ),
                home: screen.builder(),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 400));
          await tester.pump(const Duration(milliseconds: 400));

          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  // The post-request form has the densest fields, so it is also checked at
  // large system font scales on the narrowest supported phone.
  for (final double scale in <double>[1.3, 2.0]) {
    testWidgets('post request renders at 360px with ${scale}x text', (
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(360, 780) * 3;
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.light,
            debugShowCheckedModeBanner: false,
            builder: (BuildContext context, Widget? child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: const PostRequestScreen(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);

      // Move to the route step, where the location and date pickers render.
      final Finder fields = find.byType(TextFormField);
      expect(fields, findsNWidgets(5));
      await tester.enterText(fields.at(0), 'Rice bags');
      await tester.enterText(fields.at(1), '10');
      await tester.enterText(fields.at(2), '500');
      await tester.enterText(fields.at(3), '2');
      await tester.tap(find.text('Continue'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.text('Pickup location'), findsOneWidget);
      expect(find.text('Delivery location'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

Widget _requesterHome() => const RequesterHomeScreen();
Widget _myRequests() => const MyRequestsScreen();
Widget _exploreLoads() => const ExploreLoadsScreen();
Widget _requesterAlerts() =>
    const NotificationsScreen(role: UserRole.requester, showBack: false);
Widget _requesterProfile() => const RequesterProfileScreen();
Widget _postRequest() => const PostRequestScreen();
Widget _requestDetail() => const RequestDetailScreen(requestId: 'FR-2401');
Widget _editRequest() => const EditRequestScreen(requestId: 'FR-2401');
Widget _matchingPorters() => const MatchingPortersScreen(requestId: 'FR-2401');
Widget _tracking() => const TrackingScreen(requestId: 'FR-2407');
Widget _priceBreakdown() => const PriceBreakdownScreen(requestId: 'FR-2402');
Widget _porterDashboard() => const PorterDashboardScreen();
Widget _findLoads() => const PorterFindLoadsScreen();
Widget _journeySetup() => const JourneySetupScreen();
Widget _optimiser() => const OptimiserScreen();
Widget _routeControl() => const RouteControlScreen(tripId: 'TR-3103');
Widget _deviation() => const DeviationAlertScreen(tripId: 'TR-3103');
Widget _returnLoads() => const ReturnLoadsScreen();
Widget _porterTrips() => const PorterTripsScreen();
Widget _porterTripDetail() => const PorterTripDetailScreen(tripId: 'TR-3103');
Widget _earnings() => const PorterEarningsScreen();
Widget _porterProfile() => const PorterProfileScreen();
Widget _porterAlerts() => const NotificationsScreen(role: UserRole.porter);
Widget _editProfile() => const EditProfileScreen();
