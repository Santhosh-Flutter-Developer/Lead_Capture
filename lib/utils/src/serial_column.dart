import 'package:flutter/material.dart';

/// Header names that already mean "serial number".
bool isSerialHeader(String header) => const {
  's.no',
  's.no.',
  'sno',
  's no',
  'sl.no',
  'sl no',
  '#',
}.contains(header.trim().toLowerCase());

/// Returns [table] with an "S.No" column in front. [first] is the number of the
/// first row (pass the page offset for paginated listings). A table that
/// already starts with a serial column is returned unchanged.
DataTable withSerialNo(DataTable table, {int first = 1}) {
  final head = table.columns.first.label;
  if (head is Text && isSerialHeader(head.data ?? '')) return table;

  return DataTable(
    key: table.key,
    columns: [
      const DataColumn(label: Text('S.No')),
      for (final c in table.columns)
        DataColumn(
          label: c.label,
          columnWidth: c.columnWidth,
          tooltip: c.tooltip,
          numeric: c.numeric,
          mouseCursor: c.mouseCursor,
          headingRowAlignment: c.headingRowAlignment,
          // The page's sort logic does not know about the S.No column.
          onSort: c.onSort == null
              ? null
              : (index, ascending) => c.onSort!(index - 1, ascending),
        ),
    ],
    rows: [
      for (var i = 0; i < table.rows.length; i++)
        DataRow(
          key: table.rows[i].key,
          selected: table.rows[i].selected,
          onSelectChanged: table.rows[i].onSelectChanged,
          onLongPress: table.rows[i].onLongPress,
          onHover: table.rows[i].onHover,
          color: table.rows[i].color,
          mouseCursor: table.rows[i].mouseCursor,
          cells: [DataCell(Text('${first + i}')), ...table.rows[i].cells],
        ),
    ],
    sortColumnIndex: table.sortColumnIndex == null
        ? null
        : table.sortColumnIndex! + 1,
    sortAscending: table.sortAscending,
    onSelectAll: table.onSelectAll,
    decoration: table.decoration,
    dataRowColor: table.dataRowColor,
    dataRowMinHeight: table.dataRowMinHeight,
    dataRowMaxHeight: table.dataRowMaxHeight,
    dataTextStyle: table.dataTextStyle,
    headingRowColor: table.headingRowColor,
    headingRowHeight: table.headingRowHeight,
    headingTextStyle: table.headingTextStyle,
    horizontalMargin: table.horizontalMargin,
    columnSpacing: table.columnSpacing,
    showCheckboxColumn: table.showCheckboxColumn,
    showBottomBorder: table.showBottomBorder,
    dividerThickness: table.dividerThickness,
    checkboxHorizontalMargin: table.checkboxHorizontalMargin,
    border: table.border,
    clipBehavior: table.clipBehavior,
  );
}