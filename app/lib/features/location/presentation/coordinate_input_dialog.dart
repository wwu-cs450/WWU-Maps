import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/location/domain/coordinate_parser.dart';

/// Asks for a latitude and longitude. Pops with the [LatLng], or `null` when
/// cancelled.
class CoordinateInputDialog extends StatefulWidget {
  const CoordinateInputDialog({this.initial, super.key});

  /// Pre-fills the fields, e.g. with the current location.
  final LatLng? initial;

  static const invalidMessage =
      'Enter a latitude from -90 to 90 and a longitude from -180 to 180.';

  @override
  State<CoordinateInputDialog> createState() => _CoordinateInputDialogState();
}

class _CoordinateInputDialogState extends State<CoordinateInputDialog> {
  late final TextEditingController _latitude;
  late final TextEditingController _longitude;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initial;
    _latitude = TextEditingController(
      text: initial == null ? '' : initial.latitude.toStringAsFixed(6),
    );
    _longitude = TextEditingController(
      text: initial == null ? '' : initial.longitude.toStringAsFixed(6),
    );
  }

  @override
  void dispose() {
    _latitude.dispose();
    _longitude.dispose();
    super.dispose();
  }

  void _submit() {
    final point = parseCoordinates(_latitude.text, _longitude.text);
    if (point == null) {
      setState(() => _error = CoordinateInputDialog.invalidMessage);
      return;
    }
    Navigator.of(context).pop(point);
  }

  @override
  Widget build(BuildContext context) {
    const keyboard = TextInputType.numberWithOptions(
      signed: true,
      decimal: true,
    );

    return AlertDialog(
      title: const Text('Set debug location'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const ValueKey('override-latitude-field'),
            controller: _latitude,
            keyboardType: keyboard,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(labelText: 'Latitude'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const ValueKey('override-longitude-field'),
            controller: _longitude,
            keyboardType: keyboard,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            decoration: const InputDecoration(labelText: 'Longitude'),
          ),
          if (_error case final error?) ...[
            const SizedBox(height: 12),
            Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Set location')),
      ],
    );
  }
}
