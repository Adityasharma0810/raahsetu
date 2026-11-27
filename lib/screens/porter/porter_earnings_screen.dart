import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../core/utils/formatters.dart';
import '../../models/trip_model.dart';
import '../../providers/porter_provider.dart';
import '../../widgets/charts.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';

enum _EarningsPeriod {
  week('This week'),
  month('This month');

  const _EarningsPeriod(this.label);

  final String label;
}

class PorterEarningsScreen extends ConsumerStatefulWidget {
  const PorterEarningsScreen({super.key});

  @override
  ConsumerState<PorterEarningsScreen> createState() =>
      _PorterEarningsScreenState();
}

class _PorterEarningsScreenState extends ConsumerState<PorterEarningsScreen> {
  _EarningsPeriod _period = _EarningsPeriod.week;
  bool _downloading = false;

  static const List<ChartDatum> _weekBars = <ChartDatum>[
    ChartDatum(label: 'Mon', value: 2400),
    ChartDatum(label: 'Tue', value: 3850),
    ChartDatum(label: 'Wed', value: 2100),
    ChartDatum(label: 'Thu', value: 4600),
    ChartDatum(label: 'Fri', value: 3200),
    ChartDatum(label: 'Sat', value: 5100),
    ChartDatum(label: 'Sun', value: 3850),
  ];

  static const List<ChartDatum> _monthBars = <ChartDatum>[
    ChartDatum(label: 'W1', value: 18400),
    ChartDatum(label: 'W2', value: 22100),
    ChartDatum(label: 'W3', value: 17600),
    ChartDatum(label: 'W4', value: 24300),
  ];

  static const List<ChartDatum> _weekLine = <ChartDatum>[
    ChartDatum(label: 'Mon', value: 2400),
    ChartDatum(label: 'Tue', value: 3850),
    ChartDatum(label: 'Wed', value: 2100),
    ChartDatum(label: 'Thu', value: 4600),
    ChartDatum(label: 'Fri', value: 3200),
    ChartDatum(label: 'Sat', value: 5100),
    ChartDatum(label: 'Sun', value: 3850),
  ];

  static const List<ChartDatum> _monthLine = <ChartDatum>[
    ChartDatum(label: 'W1', value: 18400),
    ChartDatum(label: 'W2', value: 22100),
    ChartDatum(label: 'W3', value: 17600),
    ChartDatum(label: 'W4', value: 24300),
  ];

  Future<void> _download() async {
    setState(() => _downloading = true);
    await simulateDelay(duration: const Duration(milliseconds: 750));
    if (!mounted) return;
    setState(() => _downloading = false);
    showAppSnackBar(
      context,
      'Demo statement prepared. No file is written in this offline build.',
      icon: Icons.description_outlined,
    );
  }

