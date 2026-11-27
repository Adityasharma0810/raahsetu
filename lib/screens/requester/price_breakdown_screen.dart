import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/utils/formatters.dart';
import '../../models/freight_request_model.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/charts.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

class PriceBreakdownScreen extends ConsumerWidget {
  const PriceBreakdownScreen({super.key, required this.requestId});

  final String requestId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final FreightRequest? request = ref.watch(
      requesterRequestByIdProvider(requestId),
    );
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Price breakdown')),
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: ErrorState(
            title: 'Estimate not found',
            message: 'This request is no longer available.',
            onRetry: () => context.go('/requester/requests'),
          ),
        ),
      );
    }
    final PriceBreakdown price = request.priceBreakdown;
    final TextTheme text = Theme.of(context).textTheme;
    final List<DonutSegment> segments = <DonutSegment>[
      DonutSegment(
        label: 'Base',
        value: price.baseCost.toDouble(),
        color: AppColors.primary,
      ),
      DonutSegment(
        label: 'Distance',
        value: price.distanceShare.toDouble(),
        color: AppColors.secondary,
      ),
      DonutSegment(
        label: 'Weight',
        value: price.weightShare.toDouble(),
        color: AppColors.warning,
      ),
      if (price.additionalStopCost > 0)
        DonutSegment(
          label: 'Stops',
          value: price.additionalStopCost.toDouble(),
          color: const Color(0xFF7A5AA6),
        ),
      if (price.detourContribution > 0)
        DonutSegment(
          label: 'Detour',
          value: price.detourContribution.toDouble(),
          color: const Color(0xFF3C7A62),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Price breakdown'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Copy estimate',
            onPressed: () {
              Clipboard.setData(
                ClipboardData(
                  text:
                      '${request.id} • ${request.cargoName} • ${request.pickup.town} → ${request.delivery.town} • ${formatRupees(price.total)} (illustrative)',
                ),
              );
              showAppSnackBar(context, 'Estimate summary copied.');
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
                      request.cargoName,
                      style: text.headlineSmall?.copyWith(fontSize: 21),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${request.pickup.town} → ${request.delivery.town} • ${request.distanceKm.round()} km',
                      style: text.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              SoftChip(
                label: request.isShared ? 'Shared' : 'Dedicated',
                dense: true,
                icon: request.isShared
                    ? Icons.groups_outlined
                    : Icons.person_outline_rounded,
                foreground: request.isShared
                    ? AppColors.secondary
                    : AppColors.primary,
                background: request.isShared
                    ? AppColors.softBlue
                    : AppColors.softGreen,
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
                            'TOTAL',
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
                            'illustrative',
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
                            label: 'Base handling',
                            value: formatRupees(price.baseCost),
                          ),
                          _LegendRow(
                            color: AppColors.secondary,
                            label: 'Distance share',
                            value: formatRupees(price.distanceShare),
                          ),
                          _LegendRow(
                            color: AppColors.warning,
                            label: 'Weight share',
                            value: formatRupees(price.weightShare),
                          ),
                          if (price.additionalStopCost > 0)
                            _LegendRow(
                              color: const Color(0xFF7A5AA6),
                              label: 'Additional stops',
                              value: formatRupees(price.additionalStopCost),
                            ),
                          if (price.detourContribution > 0)
                            _LegendRow(
                              color: const Color(0xFF3C7A62),
                              label: 'Detour share',
                              value: formatRupees(price.detourContribution),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (price.sharedLoadDiscount > 0) ...<Widget>[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(11),
                    decoration: BoxDecoration(
                      color: AppColors.successLight,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: AppColors.success.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.savings_outlined,
                          size: 18,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Shared-route discount − ${formatRupees(price.sharedLoadDiscount)}',
                            style: text.labelMedium?.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${request.expectedDiscountPercent}%',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.success,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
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
                            'Why am I paying this amount?',
                            style: text.titleSmall?.copyWith(fontSize: 14.5),
                          ),
                          Text(
                            'Every line is calculated locally from your load.',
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
                  label: 'Base handling',
                  formula: 'Fixed demo base for loading, documentation and coordination.',
                  amount: formatRupees(price.baseCost),
                ),
                _CostLine(
                  color: AppColors.secondary,
                  label: 'Distance share',
                  formula:
                      '${request.distanceKm.round()} km × ₹16 per km illustrative road rate.',
                  amount: formatRupees(price.distanceShare),
                ),
                _CostLine(
                  color: AppColors.warning,
                  label: 'Weight share',
                  formula:
                      '${formatWeight(request.weightKg)} × ₹2.2 per kg illustrative handling factor.',
                  amount: formatRupees(price.weightShare),
                ),
                if (price.additionalStopCost > 0)
                  _CostLine(
                    color: const Color(0xFF7A5AA6),
                    label: 'Additional stops',
                    formula:
                        '${price.stopCount} stops in this pooled plan • ₹280 per extra stop.',
                    amount: formatRupees(price.additionalStopCost),
                  ),
                if (price.detourContribution > 0)
                  _CostLine(
                    color: const Color(0xFF3C7A62),
                    label: 'Detour contribution',
                    formula: 'Your share of the small corridor detour needed for pooling.',
                    amount: formatRupees(price.detourContribution),
                  ),
                if (price.sharedLoadDiscount > 0)
                  _CostLine(
                    color: AppColors.success,
                    label: 'Shared-load discount',
                    formula:
                        '${request.expectedDiscountPercent}% of the subtotal passed back because another business shares the truck.',
                    amount: '− ${formatRupees(price.sharedLoadDiscount)}',
                  ),
                const Divider(height: 18),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Subtotal',
                        style: text.bodySmall?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                    Text(
                      formatRupees(price.subtotal),
                      style: text.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text('Your estimate', style: text.titleSmall),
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
                const InfoBanner(
                  message: 'This is an illustrative formula, not a real freight quote. No tolls, taxes, waiting charges or live market rates are included.',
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
                Text('Dedicated vs pooled', style: text.titleSmall),
                const SizedBox(height: 3),
                Text(
                  'Pooling shares the fixed base, distance and stop costs with other cargo on the same corridor.',
                  style: text.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 12),
                _ComparisonBar(
                  label: 'Dedicated trip',
                  value: price.separateTotal.toDouble(),
                  maxValue: price.separateTotal.toDouble(),
                  color: AppColors.textMuted,
                ),
                const SizedBox(height: 8),
                _ComparisonBar(
                  label: 'This shared estimate',
                  value: price.total.toDouble(),
                  maxValue: price.separateTotal.toDouble(),
                  color: AppColors.primary,
                ),
                if (price.saved > 0) ...<Widget>[
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.trending_down_rounded,
                        size: 17,
                        color: AppColors.success,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          'You save ${formatRupees(price.saved)} in this illustration.',
                          style: text.labelMedium?.copyWith(
                            color: AppColors.success,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      SoftChip(
                        label:
                            '${((price.saved / price.separateTotal) * 100).round()}% lower',
                        dense: true,
                        foreground: AppColors.success,
                        background: AppColors.successLight,
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text('Common questions', style: text.titleSmall),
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
                        question: 'Is this a real quote?',
                        answer: 'No. RaahSetu is a local demonstration app. The price is generated by a simple in-memory formula and does not come from a transporter, market rate or payment system.',
                      ),
                      _FaqTile(
                        question: 'How is the pooling discount calculated?',
                        answer: 'The demo applies the requested discount percentage to the subtotal when pooling is enabled. In a real product, this would depend on route overlap, capacity and the transporter’s confirmed rate.',
                      ),
                      _FaqTile(
                        question: 'What happens if my cargo changes?',
                        answer: 'Edit the request before pickup. The estimate is recalculated from the new weight and the existing route. Once a transporter is assigned, the request becomes read-only in this demo.',
                      ),
                      _FaqTile(
                        question: 'Are tolls and waiting charges included?',
                        answer: 'No. Tolls, taxes, loading labour, waiting charges and return-trip costs are outside this illustrative formula. The app labels every amount as an estimate.',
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
                      context.push('/requester/request/${request.id}'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 46),
                  ),
                  child: const Text('Back to request'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => context.push('/requester/post'),
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 46)),
                  child: const Text('Post similar load'),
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

class _ComparisonBar extends StatelessWidget {
  const _ComparisonBar({
    required this.label,
    required this.value,
    required this.maxValue,
    required this.color,
  });

  final String label;
  final double value;
  final double maxValue;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final double fraction = maxValue <= 0
        ? 0
        : (value / maxValue).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
            ),
            Text(
              formatRupees(value),
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(100),
          child: Container(
            height: 10,
            color: AppColors.softGrey,
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: fraction,
              child: Container(color: color),
            ),
          ),
        ),
      ],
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
