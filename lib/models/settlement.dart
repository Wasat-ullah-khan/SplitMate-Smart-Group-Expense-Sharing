import 'package:cloud_firestore/cloud_firestore.dart';

import 'expense.dart';

/// Status of a settlement record. Legacy records created before approval
/// workflow have no stored `status` field and default to [approved].
enum SettlementStatus {
  approved,
  pending,
  rejected;

  static SettlementStatus fromString(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'pending' => SettlementStatus.pending,
      'rejected' => SettlementStatus.rejected,
      _ => SettlementStatus.approved,
    };
  }
}

/// Origin of an approved settlement record.
enum SettlementSource {
  adminDirect,
  memberRequest;

  /// Human-readable badge label for settlement history display.
  String get label => switch (this) {
        SettlementSource.adminDirect => 'Recorded by Admin',
        SettlementSource.memberRequest => 'Approved Request',
      };

  /// Parses a stored Firestore string value into a [SettlementSource].
  ///
  /// Legacy records without a stored `source` field fall back to
  /// [memberRequest] when linked to a [requestId], otherwise [adminDirect].
  static SettlementSource fromString(String? value, {String? requestId}) {
    final normalized = value?.trim().toLowerCase();
    if (normalized == 'memberrequest' || normalized == 'member_request') {
      return SettlementSource.memberRequest;
    }
    if (normalized == 'admindirect' || normalized == 'admin_direct') {
      return SettlementSource.adminDirect;
    }
    return requestId != null && requestId.trim().isNotEmpty
        ? SettlementSource.memberRequest
        : SettlementSource.adminDirect;
  }
}

/// Represents a recorded settlement payment stored at
/// `groups/{groupId}/settlements/{settlementId}`.
class Settlement {
  const Settlement({
    required this.id,
    required this.groupId,
    required this.paidBy,
    required this.receivedBy,
    required this.amount,
    required this.currencyCode,
    this.note = '',
    this.status = SettlementStatus.approved,
    this.source = SettlementSource.adminDirect,
    this.requestId,
    this.requestedBy,
    required this.createdBy,
    this.createdAt,
  });

  final String id;
  final String groupId;
  final String paidBy;
  final String receivedBy;
  final double amount;
  final String currencyCode;
  final String note;
  final SettlementStatus status;
  final SettlementSource source;
  final String? requestId;
  final String? requestedBy;
  final String createdBy;
  final DateTime? createdAt;

  /// Creates a [Settlement] from a Firestore document snapshot.
  factory Settlement.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? groupId,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return Settlement.fromMap(
      data,
      id: snapshot.id,
      groupId: groupId,
    );
  }

  /// Creates a [Settlement] from a plain map and Firestore document [id].
  factory Settlement.fromMap(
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

    final rawRequestId = (data['requestId'] as String?)?.trim();
    final resolvedRequestId =
        rawRequestId != null && rawRequestId.isNotEmpty ? rawRequestId : null;
    final rawRequestedBy = (data['requestedBy'] as String?)?.trim();
    final resolvedRequestedBy =
        rawRequestedBy != null && rawRequestedBy.isNotEmpty
            ? rawRequestedBy
            : null;
    return Settlement(
      id: id,
      groupId: resolvedGroupId,
      paidBy: (data['paidBy'] as String? ?? '').trim(),
      receivedBy: (data['receivedBy'] as String? ?? '').trim(),
      amount: amount,
      currencyCode: rawCurrency.isEmpty ? 'PKR' : rawCurrency.toUpperCase(),
      note: (data['note'] as String? ?? '').trim(),
      status: SettlementStatus.fromString(data['status'] as String?),
      source: SettlementSource.fromString(
        data['source'] as String?,
        requestId: resolvedRequestId,
      ),
      requestId: resolvedRequestId,
      requestedBy: resolvedRequestedBy,
      createdBy: (data['createdBy'] as String? ?? '').trim(),
      createdAt: _parseDateTime(data['createdAt']),
    );
  }

  /// Converts this settlement into a Firestore map suitable for creation.
  ///
  /// Uses a Firestore server timestamp for `createdAt`.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'id': id,
      'groupId': groupId.trim(),
      'paidBy': paidBy.trim(),
      'receivedBy': receivedBy.trim(),
      'amount': roundAmount(amount),
      'currencyCode': currencyCode.trim().toUpperCase(),
      'note': note.trim(),
      'status': status.name,
      'source': source.name,
      if (requestId != null && requestId!.trim().isNotEmpty)
        'requestId': requestId!.trim(),
      if (requestedBy != null && requestedBy!.trim().isNotEmpty)
        'requestedBy': requestedBy!.trim(),
      'createdBy': createdBy.trim(),
      'createdAt': FieldValue.serverTimestamp(),
    };
  }

  /// Returns a copy of this settlement with the provided fields updated.
  Settlement copyWith({
    String? id,
    String? groupId,
    String? paidBy,
    String? receivedBy,
    double? amount,
    String? currencyCode,
    String? note,
    SettlementStatus? status,
    SettlementSource? source,
    String? requestId,
    String? requestedBy,
    String? createdBy,
    DateTime? createdAt,
  }) {
    return Settlement(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      paidBy: paidBy ?? this.paidBy,
      receivedBy: receivedBy ?? this.receivedBy,
      amount: amount ?? this.amount,
      currencyCode: currencyCode ?? this.currencyCode,
      note: note ?? this.note,
      status: status ?? this.status,
      source: source ?? this.source,
      requestId: requestId ?? this.requestId,
      requestedBy: requestedBy ?? this.requestedBy,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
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