  void _payoutSettings() {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (BuildContext sheetContext) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Payout settings',
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                'Demo payouts are illustrative. No money moves and no bank or UPI details are stored.',
                style: Theme.of(sheetContext).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary, height: 1.45),
              ),
              const SizedBox(height: 14),
              const AppCard(
                padding: EdgeInsets.all(13),
                elevated: false,
                child: ActionTile(
                  icon: Icons.account_balance_outlined,
                  title: 'Bank account •••• 4821',
                  subtitle: 'Weekly settlement • illustrative',
                  trailing: Icon(
                    Icons.check_circle_rounded,
                    color: AppColors.success,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const AppCard(
                padding: EdgeInsets.all(13),
                elevated: false,
                child: ActionTile(
                  icon: Icons.qr_code_2_rounded,
                  title: 'UPI • mohan@raahsetu',
                  subtitle: 'Instant payout in a future release',
                  trailing: Icon(
                    Icons.radio_button_unchecked_rounded,
                    color: AppColors.textMuted,
                    size: 20,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              FilledButton(
                onPressed: () {
                  Navigator.of(sheetContext).pop();
                  showAppSnackBar(
                    context,
                    'Payout settings are read-only in this demo.',
                    icon: Icons.lock_outline_rounded,
                  );
                },
                child: const Text('Close'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final List<Trip> completed = ref.watch(porterCompletedTripsProvider);
    final TextTheme text = Theme.of(context).textTheme;
    final bool week = _period == _EarningsPeriod.week;
    final double total = week ? 25100 : 82400;
    final int tripCount = week ? 6 : 21;
    final double average = total / tripCount;
    final double returnEarnings = week ? 2100 : 6840;
    final List<ChartDatum> bars = week ? _weekBars : _monthBars;
    final List<ChartDatum> line = week ? _weekLine : _monthLine;
    final List<DonutSegment> segments = <DonutSegment>[
      DonutSegment(
        label: 'Trip payouts',
        value: total * 0.62,
        color: AppColors.primary,
      ),
      DonutSegment(
        label: 'Return loads',
        value: returnEarnings,
        color: AppColors.secondary,
      ),
      DonutSegment(
        label: 'Bonuses',
        value: total * 0.15,
        color: AppColors.warning,
      ),
    ];

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await simulateDelay(duration: const Duration(milliseconds: 550));
            if (!context.mounted) return;
            setState(() {});
            showAppSnackBar(context, 'Earnings refreshed.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Porter workspace',
                title: 'Earnings',
                subtitle: 'Illustrative payouts, route savings and return-load income.',
                trailing: IconButton(
                  tooltip: 'Payout settings',
                  onPressed: _payoutSettings,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    side: const BorderSide(color: AppColors.border),
                    minimumSize: const Size(42, 42),
                  ),
                  icon: const Icon(Icons.account_balance_outlined, size: 20),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: <Widget>[
                  for (final _EarningsPeriod period
                      in _EarningsPeriod.values) ...<Widget>[
                    ChoiceChip(
                      label: Text(period.label),
                      selected: _period == period,
                      onSelected: (_) => setState(() => _period = period),
                    ),
                    if (period != _EarningsPeriod.values.last)
                      const SizedBox(width: 6),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.all(17),
                color: AppColors.primary,
                borderColor: AppColors.primary,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: Text(
                            week
                                ? 'This week’s earnings'
                                : 'This month’s earnings',
                            style: text.labelMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        SoftChip(
                          label: week ? '6 trips' : '21 trips',
                          dense: true,
                          foreground: Colors.white,
                          background: Colors.white.withValues(alpha: 0.16),
                          icon: Icons.local_shipping_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      formatRupees(total),
                      style: text.displaySmall?.copyWith(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Illustrative gross payout • ${formatRupees(average)} average per trip',
                      style: text.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.72),
                        fontSize: 10.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 40,
                      child: Row(
                        children: <Widget>[
                          const Icon(
                            Icons.trending_up_rounded,
                            size: 17,
                            color: AppColors.logoMint,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '+12.4% vs previous ${week ? 'week' : 'month'}',
                            style: text.labelSmall?.copyWith(
                              color: AppColors.logoMint,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            'Demo currency ₹',
                            style: text.labelSmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.55),
                              fontSize: 9.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Today',
                      value: formatCompactRupees(3850),
                      icon: Icons.today_outlined,
                      helper: 'Illustrative payout',
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Total trips',
                      value: '${ref.watch(currentPorterProvider).completedTrips}',
                      icon: Icons.check_circle_outline_rounded,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: StatTile(
                      label: 'Avg / trip',
                      value: formatCompactRupees(average),
                      icon: Icons.show_chart_rounded,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Return loads',
                      value: formatCompactRupees(returnEarnings),
                      icon: Icons.replay_rounded,
                      accent: AppColors.secondary,
                      background: AppColors.softBlue,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StatTile(
                      label: 'Bonus',
                      value: formatCompactRupees(total * 0.15),
                      icon: Icons.workspace_premium_outlined,
                      accent: AppColors.success,
                      background: AppColors.successLight,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SectionHeader(
                title: week ? 'Daily payouts' : 'Weekly payouts',
                subtitle: 'Tap a bar label to compare the period',
              ),
              const SizedBox(height: 8),
              AppCard(
                padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
                elevated: false,
                child: EarningsBarChart(
                  data: bars,
                  height: 175,
                  highlightIndex: bars.length - 1,
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                elevated: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Row(
                        children: <Widget>[
                          Expanded(
                            child: Text(
                              'Earnings trend',
                              style: text.titleSmall?.copyWith(fontSize: 13.5),
                            ),
                          ),
                          const ChartLegendDot(
                            color: AppColors.secondary,
                            label: 'Illustrative payout',
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 4),
                    EarningsLineChart(data: line, height: 170),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const SectionHeader(
                title: 'Where it comes from',
                subtitle: 'Transparent demo split, not a real settlement',
              ),
              const SizedBox(height: 9),
              AppCard(
                padding: const EdgeInsets.all(16),
                elevated: false,
                child: Row(
                  children: <Widget>[
                    DonutChart(
                      segments: segments,
                      size: 118,
                      strokeWidth: 15,
                      center: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            formatCompactRupees(total),
                            style: text.titleSmall?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            'total',
                            style: text.labelSmall?.copyWith(
                              fontSize: 9,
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
                          for (final DonutSegment segment
                              in segments) ...<Widget>[
                            Row(
                              children: <Widget>[
                                ChartLegendDot(
                                  color: segment.color,
                                  label: segment.label,
                                ),
                                const Spacer(),
                                Text(
                                  formatCompactRupees(segment.value),
                                  style: text.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              const SectionHeader(
                title: 'Efficiency & return-load impact',
                subtitle: 'Utilisation and empty-kilometre savings, all illustrative',
              ),
              const SizedBox(height: 9),
              AppCard(
                padding: const EdgeInsets.all(16),
                elevated: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    MetricBar(
                      label: 'Vehicle capacity utilisation',
                      valueLabel:
                          '${(ref.watch(journeyPlanProvider).weightUtilisation * 100).round()}%',
                      fraction: ref
                          .watch(journeyPlanProvider)
                          .weightUtilisation,
                      helper:
                          '${formatWeight(ref.watch(journeyPlanProvider).bookedWeightKg)} booked of ${formatWeight(ref.watch(journeyPlanProvider).capacityKg)} capacity',
                    ),
                    const SizedBox(height: 14),
                    MetricBar(
                      label: 'Loaded distance',
                      valueLabel: '68%',
                      fraction: 0.68,
                      color: AppColors.primary,
                      helper: '1,020 of 1,500 demo corridor km carried cargo',
                    ),
                    const SizedBox(height: 14),
                    MetricBar(
                      label: 'Empty distance',
                      valueLabel: '32%',
                      fraction: 0.32,
                      color: AppColors.warning,
                      helper: '480 km ran without cargo before optimisation',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.all(16),
                elevated: false,
                color: AppColors.softGreen.withValues(alpha: 0.5),
                borderColor: const Color(0xFFD6E8DD),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.auto_awesome_rounded,
                          size: 18,
                          color: AppColors.primary,
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'With vs without return-load optimisation',
                            style: text.titleSmall?.copyWith(fontSize: 13.5),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _ComparisonBar(
                      label: 'Outbound only',
                      value: week ? 19800 : 65200,
                      maxValue: week ? 25100 : 82400,
                      color: AppColors.textMuted,
                    ),
                    const SizedBox(height: 8),
                    _ComparisonBar(
                      label: 'With return cargo',
                      value: week ? 25100 : 82400,
                      maxValue: week ? 25100 : 82400,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.trending_up_rounded,
                          size: 17,
                          color: AppColors.success,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            'Projected gain ${formatRupees(week ? 5300 : 17200)} per ${week ? 'week' : 'month'} • ${week ? 148 : 496} empty km avoided',
                            style: text.labelMedium?.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Projection only — simulated savings, not measured earnings.',
                      style: text.labelSmall?.copyWith(
                        fontSize: 10,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              SectionHeader(
                title: 'Recent trip payouts',
                subtitle: completed.isEmpty
                    ? 'Completed trips will appear here'
                    : '${completed.length} completed trips in demo state',
                actionLabel: 'All trips',
                onAction: () => context.go('/porter/trips'),
              ),
              const SizedBox(height: 9),
              if (completed.isEmpty)
                EmptyState(
                  icon: Icons.receipt_long_outlined,
                  title: 'No completed trips yet',
                  message: 'Finish a trip or accept an optimised route to build the payout history in this demo.',
                  actionLabel: 'View my trips',
                  onAction: () => context.go('/porter/trips'),
                  compact: true,
                )
              else
                AppCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  elevated: false,
                  child: Column(
                    children: <Widget>[
                      for (final Trip trip in completed.take(4)) ...<Widget>[
                        ActionTile(
                          icon: Icons.local_shipping_outlined,
                          title: '${trip.start.town} → ${trip.end.town}',
                          subtitle:
                              '${trip.id} • ${formatDate(trip.completedAt ?? trip.departure)} • ${trip.cargoCount} cargo',
                          trailing: Text(
                            formatRupees(trip.displayEarnings),
                            style: text.labelMedium?.copyWith(
                              color: AppColors.success,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          onTap: () => context.push('/porter/trips/${trip.id}'),
                        ),
                        if (trip != completed.take(4).last)
                          const Divider(height: 1),
                      ],
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _downloading ? null : _download,
                icon: _downloading
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.download_outlined, size: 19),
                label: Text(
                  _downloading ? 'Preparing…' : 'Download demo statement',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _payoutSettings,
                icon: const Icon(Icons.account_balance_outlined, size: 18),
                label: const Text('Payout settings'),
              ),
              const SizedBox(height: 12),
              InfoBanner(
                message: 'Earnings, bonuses and return-load income are generated from mock values. No payment gateway, bank account or tax calculation is connected.',
                tone: BannerTone.neutral,
                icon: Icons.info_outline_rounded,
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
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
