import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

class PostRequestScreen extends ConsumerStatefulWidget {
  const PostRequestScreen({super.key});

  @override
  ConsumerState<PostRequestScreen> createState() => _PostRequestScreenState();
}

class _PostRequestScreenState extends ConsumerState<PostRequestScreen> {
  final GlobalKey<FormState> _cargoFormKey = GlobalKey<FormState>();
  final GlobalKey<FormState> _prefsFormKey = GlobalKey<FormState>();

  final TextEditingController _cargoName = TextEditingController();
  final TextEditingController _quantity = TextEditingController(text: '500');
  final TextEditingController _weight = TextEditingController(text: '500');
  final TextEditingController _volume = TextEditingController(text: '2');
  final TextEditingController _handling = TextEditingController();
  final TextEditingController _instructions = TextEditingController();
  final TextEditingController _budget = TextEditingController();
  final TextEditingController _harvestTime = TextEditingController();
  final TextEditingController _shelfLife = TextEditingController(text: '36');
  final TextEditingController _maxTransit = TextEditingController(text: '8');

  int _step = 0;
  CargoCategory _category = CargoCategory.agricultural;
  WeightUnit _unit = WeightUnit.kilograms;
  Urgency _urgency = Urgency.standard;
  bool _perishable = false;

  AppLocation? _pickup;
  AppLocation? _delivery;
  DateTime _pickupDate = _tomorrow();
  String _pickupWindow = '9:00 AM – 12:00 PM';
  DateTime _deadline = _tomorrowAt(18);
  bool _flexiblePickup = true;
  double _maxWaiting = 3;
  String? _routeError;

  String _vehiclePreference = 'Any available vehicle';
  bool _allowPooling = true;
  int _discount = 15;
  bool _multipleStops = true;
  bool _terms = false;
  bool _publishing = false;

  static DateTime _tomorrow() {
    final DateTime now = DateTime.now();
    return DateTime(now.year, now.month, now.day).add(const Duration(days: 1));
  }

  static DateTime _tomorrowAt(int hour) {
    final DateTime date = _tomorrow();
    return DateTime(date.year, date.month, date.day, hour);
  }

