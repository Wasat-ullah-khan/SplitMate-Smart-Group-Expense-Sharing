import 'package:cloud_firestore/cloud_firestore.dart';

import 'expense.dart';

/// Lifecycle status of a settlement request.
enum SettlementRequestStatus {
  pending,
  approved,
  rejected;

  String get label => switch (this) {
        SettlementRequestStatus.pending => 'Pending',
        SettlementRequestStatus.approved => 'Approved',
        SettlementRequestStatus.rejected => 'Rejected',
      };

  static SettlementRequestStatus fromString(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'approved' => SettlementRequestStatus.approved,
      'rejected' => SettlementRequestStatus.rejected,
      _ => SettlementRequestStatus.pending,
    };
  }
}

/// Auditable settlement request stored at
/// `groups/{groupId}/settlementRequests/{requestId}`.
class SettlementRequest {
  const SettlementRequest({
    required this.id,
    required this.groupId,
    required this.paidBy,
    required this.receivedBy,
    required this.amount,
    required this.currencyCode,
    this.note = '',
    this.status = SettlementRequestStatus.pending,
    required this.requestedBy,
    this.requestedAt,
    this.reviewedBy,
    this.reviewedAt,
    this.rejectionReason,
    this.approvedSettlementId,
  });

  final String id;
  final String groupId;
  final String paidBy;
  final String receivedBy;
  final double amount;
  final String currencyCode;
  final String note;
  final SettlementRequestStatus status;
  final String requestedBy;
  final DateTime? requestedAt;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final String? rejectionReason;
  final String? approvedSettlementId;

  factory SettlementRequest.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? groupId,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return SettlementRequest.fromMap(
      data,
      id: snapshot.id,
      groupId: groupId,
    );
  }

  factory SettlementRequest.fromMap(
    Map<String, dynamic> data, {
    required String id,
    String? groupId,
  }) {
    final rawAmount = data['amount'];
    final amount = rawAmount is num && rawAmount.isFinite
        ? roundAmount(rawAmount.toDouble())
        : 0.0;

    final rawCurrency = (data['currencyCode'] as String? ?? 'PKR').trim();
    final resolvedGroupId =
        (data['groupId'] as String?)?.trim().isNotEmpty == true
            ? (data['groupId'] as String).trim()
            : (groupId ?? '').trim();

    final rawReviewedBy = (data['reviewedBy'] as String?)?.trim();
    final rawReason = (data['rejectionReason'] as String?)?.trim();
    final rawSettlementId = (data['approvedSettlementId'] as String?)?.trim();

    return SettlementRequest(
      id: id,
      groupId: resolvedGroupId,
      paidBy: (data['paidBy'] as String? ?? '').trim(),
      receivedBy: (data['receivedBy'] as String? ?? '').trim(),
      amount: amount,
      currencyCode: rawCurrency.isEmpty ? 'PKR' : rawCurrency.toUpperCase(),
      note: (data['note'] as String? ?? '').trim(),
      status: SettlementRequestStatus.fromString(data['status'] as String?),
      requestedBy: (data['requestedBy'] as String? ?? '').trim(),
      requestedAt: _parseDateTime(data['requestedAt']),
      reviewedBy:
          rawReviewedBy != null && rawReviewedBy.isNotEmpty ? rawReviewedBy : null,
      reviewedAt: _parseDateTime(data['reviewedAt']),
      rejectionReason:
          rawReason != null && rawReason.isNotEmpty ? rawReason : null,
      approvedSettlementId: rawSettlementId != null && rawSettlementId.isNotEmpty
          ? rawSettlementId
          : null,
    );
  }

  /// Converts this request into a Firestore map for initial creation with
  /// server timestamp `requestedAt` and `status: 'pending'`.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'id': id,
      'groupId': groupId.trim(),
      'paidBy': paidBy.trim(),
      'receivedBy': receivedBy.trim(),
      'amount': roundAmount(amount),
      'currencyCode': currencyCode.trim().toUpperCase(),
      'note': note.trim(),
      'status': SettlementRequestStatus.pending.name,
      'requestedBy': requestedBy.trim(),
      'requestedAt': FieldValue.serverTimestamp(),
      'reviewedBy': null,
      'reviewedAt': null,
      'rejectionReason': null,
      'approvedSettlementId': null,
    };
  }

  SettlementRequest copyWith({
    String? id,
    String? groupId,
    String? paidBy,
    String? receivedBy,
    double? amount,
    String? currencyCode,
    String? note,
    SettlementRequestStatus? status,
    String? requestedBy,
    DateTime? requestedAt,
    String? reviewedBy,
    DateTime? reviewedAt,
    String? rejectionReason,
    String? approvedSettlementId,
  }) {
    return SettlementRequest(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      paidBy: paidBy ?? this.paidBy,
      receivedBy: receivedBy ?? this.receivedBy,
      amount: amount ?? this.amount,
      currencyCode: currencyCode ?? this.currencyCode,
      note: note ?? this.note,
      status: status ?? this.status,
      requestedBy: requestedBy ?? this.requestedBy,
      requestedAt: requestedAt ?? this.requestedAt,
      reviewedBy: reviewedBy ?? this.reviewedBy,
      reviewedAt: reviewedAt ?? this.reviewedAt,
      rejectionReason: rejectionReason ?? this.rejectionReason,
      approvedSettlementId: approvedSettlementId ?? this.approvedSettlementId,
    );
  }

  static DateTime? _parseDateTime(dynamic value) {
    if (value is Timestamp) {
      return value.toDate();
    }
    if (value is DateTime) {
      return value;
    }
    return null;
  }
}
