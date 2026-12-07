import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/api/publish_errors.dart';
import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/locations.dart';
import '../../core/utils/mock_geo.dart';
import '../../l10n/l10n.dart';
import '../../models/app_location.dart';
import '../../features/assistant/assistant_repository.dart';
import '../../features/assistant/assistant_sheet.dart';
import '../../features/assistant/form_patch.dart';
import '../../models/freight_request_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/locale_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

enum _CargoTile {
  vegetables(CargoCategory.agricultural, Icons.eco_rounded),
  fruits(CargoCategory.agricultural, Icons.local_florist_rounded),
  grain(CargoCategory.agricultural, Icons.grain_rounded),
  dairy(CargoCategory.packaged, Icons.local_drink_rounded),
  other(CargoCategory.other, Icons.inventory_2_rounded);

  const _CargoTile(this.category, this.icon);

  final CargoCategory category;
  final IconData icon;

  String label(AppLocalizations l10n) => switch (this) {
        _CargoTile.vegetables => l10n.postReqCatVegetables,
        _CargoTile.fruits => l10n.postReqCatFruits,
        _CargoTile.grain => l10n.postReqCatGrain,
        _CargoTile.dairy => l10n.postReqCatDairy,
        _CargoTile.other => l10n.postReqCatOther,
      };

  static _CargoTile fromName(String? name) {
    for (final _CargoTile tile in _CargoTile.values) {
      if (tile.name == name) return tile;
    }
    return _CargoTile.vegetables;
  }
}

class PostRequestScreen extends ConsumerStatefulWidget {
  const PostRequestScreen({super.key});

  @override
  ConsumerState<PostRequestScreen> createState() => _PostRequestScreenState();
}

class _PostRequestScreenState extends ConsumerState<PostRequestScreen> {
  static const String _draftKey = 'post_request_draft_v1';
  static const String _lastPickupKey = 'post_request_last_pickup_id';
  static const String _lastDeliveryKey = 'post_request_last_delivery_id';
  static const String _lastCargoTileKey = 'post_request_last_cargo_tile';

  int _step = 0;

  // Step 1: What are you moving?
  _CargoTile _cargoTile = _CargoTile.vegetables;
  final TextEditingController _cargoName = TextEditingController();
  double _weightKg = 100;
  WeightUnit _unit = WeightUnit.kilograms;
  double? _quantity;
  CargoCategory? _category;
  Urgency? _urgency;
  DateTime? _customDeadline;

  // Step 2: From where, to where?
  AppLocation? _pickup;
  AppLocation? _delivery;
  String? _routeError;

  // Step 3: When? + collapsed More options
  DateTime _pickupDate = _today();
  static const String _pickupWindow = '9:00 AM – 12:00 PM';
  bool _perishable = false;
  bool _flexiblePickup = true;
  static const double _maxWaiting = 3;
  String _vehiclePreference = 'Any available vehicle';
  bool _allowPooling = true;
  bool _multipleStops = true;
  final TextEditingController _instructions = TextEditingController();
  final TextEditingController _harvestTime = TextEditingController(text: '6:00 AM');
  final TextEditingController _shelfLife = TextEditingController(text: '24');
  final TextEditingController _maxTransit = TextEditingController(text: '8');

  bool _publishing = false;

