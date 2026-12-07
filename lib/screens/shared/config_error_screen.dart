import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Shown instead of the normal app when build-time configuration is unusable.
class ConfigErrorScreen extends StatelessWidget {
  const ConfigErrorScreen({required this.message, super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = deviceLocalizations();
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Icon(
                    Icons.settings_applications_outlined,
                    size: 64,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    l10n.configNotConfigured,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 20),
                  Text(
                    l10n.configSteps,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
