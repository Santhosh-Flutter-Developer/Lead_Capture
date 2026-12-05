import 'package:flutter/material.dart';

/// File formats every "Export" button can produce.
enum ExportFormat { csv, excel, pdf }

extension ExportFormatX on ExportFormat {
  String get label => switch (this) {
    ExportFormat.csv => 'CSV',
    ExportFormat.excel => 'Excel',
    ExportFormat.pdf => 'PDF',
  };

  String get fileExt => switch (this) {
    ExportFormat.csv => 'csv',
    ExportFormat.excel => 'xlsx',
    ExportFormat.pdf => 'pdf',
  };

  String get hint => switch (this) {
    ExportFormat.csv => 'Comma separated values (.csv)',
    ExportFormat.excel => 'Microsoft Excel workbook (.xlsx)',
    ExportFormat.pdf => 'Printable report (.pdf)',
  };

  IconData get icon => switch (this) {
    ExportFormat.csv => Icons.table_view_outlined,
    ExportFormat.excel => Icons.grid_on_rounded,
    ExportFormat.pdf => Icons.picture_as_pdf_outlined,
  };

  Color get color => switch (this) {
    ExportFormat.csv => const Color(0xFF0D6EFD),
    ExportFormat.excel => const Color(0xFF198754),
    ExportFormat.pdf => const Color(0xFFDC3545),
  };
}

/// Small dialog that asks "CSV, Excel or PDF?" and returns the choice
/// (`null` when the user dismisses it).
class ExportFormatPicker {
  ExportFormatPicker._();

  static Future<ExportFormat?> show(
    BuildContext context, {
    String title = 'Export as',
    List<ExportFormat> formats = ExportFormat.values,
  }) {
    return showDialog<ExportFormat>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        children: [
          for (final f in formats)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, f),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 18,
                      backgroundColor: f.color.withValues(alpha: 0.12),
                      child: Icon(f.icon, color: f.color, size: 20),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            f.label,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            f.hint,
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}