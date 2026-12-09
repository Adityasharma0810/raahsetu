import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as mui;

import '../models/app_location.dart';
import '../models/freight_request_model.dart';
import '../models/freight_state.dart';
import '../models/trip_model.dart';
import 'app_localizations.dart';

export 'app_localizations.dart';

/// Full list of localization delegates including `material_ui`'s localized
/// Material/Cupertino delegates for Kannada, Hindi, and English.
const List<LocalizationsDelegate<dynamic>> appLocalizationsDelegates =
    <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      ...mui.GlobalMaterialLocalizations.delegates,
    ];

/// Localization helpers used across the app.
///
/// The English localization is used as a safe fallback so widgets can also be
/// rendered in tests or previews that do not install the localization
/// delegates yet.
extension AppLocalizationsContext on BuildContext {
  AppLocalizations get l10n =>
      Localizations.of<AppLocalizations>(this, AppLocalizations) ??
      lookupAppLocalizations(const Locale('en'));
}

/// Best-effort locale for screens that render before the app-wide
/// localization delegates are installed (for example the configuration error
/// screen).
AppLocalizations deviceLocalizations() {
  final String code =
      WidgetsBinding.instance.platformDispatcher.locale.languageCode;
  final String supported = <String>['kn', 'hi', 'en'].contains(code)
      ? code
      : 'en';
  return lookupAppLocalizations(Locale(supported));
}

extension LocalizedAppLocation on AppLocation {
  String localizedName(AppLocalizations l10n) {
    return switch (id) {
      'tumakuru' => l10n.locationTumakuru,
      'hoskote' => l10n.locationHoskote,
      'bengaluru' => l10n.locationBengaluru,
      'devanahalli' => l10n.locationDevanahalli,
      'doddaballapur' => l10n.locationDoddaballapur,
      'nelamangala' => l10n.locationNelamangala,
      'chikkaballapur' => l10n.locationChikkaballapur,
      'ramanagara' => l10n.locationRamanagara,
      'jigani' => l10n.locationJigani,
      'whitefield' => l10n.locationWhitefield,
      'peenya' => l10n.locationPeenya,
      'bidadi' => l10n.locationBidadi,
      'magadi' => l10n.locationMagadi,
      _ => normalizeLocationLabel(name),
    };
  }

  /// Display label with the town kept for disambiguation, matching the
  /// previous `shortLabel` format but with localized place names.
  String localizedShortLabel(AppLocalizations l10n) {
    final String localized = normalizeLocationLabel(localizedName(l10n));
    final String displayName = normalizeLocationLabel(name);
    final String displayTown = normalizeLocationLabel(town);
    if (displayName.toLowerCase() == displayTown.toLowerCase() ||
        localized.toLowerCase() == displayTown.toLowerCase()) {
      return localized;
    }
    return '$localized, $displayTown';
  }
}

extension LocalizedRequestStatus on RequestStatus {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    RequestStatus.waiting => l10n.statusWaiting,
    RequestStatus.pooling => l10n.statusPooling,
    RequestStatus.matched => l10n.statusMatched,
    RequestStatus.inTransit => l10n.statusInTransit,
    RequestStatus.delivered => l10n.statusDelivered,
    RequestStatus.cancelled => l10n.statusCancelled,
  };
}

RequestStatus requestStatusFromApi(String? raw) {
  return switch ((raw ?? '').toLowerCase()) {
    'pooling' || 'pooled' || 'shared' => RequestStatus.pooling,
    'matched' || 'assigned' || 'accepted' || 'booked' => RequestStatus.matched,
    'in_transit' || 'in transit' || 'dispatched' => RequestStatus.inTransit,
    'delivered' || 'completed' => RequestStatus.delivered,
    'cancelled' || 'canceled' => RequestStatus.cancelled,
    _ => RequestStatus.waiting,
  };
}

String shipmentStatusLabel(AppLocalizations l10n, String? raw) {
  if ((raw ?? '').trim().toLowerCase() == 'booked') {
    return l10n.trips_statusAccepted;
  }
  return raw ?? 'pending';
}

extension LocalizedUrgency on Urgency {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    Urgency.standard => l10n.urgencyStandard,
    Urgency.priority => l10n.urgencyPriority,
    Urgency.critical => l10n.urgencyCritical,
  };
}

extension LocalizedCargoCategory on CargoCategory {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    CargoCategory.agricultural => l10n.categoryFarm,
    CargoCategory.rawMaterial => l10n.categoryBuilding,
    CargoCategory.industrial => l10n.categoryBuilding,
    CargoCategory.fertiliser => l10n.categoryFarm,
    CargoCategory.construction => l10n.categoryBuilding,
    CargoCategory.packaged => l10n.categoryPackaged,
    CargoCategory.consumer => l10n.categoryPackaged,
    CargoCategory.other => l10n.categoryOther,
  };
}

extension LocalizedWeightUnit on WeightUnit {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    WeightUnit.kilograms => l10n.unitKilograms,
    WeightUnit.quintals => l10n.unitQuintals,
    WeightUnit.tonnes => l10n.unitTonnes,
    WeightUnit.packages => l10n.unitPackages,
    WeightUnit.cubicMetres => l10n.unitCubicMetres,
  };

  String localizedShortLabel(AppLocalizations l10n) => switch (this) {
    WeightUnit.kilograms => l10n.unitKgShort,
    WeightUnit.quintals => l10n.unitQuintalShort,
    WeightUnit.tonnes => l10n.unitTonneShort,
    WeightUnit.packages => l10n.unitPackageShort,
    WeightUnit.cubicMetres => l10n.unitCubicShort,
  };
}

extension LocalizedTripStatus on TripStatus {
  String localizedLabel(AppLocalizations l10n) => switch (this) {
    TripStatus.upcoming => l10n.statusWaiting,
    TripStatus.inProgress => l10n.statusInTransit,
    TripStatus.completed => l10n.statusDelivered,
    TripStatus.cancelled => l10n.statusCancelled,
  };
}
