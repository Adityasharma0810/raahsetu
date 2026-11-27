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

  String get shortLabel => '$name, $town';

  String get townOnly => town;

  @override
  bool operator ==(Object other) => other is AppLocation && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => '$name ($town)';
}