  static const List<String> _windows = <String>[
    '7:00 AM – 10:00 AM',
    '9:00 AM – 12:00 PM',
    '12:00 PM – 3:00 PM',
    '3:00 PM – 6:00 PM',
  ];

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
    AssistantFormRegistry.register('post_request', _assistantSnapshot);
    // A patch may already be waiting if the assistant opened this screen.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _consumePendingPatch();
    });
  }

  String _categoryLabel(AppLocalizations l10n, CargoCategory category) {
    return switch (category) {
      CargoCategory.agricultural => l10n.postReqCategoryAgricultural,
      CargoCategory.rawMaterial => l10n.postReqCategoryRawMaterial,
      CargoCategory.industrial => l10n.postReqCategoryIndustrial,
      CargoCategory.fertiliser => l10n.postReqCategoryFertiliser,
      CargoCategory.construction => l10n.postReqCategoryConstruction,
      CargoCategory.packaged => l10n.postReqCategoryPackaged,
      CargoCategory.consumer => l10n.postReqCategoryConsumer,
      CargoCategory.other => l10n.postReqCategoryOther,
    };
  }

  String _urgencyLabel(AppLocalizations l10n, Urgency urgency) {
    return switch (urgency) {
      Urgency.standard => l10n.postReqUrgencyStandard,
      Urgency.priority => l10n.postReqUrgencyPriority,
      Urgency.critical => l10n.postReqUrgencyCritical,
    };
  }

  @override
  void dispose() {
    AssistantFormRegistry.unregister('post_request');
    _cargoName.dispose();
    _quantity.dispose();
    _weight.dispose();
    _volume.dispose();
    _handling.dispose();
    _instructions.dispose();
    _budget.dispose();
    _harvestTime.dispose();
    _shelfLife.dispose();
    _maxTransit.dispose();
    super.dispose();
  }

  double get _distanceKm {
    if (_pickup == null || _delivery == null) return 0;
    return MockGeo.distanceKm(_pickup!, _delivery!);
  }

  double get _weightKg => double.tryParse(_weight.text.trim()) ?? 0;

  PriceBreakdown get _breakdown => PriceBreakdown.illustrative(
    distanceKm: _distanceKm,
    weightKg: _weightKg,
    pooled: _allowPooling,
    discountPercent: _discount,
    extraStops: _allowPooling ? 1 : 0,
  );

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
        'cargo.urgency': _urgency.name,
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
        quantity: _quantity.text,
        weight: _weight.text,
        instructions: _instructions.text,
        category: _category,
        unit: _unit,
        urgency: _urgency,
        perishable: _perishable,
        pickup: _pickup,
        delivery: _delivery,
        pickupDate: _pickupDate,
        deadline: _deadline,
        vehicle: _vehiclePreference,
        step: _step,
      );

  void _restoreSnapshot(_FormSnapshot snap) {
    setState(() {
      _cargoName.text = snap.cargoName;
      _quantity.text = snap.quantity;
      _weight.text = snap.weight;
      _instructions.text = snap.instructions;
      _category = snap.category;
      _unit = snap.unit;
      _urgency = snap.urgency;
      _perishable = snap.perishable;
      _pickup = snap.pickup;
      _delivery = snap.delivery;
      _pickupDate = snap.pickupDate;
      _deadline = snap.deadline;
      _vehiclePreference = snap.vehicle;
      _step = snap.step;
      _routeError = null;
      _undo = null;
    });
  }

  static String _formatNumber(Object? value) {
    final double number = (value as num).toDouble();
    return number == number.roundToDouble() ? number.toInt().toString() : number.toString();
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
          _category = CargoCategory.values.byName(value as String);
        case 'cargo.quantity':
          _quantity.text = _formatNumber(value);
        case 'cargo.unit':
          _unit = WeightUnit.values.byName(value as String);
        case 'cargo.weight_kg':
          _weight.text = _formatNumber(value);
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
          _deadline = DateTime.parse(value as String);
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
    if (_cargoName.text.trim().isEmpty || _weightKg <= 0) return 0;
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
      // The weight and quantity boxes are separate inputs; keep them in step
      // unless the user spoke in another unit.
      if (patch.fields.containsKey('cargo.weight_kg') &&
          !patch.fields.containsKey('cargo.quantity') &&
          !patch.fields.containsKey('cargo.unit') &&
          _unit == WeightUnit.kilograms) {
        _quantity.text = _weight.text;
      }
      if (!_deadline.isAfter(_pickupDate)) {
        _deadline = DateTime(_pickupDate.year, _pickupDate.month, _pickupDate.day, 18);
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
  }

  void _next() {
    FocusScope.of(context).unfocus();
    if (_step == 0) {
      if (!(_cargoFormKey.currentState?.validate() ?? false)) return;
      setState(() => _step = 1);
      return;
    }
    if (_step == 1) {
      final String? error = _validateRoute();
      if (error != null) {
        setState(() => _routeError = error);
        return;
      }
      setState(() {
        _routeError = null;
        _step = 2;
      });
      return;
    }
    if (_step == 2) {
      if (!(_prefsFormKey.currentState?.validate() ?? false)) return;
      setState(() => _step = 3);
      return;
    }
    _publish();
  }

  String? _validateRoute() {
    final AppLocalizations l10n = context.l10n;
    if (_pickup == null) return l10n.postReqPickupRequired;
    if (_delivery == null) return l10n.postReqDeliveryRequired;
    if (_pickup!.id == _delivery!.id) {
      return l10n.postReqSameLocation;
    }
    if (_distanceKm <= 0) {
      return l10n.postReqDistanceInvalid;
    }
    final DateTime today = DateTime.now();
    final DateTime todayStart = DateTime(today.year, today.month, today.day);
    if (_pickupDate.isBefore(todayStart)) {
      return l10n.postReqPickupPast;
    }
    if (!_deadline.isAfter(_pickupDate)) {
      return l10n.postReqDeadlineAfterPickup;
    }
    return null;
  }

  void _back() {
    FocusScope.of(context).unfocus();
    if (_step == 0) {
      _close();
      return;
    }
    setState(() => _step -= 1);
  }

  Future<void> _close() async {
    final bool hasData =
        _cargoName.text.trim().isNotEmpty ||
        _pickup != null ||
        _delivery != null;
    if (!hasData) {
      context.pop();
      return;
    }
    final AppLocalizations l10n = context.l10n;
    final bool discard = await showConfirmDialog(
      context,
      title: l10n.postReqDiscardTitle,
      message: l10n.postReqDiscardMessage,
      confirmLabel: l10n.postReqDiscardConfirm,
      cancelLabel: l10n.postReqKeepEditing,
      destructive: true,
    );
    if (discard && mounted) context.pop();
  }

  Future<void> _publish() async {
    if (_publishing) return;
    final AppLocalizations l10n = context.l10n;
    if (!_terms) {
      showAppSnackBar(
        context,
        l10n.postReqTermsRequired,
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    final String? routeError = _validateRoute();
    if (routeError != null) {
      setState(() {
        _step = 1;
        _routeError = routeError;
      });
      return;
    }
    if (_weightKg <= 0) {
      setState(() => _step = 0);
      showAppSnackBar(
        context,
        l10n.postReqWeightInvalid,
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    setState(() => _publishing = true);
    try {
      await simulateDelay(duration: const Duration(milliseconds: 950));
      if (!mounted) return;
      final FreightRequestDraft draft = FreightRequestDraft(
        cargoName: _cargoName.text.trim(),
        category: _category,
        quantity: double.tryParse(_quantity.text.trim()) ?? _weightKg,
        unit: _unit,
        weightKg: _weightKg,
        volumeM3: double.tryParse(_volume.text.trim()) ?? 0,
        specialHandling: _handling.text.trim().isEmpty
            ? 'Standard handling'
            : _handling.text.trim(),
        isPerishable: _perishable,
        harvestTime: _perishable ? _harvestTime.text.trim() : null,
        shelfLifeHours: _perishable ? int.tryParse(_shelfLife.text.trim()) : null,
        maxTransitHours: _perishable
            ? int.tryParse(_maxTransit.text.trim())
            : null,
        urgency: _urgency,
        pickup: _pickup!,
        delivery: _delivery!,
        distanceKm: _distanceKm,
        pickupDate: _pickupDate,
        pickupWindow: _pickupWindow,
        deliveryDeadline: _deadline,
        flexiblePickup: _flexiblePickup,
        maxWaitingHours: _maxWaiting.round(),
        budget: double.tryParse(_budget.text.trim()),
        vehiclePreference: _vehiclePreference,
        instructions: _instructions.text.trim(),
        allowPooling: _allowPooling,
        expectedDiscountPercent: _allowPooling ? _discount : 0,
        multipleStopsAllowed: _allowPooling && _multipleStops,
      );
      final String id = await ref.read(freightProvider.notifier).postRequest(draft);
      if (!mounted) return;
      setState(() => _publishing = false);
      showAppSnackBar(context, l10n.postReqShipmentPublished);
      context.pushReplacement('/requester/request/$id');
    } catch (error) {
      if (mounted) {
        showAppSnackBar(
          context,
          publishFailureMessage(error),
          icon: Icons.error_outline_rounded,
        );
      }
    } finally {
      if (mounted && _publishing) setState(() => _publishing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = context.l10n;
    final List<String> titles = <String>[
      l10n.postReqStepCargo,
      l10n.postReqStepRoute,
      l10n.postReqStepPreferences,
      l10n.postReqStepReview,
    ];
    final TextTheme text = Theme.of(context).textTheme;
    ref.listen<FormPatch?>(assistantFormPatchProvider, (FormPatch? _, FormPatch? next) {
      if (next == null) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _consumePendingPatch();
      });
    });
    final bool assistantOn = ref.watch(assistantAvailableProvider).valueOrNull ?? false;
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
      body: Stack(
        children: <Widget>[
          Column(
            children: <Widget>[
              if (_undo != null)
                _AssistantPatchBanner(
                  count: _patchCount,
                  onUndo: () => _restoreSnapshot(_undo!),
                  onDismiss: () => setState(() => _undo = null),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      titles[_step],
                      style: text.titleMedium?.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 8),
                    StepDots(total: 4, current: _step),
                  ],
                ),
              ),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: KeyedSubtree(
                    key: ValueKey<int>(_step),
                    child: _buildStep(),
                  ),
                ),
              ),
              _BottomBar(
                step: _step,
                publishing: _publishing,
                onBack: _back,
                onNext: _next,
              ),
            ],
          ),
          if (_publishing)
            Positioned.fill(
              child: ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.22),
                child: Center(
                  child: AppCard(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 30,
                          height: 30,
                          child: CircularProgressIndicator(strokeWidth: 2.6),
                        ),
                        const SizedBox(height: 14),
                        Text(l10n.postReqPublishing, style: text.titleSmall),
                        const SizedBox(height: 3),
                        Text(
                          l10n.postReqPublishingSubtitle,
                          style: text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildStep() {
    switch (_step) {
      case 0:
        return _buildCargoStep();
      case 1:
        return _buildRouteStep();
      case 2:
        return _buildPreferencesStep();
      default:
        return _buildReviewStep();
    }
  }

  Widget _buildCargoStep() {
    final AppLocalizations l10n = context.l10n;
    final TextTheme text = Theme.of(context).textTheme;
    return Form(
      key: _cargoFormKey,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        children: <Widget>[
          FormCard(
            title: l10n.postReqCargoCardTitle,
            subtitle: l10n.postReqCargoCardSubtitle,
            icon: Icons.inventory_2_outlined,
            children: <Widget>[
              TextFormField(
                controller: _cargoName,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: l10n.postReqCargoNameLabel,
                  hintText: l10n.postReqCargoNameHint,
                  prefixIcon: const Icon(Icons.category_outlined, size: 20),
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) {
                    return l10n.postReqCargoNameRequired;
                  }
                  if (value.trim().length < 3) {
                    return l10n.postReqCargoNameMin;
                  }
                  return null;
                },
              ),
              const SizedBox(height: 11),
              DropdownButtonFormField<CargoCategory>(
                initialValue: _category,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: l10n.postReqCargoCategoryLabel,
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: const Icon(Icons.sell_outlined, size: 20),
                ),
                items: CargoCategory.values
                    .map(
                      (CargoCategory category) =>
                          DropdownMenuItem<CargoCategory>(
                            value: category,
                            child: Text(_categoryLabel(l10n, category)),
                          ),
                    )
                    .toList(),
                onChanged: (CargoCategory? value) {
                  if (value != null) setState(() => _category = value);
                },
              ),
              const SizedBox(height: 11),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _quantity,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.postReqQuantityLabel,
                        prefixIcon: const Icon(Icons.numbers_rounded, size: 20),
                      ),
                      validator: (String? value) {
                        final double? parsed = double.tryParse(
                          value?.trim() ?? '',
                        );
                        if (parsed == null || parsed <= 0) {
                          return l10n.postReqQuantityInvalid;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<WeightUnit>(
                      initialValue: _unit,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.postReqUnitLabel,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                      ),
                      items: WeightUnit.values
                          .map(
                            (WeightUnit unit) => DropdownMenuItem<WeightUnit>(
                              value: unit,
                              child: Text(
                                unit.localizedShortLabel(l10n),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (WeightUnit? value) {
                        if (value != null) setState(() => _unit = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: TextFormField(
                      controller: _weight,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.postReqTotalWeightLabel,
                        suffixText: l10n.unitKgShort,
                        prefixIcon: const Icon(Icons.scale_outlined, size: 20),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (String? value) {
                        final double? parsed = double.tryParse(
                          value?.trim() ?? '',
                        );
                        if (parsed == null || parsed <= 0) {
                          return l10n.postReqWeightInvalid;
                        }
                        if (parsed > 15000) {
                          return l10n.postReqWeightLimit;
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: TextFormField(
                      controller: _volume,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: InputDecoration(
                        labelText: l10n.postReqVolumeLabel,
                        suffixText: l10n.unitCubicShort,
                        prefixIcon: const Icon(
                          Icons.view_in_ar_outlined,
                          size: 20,
                        ),
                      ),
                      validator: (String? value) {
                        final double? parsed = double.tryParse(
                          value?.trim() ?? '',
                        );
                        if (parsed == null || parsed <= 0) {
                          return l10n.postReqVolumeInvalid;
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _handling,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: l10n.postReqSpecialHandlingLabel,
                  hintText: l10n.postReqSpecialHandlingHint,
                  prefixIcon: const Icon(Icons.spa_outlined, size: 20),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FormCard(
            title: l10n.postReqPerishableCardTitle,
            subtitle: l10n.postReqPerishableCardSubtitle,
            icon: Icons.timer_outlined,
            children: <Widget>[
              _SwitchRow(
                title: l10n.postReqPerishableCargo,
                subtitle: l10n.postReqPerishableCargoSubtitle,
                value: _perishable,
                onChanged: (bool value) => setState(() => _perishable = value),
              ),
              if (_perishable) ...<Widget>[
                const SizedBox(height: 10),
                TextFormField(
                  controller: _harvestTime,
                  decoration: InputDecoration(
                    labelText: l10n.postReqHarvestLabel,
                    hintText: l10n.postReqHarvestHint,
                    prefixIcon: const Icon(
                      Icons.agriculture_outlined,
                      size: 20,
                    ),
                  ),
                ),
                const SizedBox(height: 9),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Expanded(
                      child: TextFormField(
                        controller: _shelfLife,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l10n.postReqShelfLifeLabel,
                          suffixText: l10n.postReqHoursShort,
                        ),
                        validator: (String? value) {
                          if (!_perishable) return null;
                          final int? parsed = int.tryParse(value?.trim() ?? '');
                          if (parsed == null || parsed <= 0) {
                            return l10n.postReqShelfLifeInvalid;
                          }
                          return null;
                        },
                      ),
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: TextFormField(
                        controller: _maxTransit,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(
                          labelText: l10n.postReqMaxTransitLabel,
                          suffixText: l10n.postReqHoursShort,
                        ),
                        validator: (String? value) {
                          if (!_perishable) return null;
                          final int? parsed = int.tryParse(value?.trim() ?? '');
                          if (parsed == null || parsed <= 0) {
                            return l10n.postReqMaxTransitInvalid;
                          }
                          return null;
                        },
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                l10n.urgencyQuestion,
                style: text.labelMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 7),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: Urgency.values
                    .map(
                      (Urgency urgency) => ChoiceChip(
                        label: Text(_urgencyLabel(l10n, urgency)),
                        selected: _urgency == urgency,
                        onSelected: (_) => setState(() => _urgency = urgency),
                        selectedColor: AppColors.softGreen,
                        side: BorderSide(
                          color: _urgency == urgency
                              ? AppColors.primary
                              : AppColors.border,
                        ),
                        labelStyle: text.labelSmall?.copyWith(
                          color: _urgency == urgency
                              ? AppColors.primary
                              : AppColors.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          const SizedBox(height: 12),
          InfoBanner(
            message: l10n.postReqCargoInfoBanner,
            tone: BannerTone.neutral,
            icon: Icons.science_outlined,
          ),
        ],
      ),
    );
  }

  Widget _buildRouteStep() {
    final TextTheme text = Theme.of(context).textTheme;
    final bool ready = _pickup != null && _delivery != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        if (_routeError != null) ...<Widget>[
          InfoBanner(
            title: 'Check the route details',
            message: _routeError!,
            tone: BannerTone.error,
            icon: Icons.error_outline_rounded,
          ),
          const SizedBox(height: 12),
        ],
        FormCard(
          title: 'Pickup & delivery',
          subtitle: 'Select two different demo locations.',
          icon: Icons.route_outlined,
          children: <Widget>[
            LocationPickerField(
              label: 'Pickup location',
              value: _pickup,
              pickerTitle: 'Select pickup location',
              icon: Icons.trip_origin_rounded,
              onChanged: (AppLocation location) {
                setState(() {
                  _pickup = location;
                  _routeError = null;
                });
              },
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: <Widget>[
                  const Expanded(child: Divider()),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: () {
                      setState(() {
                        final AppLocation? oldPickup = _pickup;
                        _pickup = _delivery;
                        _delivery = oldPickup;
                        _routeError = null;
                      });
                    },
                    borderRadius: BorderRadius.circular(100),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppColors.softGreen,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.16),
                        ),
                      ),
                      child: const Icon(
                        Icons.swap_vert_rounded,
                        size: 16,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(child: Divider()),
                ],
              ),
            ),
            LocationPickerField(
              label: 'Delivery location',
              value: _delivery,
              pickerTitle: 'Select delivery location',
              icon: Icons.location_on_rounded,
              onChanged: (AppLocation location) {
                setState(() {
                  _delivery = location;
                  _routeError = null;
                });
              },
            ),
            const SizedBox(height: 12),
            if (ready) ...<Widget>[
              RouteMap(
                route: <AppLocation>[_pickup!, _delivery!],
                height: 156,
                showLegend: false,
                markers: <RouteMarker>[
                  RouteMarker(
                    location: _pickup!,
                    kind: RouteMarkerKind.start,
                    label: _pickup!.town,
                  ),
                  RouteMarker(
                    location: _delivery!,
                    kind: RouteMarkerKind.end,
                    label: _delivery!.town,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  Expanded(
                    child: SoftChip(
                      label:
                          '${_distanceKm.round()} km illustrative road distance',
                      icon: Icons.straighten_rounded,
                      dense: true,
                      foreground: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                  const SizedBox(width: 6),
                  SoftChip(
                    label: formatDuration((_distanceKm / 42 * 60).round() + 20),
                    icon: Icons.schedule_rounded,
                    dense: true,
                    foreground: AppColors.textSecondary,
                    background: AppColors.softGrey,
                  ),
                ],
              ),
            ] else
              Container(
                constraints: const BoxConstraints(minHeight: 120),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: AppColors.softGrey,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.map_outlined,
                      size: 26,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Choose both locations to preview the demo route.',
                      textAlign: TextAlign.center,
                      style: text.bodySmall,
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        FormCard(
          title: 'When should it move?',
          subtitle: 'All schedules are illustrative and editable later.',
          icon: Icons.event_outlined,
          children: <Widget>[
            AppDateField(
              label: 'Pickup date',
              value: _pickupDate,
              onChanged: (DateTime date) {
                setState(() {
                  _pickupDate = date;
                  if (_deadline.isBefore(date)) {
                    _deadline = DateTime(
                      date.year,
                      date.month,
                      date.day,
                      18,
                    ).add(const Duration(days: 1));
                  }
                  _routeError = null;
                });
              },
            ),
            const SizedBox(height: 12),
            Text(
              'Preferred pickup window',
              style: text.labelMedium?.copyWith(color: AppColors.textSecondary),
            ),
            const SizedBox(height: 7),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _windows
                  .map(
                    (String window) => ChoiceChip(
                      label: Text(window),
                      selected: _pickupWindow == window,
                      onSelected: (_) => setState(() => _pickupWindow = window),
                      selectedColor: AppColors.softGreen,
                      side: BorderSide(
                        color: _pickupWindow == window
                            ? AppColors.primary
                            : AppColors.border,
                      ),
                      labelStyle: text.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: _pickupWindow == window
                            ? AppColors.primary
                            : AppColors.textSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            AppDateField(
              label: 'Delivery deadline',
              value: _deadline,
              onChanged: (DateTime date) {
                setState(() {
                  _deadline = DateTime(date.year, date.month, date.day, 18);
                  _routeError = null;
                });
              },
            ),
            const SizedBox(height: 6),
            Text(
              'Deadline is set to 6:00 PM on the chosen day.',
              style: text.labelSmall?.copyWith(
                color: AppColors.textMuted,
                fontSize: 10,
              ),
            ),
            const SizedBox(height: 10),
            _SwitchRow(
              title: 'Flexible pickup',
              subtitle: 'Allow the porter to arrive within the window.',
              value: _flexiblePickup,
              onChanged: (bool value) =>
                  setState(() => _flexiblePickup = value),
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Maximum waiting time',
                    style: text.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                Text(
                  '${_maxWaiting.round()} hrs',
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ],
            ),
            Slider(
              value: _maxWaiting,
              min: 0,
              max: 8,
              divisions: 8,
              label: '${_maxWaiting.round()} hrs',
              activeColor: AppColors.primary,
              onChanged: (double value) => setState(() => _maxWaiting = value),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const InfoBanner(
          message: 'Road distances are estimated from a small demo matrix. No live GPS, traffic service or geocoding is used.',
          tone: BannerTone.neutral,
          icon: Icons.map_outlined,
        ),
      ],
    );
  }

  Widget _buildPreferencesStep() {
    final TextTheme text = Theme.of(context).textTheme;
    final PriceBreakdown breakdown = _breakdown;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        Form(
          key: _prefsFormKey,
          child: FormCard(
            title: 'Vehicle & instructions',
            subtitle: 'Optional preferences for the transporter.',
            icon: Icons.tune_rounded,
            children: <Widget>[
              DropdownButtonFormField<String>(
                initialValue: _vehiclePreference,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Vehicle preference',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: Icon(Icons.local_shipping_outlined, size: 20),
                ),
                items: _vehicles
                    .map(
                      (String vehicle) => DropdownMenuItem<String>(
                        value: vehicle,
                        child: Text(vehicle),
                      ),
                    )
                    .toList(),
                onChanged: (String? value) {
                  if (value != null) {
                    setState(() => _vehiclePreference = value);
                  }
                },
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _instructions,
                minLines: 3,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Instructions for the porter (optional)',
                  hintText: 'Gate timings, loading help, stacking notes, contact details…',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 11),
              TextFormField(
                controller: _budget,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: <TextInputFormatter>[
                  FilteringTextInputFormatter.digitsOnly,
                ],
                decoration: const InputDecoration(
                  labelText: 'Target budget (optional)',
                  prefixText: '₹ ',
                  prefixIcon: Icon(Icons.currency_rupee_rounded, size: 20),
                  helperText: 'The demo estimate is not limited by this value.',
                ),
                validator: (String? value) {
                  if (value == null || value.trim().isEmpty) return null;
                  final double? parsed = double.tryParse(value.trim());
                  if (parsed == null || parsed < 500) {
                    return 'Enter a budget of at least ₹500.';
                  }
                  return null;
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        FormCard(
          title: 'Pooling & shared routes',
          subtitle: 'Share space and pass the savings back to you.',
          icon: Icons.groups_outlined,
          children: <Widget>[
            _SwitchRow(
              title: 'Allow pooled loads',
              subtitle: 'Nearby part-loads can join your corridor and reduce your price.',
              value: _allowPooling,
              onChanged: (bool value) => setState(() => _allowPooling = value),
            ),
            if (_allowPooling) ...<Widget>[
              const SizedBox(height: 8),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Expected shared discount',
                      style: text.labelMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ),
                  Text(
                    '$_discount%',
                    style: text.labelMedium?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              Slider(
                value: _discount.toDouble(),
                min: 5,
                max: 25,
                divisions: 20,
                label: '$_discount%',
                activeColor: AppColors.primary,
                onChanged: (double value) =>
                    setState(() => _discount = value.round()),
              ),
              _SwitchRow(
                title: 'Allow additional stops',
                subtitle:
                    'Enables pickups or deliveries that share your route.',
                value: _multipleStops,
                onChanged: (bool value) =>
                    setState(() => _multipleStops = value),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.softBlue,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFD8E9F2)),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.savings_outlined,
                      size: 20,
                      color: AppColors.secondary,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        'Dedicated trip ${formatRupees(breakdown.separateTotal)} → '
                        'pooled ${formatRupees(breakdown.total)}. '
                        'You save ${formatRupees(breakdown.saved)} in this illustration.',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.secondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...<Widget>[
              const SizedBox(height: 8),
              const InfoBanner(
                message: 'This request will be priced as a dedicated trip. You can enable pooling later by editing the request before pickup.',
                tone: BannerTone.info,
                icon: Icons.lock_outline_rounded,
              ),
            ],
          ],
        ),
        const SizedBox(height: 12),
        const InfoBanner(
          message: 'Pooling, discounts and additional-stop logic are simulated with local rules. They do not represent a live matching engine.',
          tone: BannerTone.neutral,
          icon: Icons.science_outlined,
        ),
      ],
    );
  }

  Widget _buildReviewStep() {
    final TextTheme text = Theme.of(context).textTheme;
    final PriceBreakdown breakdown = _breakdown;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: <Widget>[
        if (_pickup != null && _delivery != null) ...<Widget>[
          AppCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: <Widget>[
                RouteMap(
                  route: <AppLocation>[_pickup!, _delivery!],
                  height: 140,
                  showLegend: false,
                  markers: <RouteMarker>[
                    RouteMarker(
                      location: _pickup!,
                      kind: RouteMarkerKind.start,
                      label: _pickup!.town,
                    ),
                    RouteMarker(
                      location: _delivery!,
                      kind: RouteMarkerKind.end,
                      label: _delivery!.town,
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                RouteSummaryBar(
                  from: _pickup!,
                  to: _delivery!,
                  distanceKm: _distanceKm,
                  durationMin: (_distanceKm / 42 * 60).round() + 20,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        AppCard(
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Cargo summary', style: text.titleSmall),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _step = 0),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('Edit'),
                  ),
                ],
              ),
              DetailRow(
                label: 'Cargo',
                value: _cargoName.text.trim(),
                icon: Icons.inventory_2_outlined,
              ),
              DetailRow(
                label: 'Category',
                value: _category.label,
                icon: Icons.category_outlined,
              ),
              DetailRow(
                label: 'Quantity',
                value:
                    '${_quantity.text.trim()} ${_unit.shortLabel} • ${formatWeight(_weightKg)}',
                icon: Icons.scale_outlined,
              ),
              DetailRow(
                label: 'Volume',
                value: '${_volume.text.trim()} m³',
                icon: Icons.view_in_ar_outlined,
              ),
              DetailRow(
                label: 'Handling',
                value: _handling.text.trim().isEmpty
                    ? 'Standard handling'
                    : _handling.text.trim(),
                icon: Icons.spa_outlined,
              ),
              DetailRow(
                label: 'Urgency',
                value: _urgency.label,
                icon: Icons.bolt_outlined,
              ),
              if (_perishable)
                DetailRow(
                  label: 'Perishable',
                  value:
                      '${_shelfLife.text.trim()} h shelf life • max ${_maxTransit.text.trim()} h transit',
                  icon: Icons.eco_outlined,
                  valueColor: AppColors.success,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Route & schedule', style: text.titleSmall),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _step = 1),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('Edit'),
                  ),
                ],
              ),
              DetailRow(
                label: 'Pickup',
                value: _pickup?.shortLabel ?? 'Not selected',
                icon: Icons.trip_origin_rounded,
              ),
              DetailRow(
                label: 'Delivery',
                value: _delivery?.shortLabel ?? 'Not selected',
                icon: Icons.location_on_outlined,
              ),
              DetailRow(
                label: 'Distance',
                value: '${_distanceKm.round()} km (illustrative)',
                icon: Icons.straighten_rounded,
              ),
              DetailRow(
                label: 'Pickup',
                value: '${formatDate(_pickupDate)} • $_pickupWindow',
                icon: Icons.event_outlined,
              ),
              DetailRow(
                label: 'Deadline',
                value: formatDateTime(_deadline),
                icon: Icons.timer_outlined,
              ),
              DetailRow(
                label: 'Flexibility',
                value: _flexiblePickup
                    ? 'Flexible • up to ${_maxWaiting.round()} h wait'
                    : 'Fixed pickup window',
                icon: Icons.update_rounded,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          elevated: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(child: Text('Preferences', style: text.titleSmall)),
                  TextButton(
                    onPressed: () => setState(() => _step = 2),
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, 30),
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                    ),
                    child: const Text('Edit'),
                  ),
                ],
              ),
              DetailRow(
                label: 'Vehicle',
                value: _vehiclePreference,
                icon: Icons.local_shipping_outlined,
              ),
              DetailRow(
                label: 'Pooling',
                value: _allowPooling
                    ? 'Enabled • $_discount% target discount'
                    : 'Dedicated trip',
                icon: Icons.groups_outlined,
              ),
              DetailRow(
                label: 'Additional stops',
                value: _allowPooling && _multipleStops
                    ? 'Allowed'
                    : 'Not allowed',
                icon: Icons.alt_route_rounded,
              ),
              DetailRow(
                label: 'Budget',
                value: _budget.text.trim().isEmpty
                    ? 'No target budget'
                    : formatRupees(double.tryParse(_budget.text.trim()) ?? 0),
                icon: Icons.currency_rupee_rounded,
              ),
              if (_instructions.text.trim().isNotEmpty)
                DetailRow(
                  label: 'Instructions',
                  value: _instructions.text.trim(),
                  icon: Icons.notes_rounded,
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  IconBubble(
                    icon: Icons.receipt_long_outlined,
                    size: 34,
                    iconSize: 16,
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Illustrative price estimate',
                          style: text.titleSmall,
                        ),
                        Text(
                          _allowPooling
                              ? 'Shared-route estimate before final porter match.'
                              : 'Dedicated-trip estimate before final porter match.',
                          style: text.labelSmall?.copyWith(
                            fontSize: 10,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _PriceLine(
                label: 'Base handling',
                value: formatRupees(breakdown.baseCost),
              ),
              _PriceLine(
                label: 'Distance share',
                value: formatRupees(breakdown.distanceShare),
              ),
              _PriceLine(
                label: 'Weight share',
                value: formatRupees(breakdown.weightShare),
              ),
              if (breakdown.additionalStopCost > 0)
                _PriceLine(
                  label: 'Additional stops',
                  value: formatRupees(breakdown.additionalStopCost),
                ),
              if (breakdown.detourContribution > 0)
                _PriceLine(
                  label: 'Detour contribution',
                  value: formatRupees(breakdown.detourContribution),
                ),
              if (breakdown.sharedLoadDiscount > 0)
                _PriceLine(
                  label: 'Shared-load discount',
                  value: '− ${formatRupees(breakdown.sharedLoadDiscount)}',
                  color: AppColors.success,
                ),
              const Divider(height: 18),
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Estimated total',
                      style: text.titleSmall?.copyWith(fontSize: 14),
                    ),
                  ),
                  Text(
                    formatRupees(breakdown.total),
                    style: text.titleLarge?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
              if (_allowPooling && breakdown.saved > 0) ...<Widget>[
                const SizedBox(height: 3),
                Text(
                  'Save ${formatRupees(breakdown.saved)} compared with a dedicated trip in this illustration.',
                  style: text.labelSmall?.copyWith(
                    color: AppColors.success,
                    fontSize: 10,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        AppCard(
          elevated: false,
          padding: const EdgeInsets.all(13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  value: _terms,
                  onChanged: (bool? value) =>
                      setState(() => _terms = value ?? false),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  'I understand that RaahSetu is a demonstration app. Prices, routes, transporter availability and tracking are illustrative and no real booking is created.',
                  style: text.bodySmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.step,
    required this.publishing,
    required this.onBack,
    required this.onNext,
  });

  final int step;
  final bool publishing;
  final VoidCallback onBack;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
          child: Row(
            children: <Widget>[
              if (step > 0) ...<Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: publishing ? null : onBack,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                flex: step > 0 ? 2 : 1,
                child: FilledButton(
                  onPressed: publishing ? null : onNext,
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Flexible(
                        child: Text(
                          step == 3 ? 'Publish request' : 'Continue',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Icon(
                        step == 3
                            ? Icons.check_rounded
                            : Icons.arrow_forward_rounded,
                        size: 16,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: text.titleSmall?.copyWith(fontSize: 12.5)),
              const SizedBox(height: 1),
              Text(
                subtitle,
                style: text.bodySmall?.copyWith(
                  fontSize: 10,
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Switch(value: value, onChanged: onChanged),
      ],
    );
  }
}

class _PriceLine extends StatelessWidget {
  const _PriceLine({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3.5),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: AppColors.textSecondary),
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color ?? AppColors.textPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}


/// Everything an assistant patch can change, so "Undo" restores it exactly.
class _FormSnapshot {
  const _FormSnapshot({
    required this.cargoName,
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
  final String quantity;
  final String weight;
  final String instructions;
  final CargoCategory category;
  final WeightUnit unit;
  final Urgency urgency;
  final bool perishable;
  final AppLocation? pickup;
  final AppLocation? delivery;
  final DateTime pickupDate;
  final DateTime deadline;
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
