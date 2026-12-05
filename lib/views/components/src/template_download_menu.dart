import 'package:flutter/material.dart';
import '/utils/utils.dart';

/// One downloadable sample file (blank template or sample data,
/// in either CSV or Excel format).
class TemplateAsset {
  final String assetPath;
  final String fileName;
  final String label;
  final bool isCsv;

  const TemplateAsset({
    required this.assetPath,
    required this.fileName,
    required this.label,
    required this.isCsv,
  });

  IconData get icon =>
      isCsv ? Icons.description_outlined : Icons.table_chart_outlined;

  Color get color =>
      isCsv ? const Color(0xFF1E88E5) : const Color(0xFF1D8F4E);

  Future<void> download(BuildContext context) =>
      Download.downloadFromAsset(context, assetPath, fileName);
}

/// The four downloads of a module:
/// [templates] = blank template (CSV, Excel)
/// [samples]   = template filled with sample rows (CSV, Excel)
class TemplateSet {
  final List<TemplateAsset> templates;
  final List<TemplateAsset> samples;

  const TemplateSet({required this.templates, required this.samples});

  /// Builds the set from the asset naming convention:
  ///   assets/templates/<prefix>_upload_template.(csv|xlsx)
  ///   assets/templates/<prefix>_upload_template_with_data.(csv|xlsx)
  factory TemplateSet.forModule({
    required String assetPrefix,
    required String templateLabel, // e.g. "Lead Template"
    required String sampleLabel, // e.g. "Sample Lead Data"
    required String templateFile, // e.g. "Lead_Template" (no extension)
    required String sampleFile, // e.g. "Lead_Sample_Data" (no extension)
  }) {
    TemplateAsset a(String suffix, String label, String file, bool csv) =>
        TemplateAsset(
          assetPath:
              'assets/templates/${assetPrefix}_upload_template$suffix.${csv ? 'csv' : 'xlsx'}',
          fileName: '$file.${csv ? 'csv' : 'xlsx'}',
          label: '$label (${csv ? 'CSV' : 'Excel'})',
          isCsv: csv,
        );
    return TemplateSet(
      templates: [
        a('', templateLabel, templateFile, true),
        a('', templateLabel, templateFile, false),
      ],
      samples: [
        a('_with_data', sampleLabel, sampleFile, true),
        a('_with_data', sampleLabel, sampleFile, false),
      ],
    );
  }
}

/// Ready-made sets for every bulk-upload module.
class TemplateSets {
  TemplateSets._();

  static final TemplateSet masterClient = TemplateSet.forModule(
    assetPrefix: 'master_client',
    templateLabel: 'Master Client Template',
    sampleLabel: 'Sample Master Client Data',
    templateFile: 'Master Client Template',
    sampleFile: 'Master Client Sample Data',
  );

  static final TemplateSet lead = TemplateSet.forModule(
    assetPrefix: 'lead',
    templateLabel: 'Lead Template',
    sampleLabel: 'Sample Lead Data',
    templateFile: 'Lead_Template',
    sampleFile: 'Lead_Sample_Data',
  );

  static final TemplateSet employee = TemplateSet.forModule(
    assetPrefix: 'employee',
    templateLabel: 'Employee Template',
    sampleLabel: 'Sample Employee Data',
    templateFile: 'Employee_Template',
    sampleFile: 'Employee_Sample_Data',
  );

  static final TemplateSet deal = TemplateSet.forModule(
    assetPrefix: 'deal',
    templateLabel: 'Deal Template',
    sampleLabel: 'Sample Deal Data',
    templateFile: 'Deal_Template',
    sampleFile: 'Deal_Sample_Data',
  );

  static final TemplateSet renewal = TemplateSet.forModule(
    assetPrefix: 'renewal',
    templateLabel: 'Renewal Template',
    sampleLabel: 'Sample Renewal Data',
    templateFile: 'Renewal_Template',
    sampleFile: 'Renewal_Sample_Data',
  );
}

/// Items for a [PopupMenuButton<TemplateAsset>]:
///   Template (CSV) / Template (Excel) / ───── / Sample (CSV) / Sample (Excel)
///
/// Usage:
///   PopupMenuButton<TemplateAsset>(
///     onSelected: (a) => a.download(context),
///     itemBuilder: (_) => templateMenuEntries(TemplateSets.lead),
///     child: ...,
///   )
List<PopupMenuEntry<TemplateAsset>> templateMenuEntries(TemplateSet set) {
  PopupMenuItem<TemplateAsset> item(TemplateAsset a) =>
      PopupMenuItem<TemplateAsset>(
        value: a,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(a.icon, size: 20, color: a.color),
            const SizedBox(width: 12),
            Text(a.label, style: const TextStyle(fontSize: 14)),
          ],
        ),
      );

  return [
    for (final a in set.templates) item(a),
    const PopupMenuDivider(),
    for (final a in set.samples) item(a),
  ];
}

/// Floating card used by the "Import ..." screens (opened from the ⋮ button).
/// Closes itself, then downloads using [parentContext].
class TemplateMenuCard extends StatelessWidget {
  final BuildContext parentContext;
  final TemplateSet set;

  const TemplateMenuCard({
    super.key,
    required this.parentContext,
    required this.set,
  });

  Widget _row(BuildContext context, TemplateAsset a) {
    return InkWell(
      onTap: () async {
        if (Navigator.canPop(context)) Navigator.pop(context);
        await a.download(parentContext);
      },
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(a.icon, size: 20, color: a.color),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                a.label,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: Colors.transparent,
      child: Container(
        width: 290,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color: scheme.shadow.withValues(alpha: 0.3),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final a in set.templates) _row(context, a),
            Divider(height: 8, color: scheme.outlineVariant),
            for (final a in set.samples) _row(context, a),
          ],
        ),
      ),
    );
  }
}