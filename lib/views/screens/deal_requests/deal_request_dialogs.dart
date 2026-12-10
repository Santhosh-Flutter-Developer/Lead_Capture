import 'package:flutter/material.dart';
import '/models/models.dart';

/// Coloured-header dialog used by the Deal Request flow (same look as the
/// web CRM): header with title + subtitle + close button, a body, and a
/// footer with Cancel + primary action.
class DealRequestDialogShell extends StatelessWidget {
  final Color color;
  final IconData? icon;
  final String title;
  final String subtitle;
  final Widget body;
  final Widget action;

  const DealRequestDialogShell({
    super.key,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.body,
    required this.action,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Dialog(
      backgroundColor: scheme.surface,
      surfaceTintColor: scheme.surface,
      insetPadding: const EdgeInsets.all(20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                color: color,
                padding: const EdgeInsets.fromLTRB(20, 14, 8, 14),
                child: Row(
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            subtitle,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.92),
                              fontSize: 12.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Padding(padding: const EdgeInsets.all(20), child: body),
              Divider(height: 1, color: scheme.outlineVariant),
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      style: TextButton.styleFrom(
                        foregroundColor: scheme.onSurface,
                        backgroundColor: scheme.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text(
                        'Cancel',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 10),
                    action,
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Super Admin: confirm approving / rejecting a staff request.
/// Returns true when confirmed.
class DealRequestDecisionDialog extends StatelessWidget {
  final DealRequestModel request;
  final bool approve;
  const DealRequestDecisionDialog({
    super.key,
    required this.request,
    required this.approve,
  });

  static Future<bool> show(
    BuildContext context,
    DealRequestModel request, {
    required bool approve,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => DealRequestDecisionDialog(request: request, approve: approve),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = approve ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
    return DealRequestDialogShell(
      color: color,
      title: approve ? 'Approve Deal Request' : 'Reject Deal Request',
      subtitle: approve
          ? 'The staff will be able to edit and save this deal once.'
          : 'The deal will stay locked and the staff cannot edit it.',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text.rich(
            TextSpan(
              style: Theme.of(context).textTheme.bodyMedium,
              children: [
                TextSpan(
                  text: approve
                      ? 'Approve the edit request for '
                      : 'Reject the edit request for ',
                ),
                TextSpan(
                  text: request.dealName,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const TextSpan(text: '?'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Remarks',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  request.remarks.isEmpty ? '-' : request.remarks,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          ),
        ],
      ),
      action: ElevatedButton.icon(
        onPressed: () => Navigator.pop(context, true),
        icon: Icon(approve ? Icons.check : Icons.close, size: 18),
        label: Text(approve ? 'Approve' : 'Reject'),
        style: ElevatedButton.styleFrom(
          backgroundColor: color,
          foregroundColor: Colors.white,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        ),
      ),
    );
  }
}