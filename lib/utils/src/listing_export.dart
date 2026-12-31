import '/utils/src/server_clock.dart';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:syncfusion_flutter_xlsio/xlsio.dart'
    show Workbook, Style, HAlignType, VAlignType;
import '/services/services.dart' show ErrorService;
import '/views/views.dart';
import 'download_io.dart'
    if (dart.library.html) 'download_web.dart'
    show saveFileToDownloads;
import 'open_file.dart';
import 'export_format.dart';
import 'column_prefs.dart';
import 'serial_column.dart';

/// Shared "export the rows currently shown in the listing" helper used by the
/// Projects, Tasks and Tickets pages.
///
/// The pages pass in the rows of `controller.filteredItems` - i.e. whatever is
/// left after the search box AND every filter dropdown - so the Excel file
/// always matches what the user is looking at.
class ListingExport {
  ListingExport._();

  static List<R> _sel<R>(List<R> l, List<int> keep, int fullLen) =>
      l.length == fullLen ? [for (final i in keep) l[i]] : l;

  /// "2026-11-26 09:49:54" - same format as the web panel's Excel reports.
  static String date(DateTime? d) =>
      d == null ? '' : DateFormat('yyyy-MM-dd HH:mm:ss').format(d);

  /// "04 Dec 2026, 11:30 AM" - display format for Start/End Date Time.
  static String dateTimeDisplay(DateTime? d) =>
      d == null ? '—' : DateFormat('dd MMM yyyy, hh:mm a').format(d);

  /// "04 Dec 2026" - date-only display format for filter summaries.
  static String dateOnly(DateTime d) => DateFormat('dd MMM yyyy').format(d);

  /// Formats working duration in seconds as "2h 15m" / "15m 30s" / "0s".
  static String duration(int seconds) {
    final s = seconds < 0 ? 0 : seconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final rem = s % 60;
    if (h > 0) return '${h}h ${m.toString().padLeft(2, '0')}m';
    if (m > 0) return '${m}m ${rem.toString().padLeft(2, '0')}s';
    return '${rem}s';
  }

  /// The built-in PDF font has no glyph for dashes, curly quotes, bullets or
  /// the rupee sign (they print as empty boxes), so swap in plain look-alikes.
  static String pdfSafe(String t) => t
      .replaceAll('\u2014', '-')
      .replaceAll('\u2013', '-')
      .replaceAll('\u2012', '-')
      .replaceAll('\u2018', "'")
      .replaceAll('\u2019', "'")
      .replaceAll('\u201C', '"')
      .replaceAll('\u201D', '"')
      .replaceAll('\u2026', '...')
      .replaceAll('\u2022', '-')
      .replaceAll('\u20B9', 'Rs. ')
      .replaceAll('\u00A0', ' ');

  static String _stamp() => DateFormat('yyyy-MM-dd').format(ServerClock.now());

  /// Text printed above every export so the reader knows what was applied.
  static String filterText(String summary) {
    final t = summary.trim().replaceFirst(RegExp(r'^Filters:\s*'), '');
    return t.isEmpty ? 'None (all records)' : t;
  }

  /// Adds the mandatory "S.No" column (not numbering "Total" rows).
  static ({List<String> headers, List<List<T>> rows}) withSerial<T>(
    List<String> headers,
    List<List<T>> rows,
  ) {
    if (headers.any(isSerialHeader)) return (headers: headers, rows: rows);
    var n = 0;
    return (
      headers: ['S.No', ...headers],
      rows: [
        for (final r in rows)
          <T>[
            (r.isNotEmpty && r.first == 'Total' ? '' : (T == String ? '${++n}' : ++n)) as T,
            ...r,
          ],
      ],
    );
  }

  static final RegExp _money = RegExp(r'^-?\d+\.\d{2}$');

