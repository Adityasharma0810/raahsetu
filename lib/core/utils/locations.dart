import '../../models/app_location.dart';

/// Illustrative location constants for the RaahSetu demo.
///
/// These [AppLocation] values are used across screens and widgets for
/// routing, distance estimation, and duration calculations.  They are
/// data-only; no mapping providers are called.
final class Locations {
  const Locations._();

  /// All demo locations, in consistent order.
  static const List<AppLocation> all = <AppLocation>[
    tumakuru,
    hoskote,
    bengaluru,
    devanahalli,
    doddaballapur,
    nelamangala,
    chikkaballapur,
    ramanagara,
    jigani,
    whitefield,
    peenya,
    bidadi,
    magadi,
  ];

  /// Tumakuru (the default origin for many demo loads)
  static const AppLocation tumakuru = AppLocation(
    id: 'tumakuru',
    name: 'Tumakuru',
    town: 'Tumakuru',
    address: 'Tumakuru, Karnataka',
    latitude: 13.3400,
    longitude: 77.3200,
    mapX: 0.5,
    mapY: 0.5,
  );

  /// Hoskote
  static const AppLocation hoskote = AppLocation(
    id: 'hoskote',
    name: 'Hoskote',
    town: 'Hoskote',
    address: 'Hoskote, Karnataka',
    latitude: 13.1000,
    longitude: 77.8200,
    mapX: 0.45,
    mapY: 0.55,
  );

  /// Bengaluru
  static const AppLocation bengaluru = AppLocation(
    id: 'bengaluru',
    name: 'Bengaluru',
    town: 'Bengaluru',
    address: 'Bengaluru, Karnataka',
    latitude: 12.9716,
    longitude: 77.5946,
    mapX: 0.5,
    mapY: 0.5,
  );

  /// Devanahalli
  static const AppLocation devanahalli = AppLocation(
    id: 'devanahalli',
    name: 'Devanahalli',
    town: 'Devanahalli',
    address: 'Devanahalli, Karnataka',
    latitude: 13.1931,
    longitude: 77.7190,
    mapX: 0.52,
    mapY: 0.58,
  );

  /// Doddaballapur
  static const AppLocation doddaballapur = AppLocation(
    id: 'doddaballapur',
    name: 'Doddaballapur',
    town: 'Doddaballapur',
    address: 'Doddaballapur, Karnataka',
    latitude: 13.3000,
    longitude: 77.5000,
    mapX: 0.52,
    mapY: 0.45,
  );

  /// Nelamangala
  static const AppLocation nelamangala = AppLocation(
    id: 'nelamangala',
    name: 'Nelamangala',
    town: 'Nelamangala',
    address: 'Nelamangala, Karnataka',
    latitude: 13.1000,
    longitude: 77.2000,
    mapX: 0.48,
    mapY: 0.5,
  );

  /// Chikkaballapur
  static const AppLocation chikkaballapur = AppLocation(
    id: 'chikkaballapur',
    name: 'Chikkaballapur',
    town: 'Chikkaballapur',
    address: 'Chikkaballapur, Karnataka',
    latitude: 13.0900,
    longitude: 77.5000,
    mapX: 0.46,
    mapY: 0.48,
  );

  /// Ramanagara
  static const AppLocation ramanagara = AppLocation(
    id: 'ramanagara',
    name: 'Ramanagara',
    town: 'Ramanagara',
    address: 'Ramanagara, Karnataka',
    latitude: 12.9300,
    longitude: 77.3000,
    mapX: 0.47,
    mapY: 0.46,
  );

  /// Jigani
  static const AppLocation jigani = AppLocation(
    id: 'jigani',
    name: 'Jigani',
    town: 'Jigani',
    address: 'Jigani, Karnataka',
    latitude: 12.9000,
    longitude: 77.6500,
    mapX: 0.51,
    mapY: 0.53,
  );

  /// Whitefield
  static const AppLocation whitefield = AppLocation(
    id: 'whitefield',
    name: 'Whitefield',
    town: 'Whitefield',
    address: 'Whitefield, Bengaluru',
    latitude: 12.9450,
    longitude: 77.7600,
    mapX: 0.53,
    mapY: 0.57,
  );

  /// Peenya
  static const AppLocation peenya = AppLocation(
    id: 'peenya',
    name: 'Peenya',
    town: 'Peenya',
    address: 'Peenya, Bengaluru',
    latitude: 13.0000,
    longitude: 77.5700,
    mapX: 0.49,
    mapY: 0.5,
  );

  /// Bidadi
  static const AppLocation bidadi = AppLocation(
    id: 'bidadi',
    name: 'Bidadi',
    town: 'Bidadi',
    address: 'Bidadi, Karnataka',
    latitude: 12.8000,
    longitude: 77.5000,
    mapX: 0.44,
    mapY: 0.46,
  );

  /// Magadi
  static const AppLocation magadi = AppLocation(
    id: 'magadi',
    name: 'Magadi',
    town: 'Magadi',
    address: 'Magadi, Karnataka',
    latitude: 13.0000,
    longitude: 77.5000,
    mapX: 0.48,
    mapY: 0.42,
  );
}