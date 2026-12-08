import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_cubit.dart';
import 'package:wwu_maps_app/features/outdoor-routing/presentation/cubit/outdoor_route_state.dart';

/// A compact card describing the walking route to the nearest entrance.
class OutdoorRouteSummary extends StatelessWidget {
  const OutdoorRouteSummary({super.key});

  static String formatDistance(double meters) => meters < 1000
      ? '${meters.round()} m'
      : '${(meters / 1000).toStringAsFixed(1)} km';

  static String formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 1) {
      return '<1 min';
    }
    if (minutes < 60) {
      return '$minutes min';
    }
    return '${minutes ~/ 60} h ${minutes % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<OutdoorRouteCubit>().state;
    final theme = Theme.of(context);

    final (IconData icon, String title, String? subtitle) = switch (state) {
      OutdoorRouteIdle() => (Icons.directions_walk, '', null),
      OutdoorRouteLoading() => (
        Icons.directions_walk,
        'Finding the nearest entrance…',
        null,
      ),
      OutdoorRouteFound(:final best) => (
        Icons.directions_walk,
        best.entrance.name,
        '${formatDistance(best.route.distanceMeters)} · '
            '${formatDuration(best.route.durationSeconds)} walk',
      ),
      OutdoorRouteFailure(:final message) => (
        Icons.wrong_location,
        message,
        null,
      ),
    };

    // Nothing to say until there is a position to route from.
    if (state is OutdoorRouteIdle) {
      return const SizedBox.shrink();
    }

    return Card(
      key: const ValueKey('outdoor-route-summary'),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state is OutdoorRouteLoading)
              const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            else
              Icon(icon, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  if (subtitle != null)
                    Text(subtitle, style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