  /// Builds the .xlsx bytes. A `num` cell is written as a number, everything
  /// else as text.
  static Uint8List buildExcel({
    required String sheetName,
    required List<String> headers,
    required List<List<Object?>> rows,
    List<double>? widths,
    String title = '',
    String filterSummary = '',
  }) {
    final hadSerial = headers.any(isSerialHeader);
    final serial = withSerial<Object?>(headers, rows);
    headers = serial.headers;
    rows = serial.rows;
    if (!hadSerial && widths != null) widths = [8, ...widths];
    final wb = Workbook();
    final sheet = wb.worksheets[0];
    sheet.name = sheetName;

    var styleCount = 0;
    Style style({
      bool bold = false,
      String? fore,
      String? back,
      HAlignType align = HAlignType.left,
    }) {
      final s = wb.styles.add('listing_style_${styleCount++}');
      s.fontName = 'Arial';
      s.fontSize = 10;
      s.bold = bold;
      s.hAlign = align;
      s.vAlign = VAlignType.center;
      if (fore != null) s.fontColor = fore;
      if (back != null) s.backColor = back;
      return s;
    }

    final headStyle = style(bold: true, fore: '#FFFFFF', back: '#2E5EAA');
    final textStyle = style();

    final moneyStyle = style(align: HAlignType.right)
      ..numberFormat = '#,##0.00';

    // Title, applied filters and date above the table.
    final span = headers.length < 6 ? 6 : headers.length;
    void heading(int row, String text, Style s, double height) {
      final range = sheet.getRangeByIndex(row, 1, row, span);
      range.merge();
      range.setText(text);
      range.cellStyle = s;
      range.rowHeight = height;
    }

    heading(1, title.isEmpty ? sheetName : title, style(bold: true), 22);
    final filterStyle = style(bold: true, fore: '#1E3A8A')..wrapText = true;
    final filters = 'Applied Filters: ${filterText(filterSummary)}';
    heading(2, filters, filterStyle, filters.length > 110 ? 45 : 20);
    heading(
      3,
      'Generated: ${DateFormat('dd MMM yyyy, hh:mm a').format(ServerClock.now())}'
      '   |   Total Records: ${rows.where((r) => r.isEmpty || (r.first != '' && r.first != 'Total')).length}',
      style(fore: '#475569'),
      18,
    );
    const headerRow = 5;

    for (var c = 0; c < headers.length; c++) {
      sheet.getRangeByIndex(headerRow, c + 1)
        ..setText(headers[c])
        ..cellStyle = headStyle;
    }

    for (var r = 0; r < rows.length; r++) {
      final row = rows[r];
      for (var c = 0; c < headers.length; c++) {
        final v = c < row.length ? row[c] : null;
        final cell = sheet.getRangeByIndex(headerRow + 1 + r, c + 1);
        final t = (v ?? '').toString().trim();
        if (v is num) {
          cell.setNumber(v.toDouble());
          cell.cellStyle = textStyle;
        } else if (_money.hasMatch(t)) {
          cell.setNumber(double.parse(t));
          cell.cellStyle = moneyStyle;
        } else {
          if (t.isNotEmpty) cell.setText(t);
          cell.cellStyle = textStyle;
        }
      }
    }

    for (var c = 0; c < headers.length; c++) {
      sheet.getRangeByIndex(1, c + 1).columnWidth =
          (widths != null && c < widths.length) ? widths[c] : 20;
    }
    sheet.getRangeByIndex(headerRow, 1).rowHeight = 22;

    final bytes = wb.saveAsStream();
    wb.dispose();
    return Uint8List.fromList(bytes);
  }

  /// Builds the workbook, saves it as `<filePrefix>_Export_<yyyy-MM-dd>.xlsx`
  /// and tells the user. Never throws - failures are shown in a toast.
  static Future<void> run(
    BuildContext context, {
    required String label, // e.g. "Projects"
    required String filePrefix, // e.g. "Projects"
    required List<String> headers,
    required List<List<Object?>> rows,
    List<double>? widths,
    ColumnPrefs? columns,
    String title = '',
    String filterSummary = '',
  }) async {
    final keep = columns?.exportKeep(headers);
    if (keep != null) {
      final n = headers.length;
      headers = _sel(headers, keep, n);
      rows = [for (final r in rows) _sel(r, keep, n)];
      if (widths != null) widths = _sel(widths, keep, n);
    }
    if (rows.isEmpty) {
      FlushBar.show(context, 'No $label to export', isSuccess: false);
      return;
    }
    try {
      final bytes = buildExcel(
        sheetName: label,
        headers: headers,
        rows: rows,
        widths: widths,
        title: title,
        filterSummary: filterSummary,
      );
      final path = await saveFileToDownloads(
        bytes,
        fileName: '${filePrefix}_Export_${_stamp()}.xlsx',
      );
      if (!context.mounted) return;
      FlushBar.show(
        context,
        '$label exported successfully (${rows.length} record${rows.length == 1 ? '' : 's'})',
      );
      if (!kIsWeb) openfile(path, context);
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (context.mounted) {
        FlushBar.show(context, 'Export failed: $e', isSuccess: false);
      }
    }
  }

