import '../../models/freight_request_model.dart';
import '../../models/porter_model.dart';
import '../../models/vehicle_model.dart';
import 'mock_locations.dart';

abstract final class MockPorters {
  static const PorterModel mohan = PorterModel(
    id: 'p-mohan',
    name: 'Mohan Gowda',
    phone: '+91 98860 47219',
    vehicle: VehicleModel(
      id: 'v-mohan',
      type: VehicleType.miniTruck,
      registrationNumber: 'KA 05 MN 4821',
      capacityKg: 2000,
      capacityM3: 8,
      fuelType: 'Diesel',
      bodyType: 'Open body with tarpaulin',
      dimensions: '9 ft × 5.5 ft × 5 ft',
    ),
    currentLocation: MockLocations.tumakuru,
    rating: 4.8,
    completedTrips: 128,
    etaMinutes: 25,
    availableSpaceKg: 1550,
    corridors: <String>[
      'Tumakuru–Hoskote',
      'Nelamangala–Bengaluru',
      'Doddaballapur–Hoskote',
    ],
    acceptedCargo: <CargoCategory>[
      CargoCategory.agricultural,
      CargoCategory.packaged,
      CargoCategory.industrial,
      CargoCategory.fertiliser,
    ],
    experienceYears: 9,
    totalEarnings: 486200,
    initials: 'MG',
  );

  static const PorterModel rajesh = PorterModel(
    id: 'p-rajesh',
    name: 'Rajesh Naik',
    phone: '+91 99024 61853',
    vehicle: VehicleModel(
      id: 'v-rajesh',
      type: VehicleType.truck,
      registrationNumber: 'KA 03 AB 7742',
      capacityKg: 5000,
      capacityM3: 18,
      fuelType: 'Diesel',
      bodyType: 'Closed container',
      dimensions: '17 ft × 7 ft × 7 ft',
    ),
    currentLocation: MockLocations.devanahalli,
    rating: 4.7,
    completedTrips: 342,
    etaMinutes: 40,
    availableSpaceKg: 3800,
    corridors: <String>[
      'Devanahalli–Bengaluru',
      'Chikkaballapur–Bengaluru',
      'Hoskote–Tumakuru',
    ],
    acceptedCargo: <CargoCategory>[
      CargoCategory.industrial,
      CargoCategory.construction,
      CargoCategory.packaged,
      CargoCategory.consumer,
    ],
    experienceYears: 14,
    totalEarnings: 1284600,
    initials: 'RN',
  );

  static const PorterModel imran = PorterModel(
    id: 'p-imran',
    name: 'Imran Pasha',
    phone: '+91 97401 29586',
    vehicle: VehicleModel(
      id: 'v-imran',
      type: VehicleType.tempo,
      registrationNumber: 'KA 05 TM 9134',
      capacityKg: 1000,
      capacityM3: 4.5,
      fuelType: 'CNG',
      bodyType: 'Half-body tempo',
      dimensions: '7 ft × 4.5 ft × 4.5 ft',
    ),
    currentLocation: MockLocations.hoskote,
    rating: 4.9,
    completedTrips: 96,
    etaMinutes: 18,
    availableSpaceKg: 220,
    corridors: <String>[
      'Hoskote–Bengaluru',
      'Whitefield–Hoskote',
      'Devanahalli–Bengaluru',
    ],
    acceptedCargo: <CargoCategory>[
      CargoCategory.packaged,
      CargoCategory.consumer,
      CargoCategory.agricultural,
    ],
    experienceYears: 6,
    totalEarnings: 312800,
    initials: 'IP',
  );

  static const PorterModel suresh = PorterModel(
    id: 'p-suresh',
    name: 'Suresh Reddy',
    phone: '+91 98455 73042',
    vehicle: VehicleModel(
      id: 'v-suresh',
      type: VehicleType.tractorTrailer,
      registrationNumber: 'KA 07 TR 2085',
      capacityKg: 2500,
      capacityM3: 10,
      fuelType: 'Diesel',
      bodyType: 'Tractor with flatbed trailer',
      dimensions: '12 ft × 6 ft × 3 ft',
    ),
    currentLocation: MockLocations.ramanagara,
    rating: 4.6,
    completedTrips: 210,
    etaMinutes: 55,
    availableSpaceKg: 2500,
    corridors: <String>[
      'Ramanagara–Bengaluru',
      'Bidadi–Nelamangala',
      'Magadi–Tumakuru',
    ],
    acceptedCargo: <CargoCategory>[
      CargoCategory.agricultural,
      CargoCategory.construction,
      CargoCategory.rawMaterial,
      CargoCategory.fertiliser,
    ],
    experienceYears: 18,
    totalEarnings: 742300,
    initials: 'SR',
  );

  static const List<PorterModel> all = <PorterModel>[
    mohan,
    rajesh,
    imran,
    suresh,
  ];

  static PorterModel byId(String id) => all.firstWhere(
    (PorterModel porter) => porter.id == id,
    orElse: () => mohan,
  );
}
