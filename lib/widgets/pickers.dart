import 'package:material_ui/material_ui.dart';

import '../core/constants/app_colors.dart';
import '../core/constants/app_spacing.dart';
import '../core/utils/formatters.dart';
import '../core/utils/locations.dart';
import '../l10n/l10n.dart';
import '../models/app_location.dart';

Future<AppLocation?> showLocationPicker(
  BuildContext context, {
  String? title,
  String? selectedId,
}) {
  final TextEditingController controller = TextEditingController();
  return showModalBottomSheet<AppLocation>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (BuildContext sheetContext) {
      return StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) {
          final String query = controller.text.trim().toLowerCase();
          final List<AppLocation> results = Locations.all
              .where(
                (AppLocation location) =>
                    query.isEmpty ||
                    location.name.toLowerCase().contains(query) ||
                    location.town.toLowerCase().contains(query) ||
                    location.address.toLowerCase().contains(query),
              )
              .toList();
          return SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.76,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title ?? context.l10n.selectLocationTitle,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.l10n.illustrativeLocations,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: controller,
                    autofocus: false,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(
                      hintText: context.l10n.searchMandiTown,
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Expanded(
                    child: results.isEmpty
                        ? Center(
                            child: Text(
                              context.l10n.noLocationMatches(controller.text),
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          )
                        : ListView.separated(
                            itemCount: results.length,
                            separatorBuilder: (_, _) =>
                                const Divider(height: 1),
                            itemBuilder: (BuildContext context, int index) {
                              final AppLocation location = results[index];
                              final bool selected = location.id == selectedId;
                              return ListTile(
                                onTap: () =>
                                    Navigator.of(sheetContext).pop(location),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 5,
                                ),
                                leading: Container(
                                  width: 38,
                                  height: 38,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? AppColors.primary
                                        : AppColors.softGreen,
                                    borderRadius: BorderRadius.circular(11),
                                  ),
                                  child: Icon(
                                    Icons.location_on_outlined,
                                    size: 18,
                                    color: selected
                                        ? Colors.white
                                        : AppColors.primary,
                                  ),
                                ),
                                title: Text(location.localizedName(context.l10n)),
                                subtitle: Text(
                                  location.address,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: selected
                                    ? const Icon(
                                        Icons.check_circle_rounded,
                                        color: AppColors.primary,
                                        size: 20,
                                      )
                                    : null,
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  ).whenComplete(controller.dispose);
}

class LocationPickerField extends StatelessWidget {
  const LocationPickerField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.icon = Icons.location_on_outlined,
    this.pickerTitle,
  });

  final String label;
  final AppLocation? value;
  final ValueChanged<AppLocation> onChanged;
  final IconData icon;
  final String? pickerTitle;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final AppLocation? selected = await showLocationPicker(
          context,
          title: pickerTitle ?? context.l10n.selectLocationTitle,
          selectedId: value?.id,
        );
        if (selected != null) onChanged(selected);
      },
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          hintText: context.l10n.chooseLocationHint,
          maintainHintSize: false,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          prefixIcon: Icon(icon, size: 20),
          suffixIcon: const Icon(Icons.expand_more_rounded, size: 20),
        ),
        isEmpty: value == null,
        child: value == null
            ? const SizedBox.shrink()
            : Text(
                value!.localizedShortLabel(context.l10n),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
      ),
    );
  }
}

class AppDateField extends StatelessWidget {
  const AppDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
    this.icon = Icons.calendar_today_outlined,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final DateTime? firstDate;
  final DateTime? lastDate;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () async {
        final DateTime now = DateTime.now();
        final DateTime? picked = await showDatePicker(
          context: context,
          initialDate: value ?? now,
          firstDate: firstDate ?? DateTime(now.year, now.month, now.day),
          lastDate: lastDate ?? now.add(const Duration(days: 60)),
          builder: (BuildContext context, Widget? child) {
            return Theme(
              data: Theme.of(context).copyWith(
                colorScheme: Theme.of(context).colorScheme
                    .copyWith(primary: AppColors.primary),
              ),
              child: child!,
            );
          },
        );
        if (picked != null) onChanged(picked);
      },
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          hintText: context.l10n.selectDate,
          maintainHintSize: false,
          floatingLabelBehavior: FloatingLabelBehavior.always,
          prefixIcon: Icon(icon, size: 20),
          suffixIcon: const Icon(Icons.expand_more_rounded, size: 20),
        ),
        isEmpty: value == null,
        child: value == null
            ? const SizedBox.shrink()
            : Text(
                formatDate(value!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary,
                ),
              ),
      ),
    );
  }
}

void showAppSnackBar(
  BuildContext context,
  String message, {
  IconData icon = Icons.check_circle_outline_rounded,
  Color? iconColor,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: <Widget>[
            Icon(icon, color: iconColor ?? AppColors.logoMint, size: 18),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
        action: actionLabel == null || onAction == null
            ? null
            : SnackBarAction(label: actionLabel, onPressed: onAction),
      ),
    );
}

Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? confirmLabel,
  String? cancelLabel,
  bool destructive = false,
  IconData? icon,
}) async {
  final bool? result = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        icon: Icon(
          icon ??
              (destructive
                  ? Icons.warning_amber_rounded
                  : Icons.help_outline_rounded),
          color: destructive ? AppColors.error : AppColors.primary,
          size: 28,
        ),
        title: Text(title, textAlign: TextAlign.center),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary, height: 1.5),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: OutlinedButton(
                  onPressed: () => Navigator.of(dialogContext).pop(false),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 52),
                  ),
                  child: Text(cancelLabel ?? context.l10n.cancel),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.of(dialogContext).pop(true),
                  style: destructive
                      ? FilledButton.styleFrom(
                          backgroundColor: AppColors.error,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(48, 52),
                        )
                      : FilledButton.styleFrom(
                          minimumSize: const Size(48, 52),
                        ),
                  child: Text(confirmLabel ?? context.l10n.confirm),
                ),
              ),
            ],
          ),
        ],
      );
    },
  );
  return result ?? false;
}

Future<void> showInfoDialog(
  BuildContext context, {
  required String title,
  required String message,
  String? buttonLabel,
  IconData icon = Icons.info_outline_rounded,
}) {
  return showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) {
      return AlertDialog(
        icon: Icon(icon, color: AppColors.primary, size: 28),
        title: Text(title, textAlign: TextAlign.center),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: AppColors.textSecondary, height: 1.5),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: <Widget>[
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(buttonLabel ?? context.l10n.done),
          ),
        ],
      );
    },
  );
}

Future<void> simulateDelay({
  Duration duration = const Duration(milliseconds: 850),
}) {
  return Future<void>.delayed(duration);
}
