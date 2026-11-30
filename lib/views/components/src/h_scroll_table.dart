import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';

/// Wraps a wide widget (normally a [DataTable]) so it can be scrolled
/// horizontally, with a **visible, draggable scrollbar** at the bottom.
///
/// Why this exists
/// ---------------
/// The app theme (`theme.dart`) sets `crossAxisMargin: -4` together with
/// `thickness: 4` on [ScrollbarThemeData]. For a bottom-oriented horizontal
/// scrollbar that pushes the whole bar *outside* the scroll view, where the
/// surrounding `ClipRRect` / `Card` clips it, so the bar was never visible.
/// This widget overrides the theme locally (zero margin, 8px bar; colours are
/// taken from the app theme so they match the vertical scrollbar) and reserves space under the content so the bar never
/// overlaps the last row.
///
/// It also enables mouse / trackpad / stylus dragging (Flutter only allows
/// touch drag by default) and keeps native Shift + mouse-wheel scrolling.
///
/// Usage
/// -----
/// ```dart
/// HScrollTable(
///   controller: _hScroll,          // optional
///   child: DataTable(...),
/// )
/// ```
class HScrollTable extends StatefulWidget {
  const HScrollTable({
    super.key,
    required this.child,
    this.controller,
    this.fillWidth = true,
    this.thickness = 8,
    this.minWidth,
  });

  /// The wide content (e.g. a [DataTable]).
  final Widget child;

  /// Optional external controller. If omitted one is created and disposed
  /// internally.
  final ScrollController? controller;

  /// When true the content is at least as wide as the available space, so
  /// narrow tables still stretch to the card width (same behaviour the
  /// listing pages had before).
  final bool fillWidth;

  /// Scrollbar thickness in logical pixels.
  final double thickness;

  /// Optional extra minimum width (e.g. to force scrolling on small screens
  /// for tables with many columns).
  final double? minWidth;

  @override
  State<HScrollTable> createState() => _HScrollTableState();
}

class _HScrollTableState extends State<HScrollTable> {
  ScrollController? _ownController;

  ScrollController get _controller =>
      widget.controller ?? (_ownController ??= ScrollController());

  @override
  void dispose() {
    _ownController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseBehavior = ScrollConfiguration.of(context);

    final scrollbarTheme = ScrollbarTheme.of(context).copyWith(
      // Keep the bar INSIDE the viewport (the global theme uses -4).
      crossAxisMargin: 0,
      mainAxisMargin: 0,
      thickness: WidgetStateProperty.all(widget.thickness),
      radius: Radius.circular(widget.thickness / 2),
      minThumbLength: 48,
    );

    Widget wrap(double minW) {
      return ScrollbarTheme(
        data: scrollbarTheme,
        child: ScrollConfiguration(
          behavior: baseBehavior.copyWith(
            // We draw our own Scrollbar below; avoid a duplicate one.
            scrollbars: false,
            dragDevices: const {
              PointerDeviceKind.touch,
              PointerDeviceKind.mouse,
              PointerDeviceKind.trackpad,
              PointerDeviceKind.stylus,
              PointerDeviceKind.invertedStylus,
            },
          ),
          child: Scrollbar(
            controller: _controller,
            thumbVisibility: true,
            trackVisibility: true,
            interactive: true,
            thickness: widget.thickness,
            radius: Radius.circular(widget.thickness / 2),
            scrollbarOrientation: ScrollbarOrientation.bottom,
            child: SingleChildScrollView(
              controller: _controller,
              scrollDirection: Axis.horizontal,
              // Space for the scrollbar so it never covers the last row.
              padding: EdgeInsets.only(bottom: widget.thickness + 4),
              child: minW > 0
                  ? ConstrainedBox(
                      constraints: BoxConstraints(minWidth: minW),
                      child: widget.child,
                    )
                  : widget.child,
            ),
          ),
        ),
      );
    }

    // Only measure the available width when the content must stretch to it
    // (avoids a LayoutBuilder where it is not needed).
    if (!widget.fillWidth) return wrap(widget.minWidth ?? 0);

    return LayoutBuilder(
      builder: (context, constraints) {
        double minW = widget.minWidth ?? 0;
        if (constraints.maxWidth.isFinite && constraints.maxWidth > minW) {
          minW = constraints.maxWidth;
        }
        return wrap(minW);
      },
    );
  }
}