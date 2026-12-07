import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../l10n/l10n.dart';
import '../../models/freight_request_model.dart';
import '../../models/freight_state.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/charts.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PriceBreakdownScreen extends ConsumerWidget {
  const PriceBreakdownScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final ShipmentModel? shipment = ref.watch(
      requesterRequestByIdProvider(requestId),
    );
    if (shipment == null) {
      return Scaffold(
        appBar: AppBar(title: Text(l10n.reqHome_priceBreakdown)),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: l10n.reqHome_estimateNotFound,
            message: l10n.reqHome_requestNoLongerAvailable,
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }

    final PriceBreakdown price = PriceBreakdown.illustrative(
      distanceKm: 0,
      weightKg: shipment.quantityKg,
      pooled: false,
    );

    final TextTheme text = Theme.of(context).textTheme;
    final List<DonutSegment> segments = <DonutSegment>[
      DonutSegment(
        label: l10n.reqHome_base,
        value: price.baseCost.toDouble(),
        color: AppColors.primary,
      ),
      DonutSegment(
        label: l10n.reqHome_weight,
        value: price.weightShare.toDouble(),
        color: AppColors.warning,
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.reqHome_priceBreakdown),
        actions: <Widget>[
          IconButton(
            tooltip: l10n.reqHome_copyEstimate,
            onPressed: () {
              Clipboard.setData(
                ClipboardData(
                  text: l10n.reqHome_estimateClipboard(
                    shipment.id,
                    shipment.goodsType,
                    shipment.pickupLocation,
                    shipment.destination,
                    formatRupees(price.total),
                  ),
                ),
              );
              showAppSnackBar(context, l10n.reqHome_estimateSummaryCopied);
            },
            icon: const Icon(Icons.copy_rounded, size: 19),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shipment.goodsType,
                      style: text.headlineSmall?.copyWith(fontSize: 21),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${shipment.pickupLocation} → ${shipment.destination}',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SoftChip(
                label: l10n.reqHome_dedicated,
                dense: true,
                icon: Icons.person_outline_rounded,
                foreground: AppColors.primary,
                background: AppColors.softGreen,
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    DonutChart(
                      segments: segments,
                      size: 128,
                      strokeWidth: 17,
                      center: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            l10n.reqHome_total,
                            style: text.labelSmall?.copyWith(
                              fontSize: 8.5,
                              letterSpacing: 0.8,
                              color: AppColors.textMuted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatRupees(price.total),
                            style: text.titleMedium?.copyWith(
                              color: AppColors.primary,
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                            ),
                          ),
                          Text(
                            l10n.reqHome_illustrative,
                            style: text.labelSmall?.copyWith(
                              fontSize: 8,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          _LegendRow(
                            color: AppColors.primary,
                            label: l10n.reqHome_baseHandling,
                            value: formatRupees(price.baseCost),
                          ),
                          _LegendRow(
                            color: AppColors.warning,
                            label: l10n.reqHome_weightShare,
                            value: formatRupees(price.weightShare),
                          ),
                        ],
                      ),
                    ),
                  ],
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
                      icon: Icons.help_outline_rounded,
                      size: 34,
                      iconSize: 17,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            l10n.reqHome_whyPayThisAmount,
                            style: text.titleSmall?.copyWith(fontSize: 14.5),
                          ),
                          Text(
                            l10n.reqHome_everyLineCalculated,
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
                _CostLine(
                  color: AppColors.primary,
                  label: l10n.reqHome_baseHandling,
                  formula: l10n.reqHome_baseHandlingFormula,
                  amount: formatRupees(price.baseCost),
                ),
                _CostLine(
                  color: AppColors.warning,
                  label: l10n.reqHome_weightShare,
                  formula: l10n.reqHome_weightShareFormula(
                    shipment.quantityKg.round().toString(),
                  ),
                  amount: formatRupees(price.weightShare),
                ),
                const Divider(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        l10n.reqHome_yourEstimate,
                        style: text.titleSmall,
                      ),
                    ),
                    Text(
                      formatRupees(price.total),
                      style: text.titleMedium?.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                InfoBanner(
                  message: l10n.reqHome_illustrativeFormulaMessage,
                  tone: BannerTone.neutral,
                  icon: Icons.info_outline_rounded,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(l10n.reqHome_commonQuestions, style: text.titleSmall),
                const SizedBox(height: 4),
                Theme(
                  data: Theme.of(context).copyWith(
                    dividerColor: Colors.transparent,
                    splashColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                  ),
                  child: Column(
                    children: <Widget>[
                      _FaqTile(
                        question: l10n.reqHome_faqRealQuoteQuestion,
                        answer: l10n.reqHome_faqRealQuoteAnswer,
                      ),
                      _FaqTile(
                        question: l10n.reqHome_faqTollsQuestion,
                        answer: l10n.reqHome_faqTollsAnswer,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      context.push('/requester/request/${shipment.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 56),
                  ),
                  child: Text(l10n.reqHome_backToRequest),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => context.push('/requester/post'),
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 56)),
                  child: Text(l10n.reqHome_postSimilarLoad),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.color,
    required this.label,
    required this.value,
  });

  final Color color;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(fontSize: 9.5, color: AppColors.textSecondary),
            ),
          ),
          const SizedBox(width: 4),
          Text(
            value,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 9.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}

class _CostLine extends StatelessWidget {
  const _CostLine({
    required this.color,
    required this.label,
    required this.formula,
    required this.amount,
  });

  final Color color;
  final String label;
  final String formula;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 8,
            height: 8,
            margin: const EdgeInsets.only(top: 4),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        label,
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    Text(
                      amount,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  formula,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontSize: 10.5,
                    height: 1.45,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FaqTile extends StatelessWidget {
  const _FaqTile({required this.question, required this.answer});

  final String question;
  final String answer;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      iconColor: AppColors.primary,
      collapsedIconColor: AppColors.textMuted,
      title: Text(
        question,
        style: Theme.of(context).textTheme.labelMedium?.copyWith(
          color: AppColors.textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 12,
        ),
      ),
      children: <Widget>[
        Text(
          answer,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: AppColors.textSecondary,
            height: 1.5,
            fontSize: 11,
          ),
        ),
      ],
    );
  }
}
