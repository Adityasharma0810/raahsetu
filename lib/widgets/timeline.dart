import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';

enum TimelineTone { success, primary, secondary, warning, muted, error }

class TimelineEntry {
  const TimelineEntry({
    required this.title,
    this.subtitle,
    this.meta,
    this.tone = TimelineTone.primary,
    this.completed = false,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final String? meta;
  final TimelineTone tone;
  final bool completed;
  final Widget? trailing;
}

class TimelineList extends StatelessWidget {
  const TimelineList({super.key, required this.entries, this.dense = false});

  final List<TimelineEntry> entries;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(entries.length, (int index) {
        final TimelineEntry entry = entries[index];
        final bool last = index == entries.length - 1;
        return _TimelineRow(entry: entry, last: last, dense: dense);
      }),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.entry,
    required this.last,
    required this.dense,
  });

  final TimelineEntry entry;
  final bool last;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final Color color = _colorFor(entry.tone);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          SizedBox(
            width: 24,
            child: Column(
              children: <Widget>[
                Container(
                  width: entry.completed ? 20 : 16,
                  height: entry.completed ? 20 : 16,
                  decoration: BoxDecoration(
                    color: entry.completed ? color : Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: entry.completed
                          ? color
                          : color.withValues(alpha: 0.5),
                      width: 1.6,
                    ),
                  ),
                  alignment: Alignment.center,
                  child: entry.completed
                      ? const Icon(
                          Icons.check_rounded,
                          size: 12,
                          color: Colors.white,
                        )
                      : Container(
                          width: 5,
                          height: 5,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 3),
                      color: AppColors.border,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: last ? 0 : (dense ? 13 : 18)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          entry.title,
                          style: text.titleSmall?.copyWith(
                            fontSize: dense ? 12.5 : 13.5,
                            color: entry.completed
                                ? AppColors.textSecondary
                                : AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (entry.meta != null) ...<Widget>[
                        const SizedBox(width: 8),
                        Text(
                          entry.meta!,
                          style: text.labelSmall?.copyWith(
                            fontSize: 10,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (entry.subtitle != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      entry.subtitle!,
                      style: text.bodySmall?.copyWith(
                        fontSize: dense ? 10.5 : 11.5,
                        height: 1.45,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                  if (entry.trailing != null) ...<Widget>[
                    const SizedBox(height: 7),
                    entry.trailing!,
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Color _colorFor(TimelineTone tone) {
    switch (tone) {
      case TimelineTone.success:
        return AppColors.success;
      case TimelineTone.primary:
        return AppColors.primary;
      case TimelineTone.secondary:
        return AppColors.secondary;
      case TimelineTone.warning:
        return AppColors.warning;
      case TimelineTone.muted:
        return AppColors.textMuted;
      case TimelineTone.error:
        return AppColors.error;
    }
  }
}
