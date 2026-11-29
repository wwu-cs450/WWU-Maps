import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_cubit.dart';
import 'package:wwu_maps_app/features/search/presentation/cubit/search_state.dart';
import 'package:wwu_maps_app/features/search/presentation/room_not_found_message.dart';

/// The search bar where the user types the room they want to go to.
class RoomSearchBar extends StatefulWidget {
  const RoomSearchBar({super.key});

  @override
  State<RoomSearchBar> createState() => _RoomSearchBarState();
}

class _RoomSearchBarState extends State<RoomSearchBar> {
  final _controller = TextEditingController();
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    // Rebuild so the building prefix appears and disappears with focus and text.
    _focusNode.addListener(() => setState(() {}));
    _controller.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    unawaited(context.read<SearchCubit>().submit(_controller.text));
    FocusManager.instance.primaryFocus?.unfocus();
  }

  void _clear() {
    _controller.clear();
    context.read<SearchCubit>().clear();
  }

  /// Shown while typing, and kept afterwards so the room reads as "KRH 101".
  bool get _showPrefix => _focusNode.hasFocus || _controller.text.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildSearchBar(context),
        BlocBuilder<SearchCubit, SearchState>(
          builder: (context, state) => switch (state) {
            SearchRoomNotFound(:final query) => RoomNotFoundMessage(
              'Room KRH ${query.roomNumber} doesn\'t exist',
            ),
            _ => const SizedBox.shrink(),
          },
        ),
      ],
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return SearchBar(
      controller: _controller,
      constraints: const BoxConstraints(
        minWidth: 360,
        maxWidth: 800,
        minHeight: 44,
        maxHeight: 44,
      ),
      elevation: const WidgetStatePropertyAll(3),
      focusNode: _focusNode,
      leading: _showPrefix
          ? Padding(
              padding: const EdgeInsetsDirectional.only(start: 16),
              child: Text(
                'KRH',
                style: Theme.of(context).textTheme.bodyLarge!.copyWith(
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                ),
              ),
            )
          : null,
      hintText: _focusNode.hasFocus ? null : 'Search room number',
      keyboardType: const TextInputType.numberWithOptions(signed: true),
      textInputAction: TextInputAction.search,
      onChanged: (_) => context.read<SearchCubit>().clearNotFound(),
      onSubmitted: (_) => _submit(),
      onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
      trailing: [
        // Once there's text, the search button becomes a clear button;
        // the keyboard's search key still submits.
        if (_controller.text.isEmpty)
          IconButton(
            tooltip: 'Search',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.search),
            onPressed: _submit,
          )
        else
          IconButton(
            tooltip: 'Clear search',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
            onPressed: _clear,
          ),
      ],
    );
  }
}
