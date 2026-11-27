import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_colors.dart';
import '../../core/constants/app_spacing.dart';
import '../../models/freight_request_model.dart';
import '../../providers/requester_provider.dart';
import '../../widgets/common.dart';
import '../../widgets/pickers.dart';
import '../../widgets/request_cards.dart';

enum _RequestFilter {
  all('All'),
  active('Active'),
  waiting('Waiting'),
  pooling('Pooling'),
  matched('Matched'),
  inTransit('In transit'),
  delivered('Delivered'),
  cancelled('Cancelled');

  const _RequestFilter(this.label);

  final String label;

  bool matches(FreightRequest request) {
    switch (this) {
      case _RequestFilter.all:
        return true;
      case _RequestFilter.active:
        return request.status.isActive;
      case _RequestFilter.waiting:
        return request.status == RequestStatus.waiting;
      case _RequestFilter.pooling:
        return request.status == RequestStatus.pooling;
      case _RequestFilter.matched:
        return request.status == RequestStatus.matched;
      case _RequestFilter.inTransit:
        return request.status == RequestStatus.inTransit;
      case _RequestFilter.delivered:
        return request.status == RequestStatus.delivered;
      case _RequestFilter.cancelled:
        return request.status == RequestStatus.cancelled;
    }
  }
}

class MyRequestsScreen extends ConsumerStatefulWidget {
  const MyRequestsScreen({super.key});

  @override
  ConsumerState<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends ConsumerState<MyRequestsScreen> {
  final TextEditingController _search = TextEditingController();
  _RequestFilter _filter = _RequestFilter.all;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final List<FreightRequest> all = ref.watch(requesterRequestsProvider);
    final String query = _search.text.trim().toLowerCase();
    final List<FreightRequest> filtered = all
        .where(_filter.matches)
        .where(
          (FreightRequest request) =>
              query.isEmpty ||
              request.cargoName.toLowerCase().contains(query) ||
              request.id.toLowerCase().contains(query) ||
              request.pickup.town.toLowerCase().contains(query) ||
              request.delivery.town.toLowerCase().contains(query),
        )
        .toList();
    final int active = all
        .where((FreightRequest request) => request.status.isActive)
        .length;
    final int delivered = all
        .where(
          (FreightRequest request) => request.status == RequestStatus.delivered,
        )
        .length;

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          onRefresh: () async {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            if (!context.mounted) return;
            showAppSnackBar(context, 'Requests refreshed from demo state.');
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: AppSpacing.screen,
            children: <Widget>[
              PageIntro(
                eyebrow: 'Requester workspace',
                title: 'My Requests',
                subtitle:
                    '${all.length} freight requests • $active active • $delivered delivered',
                trailing: IconButton(
                  tooltip: 'Post a freight request',
                  onPressed: () => context.push('/requester/post'),
                  style: IconButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(42, 42),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 22),
                ),
              ),
              const SizedBox(height: 16),
              AppSearchField(
                controller: _search,
                hint: 'Search cargo, request ID or town',
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 10),
              SizedBox(
                height: 34,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _RequestFilter.values.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 6),
                  itemBuilder: (BuildContext context, int index) {
                    final _RequestFilter filter = _RequestFilter.values[index];
                    final bool selected = filter == _filter;
                    final int count = all.where(filter.matches).length;
                    return ChoiceChip(
                      label: Text(
                        filter == _RequestFilter.all
                            ? '${filter.label} ($count)'
                            : filter.label,
                      ),
                      selected: selected,
                      onSelected: (_) => setState(() => _filter = filter),
                      selectedColor: AppColors.softGreen,
                      backgroundColor: Colors.white,
                      side: BorderSide(
                        color: selected ? AppColors.primary : AppColors.border,
                      ),
                      labelStyle: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(
                            color: selected
                                ? AppColors.primary
                                : AppColors.textSecondary,
                            fontWeight: selected
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                      showCheckmark: false,
                    );
                  },
                ),
              ),
              const SizedBox(height: 16),
              if (filtered.isEmpty)
                EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No requests found',
                  message: query.isNotEmpty
                      ? 'No request matches “${_search.text.trim()}”. Try another cargo name or town.'
                      : 'There are no requests in this filter yet.',
                  actionLabel: 'Clear filters',
                  onAction: () {
                    _search.clear();
                    setState(() => _filter = _RequestFilter.all);
                  },
                )
              else
                ...filtered.map(
                  (FreightRequest request) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FreightRequestCard(
                      request: request,
                      onTap: () =>
                          context.push('/requester/request/${request.id}'),
                      footer: _RequestFooter(
                        request: request,
                        onOpen: () =>
                            context.push('/requester/request/${request.id}'),
                        onTrack: () =>
                            context.push('/requester/tracking/${request.id}'),
                        onPrice: () =>
                            context.push('/requester/price/${request.id}'),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              InfoBanner(
                message: 'Requests are stored in memory for this demo. Restarting the app restores the original sample data.',
                tone: BannerTone.neutral,
                icon: Icons.storage_rounded,
                title: 'In-memory demo',
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

class _RequestFooter extends StatelessWidget {
  const _RequestFooter({
    required this.request,
    required this.onOpen,
    required this.onTrack,
    required this.onPrice,
  });

  final FreightRequest request;
  final VoidCallback onOpen;
  final VoidCallback onTrack;
  final VoidCallback onPrice;

  @override
  Widget build(BuildContext context) {
    final TextTheme text = Theme.of(context).textTheme;
    if (request.status.isActive) {
      return Row(
        children: <Widget>[
          Expanded(
            child: OutlinedButton(
              onPressed: onPrice,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
              ),
              child: const Text('Price details'),
            ),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: FilledButton(
              onPressed: request.isAssigned ? onTrack : onOpen,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                textStyle: text.labelLarge?.copyWith(
                  color: Colors.white,
                  fontSize: 11.5,
                ),
              ),
              child: Text(request.isAssigned ? 'Track trip' : 'Find porter'),
            ),
          ),
        ],
      );
    }
    return Row(
      children: <Widget>[
        Expanded(
          child: OutlinedButton(
            onPressed: onPrice,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: text.labelLarge?.copyWith(fontSize: 11.5),
            ),
            child: const Text('Price breakdown'),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: FilledButton(
            onPressed: onOpen,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              textStyle: text.labelLarge?.copyWith(
                color: Colors.white,
                fontSize: 11.5,
              ),
            ),
            child: const Text('View details'),
          ),
        ),
      ],
    );
  }
}
