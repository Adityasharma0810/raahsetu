import '../../models/app_location.dart';

/// Illustrative locations for the RaahSetu demo. Coordinates are normalised
/// drawing positions, not real GPS readings.
abstract final class MockLocations {
  static const AppLocation tumakuru = AppLocation(
    id: 'tumakuru',
    name: 'Tumakuru APMC Yard',
    town: 'Tumakuru',
    address: 'APMC Yard, Ring Road, Tumakuru, Karnataka 572101',
    latitude: 13.3379,
    longitude: 77.1173,
    mapX: 0.07,
    mapY: 0.30,
  );

  static const AppLocation nelamangala = AppLocation(
    id: 'nelamangala',
    name: 'Nelamangala Mandi',
    town: 'Nelamangala',
    address: 'Bengaluru–Mangaluru Highway, Nelamangala 562123',
    latitude: 13.0996,
    longitude: 77.3937,
    mapX: 0.20,
    mapY: 0.43,
  );

  static const AppLocation doddaballapur = AppLocation(
    id: 'doddaballapur',
    name: 'Doddaballapur Mandi',
    town: 'Doddaballapur',
    address: 'Subhash Road, Doddaballapur, Bengaluru Rural 561203',
    latitude: 13.2945,
    longitude: 77.5378,
    mapX: 0.40,
    mapY: 0.17,
  );

  static const AppLocation devanahalli = AppLocation(
    id: 'devanahalli',
    name: 'Devanahalli APMC',
    town: 'Devanahalli',
    address: 'Old Madras Road, Devanahalli 562110',
    latitude: 13.2437,
    longitude: 77.7126,
    mapX: 0.61,
    mapY: 0.24,
  );

  static const AppLocation chikkaballapur = AppLocation(
    id: 'chikkaballapur',
    name: 'Chikkaballapur Market',
    town: 'Chikkaballapur',
    address: 'Gandhi Circle, Chikkaballapur 562101',
    latitude: 13.4355,
    longitude: 77.7315,
    mapX: 0.85,
    mapY: 0.16,
  );

  static const AppLocation hoskote = AppLocation(
    id: 'hoskote',
    name: 'Hoskote APMC Mandi',
    town: 'Hoskote',
    address: 'Mandi Road, Hoskote, Bengaluru Rural 562114',
    latitude: 13.0707,
    longitude: 77.7981,
    mapX: 0.81,
    mapY: 0.58,
  );

  static const AppLocation bengaluru = AppLocation(
    id: 'bengaluru',
    name: 'Bengaluru APMC Yard',
    town: 'Bengaluru',
    address: 'APMC Yard, Yeshwanthpur, Bengaluru 560022',
    latitude: 13.0234,
    longitude: 77.5490,
    mapX: 0.51,
    mapY: 0.68,
  );

  static const AppLocation peenya = AppLocation(
    id: 'peenya',
    name: 'Peenya Industrial Area',
    town: 'Bengaluru',
    address: 'Phase 2, Peenya Industrial Area, Bengaluru 560058',
    latitude: 13.0300,
    longitude: 77.5160,
    mapX: 0.43,
    mapY: 0.61,
  );

  static const AppLocation whitefield = AppLocation(
    id: 'whitefield',
    name: 'Whitefield Industrial Estate',
    town: 'Bengaluru',
    address: 'Hoodi Circle, Whitefield, Bengaluru 560048',
    latitude: 12.9698,
    longitude: 77.7500,
    mapX: 0.68,
    mapY: 0.66,
  );

  static const AppLocation jigani = AppLocation(
    id: 'jigani',
    name: 'Jigani Industrial Area',
    town: 'Jigani',
    address: 'Jigani–Bommasandra Link Road, Jigani 560105',
    latitude: 12.7845,
    longitude: 77.6410,
    mapX: 0.48,
    mapY: 0.84,
  );

  static const AppLocation ramanagara = AppLocation(
    id: 'ramanagara',
    name: 'Ramanagara Silk Market',
    town: 'Ramanagara',
    address: 'Bengaluru–Mysuru Road, Ramanagara 571511',
    latitude: 12.7111,
    longitude: 77.2800,
    mapX: 0.23,
    mapY: 0.83,
  );

  static const AppLocation bidadi = AppLocation(
    id: 'bidadi',
    name: 'Bidadi Industrial Area',
    town: 'Bidadi',
    address: 'Toyota Plant Road, Bidadi 562109',
    latitude: 12.7956,
    longitude: 77.3860,
    mapX: 0.31,
    mapY: 0.76,
  );

  static const AppLocation magadi = AppLocation(
    id: 'magadi',
    name: 'Magadi Road Warehouse Hub',
    town: 'Magadi',
    address: 'Magadi Main Road, Magadi 562120',
    latitude: 12.9580,
    longitude: 77.2260,
    mapX: 0.27,
    mapY: 0.56,
  );

  static const List<AppLocation> all = <AppLocation>[
    tumakuru,
    nelamangala,
    doddaballapur,
    devanahalli,
    chikkaballapur,
    hoskote,
    bengaluru,
    peenya,
    whitefield,
    jigani,
    ramanagara,
    bidadi,
    magadi,
  ];

  static AppLocation byId(String id) => all.firstWhere(
    (AppLocation location) => location.id == id,
    orElse: () => bengaluru,
  );
}
