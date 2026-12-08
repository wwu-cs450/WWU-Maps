import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/search/domain/models/room_query.dart';
import 'package:wwu_maps_app/features/search/domain/room_repository.dart';

/// The location the user confirms as their starting point.
sealed class StartingLocationChoice {
  const StartingLocationChoice();
}

final class OutsideStartingLocation extends StartingLocationChoice {
  const OutsideStartingLocation();
}

final class RoomStartingLocation extends StartingLocationChoice {
  const RoomStartingLocation(this.roomNumber);

  final String roomNumber;
}

/// Asks for the user's indoor starting location when GPS places them in a building.
class StartingLocationDialog extends StatefulWidget {
  const StartingLocationDialog({
    required this.roomRepository,
    this.nearestRoom,
    super.key,
  });

  final RoomRepository roomRepository;
  final String? nearestRoom;

  @override
  State<StartingLocationDialog> createState() => _StartingLocationDialogState();
}

class _StartingLocationDialogState extends State<StartingLocationDialog> {
  int _choice = 0;
  final _roomController = TextEditingController();
  String? _error;
  bool _validating = false;

  @override
  void dispose() {
    _roomController.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    if (_choice == 0) {
      Navigator.of(context).pop(const OutsideStartingLocation());
      return;
    }

    if (_choice == 1 && widget.nearestRoom != null) {
      Navigator.of(context).pop(RoomStartingLocation(widget.nearestRoom!));
      return;
    }

    final query = RoomQuery.parse(_roomController.text);
    if (query == null) {
      setState(() => _error = 'Enter a room number');
      return;
    }

    setState(() {
      _validating = true;
      _error = null;
    });
    final room = await widget.roomRepository.findRoom(query);
    if (!mounted) {
      return;
    }
    if (room == null) {
      setState(() {
        _validating = false;
        _error = 'Room ${query.roomNumber} doesn\'t exist';
      });
      return;
    }

    Navigator.of(context).pop(RoomStartingLocation(query.roomNumber));
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Where are you starting from?'),
            const SizedBox(height: 16),
            RadioGroup<int>(
              groupValue: _choice,
              onChanged: (value) => setState(() {
                _choice = value!;
                _error = null;
              }),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const RadioListTile<int>(
                    value: 0,
                    title: Text('Outside, but GPS is just buggy'),
                  ),
                  if (widget.nearestRoom != null)
                    RadioListTile<int>(
                      value: 1,
                      title: Text('Inside, near room ${widget.nearestRoom}'),
                    ),
                  const RadioListTile<int>(
                    value: 2,
                    title: Text('Near some other room'),
                  ),
                ],
              ),
            ),
            if (_choice == 2) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _roomController,
                keyboardType: const TextInputType.numberWithOptions(
                  signed: true,
                ),
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Room number',
                  prefixText: 'KRH ',
                  errorText: _error,
                ),
                onSubmitted: (_) => _continue(),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _validating ? null : _continue,
                  child: const Text('Continue'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
