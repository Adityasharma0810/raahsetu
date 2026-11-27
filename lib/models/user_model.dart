import 'app_location.dart';

enum UserRole { requester, porter }

enum UserCategory {
  farmer('Farmer'),
  smallIndustry('Small industry'),
  trader('Trader'),
  wholesaler('Wholesaler'),
  warehouse('Warehouse'),
  retailer('Retailer'),
  other('Other');

  const UserCategory(this.label);

  final String label;
}

class UserModel {
  const UserModel({
    required this.id,
    required this.name,
    required this.businessName,
    required this.category,
    required this.phone,
    required this.location,
    required this.initials,
    this.role = UserRole.requester,
  });

  final String id;
  final String name;
  final String businessName;
  final UserCategory category;
  final String phone;
  final AppLocation location;
  final String initials;
  final UserRole role;

  UserModel copyWith({
    String? name,
    String? businessName,
    UserCategory? category,
    String? phone,
    AppLocation? location,
    String? initials,
    UserRole? role,
  }) {
    return UserModel(
      id: id,
      name: name ?? this.name,
      businessName: businessName ?? this.businessName,
      category: category ?? this.category,
      phone: phone ?? this.phone,
      location: location ?? this.location,
      initials: initials ?? this.initials,
      role: role ?? this.role,
    );
  }
}