  /// Builds a landscape A4 PDF report with applied filters and optional footer
  /// row (e.g. Overall Working Hours), saves it to Downloads, and notifies.
  static Future<void> runPdf(
    BuildContext context, {
    required String title,
    required String label,
    required String filePrefix,
    required String filterSummary,
    required List<String> headers,
    required List<List<String>> rows,
    List<String>? footerRow,
    String? summaryRightText,
    List<double>? pdfFlex,
    PdfPageFormat? pdfPageFormat,
    double pdfFontSize = 7.5,
    ColumnPrefs? columns,
  }) async {
    final keep = columns?.exportKeep(headers);
    if (keep != null) {
      final n = headers.length;
      headers = _sel(headers, keep, n);
      rows = [for (final r in rows) _sel(r, keep, n)];
      if (footerRow != null) footerRow = _sel(footerRow, keep, n);
      if (pdfFlex != null) pdfFlex = _sel(pdfFlex, keep, n);
      // Fewer columns -> bigger, readable text (and a smaller page).
      final cols = headers.length;
      if (cols <= 10) {
        if (pdfFontSize < 8.5) pdfFontSize = cols <= 6 ? 10 : 8.5;
        if (pdfPageFormat != null &&
            pdfPageFormat.width > PdfPageFormat.a4.landscape.width) {
          pdfPageFormat = PdfPageFormat.a4.landscape;
        }
      } else if (cols <= 14 && pdfFontSize < 7) {
        pdfFontSize = 7;
      }
    }
    if (rows.isEmpty) {
      FlushBar.show(context, 'No $label to export', isSuccess: false);
      return;
    }
    final hadSerial = headers.any(isSerialHeader);
    final serial = withSerial<String>(headers, [
      ...rows,
      if (footerRow != null && footerRow.isNotEmpty) footerRow,
    ]);
    headers = serial.headers;
    if (footerRow != null && footerRow.isNotEmpty) {
      footerRow = hadSerial ? serial.rows.last : ['', ...footerRow];
      rows = serial.rows.sublist(0, serial.rows.length - 1);
    } else {
      rows = serial.rows;
    }
    if (!hadSerial && pdfFlex != null) pdfFlex = [0.5, ...pdfFlex];
    try {
      final doc = pw.Document();
      final generated = DateFormat('dd MMM yyyy, hh:mm a').format(ServerClock.now());
      final headerBg = PdfColor.fromHex('#0052D4');
      final footerBg = PdfColor.fromHex('#F1F5F9');
      final borderCol = PdfColor.fromHex('#CBD5E1');
      final altRowBg = PdfColor.fromHex('#F8FAFC');

      final allRows = <List<String>>[
        ...rows,
        if (footerRow != null && footerRow.isNotEmpty) footerRow,
      ];

      doc.addPage(
        pw.MultiPage(
          pageFormat: pdfPageFormat ?? PdfPageFormat.a4.landscape,
          margin: const pw.EdgeInsets.all(24),
          build: (ctx) => [
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: pw.BoxDecoration(
                color: headerBg,
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text(
                    pdfSafe(title),
                    style: pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 14,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.SizedBox(height: 3),
                  pw.Text(
                    pdfSafe(
                      'Generated: $generated   |   Total Records: ${rows.length}'
                      '${summaryRightText != null && summaryRightText.isNotEmpty ? '   |   $summaryRightText' : ''}',
                    ),
                    style: const pw.TextStyle(
                      color: PdfColors.white,
                      fontSize: 8.5,
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Text(
              pdfSafe('Applied Filters: ${filterText(filterSummary)}'),
              style: pw.TextStyle(
                fontSize: 8.5,
                color: PdfColor.fromHex('#334155'),
              ),
            ),
            pw.SizedBox(height: 8),
            pw.Table(
              border: pw.TableBorder.all(color: borderCol, width: 0.5),
              columnWidths: pdfFlex == null
                  ? null
                  : {
                      for (var i = 0; i < headers.length; i++)
                        i: pw.FlexColumnWidth(
                          i < pdfFlex.length ? pdfFlex[i] : 1,
                        ),
                    },
              children: [
                pw.TableRow(
                  decoration: pw.BoxDecoration(color: headerBg),
                  children: headers
                      .map(
                        (h) => pw.Padding(
                          padding: const pw.EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 5,
                          ),
                          child: pw.Text(
                            pdfSafe(h),
                            style: pw.TextStyle(
                              color: PdfColors.white,
                              fontSize: pdfFontSize,
                              fontWeight: pw.FontWeight.bold,
                            ),
                          ),
                        ),
                      )
                      .toList(),
                ),
                for (var rIdx = 0; rIdx < allRows.length; rIdx++)
                  (() {
                    final isFooter =
                        footerRow != null && rIdx == allRows.length - 1;
                    final row = allRows[rIdx];
                    return pw.TableRow(
                      decoration: pw.BoxDecoration(
                        color: isFooter
                            ? footerBg
                            : (rIdx.isOdd ? altRowBg : PdfColors.white),
                      ),
                      children: [
                        for (var cIdx = 0; cIdx < headers.length; cIdx++)
                          pw.Padding(
                            padding: const pw.EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 4,
                            ),
                            child: pw.Text(
                              pdfSafe(cIdx < row.length ? row[cIdx] : ''),
                              style: pw.TextStyle(
                                fontSize: isFooter ? pdfFontSize + 0.5 : pdfFontSize,
                                fontWeight: isFooter
                                    ? pw.FontWeight.bold
                                    : pw.FontWeight.normal,
                                color: isFooter
                                    ? headerBg
                                    : PdfColor.fromHex('#0F172A'),
                              ),
                            ),
                          ),
                      ],
                    );
                  })(),
              ],
            ),
          ],
        ),
      );

      final bytes = Uint8List.fromList(await doc.save());
      final path = await saveFileToDownloads(
        bytes,
        fileName: '${filePrefix}_Report_${_stamp()}.pdf',
      );
      if (!context.mounted) return;
      FlushBar.show(
        context,
        '$label PDF exported successfully (${rows.length} record${rows.length == 1 ? '' : 's'})',
      );
      if (!kIsWeb) openfile(path, context);
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (context.mounted) {
        FlushBar.show(context, 'PDF export failed: $e', isSuccess: false);
      }
    }
  }

  // ---------------------------------------------------------------------
  // CSV + "choose a format" entry points
  // ---------------------------------------------------------------------

  // Dates, leading-zero codes and very long digit strings are written as
  // ="text" so Excel keeps them as text. Otherwise Excel turns them into
  // real dates / numbers and shows "#####" when the column is narrow.
  static final RegExp _keepAsText = RegExp(
    r'^(\d{1,4}[-/.]\d{1,2}[-/.]\d{1,4}(\s.*)?|\d{1,2}\s[A-Za-z]{3,9}\s\d{4}(,?\s.*)?|0\d+|\d{10,})$',
  );

  static String _csvCell(Object? v) {
    var t = (v ?? '').toString();
    if (v is String && _keepAsText.hasMatch(t.trim())) {
      t = '="${t.trim()}"';
    }
    if (t.contains(',') ||
        t.contains('"') ||
        t.contains('\n') ||
        t.contains('\r')) {
      return '"${t.replaceAll('"', '""')}"';
    }
    return t;
  }

  /// Builds UTF-8 CSV bytes (with BOM so Excel opens non-English text right).
  static Uint8List buildCsv({
    required List<String> headers,
    required List<List<Object?>> rows,
    ColumnPrefs? columns,
    String title = '',
    String filterSummary = '',
  }) {
    final keep = columns?.exportKeep(headers);
    if (keep != null) {
      final n = headers.length;
      headers = _sel(headers, keep, n);
      rows = [for (final r in rows) _sel(r, keep, n)];
    }
    final b = StringBuffer('﻿');
    final serial = withSerial<Object?>(headers, rows);
    headers = serial.headers;
    rows = serial.rows;
    if (title.isNotEmpty) b.write('${_csvCell(title)}\r\n');
    b.write('Applied Filters,${_csvCell(filterText(filterSummary))}\r\n');
    b.write(
      'Generated,${_csvCell(DateFormat('dd MMM yyyy, hh:mm a').format(ServerClock.now()))}\r\n\r\n',
    );
    b.write(headers.map(_csvCell).join(','));
    for (final r in rows) {
      b.write('\r\n');
      b.write(
        [
          for (var c = 0; c < headers.length; c++)
            _csvCell(c < r.length ? r[c] : ''),
        ].join(','),
      );
    }
    return Uint8List.fromList(utf8.encode(b.toString()));
  }

  /// Saves [bytes] to Downloads, shows a toast and opens the file.
  static Future<void> saveBytes(
    BuildContext context, {
    required Uint8List bytes,
    required String fileName,
    required String message,
  }) async {
    final path = await saveFileToDownloads(bytes, fileName: fileName);
    if (!context.mounted) return;
    FlushBar.show(context, message);
    if (!kIsWeb) openfile(path, context);
  }

  /// Builds a CSV and saves it as `<filePrefix>_Export_<yyyy-MM-dd>.csv`.
  static Future<void> runCsv(
    BuildContext context, {
    required String label,
    required String filePrefix,
    required List<String> headers,
    required List<List<Object?>> rows,
    ColumnPrefs? columns,
    String title = '',
    String filterSummary = '',
  }) async {
    final keep = columns?.exportKeep(headers);
    if (keep != null) {
      final n = headers.length;
      headers = _sel(headers, keep, n);
      rows = [for (final r in rows) _sel(r, keep, n)];
    }
    if (rows.isEmpty) {
      FlushBar.show(context, 'No $label to export', isSuccess: false);
      return;
    }
    try {
      await saveBytes(
        context,
        bytes: buildCsv(
          headers: headers,
          rows: rows,
          title: title,
          filterSummary: filterSummary,
        ),
        fileName: '${filePrefix}_Export_${_stamp()}.csv',
        message:
            '$label CSV exported successfully (${rows.length} record${rows.length == 1 ? '' : 's'})',
      );
    } catch (e, st) {
      await ErrorService.recordError(e, st);
      if (context.mounted) {
        FlushBar.show(context, 'CSV export failed: $e', isSuccess: false);
      }
    }
  }

  /// One call for every format. CSV / Excel use [headers] + [rows]; PDF uses
  /// [pdfHeaders] + [pdfRows] when given (handy to drop wide columns),
  /// otherwise the same table.
  static Future<void> runAs(
    BuildContext context,
    ExportFormat format, {
    required String label,
    required String filePrefix,
    String pdfTitle = '',
    String filterSummary = '',
    required List<String> headers,
    required List<List<Object?>> rows,
    List<double>? widths,
    List<String>? pdfHeaders,
    List<List<String>>? pdfRows,
    List<String>? footerRow,
    String? summaryRightText,
    List<double>? pdfFlex,
    PdfPageFormat? pdfPageFormat,
    double pdfFontSize = 7.5,
    ColumnPrefs? columns,
  }) {
    final useFull =
        (columns?.isCustomized ?? false) &&
        (pdfHeaders != null || pdfRows != null);
    final title = pdfTitle.isEmpty ? '${label.toUpperCase()} REPORT' : pdfTitle;
    switch (format) {
      case ExportFormat.csv:
        return runCsv(
          context,
          label: label,
          filePrefix: filePrefix,
          headers: headers,
          rows: rows,
          columns: columns,
          title: title,
          filterSummary: filterSummary,
        );
      case ExportFormat.excel:
        return run(
          context,
          label: label,
          filePrefix: filePrefix,
          headers: headers,
          rows: rows,
          widths: widths,
          columns: columns,
          title: title,
          filterSummary: filterSummary,
        );
      case ExportFormat.pdf:
        return runPdf(
          context,
          title: title,
          label: label,
          filePrefix: filePrefix,
          filterSummary: filterSummary,
          // When the user customized the columns, every table column must be
          // available, so the narrower PDF-only layout is not used.
          headers: (useFull ? null : pdfHeaders) ?? headers,
          rows:
              (useFull ? null : pdfRows) ??
              [
                for (final r in rows)
                  [
                    for (var c = 0; c < headers.length; c++)
                      c < r.length ? (r[c] ?? '').toString() : '',
                  ],
              ],
          footerRow: (useFull && footerRow?.length != headers.length)
              ? null
              : footerRow,
          summaryRightText: summaryRightText,
          pdfFlex: useFull ? widths : pdfFlex,
          pdfPageFormat: pdfPageFormat,
          pdfFontSize: pdfFontSize,
          columns: columns,
        );
    }
  }
}