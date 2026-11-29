import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

class OptimiserScreen extends StatelessWidget {
  const OptimiserScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Route planning')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.alt_route_outlined, size: 40),
              const SizedBox(height: 12),
              Text(
                'Automated route optimization is not connected to a live routing service yet.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => context.go('/porter/find-loads'),
                icon: const Icon(Icons.local_shipping_outlined),
                label: const Text('Browse live shipments'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}