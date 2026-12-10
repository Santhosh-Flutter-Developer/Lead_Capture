/// One "edit / delete access" request raised by staff for a deal
/// (deal_requests.php).
class DealRequestModel {
  static const String pending = 'pending';
  static const String approved = 'approved';
  static const String rejected = 'rejected';

  final int id;
  final String dealUid;
  final int dealNumber;
  final String dealName;
  final String clientCompany;
  final String remarks;

  /// pending | approved | rejected
  final String status;
  final String createdByName;
  final DateTime? createdAt;

  /// Name of the Super Admin who approved / rejected the request.
  final String? decidedByName;
  final DateTime? decidedAt;

  const DealRequestModel({
    required this.id,
    required this.dealUid,
    required this.dealNumber,
    required this.dealName,
    required this.clientCompany,
    required this.remarks,
    required this.status,
    required this.createdByName,
    this.createdAt,
    this.decidedByName,
    this.decidedAt,
  });

  bool get isPending => status == pending;
  bool get isApproved => status == approved;
  bool get isRejected => status == rejected;
}