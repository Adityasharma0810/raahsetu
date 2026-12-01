import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/locations.dart';
import '../../core/utils/mock_geo.dart';
import '../../models/app_location.dart';
import '../../models/journey_plan.dart';
import '../../models/vehicle_model.dart';
import '../../providers/freight_provider.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/route_map.dart';

class _BudgetFact extends StatelessWidget {
  const _BudgetFact({
    required this.label,
    required this.value,
    this.highlight = false,
  });

  final String label;
  final String value;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
      decoration: BoxDecoration(
        color: highlight ? AppColors.primary : Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(
          color: highlight ? AppColors.primary : const Color(0xFFD6E8DD),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelSmall?.copyWith(
              fontSize: 9.5,
              color: highlight
                  ? Colors.white.withValues(alpha: 0.75)
                  : AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: text.labelMedium?.copyWith(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: highlight ? Colors.white : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class JourneySetupScreen extends ConsumerStatefulWidget {
  const JourneySetupScreen({super.key});

  @override
  ConsumerState<JourneySetupScreen> createState() => _JourneySetupScreenState();
}

class _JourneySetupScreenState extends ConsumerState<JourneySetupScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _registration = TextEditingController();
  final TextEditingController _capacityKg = TextEditingController();
  final TextEditingController _capacityM3 = TextEditingController();

  AppLocation? _from;
  AppLocation? _to;
  late DateTime _departure;
  VehicleType _vehicleType = VehicleType.miniTruck;
  String _fuelType = 'Diesel';
  String _routePreference = 'Fastest route';
  double _maxDetour = 25;
  bool _saving = false;

  static const List<String> _routePreferences = <String>[
    'Fastest route',
    'Highway preferred',
    'Avoid city centre',
  ];

  @override
  void initState() {
    super.initState();
    final JourneyPlan plan = ref.read(journeyPlanProvider);
    _from = plan.from;
    _to = plan.to;
    _departure = plan.departure;
    _vehicleType = plan.vehicleType;
    _registration.text = plan.registrationNumber;
    _capacityKg.text = plan.capacityKg.round().toString();
    _capacityM3.text = plan.capacityM3.toStringAsFixed(1);
    _fuelType = plan.fuelType;
    _maxDetour = plan.maxDetourKm.toDouble();
    if (plan.preferredRoute.toLowerCase().contains('highway')) {
      _routePreference = 'Highway preferred';
    } else if (plan.preferredRoute.toLowerCase().contains('avoid')) {
      _routePreference = 'Avoid city centre';
    }
  }

  @override
  void dispose() {
    _registration.dispose();
    _capacityKg.dispose();
    _capacityM3.dispose();
    super.dispose();
  }

  String? _positive(String? value, String label) {
    if (value == null || value.trim().isEmpty) return 'Enter $label';
    final double? parsed = double.tryParse(value.trim());
    if (parsed == null || parsed <= 0) return 'Enter a valid $label';
    return null;
  }

  Future<void> _pickTime() async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_departure),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _departure = DateTime(
        _departure.year,
        _departure.month,
        _departure.day,
        picked.hour,
        picked.minute,
      );
    });
  }

  Future<void> _save({required bool runOptimiser}) async {
    if (!_formKey.currentState!.validate()) return;
    if (_from == null || _to == null) {
      showAppSnackBar(
        context,
        'Choose both a start and destination.',
        icon: Icons.location_off_outlined,
        iconColor: AppColors.warning,
      );
      return;
    }
    if (_from!.id == _to!.id) {
      showAppSnackBar(
        context,
        'Start and destination must be different towns.',
        icon: Icons.error_outline_rounded,
        iconColor: AppColors.error,
      );
      return;
    }
    setState(() => _saving = true);
    final double distance = MockGeo.distanceKm(_from!, _to!);
    final int duration = MockGeo.directDurationMin(_from!, _to!);
    final JourneyPlan plan = ref
        .read(journeyPlanProvider)
        .copyWith(
          from: _from,
          to: _to,
          departure: _departure,
          vehicleType: _vehicleType,
          registrationNumber: _registration.text.trim().toUpperCase(),
          capacityKg: double.parse(_capacityKg.text.trim()),
          capacityM3: double.parse(_capacityM3.text.trim()),
          fuelType: _fuelType,
          preferredRoute: '$_routePreference • demo corridor',
          directDistanceKm: distance,
          directDurationMin: duration,
          maxDetourKm: _maxDetour.round(),
        );
    try {
      await ref.read(freightProvider.notifier).updateJourney(plan);
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(context, 'Could not save vehicle details: $error');
      }
      return;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    showAppSnackBar(
      context,
      'Journey saved • ${distance.round()} km direct.',
      icon: Icons.route_rounded,
    );
    if (runOptimiser) {
      context.push('/porter/optimiser');
    } else {
      context.pop();
    }
  }

