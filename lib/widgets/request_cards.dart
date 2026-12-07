import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../core/utils/formatters.dart';
import '../l10n/l10n.dart';
import '../models/freight_request_model.dart';
import '../models/porter_model.dart';
import '../models/trip_model.dart';
import 'common.dart';

class FreightRequestCard extends StatelessWidget {
  const FreightRequestCard({
    super.key,
    required this.request,
    this.onTap,
    this.showRequester = false,
    this.compact = false,
    this.footer,
  });

  final FreightRequest request;
  final VoidCallback? onTap;
  final bool showRequester;
  final bool compact;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    return AppCard(
      onTap: onTap,
      padding: EdgeInsets.all(compact ? 13 : 15),
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      request.cargoName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.titleSmall?.copyWith(fontSize: 14.5),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      showRequester
                          ? '${request.requesterBusiness} • ${request.id}'
                          : request.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(
                        fontSize: 10.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StatusChip(status: request.status, dense: true),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              const Icon(
                Icons.trip_origin_rounded,
                size: 13,
                color: AppColors.success,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  request.pickup.town,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.arrow_right_alt_rounded,
                  size: 18,
                  color: AppColors.textMuted,
                ),
              ),
              Expanded(
                child: Text(
                  request.delivery.town,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: text.labelMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 5),
              const Icon(
                Icons.location_on_rounded,
                size: 13,
                color: AppColors.primary,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              SoftChip(
                label: formatWeight(request.weightKg),
                icon: Icons.scale_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              SoftChip(
                label: l10n.sharedUi_distanceKm('${request.distanceKm.round()}'),
                icon: Icons.straighten_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              if (request.urgency != Urgency.standard)
                UrgencyChip(urgency: request.urgency),
              if (request.isShared)
                SoftChip(
                  label: l10n.sharedUi_shared,
                  icon: Icons.groups_outlined,
                  dense: true,
                  foreground: AppColors.secondary,
                  background: AppColors.softBlue,
                ),
              if (request.isPerishable)
                SoftChip(
                  label: l10n.sharedUi_perishable,
                  icon: Icons.eco_outlined,
                  dense: true,
                  foreground: AppColors.success,
                  background: AppColors.successLight,
                ),
            ],
          ),
          const SizedBox(height: 11),
          const Divider(height: 1),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      formatRupees(request.estimatedPrice),
                      style: text.titleSmall?.copyWith(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.primary,
                      ),
                    ),
                    Text(
                      request.isShared
                          ? l10n.sharedUi_sharedEstimateSave(formatRupees(request.savedAmount))
                          : l10n.sharedUi_illustrativeEstimate,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.labelSmall?.copyWith(
                        fontSize: 10,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              SoftChip(
                label:
                    '${todayLabel(request.pickupDate)} · ${request.pickupWindow.split(' – ').first}',
                icon: Icons.schedule_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
            ],
          ),
          if (footer != null) ...<Widget>[const SizedBox(height: 10), footer!],
        ],
      ),
    );
  }
}

class TripCard extends StatelessWidget {
  const TripCard({super.key, required this.trip, this.onTap, this.trailing});

  final Trip trip;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    final Color statusColor = switch (trip.status) {
      TripStatus.upcoming => AppColors.secondary,
      TripStatus.inProgress => AppColors.primary,
      TripStatus.completed => AppColors.success,
      TripStatus.cancelled => AppColors.error,
    };
    final Color statusBackground = switch (trip.status) {
      TripStatus.upcoming => AppColors.softBlue,
      TripStatus.inProgress => AppColors.softGreen,
      TripStatus.completed => AppColors.successLight,
      TripStatus.cancelled => AppColors.errorLight,
    };
    return AppCard(
      onTap: onTap,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  trip.id,
                  style: text.labelMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              SoftChip(
                label: trip.status.localizedLabel(l10n),
                dense: true,
                foreground: statusColor,
                background: statusBackground,
                icon: trip.status == TripStatus.completed
                    ? Icons.check_circle_outline_rounded
                    : Icons.local_shipping_outlined,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  trip.start.town,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.arrow_right_alt_rounded,
                  size: 20,
                  color: AppColors.textMuted,
                ),
              ),
              Expanded(
                child: Text(
                  trip.end.town,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: text.titleSmall,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              SoftChip(
                label: l10n.sharedUi_cargoCount(trip.cargoCount),
                icon: Icons.inventory_2_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              SoftChip(
                label: l10n.sharedUi_distanceKm('${trip.distanceKm.round()}'),
                icon: Icons.straighten_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              SoftChip(
                label: formatWeight(trip.totalWeightKg),
                icon: Icons.scale_outlined,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
              SoftChip(
                label: formatDateTime(trip.departure),
                icon: Icons.schedule_rounded,
                dense: true,
                foreground: AppColors.textSecondary,
                background: AppColors.softGrey,
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      formatRupees(trip.displayEarnings),
                      style: text.titleSmall?.copyWith(
                        fontSize: 16,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      trip.status == TripStatus.completed
                          ? l10n.sharedUi_completedEarningsIllustrative
                          : l10n.sharedUi_expectedEarningsIllustrative,
                      style: text.labelSmall?.copyWith(
                        fontSize: 9.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null)
                trailing!
              else
                Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                  size: 20,
                ),
            ],
          ),
          if (trip.needsReoptimisation) ...<Widget>[
            const SizedBox(height: 10),
            InfoBanner(
              message: l10n.sharedUi_cargoChangedMessage,
              tone: BannerTone.warning,
              title: l10n.sharedUi_reoptimisationAvailable,
              icon: Icons.healing_rounded,
            ),
          ],
        ],
      ),
    );
  }
}

