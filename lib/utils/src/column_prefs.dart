import 'serial_column.dart';
import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '/services/services.dart';
import '/views/views.dart' show FlushBar;

/// Per page, per user "which columns do I want" preference.
///
/// Drop-in design so existing pages keep working exactly as before:
///  * Nothing is hidden until the user opens **Columns** and unticks something.
///  * The same selection is applied to the list table ([pick]) and to the
///    Excel / CSV / PDF export ([applyToExport]).
///  * Anything unexpected (length mismatch, storage error) falls back to the
///    original, unfiltered data.
///
/// Usage in a page State:
/// ```dart
/// late final ColumnPrefs _cols = ColumnPrefs(
///   'payments',
///   const ['Id', 'Name', 'Value', 'Action'],   // same order as the table
///   fixed: const {'Action'},                    // cannot be hidden
/// )..load();
/// // initState: _cols.addListener(() { if (mounted) setState(() {}); });
/// // dispose:   _cols.dispose();
/// // table:     columns: _cols.pick(allColumns), cells: _cols.pick(allCells)
/// // toolbar:   ColumnsButton(prefs: _cols)
/// // export:    final e = _cols.applyToExport(headers, rows, widths: widths);
/// ```
class ColumnPrefs extends ChangeNotifier {
  ColumnPrefs(
    this.pageKey,
    this.labels, {
    this.fixed = const {},
    this.exportAliases = const {},
  });

  /// Unique id of the page, e.g. `payments`, `expense_report`.
  final String pageKey;

  /// Every table column label, in table order (include fixed ones).
  final List<String> labels;

  /// Labels that are always shown (Action, checkbox, ...).
  final Set<String> fixed;

  /// Export header -> table label, for headers named differently in the
  /// export than in the table (e.g. `{'Deal Name': 'Name'}`).
  final Map<String, String> exportAliases;

  final Set<String> _hidden = <String>{};
  bool _loaded = false;

  bool get loaded => _loaded;

  /// True when the user hid at least one column.
  bool get isCustomized => _hidden.isNotEmpty;

  bool isVisible(String label) => isSerialHeader(label) || fixed.contains(label) || !_hidden.contains(label);

  List<String> get toggleable => labels
      .where((l) => !fixed.contains(l) && !isSerialHeader(l))
      .toList();

  // ------------------------------------------------------------- storage

  Future<String> _key() async {
    String uid = 'anon';
    try {
      if (await Spdb.isAdminLoggedIn()) {
        uid = (await Spdb.getAdmin())?.uid ?? 'admin';
      } else {
        uid = (await Spdb.getEmployee())?.uid ?? 'anon';
      }
    } catch (_) {}
    return 'cols.$uid.$pageKey';
  }

