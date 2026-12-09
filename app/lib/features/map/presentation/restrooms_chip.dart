import 'package:material_ui/material_ui.dart';

/// A pill under the search bar that turns the restroom highlight on and off.
class RestroomsChip extends StatelessWidget {
  const RestroomsChip({
    required this.selected,
    required this.onChanged,
    super.key,
  });

  /// Whether the restrooms are highlighted.
  final bool selected;

  /// Called with the new value when the chip is tapped.
  final ValueChanged<bool> onChanged;

  static const _height = 36.0;

  // While selected, the chip takes the colours of the restrooms it
  // highlights on the map (see FloorPlanLayer).
  static const _selectedFill = Color(0xFFE3ECFF);
  static const _selectedStroke = Color(0xFF2979FF);
  static const _selectedForeground = Color(0xFF0D47A1);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final foreground = selected ? _selectedForeground : colors.onSurface;

    return Semantics(
      button: true,
      toggled: selected,
      label: 'Restrooms',
      excludeSemantics: true,
      child: Material(
        color: selected ? _selectedFill : Colors.white,
        elevation: 3,
        shadowColor: colors.shadow,
        surfaceTintColor: Colors.transparent,
        shape: StadiumBorder(
          side: selected
              ? const BorderSide(color: _selectedStroke, width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(!selected),
          child: SizedBox(
            height: _height,
            child: Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, end: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  Icon(Icons.wc, size: 20, color: foreground),
                  Text(
                    'Restrooms',
                    style: Theme.of(context).textTheme.labelLarge!.copyWith(
                      color: foreground,
                      fontWeight: FontWeight.w600,
                    ),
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