  void _reset() {
    // Reset to the default demo corridor (Tumakuru ↔ Nelamangala)
    setState(() {
      _from = Locations.tumakuru;
      _to = Locations.nelamangala;
      _departure = DateTime.now();
      _vehicleType = VehicleType.miniTruck;
      _registration.text = 'KA-01-1234';
      _capacityKg.text = '5000';
      _capacityM3.text = '10.0';
      _fuelType = 'Diesel';
      _routePreference = 'Fastest route';
      _maxDetour = 25;
    });
    showAppSnackBar(context, 'Journey form reset to the demo corridor.');
  }

  @override
  Widget build(BuildContext context) {
    final double? distance = _from != null && _to != null
        ? MockGeo.distanceKm(_from!, _to!)
        : null;
    final int? duration = _from != null && _to != null
        ? MockGeo.directDurationMin(_from!, _to!)
        : null;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Journey setup'),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => _save(runOptimiser: false),
            child: const Text('Save'),
          ),
        ],
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: <Widget>[
              InfoBanner(
                title: 'This plan drives the optimiser',
                message: 'Your corridor, departure window, vehicle capacity and detour limit are used to screen candidate loads. All values stay in the local demo.',
                tone: BannerTone.info,
                icon: Icons.route_rounded,
              ),
              const SizedBox(height: 14),
              FormCard(
                title: 'Corridor',
                subtitle: 'Where the journey starts and ends',
                icon: Icons.alt_route_rounded,
                children: <Widget>[
                  LocationPickerField(
                    label: 'Start location',
                    value: _from,
                    pickerTitle: 'Select journey start',
                    icon: Icons.trip_origin_rounded,
                    onChanged: (AppLocation location) =>
                        setState(() => _from = location),
                  ),
                  const SizedBox(height: 12),
                  LocationPickerField(
                    label: 'Destination',
                    value: _to,
                    pickerTitle: 'Select journey destination',
                    icon: Icons.location_on_rounded,
                    onChanged: (AppLocation location) =>
                        setState(() => _to = location),
                  ),
                  if (distance != null) ...<Widget>[
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        SoftChip(
                          label: '${distance.round()} km direct',
                          icon: Icons.straighten_rounded,
                          dense: true,
                        ),
                        const SizedBox(width: 6),
                        SoftChip(
                          label: formatDuration(duration ?? 0),
                          icon: Icons.schedule_rounded,
                          dense: true,
                          foreground: AppColors.secondary,
                          background: AppColors.softBlue,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              FormCard(
                title: 'Departure',
                subtitle: 'Pickup windows are checked against this time',
                icon: Icons.schedule_rounded,
                children: <Widget>[
                  AppDateField(
                    label: 'Departure date',
                    value: _departure,
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 60)),
                    onChanged: (DateTime date) {
                      setState(() {
                        _departure = DateTime(
                          date.year,
                          date.month,
                          date.day,
                          _departure.hour,
                          _departure.minute,
                        );
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _pickTime,
                    borderRadius: BorderRadius.circular(14),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Departure time',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: Icon(Icons.access_time_rounded, size: 20),
                        suffixIcon: Icon(Icons.expand_more_rounded, size: 20),
                      ),
                      isEmpty: false,
                      child: Text(
                        formatTime(_departure),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              FormCard(
                title: 'Vehicle & limits',
                subtitle: 'Used for capacity and detour screening',
                icon: Icons.local_shipping_outlined,
                children: <Widget>[
                  DropdownButtonFormField<VehicleType>(
                    initialValue: _vehicleType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Vehicle type',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      prefixIcon: Icon(Icons.local_shipping_outlined, size: 20),
                    ),
                    items: VehicleType.values
                        .map(
                          (VehicleType type) => DropdownMenuItem<VehicleType>(
                            value: type,
                            child: Text(
                              '${type.label} • ${type.defaultCapacityKg.round()} kg',
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (VehicleType? value) {
                      if (value == null) return;
                      setState(() {
                        _vehicleType = value;
                        _capacityKg.text = value.defaultCapacityKg
                            .round()
                            .toString();
                        _capacityM3.text = value.defaultCapacityM3
                            .toStringAsFixed(1);
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _registration,
                    textCapitalization: TextCapitalization.characters,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Registration number',
                      prefixIcon: Icon(Icons.badge_outlined, size: 20),
                    ),
                    validator: (String? value) {
                      if (value == null || value.trim().isEmpty) {
                        return 'Enter a registration number';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: TextFormField(
                          controller: _capacityKg,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Capacity (kg)',
                            prefixIcon: Icon(Icons.scale_outlined, size: 20),
                          ),
                          validator: (String? value) =>
                              _positive(value, 'capacity in kg'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _capacityM3,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          textInputAction: TextInputAction.next,
                          decoration: const InputDecoration(
                            labelText: 'Capacity (m³)',
                            prefixIcon: Icon(
                              Icons.view_in_ar_outlined,
                              size: 20,
                            ),
                          ),
                          validator: (String? value) =>
                              _positive(value, 'capacity in m³'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _fuelType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Fuel type',
                      floatingLabelBehavior: FloatingLabelBehavior.always,
                      prefixIcon: Icon(
                        Icons.local_gas_station_outlined,
                        size: 20,
                      ),
                    ),
                    items: <String>['Diesel', 'Petrol', 'CNG', 'Electric']
                        .map(
                          (String fuel) => DropdownMenuItem<String>(
                            value: fuel,
                            child: Text(fuel),
                          ),
                        )
                        .toList(),
                    onChanged: (String? value) {
                      if (value != null) setState(() => _fuelType = value);
                    },
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          'Maximum detour',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                      Text(
                        '${_maxDetour.round()} km',
                        style: text.labelMedium?.copyWith(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _maxDetour,
                    min: 5,
                    max: 45,
                    divisions: 8,
                    label: '${_maxDetour.round()} km',
                    onChanged: (double value) =>
                        setState(() => _maxDetour = value),
                  ),
                  Text(
                    'Candidates that push the journey beyond this detour are rejected by the demo optimiser.',
                    style: text.labelSmall?.copyWith(
                      color: AppColors.textMuted,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    'Route preference',
                    style: text.labelMedium?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final String preference in _routePreferences)
                        ChoiceChip(
                          label: Text(preference),
                          selected: _routePreference == preference,
                          onSelected: (_) =>
                              setState(() => _routePreference = preference),
                        ),
                    ],
                  ),
                ],
              ),
              if (_from != null && _to != null) ...<Widget>[
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.all(10),
                  elevated: false,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      RouteMap(
                        route: <AppLocation>[_from!, _to!],
                        height: 175,
                        showLegend: false,
                      ),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 5),
                        child: RouteSummaryBar(
                          from: _from!,
                          to: _to!,
                          distanceKm: distance ?? 0,
                          durationMin: duration ?? 0,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              ],
              if (distance != null) ...<Widget>[
                const SizedBox(height: 14),
                AppCard(
                  padding: const EdgeInsets.all(15),
                  elevated: false,
                  color: AppColors.softGreen.withValues(alpha: 0.55),
                  borderColor: const Color(0xFFD6E8DD),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.timer_outlined,
                            size: 18,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 7),
                          Text(
                            'Journey-time budget',
                            style: text.titleSmall?.copyWith(fontSize: 13.5),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _BudgetFact(
                              label: 'Direct road distance',
                              value: '${distance.round()} km',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BudgetFact(
                              label: 'Direct ETA',
                              value: formatDuration(duration ?? 0),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _BudgetFact(
                              label: 'Max route duration',
                              value: formatDuration(
                                ((duration ?? 0) * 1.5).round(),
                              ),
                              highlight: true,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Maximum journey-time budget = 1.5 × direct ETA. The optimiser rejects any route plan that exceeds it.',
                        style: text.bodySmall?.copyWith(
                          fontSize: 10.5,
                          color: AppColors.textSecondary,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 14),
              InfoBanner(
                message: 'Saving replaces the shared journey plan. Existing trips are not moved, but new optimiser runs and return-load scans use these values.',
                tone: BannerTone.neutral,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(runOptimiser: true),
                icon: _saving
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.auto_awesome_rounded, size: 19),
                label: Text(
                  _saving ? 'Saving…' : 'Find Optimised Freight Route',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _saving ? null : () => _save(runOptimiser: false),
                child: const Text('Save journey only'),
              ),
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: _saving ? null : _reset,
                icon: const Icon(Icons.restart_alt_rounded, size: 18),
                label: const Text('Reset to demo corridor'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
