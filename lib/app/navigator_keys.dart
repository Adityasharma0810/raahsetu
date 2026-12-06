import 'package:material_ui/material_ui.dart';

/// The root navigator, shared so the assistant can open its sheet from the
/// overlay that sits above the router.
final GlobalKey<NavigatorState> rootNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'root');
