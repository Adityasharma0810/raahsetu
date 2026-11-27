import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/user_model.dart';

final NotifierProvider<RoleNotifier, UserRole> roleProvider =
    NotifierProvider<RoleNotifier, UserRole>(RoleNotifier.new);

class RoleNotifier extends Notifier<UserRole> {
  @override
  UserRole build() => UserRole.requester;

  void setRole(UserRole role) => state = role;

  void toggle() {
    state = state == UserRole.requester ? UserRole.porter : UserRole.requester;
  }
}