  static DateTime _today() {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime _tomorrow() => _today().add(const Duration(days: 1));

  static bool _isSameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  static const List<String> _vehicles = <String>[
    'Any available vehicle',
    'Mini truck',
    'Pickup',
    'Tempo',
    '5-tonne truck',
    'Closed container',
    'Tractor + trailer',
  ];

  // ---- Assistant (Saathi) integration ----------------------------------
  int _lastPatchNonce = 0;
  _FormSnapshot? _undo;
  int _patchCount = 0;

  @override
  void initState() {
    super.initState();
    _loadSmartDefaultsAndDraft();
    AssistantFormRegistry.register('post_request', _assistantSnapshot);
    // A patch may already be waiting if the assistant opened this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingPatch();
    });
  }

  @override
  void dispose() {
    AssistantFormRegistry.unregister('post_request');
    _cargoName.dispose();
    _instructions.dispose();
    _harvestTime.dispose();
    _shelfLife.dispose();
    _maxTransit.dispose();
    super.dispose();
  }

  AppLocation? _findLocation(String? id) {
    if (id == null || id.isEmpty) return null;
    for (final AppLocation loc in Locations.all) {
      if (loc.id == id) return loc;
    }
    return null;
  }

  void _loadSmartDefaultsAndDraft() {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;

    final String? lastPickup = prefs.getString(_lastPickupKey);
    final String? lastDelivery = prefs.getString(_lastDeliveryKey);
    final String? lastTile = prefs.getString(_lastCargoTileKey);
    _pickup = _findLocation(lastPickup);
    _delivery = _findLocation(lastDelivery);
    _cargoTile = _CargoTile.fromName(lastTile);

    final String? rawDraft = prefs.getString(_draftKey);
    if (rawDraft == null || rawDraft.isEmpty) return;
    try {
      final Object? decoded = jsonDecode(rawDraft);
      if (decoded is! Map<String, dynamic>) return;
      _step = (decoded['step'] as int?)?.clamp(0, 3) ?? 0;
      _cargoTile = _CargoTile.fromName(decoded['cargoTile'] as String?);
      _cargoName.text = (decoded['cargoName'] as String?) ?? '';
      _weightKg = ((decoded['weightKg'] as num?)?.toDouble() ?? 100)
          .clamp(10, 15000);
      final String? unitName = decoded['unit'] as String?;
      for (final WeightUnit u in WeightUnit.values) {
        if (u.name == unitName) _unit = u;
      }
      _quantity = (decoded['quantity'] as num?)?.toDouble();
      _category = CargoCategory.values.asNameMap()[decoded['category']];
      _urgency = Urgency.values.asNameMap()[decoded['urgency']];
      _customDeadline =
          DateTime.tryParse((decoded['deadline'] as String?) ?? '');
      _pickup = _findLocation(decoded['pickupId'] as String?) ?? _pickup;
      _delivery = _findLocation(decoded['deliveryId'] as String?) ?? _delivery;
      final String? dateIso = decoded['pickupDate'] as String?;
      if (dateIso != null) {
        final DateTime? parsed = DateTime.tryParse(dateIso);
        if (parsed != null && !parsed.isBefore(_today())) {
          _pickupDate = DateTime(parsed.year, parsed.month, parsed.day);
        }
      }
      _perishable = (decoded['perishable'] as bool?) ?? false;
      _flexiblePickup = (decoded['flexiblePickup'] as bool?) ?? true;
      _vehiclePreference =
          (decoded['vehiclePreference'] as String?) ?? 'Any available vehicle';
      _allowPooling = (decoded['allowPooling'] as bool?) ?? true;
      _multipleStops = (decoded['multipleStops'] as bool?) ?? true;
      _instructions.text = (decoded['instructions'] as String?) ?? '';
    } on Object {
      // Ignore corrupt draft and keep smart defaults.
    }
  }

  Future<void> _saveDraft() async {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    final Map<String, dynamic> data = <String, dynamic>{
      'step': _step,
      'cargoTile': _cargoTile.name,
      'cargoName': _cargoName.text.trim(),
      'weightKg': _weightKg,
      'unit': _unit.name,
      'quantity': _quantity,
      'category': _category?.name,
      'urgency': _urgency?.name,
      'deadline': _customDeadline?.toIso8601String(),
      'pickupId': _pickup?.id,
      'deliveryId': _delivery?.id,
      'pickupDate': _pickupDate.toIso8601String(),
      'perishable': _perishable,
      'flexiblePickup': _flexiblePickup,
      'vehiclePreference': _vehiclePreference,
      'allowPooling': _allowPooling,
      'multipleStops': _multipleStops,
      'instructions': _instructions.text.trim(),
    };
    await prefs.setString(_draftKey, jsonEncode(data));
  }

  Future<void> _clearDraftAndSaveDefaults() async {
    final SharedPreferences? prefs = ref.read(sharedPreferencesProvider);
    if (prefs == null) return;
    await prefs.remove(_draftKey);
    if (_pickup != null) await prefs.setString(_lastPickupKey, _pickup!.id);
    if (_delivery != null) {
      await prefs.setString(_lastDeliveryKey, _delivery!.id);
    }
    await prefs.setString(_lastCargoTileKey, _cargoTile.name);
  }

  double get _distanceKm {
    if (_pickup == null || _delivery == null) return 0;
    if (_pickup!.id == _delivery!.id) return 0;
    return MockGeo.distanceKm(_pickup!, _delivery!);
  }

  PriceBreakdown get _breakdown => PriceBreakdown.illustrative(
        distanceKm: _distanceKm,
        weightKg: _weightKg,
        pooled: _allowPooling,
        discountPercent: 15,
        extraStops: _allowPooling && _multipleStops ? 1 : 0,
      );

  DateTime get _deadline {
    final DateTime? custom = _customDeadline;
    if (custom != null && custom.isAfter(_pickupDate)) return custom;
    return DateTime(_pickupDate.year, _pickupDate.month, _pickupDate.day + 1, 18);
  }

  String? _validateRoute() {
    final AppLocalizations l10n = context.l10n;
    if (_pickup == null) return l10n.postReqPickupRequired;
    if (_delivery == null) return l10n.postReqDeliveryRequired;
    if (_pickup!.id == _delivery!.id) return l10n.postReqSameLocation;
    if (_distanceKm <= 0) return l10n.postReqDistanceInvalid;
    return null;
  }

  /// What the assistant is told about this form on every message.
  /// Deliberately small: no instructions text, no phone numbers.
  Map<String, dynamic> _assistantSnapshot() {
    String day(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    return <String, dynamic>{
      'step': _step,
      'draft': <String, dynamic>{
        'cargo.name': _cargoName.text.trim(),
        'cargo.weight_kg': _weightKg,
        'cargo.perishable': _perishable,
        'cargo.urgency': _effectiveUrgency.name,
        'route.pickup': _pickup?.id,
        'route.delivery': _delivery?.id,
        'route.pickup_date': day(_pickupDate),
        'route.deadline': _deadline.toIso8601String(),
        'prefs.vehicle': _vehiclePreference,
      },
    };
  }

  void _consumePendingPatch() {
    final FormPatch? patch = ref.read(assistantFormPatchProvider);
    if (patch == null || patch.form != 'post_request') return;
    ref.read(assistantFormPatchProvider.notifier).state = null;
    _applyPatch(patch);
  }

  _FormSnapshot _takeSnapshot() => _FormSnapshot(
        cargoName: _cargoName.text,
        cargoTile: _cargoTile,
        quantity: _quantity,
        weight: _weightKg,
        instructions: _instructions.text,
        category: _category,
        unit: _unit,
        urgency: _urgency,
        perishable: _perishable,
        pickup: _pickup,
        delivery: _delivery,
        pickupDate: _pickupDate,
        deadline: _customDeadline,
        vehicle: _vehiclePreference,
        step: _step,
      );

  void _restoreSnapshot(_FormSnapshot snap) {
    setState(() {
      _cargoName.text = snap.cargoName;
      _cargoTile = snap.cargoTile;
      _quantity = snap.quantity;
      _weightKg = snap.weight;
      _instructions.text = snap.instructions;
      _category = snap.category;
      _unit = snap.unit;
      _urgency = snap.urgency;
      _perishable = snap.perishable;
      _pickup = snap.pickup;
      _delivery = snap.delivery;
      _pickupDate = snap.pickupDate;
      _customDeadline = snap.deadline;
      _vehiclePreference = snap.vehicle;
      _step = snap.step;
      _routeError = null;
      _undo = null;
    });
    _saveDraft();
  }

  /// Applies one validated field. Returns false (and changes nothing) for an
  /// unknown field or a value the form cannot represent. `terms.accepted` is
  /// intentionally not handled: only the user can accept the notice.
  bool _setField(String key, Object? value) {
    try {
      switch (key) {
        case 'cargo.name':
          _cargoName.text = (value as String).trim();
        case 'cargo.category':
          final category = CargoCategory.values.byName(value as String);
          if (_cargoTile.category != category) {
            _cargoTile = _CargoTile.values.firstWhere(
              (tile) => tile.category == category,
              orElse: () => _CargoTile.other,
            );
          }
          _category = category;
        case 'cargo.quantity':
          _quantity = (value as num).toDouble();
        case 'cargo.unit':
          _unit = WeightUnit.values.byName(value as String);
        case 'cargo.weight_kg':
          _weightKg = (value as num).toDouble();
          if (_unit == WeightUnit.kilograms) _quantity = null;
        case 'cargo.instructions':
          _instructions.text = (value as String).trim();
        case 'cargo.perishable':
          _perishable = value as bool;
        case 'cargo.urgency':
          _urgency = Urgency.values.byName(value as String);
        case 'route.pickup':
          _pickup = Locations.all.firstWhere((AppLocation l) => l.id == value);
        case 'route.delivery':
          _delivery = Locations.all.firstWhere((AppLocation l) => l.id == value);
        case 'route.pickup_date':
          final DateTime day = DateTime.parse(value as String);
          _pickupDate = DateTime(day.year, day.month, day.day);
        case 'route.deadline':
          _customDeadline = DateTime.parse(value as String);
        case 'prefs.vehicle':
          if (!_vehicles.contains(value)) return false;
          _vehiclePreference = value as String;
        default:
          return false;
      }
      return true;
    } on Object {
      return false;
    }
  }

  /// Never jump past a step whose required details are still missing.
  int _firstIncompleteStep() {
    if (_weightKg <= 0) return 0;
    if (_validateRoute() != null) return 1;
    return 3;
  }

  void _applyPatch(FormPatch patch) {
    if (patch.nonce == _lastPatchNonce) return;
    _lastPatchNonce = patch.nonce;
    final _FormSnapshot before = _takeSnapshot();
    int applied = 0;
    setState(() {
      for (final MapEntry<String, dynamic> entry in patch.fields.entries) {
        if (_setField(entry.key, entry.value)) applied++;
      }
      if (applied == 0) return;
      if (patch.fields.containsKey('cargo.weight_kg') &&
          patch.fields['cargo.quantity'] is num) {
        _quantity = (patch.fields['cargo.quantity'] as num).toDouble();
      }
      _routeError = null;
      int target = patch.step ?? _step;
      final int limit = _firstIncompleteStep();
      if (target > limit) target = limit;
      if (target < 0) target = 0;
      _step = target;
      _undo = before;
      _patchCount = applied;
    });
    if (applied > 0) _saveDraft();
  }

  void _next() {
    FocusScope.of(context).unfocus();
    if (_step == 0) {
      if (_weightKg <= 0) {
        showAppSnackBar(
          context,
          context.l10n.postReqWeightInvalid,
          icon: Icons.info_outline_rounded,
        );
        return;
      }
      setState(() => _step = 1);
      _saveDraft();
      return;
    }
    if (_step == 1) {
      final String? err = _validateRoute();
      if (err != null) {
        setState(() => _routeError = err);
        return;
      }
      setState(() {
        _routeError = null;
        _step = 2;
      });
      _saveDraft();
      return;
    }
    if (_step == 2) {
      setState(() => _step = 3);
      _saveDraft();
      return;
    }
    _publish();
  }

  void _back() {
    FocusScope.of(context).unfocus();
    if (_step == 0) {
      _close();
      return;
    }
    setState(() => _step -= 1);
    _saveDraft();
  }

  Future<void> _close() async {
    _saveDraft();
    if (mounted) context.pop();
  }

  void _adjustWeight(double delta) {
    setState(() {
      _weightKg = (_weightKg + delta).clamp(10, 15000);
      _quantity = null;
      _unit = WeightUnit.kilograms;
    });
    _saveDraft();
  }

  void _swapLocations() {
    setState(() {
      final AppLocation? temp = _pickup;
      _pickup = _delivery;
      _delivery = temp;
      _routeError = null;
    });
    _saveDraft();
  }

  Future<void> _pickDate() async {
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: _pickupDate.isBefore(_today()) ? _today() : _pickupDate,
      firstDate: _today(),
      lastDate: _today().add(const Duration(days: 60)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _pickupDate = DateTime(picked.year, picked.month, picked.day);
    });
    _saveDraft();
  }

  void _showPriceDetails(BuildContext context) {
    final l10n = context.l10n;
    final PriceBreakdown b = _breakdown;
    final TextTheme text = Theme.of(context).textTheme;
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(l10n.reqDetail_priceBreakdown, style: text.titleLarge),
              const SizedBox(height: 12),
              DetailRow(
                label: l10n.reqHome_baseHandling,
                value: formatRupees(b.baseCost),
                icon: Icons.inventory_2_outlined,
              ),
              DetailRow(
                label: l10n.reqHome_weightShare,
                value: formatRupees(b.weightShare),
                icon: Icons.scale_outlined,
              ),
              DetailRow(
                label: l10n.tripDetail_distance,
                value: formatRupees(b.distanceShare),
                icon: Icons.route_outlined,
              ),
              if (b.sharedLoadDiscount > 0)
                DetailRow(
                  label: l10n.postReqPoolingDetailLabel,
                  value: '-${formatRupees(b.sharedLoadDiscount)}',
                  icon: Icons.savings_outlined,
                ),
              const Divider(height: 16),
              DetailRow(
                label: l10n.reqHome_total,
                value: formatRupees(b.total),
                icon: Icons.currency_rupee_rounded,
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  child: Text(l10n.close),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Urgency get _effectiveUrgency =>
      _urgency ?? (_perishable ? Urgency.priority : Urgency.standard);

  Future<void> _publish() async {
    if (_publishing) return;
    final AppLocalizations l10n = context.l10n;
    final String? routeError = _validateRoute();
    if (routeError != null) {
      setState(() {
        _step = 1;
        _routeError = routeError;
      });
      return;
    }

    final String effectiveName = _cargoName.text.trim().isEmpty
        ? _cargoTile.label(l10n)
        : _cargoName.text.trim();

    setState(() => _publishing = true);
    try {
      final FreightRequestDraft draft = FreightRequestDraft(
        cargoName: effectiveName,
        category: _category ?? _cargoTile.category,
        quantity: _quantity ?? _weightKg,
        unit: _unit,
        weightKg: _weightKg,
        volumeM3: (_weightKg / 500).clamp(0.5, 30.0),
        specialHandling: _perishable ? l10n.postReqPerishableCargo : 'Standard',
        isPerishable: _perishable,
        harvestTime: _perishable ? _harvestTime.text.trim() : null,
        shelfLifeHours:
            _perishable ? int.tryParse(_shelfLife.text.trim()) : null,
        maxTransitHours:
            _perishable ? int.tryParse(_maxTransit.text.trim()) : null,
        urgency: _effectiveUrgency,
        pickup: _pickup!,
        delivery: _delivery!,
        distanceKm: _distanceKm,
        pickupDate: _pickupDate,
        pickupWindow: _pickupWindow,
        deliveryDeadline: _deadline,
        flexiblePickup: _flexiblePickup,
        maxWaitingHours: _maxWaiting.round(),
        budget: null,
        vehiclePreference: _vehiclePreference,
        instructions: _instructions.text.trim(),
        allowPooling: _allowPooling,
        expectedDiscountPercent: _allowPooling ? 15 : 0,
        multipleStopsAllowed: _allowPooling && _multipleStops,
      );
      final String id =
          await ref.read(freightProvider.notifier).postRequest(draft);
      await _clearDraftAndSaveDefaults();
      if (!mounted) return;
      setState(() => _publishing = false);
      showAppSnackBar(context, l10n.postReqShipmentPublished);
      context.pushReplacement('/requester/request/$id');
    } catch (error) {
      if (mounted) {
        setState(() => _publishing = false);
        showAppSnackBar(
          context,
          publishFailureMessage(error),
          icon: Icons.error_outline_rounded,
          iconColor: AppColors.error,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    ref.listen<FormPatch?>(assistantFormPatchProvider, (FormPatch? _, FormPatch? next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _consumePendingPatch();
      });
    });
    final bool assistantOn = ref.watch(assistantAvailableProvider).valueOrNull ?? false;
    final List<String> titles = <String>[
      l10n.postReqStep1Question,
      l10n.postReqStep2Question,
      l10n.postReqStep3Question,
      l10n.postReqReviewTitle,
    ];

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(l10n.postReqTitle),
        leading: IconButton(
          tooltip: l10n.close,
          onPressed: _close,
          icon: const Icon(Icons.close_rounded),
        ),
        actions: <Widget>[
          if (assistantOn)
            IconButton(
              tooltip: 'Ask Saathi',
              onPressed: () => showAssistantSheet(GoRouter.of(context)),
              icon: const Icon(Icons.support_agent_rounded, color: AppColors.primary),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                l10n.stepOf(_step + 1, 4),
                style: text.labelSmall?.copyWith(
                  color: AppColors.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (_undo != null)
            _AssistantPatchBanner(
              count: _patchCount,
              onUndo: () => _restoreSnapshot(_undo!),
              onDismiss: () => setState(() => _undo = null),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ClipRRect(
                  borderRadius: BorderRadius.circular(100),
                  child: LinearProgressIndicator(
                    value: (_step + 1) / 4,
                    minHeight: 6,
                    backgroundColor: AppColors.softGrey,
                  ),
                ),
                const SizedBox(height: 10),
                Text(titles[_step], style: text.titleLarge),
              ],
            ),
          ),
          Expanded(
            child: switch (_step) {
              0 => _buildStep1What(l10n, text),
              1 => _buildStep2Where(l10n, text),
              2 => _buildStep3When(l10n, text),
              _ => _buildReviewStep(l10n, text),
            },
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: Row(
            children: <Widget>[
              if (_step > 0) ...<Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _publishing ? null : _back,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 52),
                    ),
                    child: Text(l10n.back),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _publishing ? null : _next,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 56),
                  ),
                  child: _publishing
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          _step == 3 ? l10n.postReqSendRequest : l10n.next,
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep1What(AppLocalizations l10n, TextTheme text) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            for (final _CargoTile tile in _CargoTile.values)
              SizedBox(
                width: 152,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    setState(() {
                      _cargoTile = tile;
                      _category = null;
                    });
                    _saveDraft();
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: _cargoTile == tile
                          ? AppColors.softGreen
                          : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _cargoTile == tile
                            ? AppColors.primary
                            : AppColors.border,
                        width: _cargoTile == tile ? 2 : 1,
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Icon(
                          tile.icon,
                          size: 26,
                          color: _cargoTile == tile
                              ? AppColors.primary
                              : AppColors.textSecondary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            tile.label(l10n),
                            style: text.titleSmall?.copyWith(
                              color: _cargoTile == tile
                                  ? AppColors.primary
                                  : AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _cargoName,
          onChanged: (_) => _saveDraft(),
          decoration: InputDecoration(
            labelText: l10n.postReqItemNameOptional,
            hintText: _cargoTile.label(l10n),
            prefixIcon: const Icon(Icons.edit_outlined),
          ),
        ),
        const SizedBox(height: 18),
        AppCard(
          padding: const EdgeInsets.all(16),
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(l10n.postReqQuantityLabel, style: text.titleSmall),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: OutlinedButton(
                      onPressed: () => _adjustWeight(-50),
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(52, 52),
                      ),
                      child: Semantics(
                        label: l10n.postReqDecreaseQty,
                        child: const Icon(Icons.remove_rounded, size: 24),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${_weightKg.round()} kg',
                      textAlign: TextAlign.center,
                      style: text.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    height: 52,
                    child: FilledButton(
                      onPressed: () => _adjustWeight(50),
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(52, 52),
                      ),
                      child: Semantics(
                        label: l10n.postReqIncreaseQty,
                        child: const Icon(Icons.add_rounded, size: 24),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final double preset in <double>[50, 100, 250, 500, 1000])
                    ChoiceChip(
                      label: Text('${preset.round()} kg'),
                      selected: _weightKg == preset,
                      onSelected: (_) {
                        setState(() => _weightKg = preset);
                        _saveDraft();
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep2Where(AppLocalizations l10n, TextTheme text) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        LocationPickerField(
          label: l10n.postReqPickupLocationLabel,
          value: _pickup,
          pickerTitle: l10n.postReqPickupLocationPicker,
          icon: Icons.trip_origin_rounded,
          onChanged: (AppLocation loc) {
            setState(() {
              _pickup = loc;
              _routeError = null;
            });
            _saveDraft();
          },
        ),
        const SizedBox(height: 10),
        Center(
          child: OutlinedButton.icon(
            onPressed: (_pickup == null && _delivery == null)
                ? null
                : _swapLocations,
            icon: const Icon(Icons.swap_vert_rounded, size: 20),
            label: Text(l10n.postReqSwapLocations),
          ),
        ),
        const SizedBox(height: 10),
        LocationPickerField(
          label: l10n.postReqDeliveryLocationLabel,
          value: _delivery,
          pickerTitle: l10n.postReqDeliveryLocationPicker,
          icon: Icons.location_on_rounded,
          onChanged: (AppLocation loc) {
            setState(() {
              _delivery = loc;
              _routeError = null;
            });
            _saveDraft();
          },
        ),
        if (_routeError != null) ...<Widget>[
          const SizedBox(height: 12),
          InfoBanner(
            message: _routeError!,
            tone: BannerTone.error,
            icon: Icons.error_outline_rounded,
          ),
        ],
        if (_pickup != null && _delivery != null && _distanceKm > 0) ...<Widget>[
          const SizedBox(height: 16),
          AppCard(
            padding: const EdgeInsets.all(10),
            elevated: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                RouteMap(
                  route: <AppLocation>[_pickup!, _delivery!],
                  height: 165,
                  showLegend: false,
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: SoftChip(
                    label: l10n.postReqDistanceChip(_distanceKm.round()),
                    icon: Icons.straighten_rounded,
                    dense: true,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildStep3When(AppLocalizations l10n, TextTheme text) {
    final bool isToday = _isSameDay(_pickupDate, _today());
    final bool isTomorrow = _isSameDay(_pickupDate, _tomorrow());
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: <Widget>[
            ChoiceChip(
              label: Text(l10n.postReqToday),
              selected: isToday,
              onSelected: (_) {
                setState(() => _pickupDate = _today());
                _saveDraft();
              },
            ),
            ChoiceChip(
              label: Text(l10n.postReqTomorrow),
              selected: isTomorrow,
              onSelected: (_) {
                setState(() => _pickupDate = _tomorrow());
                _saveDraft();
              },
            ),
            ActionChip(
              avatar: const Icon(Icons.calendar_today_rounded, size: 18),
              label: Text(
                (!isToday && !isTomorrow)
                    ? formatDateShort(_pickupDate)
                    : l10n.postReqPickDate,
              ),
              onPressed: _pickDate,
            ),
          ],
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(14),
          elevated: false,
          child: DetailRow(
            label: l10n.postReqPickupDateLabel,
            value: formatDateShort(_pickupDate),
            icon: Icons.event_available_rounded,
          ),
        ),
        const SizedBox(height: 16),
        AppCard(
          padding: EdgeInsets.zero,
          elevated: false,
          child: ExpansionTile(
            title: Text(l10n.postReqMoreOptions, style: text.titleSmall),
            subtitle: Text(
              l10n.postReqMoreOptionsHint,
              style: text.bodySmall?.copyWith(color: AppColors.textSecondary),
            ),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: <Widget>[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.postReqPerishableCargo),
                subtitle: Text(l10n.postReqPerishableCardSubtitle),
                value: _perishable,
                onChanged: (bool val) {
                  setState(() => _perishable = val);
                  _saveDraft();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.postReqFlexiblePickup),
                subtitle: Text(l10n.postReqFlexiblePickupSubtitle),
                value: _flexiblePickup,
                onChanged: (bool val) {
                  setState(() => _flexiblePickup = val);
                  _saveDraft();
                },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(l10n.postReqAllowPooled),
                subtitle: Text(l10n.postReqAllowPooledSubtitle),
                value: _allowPooling,
                onChanged: (bool val) {
                  setState(() => _allowPooling = val);
                  _saveDraft();
                },
              ),
              if (_allowPooling)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.postReqAllowStops),
                  value: _multipleStops,
                  onChanged: (bool val) {
                    setState(() => _multipleStops = val);
                    _saveDraft();
                  },
                ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _vehiclePreference,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.reqDetail_vehiclePreference,
                ),
                items: _vehicles
                    .map(
                      (String v) => DropdownMenuItem<String>(
                        value: v,
                        child: Text(v),
                      ),
                    )
                    .toList(),
                onChanged: (String? v) {
                  if (v != null) {
                    setState(() => _vehiclePreference = v);
                    _saveDraft();
                  }
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _instructions,
                onChanged: (_) => _saveDraft(),
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: l10n.postReqInstructionsLabel,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildReviewStep(AppLocalizations l10n, TextTheme text) {
    final PriceBreakdown breakdown = _breakdown;
    final String goods = _cargoName.text.trim().isEmpty
        ? _cargoTile.label(l10n)
        : _cargoName.text.trim();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        AppCard(
          padding: const EdgeInsets.all(20),
          color: AppColors.softGreen,
          borderColor: AppColors.primary.withValues(alpha: 0.35),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                l10n.postReqYouPay(formatRupees(breakdown.total)),
                style: text.headlineSmall?.copyWith(
                  color: AppColors.primaryDark,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              TextButton.icon(
                onPressed: () => _showPriceDetails(context),
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                icon: const Icon(Icons.receipt_long_outlined, size: 18),
                label: Text(l10n.postReqSeeDetails),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        AppCard(
          padding: const EdgeInsets.all(16),
          elevated: false,
          child: Column(
            children: <Widget>[
              DetailRow(
                label: l10n.reqDetail_goods,
                value: '$goods • ${_weightKg.round()} kg',
                icon: _cargoTile.icon,
              ),
              if (_pickup != null && _delivery != null)
                DetailRow(
                  label: l10n.reqDetail_route,
                  value:
                      '${_pickup!.localizedName(l10n)} → ${_delivery!.localizedName(l10n)}',
                  icon: Icons.route_rounded,
                ),
              DetailRow(
                label: l10n.reqDetail_pickupTime,
                value: formatDateShort(_pickupDate),
                icon: Icons.event_outlined,
              ),
              if (_allowPooling)
                DetailRow(
                  label: l10n.postReqPoolingDetailLabel,
                  value: l10n.postReqPoolingCardTitle,
                  icon: Icons.savings_outlined,
                ),
            ],
          ),
        ),
      ],
    );
  }
}


/// Everything an assistant patch can change, so "Undo" restores it exactly.
class _FormSnapshot {
  const _FormSnapshot({
    required this.cargoName,
    required this.cargoTile,
    required this.quantity,
    required this.weight,
    required this.instructions,
    required this.category,
    required this.unit,
    required this.urgency,
    required this.perishable,
    required this.pickup,
    required this.delivery,
    required this.pickupDate,
    required this.deadline,
    required this.vehicle,
    required this.step,
  });

  final String cargoName;
  final _CargoTile cargoTile;
  final double? quantity;
  final double weight;
  final String instructions;
  final CargoCategory? category;
  final WeightUnit unit;
  final Urgency? urgency;
  final bool perishable;
  final AppLocation? pickup;
  final AppLocation? delivery;
  final DateTime pickupDate;
  final DateTime? deadline;
  final String vehicle;
  final int step;
}

class _AssistantPatchBanner extends StatelessWidget {
  const _AssistantPatchBanner({
    required this.count,
    required this.onUndo,
    required this.onDismiss,
  });

  final int count;
  final VoidCallback onUndo;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      decoration: BoxDecoration(
        color: AppColors.primaryLight,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          const Icon(Icons.auto_awesome_rounded, size: 18, color: AppColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Saathi filled $count field${count == 1 ? '' : 's'}. Please check them before you publish.',
              style: text.bodySmall,
            ),
          ),
          TextButton(onPressed: onUndo, child: const Text('Undo')),
          IconButton(
            tooltip: 'Dismiss',
            onPressed: onDismiss,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}
