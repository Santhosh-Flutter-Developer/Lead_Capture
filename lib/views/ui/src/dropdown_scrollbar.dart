import 'package:flutter/material.dart';

/// Scrollbar look used by EVERY dropdown list in the app (single select,
/// multi select, searchable, async and the Material dropdowns).
///
/// It is exactly the app's normal page scrollbar (see `scrollbarTheme` in the
/// app theme: same colours, thickness, radius, hover colour) with two
/// differences: it is always visible, and it is interactive, so the thumb can
/// be dragged and the track clicked.
ScrollbarThemeData dropdownScrollbarThemeData(BuildContext context) {
  return Theme.of(context).scrollbarTheme.copyWith(
    thumbVisibility: WidgetStateProperty.all(true),
    interactive: true,
    // The page theme pushes the bar outside its box (-4); inside a dropdown
    // panel it must stay within the panel.
    crossAxisMargin: 2,
  );
}

/// Wraps the scrollable list inside a dropdown panel with a visible,
/// draggable scrollbar. The list must use the [ScrollController] it is given:
///
/// ```dart
/// DropdownScrollbar(
///   builder: (context, controller) =>
///       ListView.builder(controller: controller, ...),
/// )
/// ```
class DropdownScrollbar extends StatefulWidget {
  final Widget Function(BuildContext context, ScrollController controller)
  builder;

  /// Free space kept at the right so the thumb never covers item content
  /// (check marks, trailing icons).
  final double gutter;

  const DropdownScrollbar({super.key, required this.builder, this.gutter = 8});

  @override
  State<DropdownScrollbar> createState() => _DropdownScrollbarState();
}

class _DropdownScrollbarState extends State<DropdownScrollbar> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ScrollbarTheme(
      data: dropdownScrollbarThemeData(context),
      child: Scrollbar(
        controller: _controller,
        // Flutter adds its own scrollbar to every scrollable on desktop / web.
        // Turn that one off, otherwise the list shows TWO scrollbars.
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: Padding(
            padding: EdgeInsets.only(right: widget.gutter),
            child: widget.builder(context, _controller),
          ),
        ),
      ),
    );
  }
}

/// Wrap a Material [DropdownButton] / [DropdownButtonFormField] with this so
/// its popup menu gets the same visible, draggable scrollbar. (The popup
/// inherits the theme of the widget that opened it.)
class DropdownScrollbarTheme extends StatelessWidget {
  final Widget child;
  const DropdownScrollbarTheme({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(scrollbarTheme: dropdownScrollbarThemeData(context)),
      child: child,
    );
  }
}