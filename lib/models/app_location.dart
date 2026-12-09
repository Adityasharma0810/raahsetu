/// A demo location used by every map and route in RaahSetu.
///
/// [mapX] and [mapY] are normalised coordinates (0..1) for the custom
/// map painter. [latitude] and [longitude] are illustrative only.
class AppLocation {
  const AppLocation({
    required this.id,
    required this.name,
    required this.town,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.mapX,
    required this.mapY,
  });

  final String id;
  final String name;
  final String town;
  final String address;
  final double latitude;
  final double longitude;
  final double mapX;
  final double mapY;

  String get shortLabel =>
      name.trim().toLowerCase() == town.trim().toLowerCase()
      ? name
      : '$name, $town';

  String get townOnly => town;

  @override
  bool operator ==(Object other) => other is AppLocation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => '$name ($town)';

  /// Creates an [AppLocation] from raw coordinates and a name string.
  /// Used when converting [ShipmentModel] lat/lng fields into an [AppLocation]
  /// for widgets that expect this type (RouteMap, RouteSummaryBar, etc.).
  factory AppLocation.fromCoordinates({
    required String name,
    required double lat,
    required double lng,
  }) {
    // Approximate normalised map coordinates for the demo canvas.
    // Karnataka bounding box: lat ~11.5-18.5, lng ~74-78.5.
    final double mapX = ((lng - 74.0) / (78.5 - 74.0)).clamp(0.0, 1.0);
    final double mapY = (1.0 - (lat - 11.5) / (18.5 - 11.5)).clamp(0.0, 1.0);
    return AppLocation(
      id: name.toLowerCase().replaceAll(RegExp(r'\s+'), '-'),
      name: name,
      town: name,
      address: name,
      latitude: lat,
      longitude: lng,
      mapX: mapX,
      mapY: mapY,
    );
  }
}
