import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../models/app_location.dart';
import '../../models/user_model.dart';
import '../../models/vehicle_model.dart';
import '../../providers/app_providers.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});

  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _name = TextEditingController();
  final TextEditingController _business = TextEditingController();
  final TextEditingController _phone = TextEditingController();
  final TextEditingController _registration = TextEditingController();
  final TextEditingController _capacityKg = TextEditingController();
  final TextEditingController _capacityM3 = TextEditingController();
  final TextEditingController _dimensions = TextEditingController();

  UserCategory _category = UserCategory.smallIndustry;
  AppLocation? _location;
  VehicleType _vehicleType = VehicleType.miniTruck;
  String _fuelType = 'Diesel';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final UserModel requester = ref.read(currentRequesterProvider);
    _name.text = requester.name;
    _business.text = requester.businessName;
    _phone.text = requester.phone;
    _category = requester.category;
    _location = requester.location;
    final ApiVehicleModel? vehicle = ref.read(freightProvider).valueOrNull?.vehicles.firstOrNull;
    if (vehicle != null) {
      _registration.text = vehicle.vehicleName ?? '';
      _capacityKg.text = vehicle.capacityKg.toStringAsFixed(0);
      _capacityM3.text = vehicle.capacityM3?.toStringAsFixed(1) ?? '';
      _dimensions.text = vehicle.dimensions ?? '';
      _fuelType = vehicle.fuelType ?? _fuelType;
      _vehicleType = VehicleType.values.where((value) => value.name == vehicle.vehicleType).firstOrNull ?? _vehicleType;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _business.dispose();
    _phone.dispose();
    _registration.dispose();
    _capacityKg.dispose();
    _capacityM3.dispose();
    _dimensions.dispose();
    super.dispose();
  }

  String? _required(String? value, String label) {
    if (value == null || value.trim().isEmpty) return 'Enter $label';
    return null;
  }

  String? _positiveNumber(String? value, String label) {
    if (value == null || value.trim().isEmpty) return 'Enter $label';
    final double? parsed = double.tryParse(value.trim());
    if (parsed == null || parsed <= 0) return 'Enter a valid $label';
    return null;
  }

  Future<void> _save(UserRole role) async {
    if (!_formKey.currentState!.validate()) return;
    if (role == UserRole.requester && _location == null) {
      showAppSnackBar(
        context,
        'Choose a base location before saving.',
        icon: Icons.location_off_outlined,
        iconColor: AppColors.warning,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (role == UserRole.requester) {
        await ref.read(freightProvider.notifier).updateRequesterProfile(
            name: _name.text.trim(),
            businessName: _business.text.trim(),
            phone: _phone.text.trim(),
            category: _category,
            location: _location!,
          );
      } else {
        await ref.read(freightProvider.notifier).updatePorterProfile(
            name: _name.text.trim(),
            phone: _phone.text.trim(),
            vehicleType: _vehicleType,
            registrationNumber: _registration.text.trim().toUpperCase(),
            capacityKg: double.parse(_capacityKg.text.trim()),
            capacityM3: double.parse(_capacityM3.text.trim()),
            fuelType: _fuelType,
            dimensions: _dimensions.text.trim(),
          );
      }
      if (!mounted) return;
      showAppSnackBar(context, 'Profile saved.');
      context.pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(context, 'Could not save profile: $error');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserRole role = ref.watch(roleProvider);
    final bool requester = role == UserRole.requester;
    final TextTheme text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(requester ? 'Business profile' : 'Porter profile'),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => _save(role),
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
              AppCard(
                padding: const EdgeInsets.all(16),
                color: AppColors.softGreen,
                borderColor: const Color(0xFFD6E8DD),
                elevated: false,
                child: Row(
                  children: <Widget>[
                    IconBubble(
                      icon: requester
                          ? Icons.storefront_outlined
                          : Icons.local_shipping_outlined,
                      size: 42,
                    ),
                    const SizedBox(width: 11),
                    Expanded(
                      child: Text(
                        requester
                            ? 'Changes update your name on every open request and on the porter load board.'
                            : 'Changes update your vehicle details on active trips and the requester transporter list.',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                          height: 1.45,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              FormCard(
                title: requester ? 'Contact details' : 'Personal details',
                subtitle: 'Saved to your RaahSetu account',
                icon: Icons.person_outline_rounded,
                children: <Widget>[
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Full name',
                      prefixIcon: Icon(Icons.person_outline_rounded, size: 20),
                    ),
                    validator: (String? value) => _required(value, 'your name'),
                  ),
                  const SizedBox(height: 12),
                  if (requester) ...<Widget>[
                    TextFormField(
                      controller: _business,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Business or farm name',
                        prefixIcon: Icon(Icons.storefront_outlined, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, 'a business name'),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Phone number',
                      hintText: '+91 98450 00000',
                      prefixIcon: Icon(Icons.phone_outlined, size: 20),
                    ),
                    validator: (String? value) {
                      final String? required = _required(
                        value,
                        'a phone number',
                      );
                      if (required != null) return required;
                      final String digits = value!.replaceAll(
                        RegExp(r'[^0-9]'),
                        '',
                      );
                      if (digits.length < 10) {
                        return 'Enter a 10-digit phone number';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  if (requester) ...<Widget>[
                    DropdownButtonFormField<UserCategory>(
                      initialValue: _category,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Business category',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: Icon(Icons.category_outlined, size: 20),
                      ),
                      items: UserCategory.values
                          .map(
                            (UserCategory category) =>
                                DropdownMenuItem<UserCategory>(
                                  value: category,
                                  child: Text(category.label),
                                ),
                          )
                          .toList(),
                      onChanged: (UserCategory? value) {
                        if (value != null) setState(() => _category = value);
                      },
                    ),
                    const SizedBox(height: 12),
                    LocationPickerField(
                      label: 'Base location',
                      value: _location,
                      pickerTitle: 'Select your base location',
                      onChanged: (AppLocation location) =>
                          setState(() => _location = location),
                    ),
                  ],
                ],
              ),
              if (!requester) ...<Widget>[
                const SizedBox(height: 14),
                FormCard(
                  title: 'Vehicle',
                  subtitle: 'Capacity checks use these figures',
                  icon: Icons.local_shipping_outlined,
                  children: <Widget>[
                    DropdownButtonFormField<VehicleType>(
                      initialValue: _vehicleType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle type',
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: Icon(
                          Icons.local_shipping_outlined,
                          size: 20,
                        ),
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
                        hintText: 'KA 05 MN 4821',
                        prefixIcon: Icon(Icons.badge_outlined, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, 'a registration number'),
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
                                _positiveNumber(value, 'capacity in kg'),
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
                                _positiveNumber(value, 'capacity in m³'),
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
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _dimensions,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _save(role),
                      decoration: const InputDecoration(
                        labelText: 'Cargo body dimensions',
                        hintText: '9 ft × 5.5 ft × 5 ft',
                        prefixIcon: Icon(Icons.straighten_rounded, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, 'body dimensions'),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              InfoBanner(
                message: requester
                    ? 'Your initials and business name are recalculated automatically. Existing requests keep their original cargo details.'
                    : 'Vehicle capacity changes are reflected in future optimiser runs. Existing trips keep their recorded capacity.',
                tone: BannerTone.neutral,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _saving ? null : () => _save(role),
                icon: _saving
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.check_rounded, size: 19),
                label: Text(_saving ? 'Saving…' : 'Save changes'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _saving ? null : () => context.pop(),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
