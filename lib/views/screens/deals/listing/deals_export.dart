import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_xlsio/xlsio.dart';

/// Builds the Deals export (.xlsx) from the rows returned by deals.php
/// `export`. Returns the file bytes; saving / opening is done by the caller.
class DealsExport {
  static String _s(dynamic v) => v == null ? '' : v.toString().trim();

  static double _d(dynamic v) =>
      v is num ? v.toDouble() : double.tryParse('${v ?? ''}') ?? 0;

  static String _date(dynamic v) {
    final raw = _s(v);
    if (raw.isEmpty) return '';
    final ms = int.tryParse(raw);
    final dt = ms != null
        ? DateTime.fromMillisecondsSinceEpoch(ms)
        : DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    return dt == null ? raw : DateFormat('dd MMM yyyy hh:mm a').format(dt);
  }

  /// Column titles shared by the CSV / Excel / PDF exports.
  static const List<String> headers = [
    'Deal #',
    'Deal Name',
    'Project',
    'Value',
    'Company',
    'Client',
    'Email',
    'Mobile',
    'Status',
    'Notes',
    'Created',
    'Created By',
    'Client Category',
  ];

  /// Flat table rows (same order as [headers]) used by the CSV and PDF files.
  static List<List<Object?>> tableRows(List<Map<String, dynamic>> rows) => [
    for (final m in rows)
      [
        _s(m['deal_number']),
        _s(m['deal_name']),
        _s(m['project_name']),
        _d(m['deal_value']).toStringAsFixed(2),
        _s(m['company_name']),
        _s(m['client_name']),
        _s(m['deal_email']),
        _s(m['client_mobile']),
        _s(m['status_name']),
        _s(m['notes']),
        _date(m['created_at']),
        _s(m['created_by_name']),
        _s(m['client_category_name']),
      ],
  ];

  static Uint8List buildExcel(
    List<Map<String, dynamic>> rows, {
    Set<int> hiddenColumns = const {},
  }) {
    final wb = Workbook();
    final sheet = wb.worksheets[0];
    sheet.name = 'Deals';

    // Styles must be registered on the workbook.
    var styleCount = 0;
    Style style({
      bool bold = false,
      double size = 10,
      String? fore,
      String? back,
      HAlignType align = HAlignType.left,
      String? format,
    }) {
      final s = wb.styles.add('deal_style_${styleCount++}');
      s.fontName = 'Arial';
      s.fontSize = size;
      s.bold = bold;
      s.hAlign = align;
      s.vAlign = VAlignType.center;
      if (fore != null) s.fontColor = fore;
      if (back != null) s.backColor = back;
      if (format != null) s.numberFormat = format;
      return s;
    }

    final headStyle = style(bold: true, fore: '#FFFFFF', back: '#2E5EAA');
    final headRight = style(
      bold: true,
      fore: '#FFFFFF',
      back: '#2E5EAA',
      align: HAlignType.right,
    );
    final textStyle = style();
    final boldStyle = style(bold: true);
    final moneyStyle = style(align: HAlignType.right, format: '#,##0.00');

    const headers = DealsExport.headers;
    final pos = <int, int>{};
    var shown = 0;
    for (var i = 0; i < headers.length; i++) {
      if (!hiddenColumns.contains(i)) pos[i] = ++shown;
    }
    if (pos.isEmpty) {
      for (var i = 0; i < headers.length; i++) {
        pos[i] = i + 1;
      }
    }
    Range? at(int row, int col) {
      final p = pos[col - 1];
      return p == null ? null : sheet.getRangeByIndex(row, p);
    }
    for (var c = 0; c < headers.length; c++) {
      final cell = at(1, c + 1);
      if (cell == null) continue;
      cell.setText(headers[c]);
      cell.cellStyle = c == 3 ? headRight : headStyle;
    }

    for (var i = 0; i < rows.length; i++) {
      final r = i + 2;
      final m = rows[i];
      at(r, 1)
        ?..setText(_s(m['deal_number']))
        ..cellStyle = textStyle;
      at(r, 2)
        ?..setText(_s(m['deal_name']))
        ..cellStyle = boldStyle;
      at(r, 3)
        ?..setText(_s(m['project_name']))
        ..cellStyle = textStyle;
      at(r, 4)
        ?..setNumber(_d(m['deal_value']))
        ..cellStyle = moneyStyle;
      at(r, 5)
        ?..setText(_s(m['company_name']))
        ..cellStyle = textStyle;
      at(r, 6)
        ?..setText(_s(m['client_name']))
        ..cellStyle = textStyle;
      at(r, 7)
        ?..setText(_s(m['deal_email']))
        ..cellStyle = textStyle;
      at(r, 8)
        ?..setText(_s(m['client_mobile']))
        ..cellStyle = textStyle;
      at(r, 9)
        ?..setText(_s(m['status_name']))
        ..cellStyle = textStyle;
      at(r, 10)
        ?..setText(_s(m['notes']))
        ..cellStyle = textStyle;
      at(r, 11)
        ?..setText(_date(m['created_at']))
        ..cellStyle = textStyle;
      at(r, 12)
        ?..setText(_s(m['created_by_name']))
        ..cellStyle = textStyle;
    }

    const widths = [9.0, 28.0, 28.0, 14.0, 26.0, 22.0, 28.0, 16.0, 16.0, 36.0, 20.0, 22.0];
    for (var c = 0; c < widths.length; c++) {
      final cell = at(1, c + 1);
      if (cell != null) cell.columnWidth = widths[c];
    }
    sheet.getRangeByIndex(1, 1).rowHeight = 22;

    final bytes = wb.saveAsStream();
    wb.dispose();
    return Uint8List.fromList(bytes);
  }
}