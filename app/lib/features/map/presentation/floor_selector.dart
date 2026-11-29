import 'package:material_ui/material_ui.dart';

/// A round button that expands into a floor selector.
class FloorSelector extends StatefulWidget {
  const FloorSelector({
    required this.levels,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  /// The building's floors, lowest first.
  final List<int> levels;

  /// The floor being viewed.
  final int selected;

  /// Called with the floor the user picks, when it isn't [selected].
  final ValueChanged<int> onSelected;

  @override
  State<FloorSelector> createState() => _FloorSelectorState();
}

class _FloorSelectorState extends State<FloorSelector> {
  /// The button's diameter. Matches the search bar's height.
  static const _size = 44.0;

  /// The diameter of the highlight behind the selected floor.
  static const _highlightSize = 32.0;

  static const _duration = Duration(milliseconds: 220);

  bool _expanded = false;

  void _collapse() {
    if (_expanded) {
      setState(() => _expanded = false);
    }
  }

  void _pick(int level) {
    _collapse();
    if (level != widget.selected) {
      widget.onSelected(level);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return TapRegion(
      onTapOutside: (_) => _collapse(),
      child: Material(
        color: Colors.white,
        elevation: 3,
        shadowColor: colors.shadow,
        surfaceTintColor: Colors.transparent,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: AnimatedSize(
          duration: _duration,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: AnimatedSwitcher(
            duration: _duration,
            // Only the incoming list is drawn, so the pill never shows both.
            layoutBuilder: (current, _) => current!,
            child: _expanded ? _buildList(colors) : _buildButton(),
          ),
        ),
      ),
    );
  }

  Widget _buildButton() {
    return Tooltip(
      key: const ValueKey('floor-selector-button'),
      message: 'Change floor',
      child: Semantics(
        button: true,
        label: 'Floor ${widget.selected}',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => setState(() => _expanded = true),
          child: SizedBox.square(
            dimension: _size,
            child: const Icon(Icons.layers_outlined, size: 22),
          ),
        ),
      ),
    );
  }

  Widget _buildList(ColorScheme colors) {
    return Column(
      key: const ValueKey('floor-selector-list'),
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final level in widget.levels.reversed) _buildOption(level, colors),
      ],
    );
  }

  Widget _buildOption(int level, ColorScheme colors) {
    final selected = level == widget.selected;
    return Semantics(
      key: ValueKey('floor-option-$level'),
      button: true,
      selected: selected,
      label: 'Floor $level',
      excludeSemantics: true,
      child: InkWell(
        onTap: () => _pick(level),
        child: SizedBox.square(
          dimension: _size,
          child: Center(
            child: Container(
              width: _highlightSize,
              height: _highlightSize,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.primary : Colors.transparent,
              ),
              child: _label(level, color: selected ? colors.onPrimary : null),
            ),
          ),
        ),
      ),
    );
  }

  Widget _label(int level, {Color? color}) {
    return Text(
      '$level',
      style: Theme.of(context).textTheme.titleMedium!
          .copyWith(color: color, fontWeight: FontWeight.w600),
    );
  }
}
