import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../models/user_model.dart';
import '../../providers/freight_provider.dart';
import 'assistant_controller.dart';
import 'assistant_models.dart';
import 'form_patch.dart';

const String postRequestRoute = '/requester/post';

/// Runs the UI actions the backend returned.
///
/// This is the second line of defence: the backend already allow-lists routes
/// and fields, and the runner re-checks the route against the user's role.
/// Unknown action types are ignored. There is deliberately no "submit form"
/// action: publishing is always the user's own tap.
abstract final class AssistantActionRunner {
  static bool routeAllowed(UserRole role, String route) {
    if (route.contains('..') || route.contains('://') || !route.startsWith('/')) return false;
    if (route == '/notifications') return true;
    return role == UserRole.requester
        ? route.startsWith('/requester/')
        : route.startsWith('/porter/');
  }

  static String currentPath(GoRouter router) {
    try {
      return router.routerDelegate.currentConfiguration.uri.path;
    } on Object {
      return '';
    }
  }

  static void _open(GoRouter router, UserRole role, String route) {
    if (!routeAllowed(role, route)) return;
    if (currentPath(router) == route) return; // already there: do not stack a duplicate
    router.push(route);
  }

  static void apply({
    required WidgetRef ref,
    required GoRouter router,
    required UserRole role,
    required AssistantReply reply,
  }) {
    // Navigation first, so a form exists before it receives a patch.
    for (final AssistantAction action in reply.actions) {
      if (action.type == 'navigate' && action.route != null) {
        _open(router, role, action.route!);
      }
    }
    for (final AssistantAction action in reply.actions) {
      switch (action.type) {
        case 'form.patch':
          if (role != UserRole.requester) break;
          final FormPatch? patch = FormPatch.fromAction(action.data);
          if (patch == null) break;
          _open(router, role, postRequestRoute);
          ref.read(assistantFormPatchProvider.notifier).state = patch;
        case 'show_message':
          final String? message = action.data['message'] as String?;
          if (message != null && message.isNotEmpty) {
            ref.read(assistantControllerProvider.notifier).addNote(message);
          }
        case 'refresh':
          _refresh(ref);
        default:
          break; // navigate handled above; confirm_action is shown on the message card
      }
    }
  }

  static void _refresh(WidgetRef ref) {
    try {
      ref.read(freightProvider.notifier).refresh();
    } on Object {
      // A failed refresh just leaves the old list; pull-to-refresh still works.
    }
  }

  /// After the user confirms a proposal: refresh lists and open the new record.
  static void afterConfirm({
    required WidgetRef ref,
    required GoRouter router,
    required UserRole role,
    required ConfirmResult result,
  }) {
    if (result.refresh.isNotEmpty) _refresh(ref);
  }
}
