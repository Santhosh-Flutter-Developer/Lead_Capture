import 'package:flutter/material.dart';
import 'package:iconsax/iconsax.dart';
import '/models/models.dart';
import '/services/services.dart';
import '/views/views.dart';
import 'deal_request_dialogs.dart';

/// Shared helpers for the deal edit rule.
///
///  * Every field (and status change / delete) follows the role permission
///    (canEdit / canDelete) - no request needed.
///  * Only the **Deal Value** needs Super Admin approval for non Super Admins.
///    One approval = one save ([DealModel.hasEditApproval]).
class DealEditAccess {
  DealEditAccess._();

  static Future<bool> isSuperAdmin() => DealRequestService.isSuperAdmin();

  /// Deal Value can be edited by the Super Admin, or by staff holding an
  /// approved, not yet used request.
  static bool canEditValue(DealModel deal, bool isSuperAdmin) =>
      isSuperAdmin || deal.hasEditApproval;

  /// Kept for older call sites. Edit / delete / status no longer need an
  /// approval, so this is always true; use [canEditValue] for Deal Value.
  static bool canModify(DealModel deal, bool isSuperAdmin) => true;

  /// Icon + tooltip for staff when they cannot edit yet.
  static String stateLabel(DealModel deal) {
    if (deal.hasPendingEditRequest) return 'Deal value request pending approval';
    if (deal.lastRequestStatus == DealRequestModel.rejected) {
      return 'Request rejected - send a new Deal Value request';
    }
    return 'Request Deal Value edit';
  }

  /// Asks for remarks and sends the request. Returns true when sent.
  static Future<bool> requestAccess(BuildContext context, DealModel deal) async {
    if (deal.hasPendingEditRequest) {
      FlushBar.show(
        context,
        'Your request is already pending Super Admin approval',
        isSuccess: false,
      );
      return false;
    }
    final remarks = await showDialog<String>(
      context: context,
      builder: (_) => _RemarksDialog(deal: deal),
    );
    if (remarks == null || remarks.trim().isEmpty) return false;
    try {
      await DealRequestService.requestAccess(
        dealUid: deal.uid ?? '',
        remarks: remarks,
      );
      if (context.mounted) {
        FlushBar.show(
          context,
          'Request sent. Waiting for Super Admin approval',
        );
      }
      return true;
    } catch (e) {
      if (context.mounted) {
        FlushBar.show(context, e.toString(), isSuccess: false);
      }
      return false;
    }
  }
}

class _RemarksDialog extends StatefulWidget {
  final DealModel deal;
  const _RemarksDialog({required this.deal});

  @override
  State<_RemarksDialog> createState() => _RemarksDialogState();
}

class _RemarksDialogState extends State<_RemarksDialog> {
  final _ctrl = TextEditingController();
  bool _showError = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _send() {
    if (_ctrl.text.trim().isEmpty) {
      setState(() => _showError = true);
      return;
    }
    Navigator.pop(context, _ctrl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const blue = Color(0xFF4364F7);
    return DealRequestDialogShell(
      color: blue,
      icon: Iconsax.send_1,
      title: 'Request Deal Value Edit',
      subtitle: 'Super Admin approval required',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Remarks *',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _ctrl,
            maxLines: 4,
            maxLength: 1000,
            autofocus: true,
            onChanged: (_) {
              if (_showError) setState(() => _showError = false);
            },
            decoration: InputDecoration(
              counterText: '',
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: _showError ? scheme.error : scheme.outlineVariant,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide(
                  color: _showError ? scheme.error : scheme.outlineVariant,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: const BorderSide(color: blue, width: 1.4),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Tell the Super Admin why the Deal Value must change. They will see this when approving.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: _showError ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      action: ElevatedButton.icon(
        onPressed: _send,
        icon: const Icon(Iconsax.send_1, size: 16),
        label: const Text('Send Request'),
        style: ElevatedButton.styleFrom(
          backgroundColor: blue,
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