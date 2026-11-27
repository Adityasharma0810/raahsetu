import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/freight_request_model.dart';
import '../../providers/freight_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class EditRequestScreen extends ConsumerStatefulWidget {
  const EditRequestScreen({super.key, required this.requestId});

  final String requestId;

  @override
  ConsumerState<EditRequestScreen> createState() => _EditRequestScreenState();
}

class _EditRequestScreenState extends ConsumerState<EditRequestScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  final TextEditingController _cargoName = TextEditingController();
  final TextEditingController _quantity = TextEditingController();
  final TextEditingController _weight = TextEditingController();
  final TextEditingController _volume = TextEditingController();
  final TextEditingController _instructions = TextEditingController();
  final TextEditingController _budget = TextEditingController();
  DateTime? _deadline;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final FreightRequest? request = ref
        .read(freightProvider)
        .requestById(widget.requestId);
    if (request != null) {
      _cargoName.text = request.cargoName;
      _quantity.text = request.quantity == request.quantity.roundToDouble()
          ? request.quantity.round().toString()
          : request.quantity.toString();
      _weight.text = request.weightKg.round().toString();
      _volume.text = request.volumeM3.toString();
      _instructions.text = request.instructions;
      _budget.text = request.budget == null
          ? ''
          : request.budget!.round().toString();
      _deadline = request.deliveryDeadline;
    }
  }

  @override
  void dispose() {
    _cargoName.dispose();
    _quantity.dispose();
    _weight.dispose();
    _volume.dispose();
    _instructions.dispose();
    _budget.dispose();
    super.dispose();
  }

  Future<void> _save(FreightRequest request) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    if (_deadline == null) {
      showAppSnackBar(
        context,
        'Choose a delivery deadline before saving.',
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    setState(() => _saving = true);
    await simulateDelay(duration: const Duration(milliseconds: 650));
    if (!mounted) return;
    final bool updated = ref
        .read(freightProvider.notifier)
        .updateRequest(
          request.id,
          cargoName: _cargoName.text.trim(),
          quantity: double.tryParse(_quantity.text.trim()) ?? request.quantity,
          weightKg: double.tryParse(_weight.text.trim()) ?? request.weightKg,
          volumeM3: double.tryParse(_volume.text.trim()) ?? request.volumeM3,
          deadline: _deadline!,
          instructions: _instructions.text.trim(),
          budget: double.tryParse(_budget.text.trim()),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    if (!updated) {
      showAppSnackBar(
        context,
        'This request could not be updated. It may have been closed.',
        icon: Icons.info_outline_rounded,
      );
      return;
    }
    showAppSnackBar(
      context,
      '${request.id} updated. Price estimate recalculated.',
    );
    context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final FreightRequest? request = ref
        .watch(freightProvider)
        .requestById(widget.requestId);
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Edit request')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Request not found',
            message: 'This request is no longer available to edit.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final double weight =
        double.tryParse(_weight.text.trim()) ?? request.weightKg;
    final PriceBreakdown breakdown = PriceBreakdown.illustrative(
      distanceKm: request.distanceKm,
      weightKg: weight,
      pooled: request.allowPooling,
      discountPercent: request.expectedDiscountPercent,
    );
    final bool editable = request.canEdit;

    return Scaffold(
      appBar: AppBar(title: Text('Edit ${request.id}')),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: <Widget>[
              PageIntro(
                title: request.cargoName,
                subtitle:
                    '${request.pickup.town} → ${request.delivery.town} • ${request.distanceKm.round()} km',
                trailing: StatusChip(status: request.status),
              ),
              const SizedBox(height: 14),
              if (!editable)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: InfoBanner(
                    title: 'Editing is closed',
                    message: 'Only requests that are waiting or pooling can be edited. The fields below are read-only for this record.',
                    tone: BannerTone.warning,
                    icon: Icons.lock_outline_rounded,
                  ),
                ),
              Form(
                key: _formKey,
                child: FormCard(
                  title: 'Cargo details',
                  subtitle: 'Changes recalculate the illustrative price.',
                  icon: Icons.inventory_2_outlined,
                  children: <Widget>[
                    TextFormField(
                      controller: _cargoName,
                      enabled: editable,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Cargo name',
                        prefixIcon: Icon(Icons.category_outlined, size: 20),
                      ),
                      validator: (String? value) {
                        if (value == null || value.trim().length < 3) {
                          return 'Enter at least 3 characters.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Expanded(
                          child: TextFormField(
                            controller: _quantity,
                            enabled: editable,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: <TextInputFormatter>[
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: InputDecoration(
                              labelText: 'Quantity',
                              suffixText: request.unit.shortLabel,
                              prefixIcon: const Icon(
                                Icons.numbers_rounded,
                                size: 20,
                              ),
                            ),
                            validator: (String? value) {
                              final double? parsed = double.tryParse(
                                value?.trim() ?? '',
                              );
                              if (parsed == null || parsed <= 0) {
                                return 'Enter a quantity above 0.';
                              }
                              return null;
                            },
                          ),
                        ),
                        const SizedBox(width: 9),
                        Expanded(
                          child: TextFormField(
                            controller: _weight,
                            enabled: editable,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            inputFormatters: <TextInputFormatter>[
                              FilteringTextInputFormatter.allow(
                                RegExp(r'^\d*\.?\d{0,2}'),
                              ),
                            ],
                            decoration: const InputDecoration(
                              labelText: 'Weight',
                              suffixText: 'kg',
                              prefixIcon: Icon(Icons.scale_outlined, size: 20),
                            ),
                            onChanged: (_) => setState(() {}),
                            validator: (String? value) {
                              final double? parsed = double.tryParse(
                                value?.trim() ?? '',
                              );
                              if (parsed == null || parsed <= 0) {
                                return 'Weight must be above 0.';
                              }
                              if (parsed > 15000) {
                                return 'Demo limit is 15,000 kg.';
                              }
                              return null;
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _volume,
                      enabled: editable,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.allow(
                          RegExp(r'^\d*\.?\d{0,2}'),
                        ),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Volume',
                        suffixText: 'm³',
                        prefixIcon: Icon(Icons.view_in_ar_outlined, size: 20),
                      ),
                      validator: (String? value) {
                        final double? parsed = double.tryParse(
                          value?.trim() ?? '',
                        );
                        if (parsed == null || parsed <= 0) {
                          return 'Volume must be above 0.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    AppDateField(
                      label: 'Delivery deadline',
                      value: _deadline,
                      onChanged: editable
                          ? (DateTime date) => setState(
                              () => _deadline = DateTime(
                                date.year,
                                date.month,
                                date.day,
                                18,
                              ),
                            )
                          : (DateTime date) {},
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _budget,
                      enabled: editable,
                      keyboardType: TextInputType.number,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Target budget (optional)',
                        prefixText: '₹ ',
                        prefixIcon: Icon(
                          Icons.currency_rupee_rounded,
                          size: 20,
                        ),
                      ),
                      validator: (String? value) {
                        if (value == null || value.trim().isEmpty) return null;
                        final double? parsed = double.tryParse(value.trim());
                        if (parsed == null || parsed < 500) {
                          return 'Enter at least ₹500.';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _instructions,
                      enabled: editable,
                      minLines: 3,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        labelText: 'Instructions',
                        alignLabelWithHint: true,
                        hintText: 'Anything the porter should know',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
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
                          child: Text(
                            'Updated price estimate',
                            style: text.titleSmall,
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
                    const SizedBox(height: 10),
                    Text(
                      'Recalculated from the demo distance of ${request.distanceKm.round()} km, '
                      '${formatWeight(weight)} payload and the existing pooling preference.',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                    if (request.allowPooling) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        'Shared-load discount: ${formatRupees(breakdown.sharedLoadDiscount)}. '
                        'Dedicated-trip comparison: ${formatRupees(breakdown.separateTotal)}.',
                        style: text.labelSmall?.copyWith(
                          fontSize: 10,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const InfoBanner(
                message: 'Updating a request notifies both dashboards. This demo recalculates pricing locally and does not send anything to a server.',
                tone: BannerTone.neutral,
                icon: Icons.sync_rounded,
              ),
            ],
          ),
          if (_saving)
            Positioned.fill(
              child: ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.18),
                child: const Center(
                  child: AppCard(
                    padding: EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        SizedBox(height: 12),
                        Text('Saving changes…'),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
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
                Expanded(
                  child: OutlinedButton(
                    onPressed: _saving ? null : () => context.pop(),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: editable && !_saving
                        ? () => _save(request)
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 46),
                    ),
                    child: const Text('Save changes'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