class PorterCard extends StatelessWidget {
  const PorterCard({
    super.key,
    required this.porter,
    this.onTap,
    this.action,
    this.fitNote,
    this.compact = false,
  });

  final PorterModel porter;
  final VoidCallback? onTap;
  final Widget? action;
  final String? fitNote;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    final l10n = context.l10n;
    return AppCard(
      onTap: onTap,
      elevated: false,
      padding: EdgeInsets.all(compact ? 13 : 15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              AvatarCircle(
                name: porter.name,
                initials: porter.initials,
                size: compact ? 40 : 46,
                badge: Container(
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    color: porter.isAvailable
                        ? AppColors.success
                        : AppColors.textMuted,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Flexible(
                          child: Text(
                            porter.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: text.titleSmall,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Icon(
                          Icons.verified_rounded,
                          size: 14,
                          color: AppColors.secondary,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${porter.vehicle.type.label} • ${porter.vehicle.registrationNumber}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: text.bodySmall?.copyWith(fontSize: 10.5),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.star_rounded,
                          size: 13,
                          color: AppColors.warning,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          porter.rating.toStringAsFixed(1),
                          style: text.labelSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        Text(
                          l10n.sharedUi_ratingTripsExperience(porter.completedTrips, porter.experienceYears),
                          style: text.labelSmall?.copyWith(
                            fontSize: 9.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 5,
            runSpacing: 5,
            children: <Widget>[
              SoftChip(
                label: l10n.sharedUi_kgFree('${porter.availableSpaceKg.round()}'),
                icon: Icons.inventory_2_outlined,
                dense: true,
                foreground: AppColors.primary,
                background: AppColors.softGreen,
              ),
              SoftChip(
                label: l10n.sharedUi_minAway(porter.etaMinutes),
                icon: Icons.near_me_outlined,
                dense: true,
                foreground: AppColors.secondary,
                background: AppColors.softBlue,
              ),
              if (fitNote != null)
                SoftChip(
                  label: fitNote!,
                  icon: Icons.check_circle_outline_rounded,
                  dense: true,
                  foreground: AppColors.success,
                  background: AppColors.successLight,
                ),
            ],
          ),
          if (action != null) ...<Widget>[const SizedBox(height: 10), action!],
        ],
      ),
    );
  }
}

class RouteLine extends StatelessWidget {
  const RouteLine({
    super.key,
    required this.from,
    required this.to,
    this.distanceKm,
    this.compact = false,
  });

  final String from;
  final String to;
  final double? distanceKm;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    return Row(
      children: <Widget>[
        Column(
          children: <Widget>[
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                color: AppColors.success,
                shape: BoxShape.circle,
              ),
            ),
            Container(
              width: 1.4,
              height: compact ? 17 : 22,
              margin: const EdgeInsets.symmetric(vertical: 2),
              color: AppColors.border,
            ),
            Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: AppColors.primary, width: 1.5),
              ),
            ),
          ],
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                from,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: compact ? 6 : 9),
              Text(
                to,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: text.labelMedium?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        if (distanceKm != null)
          SoftChip(
            label: '${distanceKm!.round()} km',
            icon: Icons.straighten_rounded,
            dense: true,
            foreground: AppColors.textSecondary,
            background: AppColors.softGrey,
          ),
      ],
    );
  }
}
