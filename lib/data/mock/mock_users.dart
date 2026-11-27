import '../../models/user_model.dart';
import 'mock_locations.dart';

abstract final class MockUsers {
  static const UserModel aditya = UserModel(
    id: 'u-aditya',
    name: 'Aditya Rao',
    businessName: 'Aditya Precision Works',
    category: UserCategory.smallIndustry,
    phone: '+91 98450 22184',
    location: MockLocations.nelamangala,
    initials: 'AR',
  );

  static const UserModel ramesh = UserModel(
    id: 'u-ramesh',
    name: 'Ramesh Gowda',
    businessName: 'Ramesh Tomato Farm',
    category: UserCategory.farmer,
    phone: '+91 98861 40725',
    location: MockLocations.devanahalli,
    initials: 'RG',
  );

  static const UserModel sunita = UserModel(
    id: 'u-sunita',
    name: 'Sunita Devi',
    businessName: 'Hoskote Women Farmers FPO',
    category: UserCategory.farmer,
    phone: '+91 97410 88316',
    location: MockLocations.doddaballapur,
    initials: 'SD',
  );

  static const UserModel priya = UserModel(
    id: 'u-priya',
    name: 'Priya Shetty',
    businessName: 'Nandi Agri Inputs',
    category: UserCategory.trader,
    phone: '+91 99012 67408',
    location: MockLocations.chikkaballapur,
    initials: 'PS',
  );

  static const UserModel mohan = UserModel(
    id: 'u-mohan',
    name: 'Mohan Kumar',
    businessName: 'Sri Lakshmi Wholesale Traders',
    category: UserCategory.wholesaler,
    phone: '+91 94480 31562',
    location: MockLocations.tumakuru,
    initials: 'MK',
  );

  static const UserModel kiran = UserModel(
    id: 'u-kiran',
    name: 'Kiran Patel',
    businessName: 'Northstar Warehousing',
    category: UserCategory.warehouse,
    phone: '+91 96860 75241',
    location: MockLocations.nelamangala,
    initials: 'KP',
  );

  static const UserModel lakshmi = UserModel(
    id: 'u-lakshmi',
    name: 'Lakshmi Hegde',
    businessName: 'Hegde Poultry & Feed',
    category: UserCategory.retailer,
    phone: '+91 98806 11973',
    location: MockLocations.hoskote,
    initials: 'LH',
  );

  static const List<UserModel> all = <UserModel>[
    aditya,
    ramesh,
    sunita,
    priya,
    mohan,
    kiran,
    lakshmi,
  ];

  static UserModel byId(String id) =>
      all.firstWhere((UserModel user) => user.id == id, orElse: () => aditya);
}
