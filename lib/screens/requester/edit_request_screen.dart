import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../core/api/error_mapper.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_request_model.dart';
import '../../models/freight_state.dart';
import '../../providers/freight_provider.dart';
import '../../providers/requester_provider.dart';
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
  final TextEditingController _goodsType = TextEditingController();
  final TextEditingController _weight = TextEditingController();
  final TextEditingController _notes = TextEditingController();
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final ShipmentModel? shipment = ref
        .read(requesterRequestByIdProvider(widget.requestId));
    if (shipment != null) {
      _goodsType.text = shipment.goodsType;
      _weight.text = shipment.quantityKg.round().toString();
      _notes.text = shipment.additionalNotes ?? '';
    }
  }

  @override
  void dispose() {
    _goodsType.dispose();
    _weight.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save(ShipmentModel shipment) async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await ref.read(freightProvider.notifier).updateRequest(
        shipment.id,
        cargoName: _goodsType.text.trim(),
        weightKg: double.tryParse(_weight.text.trim()) ?? shipment.quantityKg,
        instructions: _notes.text.trim(),
      );
      if (!mounted) return;
      showAppSnackBar(context, context.l10n.reqHome_shipmentUpdated);
      context.pop();
    } catch (error) {
      if (mounted) {
        setState(() => _saving = false);
        showAppSnackBar(
          context,
          friendlyErrorMessage(context.l10n, error),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ShipmentModel? shipment = ref.watch(
      requesterRequestByIdProvider(widget.requestId),
    );
    if (shipment == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.reqHome_editRequest)),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: l10n.reqHome_requestNotFound,
            message: l10n.reqHome_requestNotAvailableEdit,
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final TextTheme text = Theme.of(context).textTheme;
    final double weight =
        double.tryParse(_weight.text.trim()) ?? shipment.quantityKg;
    final PriceBreakdown breakdown = PriceBreakdown.illustrative(
      distanceKm: 0,
      weightKg: weight,
      pooled: false,
    );
    final bool editable = shipment.statusEnum == ShipmentStatus.pending ||
        shipment.statusEnum == ShipmentStatus.proposed;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.reqHome_editShipmentId(shipment.id))),
      body: Stack(
        children: <Widget>[
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            children: <Widget>[
              PageIntro(
                title: shipment.goodsType,
                subtitle:
                    '${shipment.pickupLocation} → ${shipment.destination}',
                trailing: SoftChip(
                  label: shipment.status ?? 'pending',
                  dense: true,
                  foreground: AppColors.textSecondary,
                  background: AppColors.softGrey,
                ),
              ),
              const SizedBox(height: 14),
              if (!editable)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: InfoBanner(
                    title: l10n.reqHome_editingClosed,
                    message: l10n.reqHome_editingClosedMessage,
                    tone: BannerTone.warning,
                    icon: Icons.lock_outline_rounded,
                  ),
                ),
              Form(
                key: _formKey,
                child: FormCard(
                  title: l10n.reqHome_cargoDetails,
                  subtitle: l10n.reqHome_cargoDetailsSubtitle,
                  icon: Icons.inventory_2_outlined,
                  children: <Widget>[
                    TextFormField(
                      controller: _goodsType,
                      enabled: editable,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: l10n.reqHome_goodsType,
                        prefixIcon: const Icon(
                          Icons.category_outlined,
                          size: 20,
                        ),
                      ),
                      validator: (String? value) {
                        if (value == null || value.trim().length < 3) {
                          return l10n.reqHome_goodsTypeMinLength;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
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
                      decoration: InputDecoration(
                        labelText: l10n.reqHome_weight,
                        suffixText: l10n.unitKgShort,
                        prefixIcon: const Icon(Icons.scale_outlined, size: 20),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (String? value) {
                        final double? parsed = double.tryParse(
                          value?.trim() ?? '',
                        );
                        if (parsed == null || parsed <= 0) {
                          return l10n.reqHome_weightAboveZero;
                        }
                        if (parsed > 15000) {
                          return l10n.reqHome_weightLimit;
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _notes,
                      enabled: editable,
                      minLines: 3,
                      maxLines: 4,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: l10n.reqHome_additionalNotes,
                        alignLabelWithHint: true,
                        hintText: l10n.reqHome_notesHint,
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
                            l10n.reqHome_updatedPriceEstimate,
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
                      l10n.reqHome_recalculatedFrom(formatWeight(weight)),
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              InfoBanner(
                message: l10n.reqHome_fullEditSupportMessage,
                tone: BannerTone.neutral,
                icon: Icons.sync_rounded,
              ),
            ],
          ),
          if (_saving)
            Positioned.fill(
              child: ColoredBox(
                color: AppColors.textPrimary.withValues(alpha: 0.18),
                child: Center(
                  child: AppCard(
                    padding: const EdgeInsets.all(22),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                        const SizedBox(height: 12),
                        Text(l10n.reqHome_savingChanges),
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
                      minimumSize: const Size(48, 56),
                    ),
                    child: Text(l10n.cancel),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  flex: 2,
                  child: FilledButton(
                    onPressed: editable && !_saving
                        ? () => _save(shipment)
                        : null,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(48, 56),
                    ),
                    child: Text(l10n.reqHome_saveChanges),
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
