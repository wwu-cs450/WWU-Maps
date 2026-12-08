import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/location/presentation/coordinate_input_dialog.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_cubit.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_state.dart';

enum _DebugAction { pickOnMap, enterCoordinates, clearOverride }

/// A debug-only menu for faking the user's location without travelling.
class LocationDebugControls extends StatelessWidget {
  const LocationDebugControls({required this.onPickOnMap, super.key});

  /// Called when the developer wants the next map tap to set the location.
  final VoidCallback onPickOnMap;

  Future<void> _enterCoordinates(BuildContext context) async {
    final cubit = context.read<LocationCubit>();
    final initial = switch (cubit.state) {
      LocationTracking(:final location) => location.point,
      _ => null,
    };
    final point = await showDialog<LatLng>(
      context: context,
      builder: (_) => CoordinateInputDialog(initial: initial),
    );
    if (point != null) {
      cubit.overrideLocation(point);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<LocationCubit>().state;
    final overridden = state is LocationTracking && state.location.isOverride;
    final colors = Theme.of(context).colorScheme;

    return Material(
      color: overridden ? Colors.orange.shade700 : colors.surface,
      shape: const CircleBorder(),
      elevation: 4,
      child: PopupMenuButton<_DebugAction>(
        tooltip: 'Debug location',
        icon: Icon(
          Icons.bug_report,
          color: overridden ? Colors.white : colors.onSurface,
        ),
        onSelected: (action) {
          switch (action) {
            case _DebugAction.pickOnMap:
              onPickOnMap();
            case _DebugAction.enterCoordinates:
              unawaited(_enterCoordinates(context));
            case _DebugAction.clearOverride:
              context.read<LocationCubit>().clearOverride();
          }
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: _DebugAction.pickOnMap,
            child: ListTile(
              leading: Icon(Icons.touch_app),
              title: Text('Pick location on map'),
            ),
          ),
          const PopupMenuItem(
            value: _DebugAction.enterCoordinates,
            child: ListTile(
              leading: Icon(Icons.edit_location_alt),
              title: Text('Enter coordinates'),
            ),
          ),
          PopupMenuItem(
            value: _DebugAction.clearOverride,
            enabled: overridden,
            child: const ListTile(
              leading: Icon(Icons.gps_fixed),
              title: Text('Clear override'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shown while waiting for the map tap that sets the debug location.
class PickLocationBanner extends StatelessWidget {
  const PickLocationBanner({required this.onCancel, super.key});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.orange.shade700,
      borderRadius: BorderRadius.circular(24),
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Tap the map to set your location',
              style: TextStyle(color: Colors.white),
            ),
            IconButton(
              tooltip: 'Cancel picking',
              onPressed: onCancel,
              icon: const Icon(Icons.close, color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }
}