  Future<void> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final saved = sp.getStringList(await _key()) ?? const <String>[];
      _hidden
        ..clear()
        ..addAll(saved.where((l) => labels.contains(l) && !fixed.contains(l)));
    } catch (_) {
      _hidden.clear();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> setHidden(Set<String> hidden) async {
    _hidden
      ..clear()
      ..addAll(hidden.where((l) => labels.contains(l) && !fixed.contains(l)));
    notifyListeners();
    try {
      final sp = await SharedPreferences.getInstance();
      final key = await _key();
      if (_hidden.isEmpty) {
        await sp.remove(key);
      } else {
        await sp.setStringList(key, _hidden.toList());
      }
    } catch (_) {}
  }

  Future<void> reset() => setHidden(<String>{});

  // --------------------------------------------------------------- table

  /// Keeps only the visible items of [items] (columns or the cells of one
  /// row). [items] must be aligned with [labels]; otherwise it is returned
  /// unchanged so a mismatch can never break the table.
  List<T> pick<T>(List<T> items) {
    if (_hidden.isEmpty || items.length != labels.length) return items;
    final out = <T>[];
    for (var i = 0; i < items.length; i++) {
      if (isVisible(labels[i])) out.add(items[i]);
    }
    return out.isEmpty ? items : out;
  }

  // ---------------------------------------------------------- sorting

  /// DataTable reports the sorted column as an index into the *visible*
  /// columns. These helpers convert to / from the full [labels] order that the
  /// page's sort logic uses, so sorting keeps working with hidden columns.
  List<int> get _visibleFullIndexes => [
    for (var i = 0; i < labels.length; i++)
      if (isVisible(labels[i])) i,
  ];

  /// Full-table index -> visible index (null when that column is hidden).
  int? visibleSortIndex(int? fullIndex) {
    if (fullIndex == null || _hidden.isEmpty) return fullIndex;
    final i = _visibleFullIndexes.indexOf(fullIndex);
    return i < 0 ? null : i;
  }

  /// Wraps a `(columnIndex, ascending)` sort callback for use as
  /// `DataColumn.onSort`.
  void Function(int, bool) sort(void Function(int, bool) onSort) {
    return (visibleIndex, asc) {
      final map = _visibleFullIndexes;
      final full = (_hidden.isEmpty || visibleIndex >= map.length)
          ? visibleIndex
          : map[visibleIndex];
      onSort(full, asc);
    };
  }

  // -------------------------------------------------------------- export

  String _norm(String s) => s.trim().toLowerCase();

  bool _exportHeaderVisible(String header) {
    if (isSerialHeader(header)) return true;
    final target = exportAliases[header] ?? header;
    final t = _norm(target);
    for (final l in labels) {
      if (_norm(l) == t) return isVisible(l);
    }
    // Not shown in the table: it is exported only while nothing is hidden
    // (callers return early then), except the serial-number column.
    return const {'s.no', 'sno', 's no', 'sl.no', 'sl no', '#'}.contains(t);
  }

  /// Indexes of [headers] that the user hid (for exports built by hand
  /// instead of through [applyToExport]).
  Set<int> hiddenExportIndexes(List<String> headers) => {
    for (var i = 0; i < headers.length; i++)
      if (!_exportHeaderVisible(headers[i])) i,
  };

  /// Filters export [headers] / [rows] (and optional [widths] / [pdfFlex])
  /// with the same selection as the table. Returns the inputs untouched when
  /// nothing is hidden or the shapes do not line up.
  ({
    List<String> headers,
    List<List<T>> rows,
    List<double>? widths,
  })
  applyToExport<T>(
    List<String> headers,
    List<List<T>> rows, {
    List<double>? widths,
  }) {
    if (_hidden.isEmpty) return (headers: headers, rows: rows, widths: widths);
    final keep = <int>[
      for (var i = 0; i < headers.length; i++)
        if (_exportHeaderVisible(headers[i])) i,
    ];
    if (keep.isEmpty || keep.length == headers.length) {
      return (headers: headers, rows: rows, widths: widths);
    }
    List<R> sel<R>(List<R> l) => [for (final i in keep) if (i < l.length) l[i]];
    return (
      headers: sel(headers),
      rows: [for (final r in rows) r.length == headers.length ? sel(r) : r],
      widths: (widths != null && widths.length == headers.length) ? sel(widths) : widths,
    );
  }

  /// Indexes of [headers] to keep, or null when nothing must be filtered
  /// (nothing hidden, or filtering would leave no column).
  List<int>? exportKeep(List<String> headers) {
    if (_hidden.isEmpty) return null;
    final keep = <int>[
      for (var i = 0; i < headers.length; i++)
        if (_exportHeaderVisible(headers[i])) i,
    ];
    if (keep.isEmpty || keep.length == headers.length) return null;
    return keep;
  }

  // -------------------------------------------------------------- dialog

  Future<void> showPicker(BuildContext context) async {
    final hidden = Set<String>.from(_hidden);
    final result = await showDialog<Set<String>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setLocal) {
            final cols = toggleable;
            final allShown = hidden.isEmpty;
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(Iconsax.setting_4, size: 20),
                  const SizedBox(width: 10),
                  const Expanded(child: Text('Customize columns')),
                  TextButton(
                    onPressed: () => setLocal(() {
                      if (allShown) {
                        hidden
                          ..clear()
                          ..addAll(cols);
                      } else {
                        hidden.clear();
                      }
                    }),
                    child: Text(allShown ? 'Clear all' : 'Select all'),
                  ),
                ],
              ),
              content: SizedBox(
                width: 380,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(ctx).size.height * 0.6,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final l in cols)
                          CheckboxListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(l),
                            value: !hidden.contains(l),
                            onChanged: (v) => setLocal(() {
                              if (v == true) {
                                hidden.remove(l);
                              } else {
                                hidden.add(l);
                              }
                            }),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, <String>{}),
                  child: const Text('Reset'),
                ),
                FilledButton(
                  onPressed: () {
                    // at least one column must stay selected
                    if (cols.isNotEmpty && hidden.length >= cols.length) {
                      FlushBar.show(
                        ctx,
                        'Please select at least one column',
                        isSuccess: false,
                      );
                      return;
                    }
                    Navigator.pop(ctx, hidden);
                  },
                  child: const Text('Apply'),
                ),
              ],
            );
          },
        );
      },
    );
    if (result != null) await setHidden(result);
  }
}

/// "Columns" toolbar button. Shows a small dot while a custom selection is
/// active.
class ColumnsButton extends StatelessWidget {
  const ColumnsButton({super.key, required this.prefs});
  final ColumnPrefs prefs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        return Tooltip(
          message: 'Show / hide columns (used in the table and in exports)',
          child: OutlinedButton.icon(
            onPressed: () => prefs.showPicker(context),
            icon: Badge(
              isLabelVisible: prefs.isCustomized,
              smallSize: 8,
              child: const Icon(Iconsax.setting_4, size: 16),
            ),
            label: const Text('Columns'),
            style: OutlinedButton.styleFrom(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        );
      },
    );
  }
}