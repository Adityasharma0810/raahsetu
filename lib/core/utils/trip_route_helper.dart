import '../../l10n/l10n.dart';
import '../../models/app_location.dart';
import '../../models/trip_model.dart';
import 'locations.dart';

/// Matches [rawName] against known [Locations.all] and returns its localized
/// display name; otherwise returns [rawName] trimmed.
String localizeLocationName(AppLocalizations l10n, String rawName) {
  final String trimmed = normalizeLocationLabel(rawName);
  if (trimmed.isEmpty) return trimmed;
  final String lower = trimmed.toLowerCase();
  final String head = trimmed.split(',').first.trim().toLowerCase();

  for (final AppLocation loc in Locations.all) {
    if (loc.id.toLowerCase() == lower ||
        loc.name.toLowerCase() == lower ||
        loc.town.toLowerCase() == lower ||
        loc.shortLabel.toLowerCase() == lower ||
        loc.name.toLowerCase() == head ||
        loc.town.toLowerCase() == head) {
      return loc.localizedName(l10n);
    }
  }
  return trimmed;
}

int _parseSequence(Object? raw) {
  if (raw is int) return raw;
  if (raw is num) return raw.toInt();
  if (raw is String) return int.tryParse(raw.trim()) ?? 0;
  return 0;
}

/// Extracts the pickup stop with the lowest `stop_sequence` and the delivery
/// stop with the highest `stop_sequence` on the outbound leg.
///
/// Returns `null` if either a pickup or delivery stop with a non-empty
/// `location_name` is missing.
({String start, String end})? tripRouteEndpoints(
  List<Map<String, dynamic>> stops,
) {
  String? startName;
  int? minPickupSeq;
  String? endName;
  int? maxDeliverySeq;

  for (final Map<String, dynamic> stop in stops) {
    if (stop['is_return_leg'] == true) continue;
    final String type = (stop['stop_type'] as String? ?? '').trim().toLowerCase();
    final String name = normalizeLocationLabel(
      stop['location_name'] as String? ?? '',
    );
    if (name.isEmpty) continue;
    final int seq = _parseSequence(stop['stop_sequence']);

    if (type == 'pickup') {
      if (minPickupSeq == null || seq < minPickupSeq) {
        minPickupSeq = seq;
        startName = name;
      }
    } else if (type == 'delivery') {
      if (maxDeliverySeq == null || seq >= maxDeliverySeq) {
        maxDeliverySeq = seq;
        endName = name;
      }
    }
  }

  if (startName == null || endName == null) return null;
  return (start: startName, end: endName);
}

/// Formats a localized `"Start → End"` route title from raw trip [stops],
/// falling back to [AppLocalizations.tripFallbackLabel] when stops are missing.
String formatTripRouteTitle(
  AppLocalizations l10n,
  List<Map<String, dynamic>> stops,
) {
  final ({String start, String end})? endpoints = tripRouteEndpoints(stops);
  if (endpoints == null) return l10n.tripFallbackLabel;
  return '${localizeLocationName(l10n, endpoints.start)} → '
      '${localizeLocationName(l10n, endpoints.end)}';
}

/// Formats a localized `"Start → End"` route title from a [Trip] model.
String tripRouteTitleFromTrip(AppLocalizations l10n, Trip trip) {
  return '${trip.start.localizedName(l10n)} → ${trip.end.localizedName(l10n)}';
}

/// Maps an API trip status string to a localized display label.
String localizedTripStatus(AppLocalizations l10n, String status) {
  return switch (status) {
    'proposed' => l10n.trips_statusProposed,
    'accepted' => l10n.trips_statusAccepted,
    'in_transit' => l10n.trips_statusInProgress,
    'completed' => l10n.trips_statusCompleted,
    'cancelled' => l10n.trips_statusCancelled,
    _ => status,
  };
}
