import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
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

  String? _required(String? value, String message) {
    if (value == null || value.trim().isEmpty) return message;
    return null;
  }

  String? _positiveNumber(String? value, {required String emptyMessage, required String invalidMessage}) {
    if (value == null || value.trim().isEmpty) return emptyMessage;
    final double? parsed = double.tryParse(value.trim());
    if (parsed == null || parsed <= 0) return invalidMessage;
    return null;
  }

  Future<void> _save(UserRole role) async {
    final l10n = context.l10n;
    if (!_formKey.currentState!.validate()) return;
    if (role == UserRole.requester && _location == null) {
      showAppSnackBar(
        context,
        l10n.sharedUi_chooseBaseLocationBeforeSaving,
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
      showAppSnackBar(context, l10n.sharedUi_profileSaved);
      context.pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(context, friendlyErrorMessage(l10n, error));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final UserRole role = ref.watch(roleProvider);
    final bool requester = role == UserRole.requester;
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;

    return Scaffold(
      appBar: AppBar(
        title: Text(requester ? l10n.sharedUi_businessProfile : l10n.sharedUi_porterProfile),
        actions: <Widget>[
          TextButton(
            onPressed: _saving ? null : () => _save(role),
            child: Text(l10n.sharedUi_save),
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
                            ? l10n.sharedUi_requesterProfileChangesNote
                            : l10n.sharedUi_porterProfileChangesNote,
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
                title: requester ? l10n.sharedUi_contactDetails : l10n.sharedUi_personalDetails,
                subtitle: l10n.sharedUi_savedToYourRaahSetuAccount,
                icon: Icons.person_outline_rounded,
                children: <Widget>[
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: l10n.sharedUi_fullName,
                      prefixIcon: const Icon(Icons.person_outline_rounded, size: 20),
                    ),
                    validator: (String? value) => _required(value, l10n.sharedUi_enterYourName),
                  ),
                  const SizedBox(height: 12),
                  if (requester) ...<Widget>[
                    TextFormField(
                      controller: _business,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_businessOrFarmName,
                        prefixIcon: const Icon(Icons.storefront_outlined, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, l10n.sharedUi_enterBusinessName),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextFormField(
                    controller: _phone,
                    keyboardType: TextInputType.phone,
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: l10n.sharedUi_phoneNumber,
                      hintText: l10n.sharedUi_phoneHint,
                      prefixIcon: const Icon(Icons.phone_outlined, size: 20),
                    ),
                    validator: (String? value) {
                      final String? required = _required(
                        value,
                        l10n.sharedUi_enterPhoneNumber,
                      );
                      if (required != null) return required;
                      final String digits = value!.replaceAll(
                        RegExp(r'[^0-9]'),
                        '',
                      );
                      if (digits.length < 10) {
                        return l10n.sharedUi_enterValidPhoneNumber;
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 12),
                  if (requester) ...<Widget>[
                    DropdownButtonFormField<UserCategory>(
                      initialValue: _category,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_businessCategory,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: const Icon(Icons.category_outlined, size: 20),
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
                      label: l10n.sharedUi_baseLocation,
                      value: _location,
                      pickerTitle: l10n.sharedUi_selectYourBaseLocation,
                      onChanged: (AppLocation location) =>
                          setState(() => _location = location),
                    ),
                  ],
                ],
              ),
              if (!requester) ...<Widget>[
                const SizedBox(height: 14),
                FormCard(
                  title: l10n.sharedUi_vehicle,
                  subtitle: l10n.sharedUi_capacityChecksNote,
                  icon: Icons.local_shipping_outlined,
                  children: <Widget>[
                    DropdownButtonFormField<VehicleType>(
                      initialValue: _vehicleType,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_vehicleType,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: const Icon(
                          Icons.local_shipping_outlined,
                          size: 20,
                        ),
                      ),
                      items: VehicleType.values
                          .map(
                            (VehicleType type) => DropdownMenuItem<VehicleType>(
                              value: type,
                              child: Text(
                                l10n.sharedUi_vehicleTypeOption(type.label, type.defaultCapacityKg.round().toString()),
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
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_registrationNumber,
                        hintText: l10n.sharedUi_registrationHint,
                        prefixIcon: const Icon(Icons.badge_outlined, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, l10n.sharedUi_enterRegistrationNumber),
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
                            decoration: InputDecoration(
                              labelText: l10n.sharedUi_capacityKg,
                              prefixIcon: const Icon(Icons.scale_outlined, size: 20),
                            ),
                            validator: (String? value) => _positiveNumber(
                              value,
                              emptyMessage: l10n.sharedUi_enterCapacityKg,
                              invalidMessage: l10n.sharedUi_enterValidCapacityKg,
                            ),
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
                            decoration: InputDecoration(
                              labelText: l10n.sharedUi_capacityM3,
                              prefixIcon: const Icon(
                                Icons.view_in_ar_outlined,
                                size: 20,
                              ),
                            ),
                            validator: (String? value) => _positiveNumber(
                              value,
                              emptyMessage: l10n.sharedUi_enterCapacityM3,
                              invalidMessage: l10n.sharedUi_enterValidCapacityM3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _fuelType,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_fuelType,
                        floatingLabelBehavior: FloatingLabelBehavior.always,
                        prefixIcon: const Icon(
                          Icons.local_gas_station_outlined,
                          size: 20,
                        ),
                      ),
                      items: <String>[
                        l10n.sharedUi_fuelDiesel,
                        l10n.sharedUi_fuelPetrol,
                        l10n.sharedUi_fuelCng,
                        l10n.sharedUi_fuelElectric,
                      ]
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
                      decoration: InputDecoration(
                        labelText: l10n.sharedUi_cargoBodyDimensions,
                        hintText: l10n.sharedUi_dimensionsHint,
                        prefixIcon: const Icon(Icons.straighten_rounded, size: 20),
                      ),
                      validator: (String? value) =>
                          _required(value, l10n.sharedUi_enterBodyDimensions),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              InfoBanner(
                message: requester
                    ? l10n.sharedUi_requesterProfileFooterNote
                    : l10n.sharedUi_porterProfileFooterNote,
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
                label: Text(_saving ? l10n.sharedUi_saving : l10n.sharedUi_saveChanges),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _saving ? null : () => context.pop(),
                child: Text(l10n.sharedUi_cancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
