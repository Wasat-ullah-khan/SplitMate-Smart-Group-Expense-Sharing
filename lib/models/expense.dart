import 'package:cloud_firestore/cloud_firestore.dart';

/// Supported expense categories for SplitMate groups.
const List<String> kExpenseCategories = [
  'Food',
  'Transport',
  'Shopping',
  'Bills',
  'Rent',
  'Entertainment',
  'Travel',
  'Groceries',
  'Other',
];

/// Supported ways of splitting an expense among participants.
enum ExpenseSplitType {
  equal,
  custom;

  /// Human-readable label for UI display.
  String get label => switch (this) {
        ExpenseSplitType.equal => 'Equal',
        ExpenseSplitType.custom => 'Custom',
      };

  /// Parses a stored Firestore string value into an [ExpenseSplitType].
  static ExpenseSplitType fromString(String? value) {
    return switch (value?.trim().toLowerCase()) {
      'custom' => ExpenseSplitType.custom,
      _ => ExpenseSplitType.equal,
    };
  }
}

/// Converts a currency amount to integer minor units (cents/paisa).
int amountToMinorUnits(double amount) => (amount * 100).round();

/// Converts integer minor units back to a 2-decimal double.
double minorUnitsToAmount(int minorUnits) => minorUnits / 100.0;

/// Rounds an amount to 2 decimal places.
double roundAmount(double amount) =>
    minorUnitsToAmount(amountToMinorUnits(amount));

/// Divides [totalAmount] equally among [participantIds], distributing any
/// remainder cents to the first participants so the shares always sum exactly
/// to [totalAmount].
Map<String, double> calculateEqualSplits({
  required double totalAmount,
  required List<String> participantIds,
}) {
  if (participantIds.isEmpty) {
    return const <String, double>{};
  }

  final totalCents = amountToMinorUnits(totalAmount);
  final count = participantIds.length;
  final baseShare = totalCents ~/ count;
  final remainder = totalCents % count;

  final result = <String, double>{};
  for (var i = 0; i < count; i++) {
    final cents = baseShare + (i < remainder ? 1 : 0);
    result[participantIds[i]] = minorUnitsToAmount(cents);
  }
  return result;
}

/// Returns the difference `totalAmount - sum(customSplits)` in currency units.
///
/// Positive means remaining amount to assign; negative means over-assigned.
double customSplitRemaining({
  required double totalAmount,
  required List<String> participantIds,
  required Map<String, double> customSplits,
}) {
  final totalCents = amountToMinorUnits(totalAmount);
  var assignedCents = 0;
  for (final uid in participantIds) {
    final share = customSplits[uid] ?? 0;
    if (share.isFinite) {
      assignedCents += amountToMinorUnits(share);
    }
  }
  return minorUnitsToAmount(totalCents - assignedCents);
}

/// Formats an amount with currency code (e.g. `PKR 1,250.00` -> `PKR 1250.00`).
String formatAmount(double amount, String currencyCode) {
  return '${currencyCode.trim().toUpperCase()} ${amount.toStringAsFixed(2)}';
}

/// Represents a group expense stored at `groups/{groupId}/expenses/{expenseId}`.
class Expense {
  const Expense({
    required this.id,
    required this.groupId,
    required this.title,
    this.description = '',
    required this.amount,
    required this.currencyCode,
    required this.category,
    required this.paidBy,
    required this.participantIds,
    required this.splitType,
    required this.splits,
    required this.createdBy,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String groupId;
  final String title;
  final String description;
  final double amount;
  final String currencyCode;
  final String category;
  final String paidBy;
  final List<String> participantIds;
  final ExpenseSplitType splitType;
  final Map<String, double> splits;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Creates an [Expense] from a Firestore document snapshot.
  ///
  /// Always uses [snapshot.id] as the expense's [id].
  factory Expense.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot, {
    String? groupId,
  }) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return Expense.fromMap(
      data,
      id: snapshot.id,
      groupId: groupId,
    );
  }

  /// Creates an [Expense] from a plain map and Firestore document [id].
  factory Expense.fromMap(
    Map<String, dynamic> data, {
    required String id,
    String? groupId,
  }) {
    final rawParticipants = data['participantIds'];
    final participantIds = rawParticipants is Iterable
        ? rawParticipants
            .whereType<String>()
            .map((uid) => uid.trim())
            .where((uid) => uid.isNotEmpty)
            .toList(growable: false)
        : const <String>[];

    final rawSplits = data['splits'];
    final splits = <String, double>{};
    if (rawSplits is Map) {
      for (final entry in rawSplits.entries) {
        final key = entry.key.toString().trim();
        final value = entry.value;
        if (key.isNotEmpty && value is num && value.isFinite) {
          splits[key] = roundAmount(value.toDouble());
        }
      }
    }

    final rawAmount = data['amount'];
    final amount = rawAmount is num && rawAmount.isFinite
        ? roundAmount(rawAmount.toDouble())
        : 0.0;

    final rawCurrency = (data['currencyCode'] as String? ?? 'PKR').trim();
    final rawCategory = (data['category'] as String? ?? 'Other').trim();
    final resolvedGroupId = (data['groupId'] as String?)?.trim().isNotEmpty == true
        ? (data['groupId'] as String).trim()
        : (groupId ?? '').trim();

    return Expense(
      id: id,
      groupId: resolvedGroupId,
      title: (data['title'] as String? ?? '').trim(),
      description: (data['description'] as String? ?? '').trim(),
      amount: amount,
      currencyCode: rawCurrency.isEmpty ? 'PKR' : rawCurrency.toUpperCase(),
      category: rawCategory.isEmpty ? 'Other' : rawCategory,
      paidBy: (data['paidBy'] as String? ?? '').trim(),
      participantIds: participantIds,
      splitType: ExpenseSplitType.fromString(data['splitType'] as String?),
      splits: Map<String, double>.unmodifiable(splits),
      createdBy: (data['createdBy'] as String? ?? '').trim(),
      createdAt: _parseDateTime(data['createdAt']),
      updatedAt: _parseDateTime(data['updatedAt']),
    );
  }

  /// Converts this expense into a Firestore map suitable for initial creation.
  ///
  /// Uses Firestore server timestamps for `createdAt` and `updatedAt`.
  Map<String, dynamic> toCreateMap() {
    final normalizedSplits = <String, double>{
      for (final entry in splits.entries) entry.key: roundAmount(entry.value),
    };

    return <String, dynamic>{
      'id': id,
      'groupId': groupId.trim(),
      'title': title.trim(),
      'description': description.trim(),
      'amount': roundAmount(amount),
      'currencyCode': currencyCode.trim().toUpperCase(),
      'category': category.trim(),
      'paidBy': paidBy.trim(),
      'participantIds': List<String>.unmodifiable(participantIds),
      'splitType': splitType.name,
      'splits': normalizedSplits,
      'createdBy': createdBy.trim(),
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Returns a copy of this expense with the provided fields updated.
  Expense copyWith({
    String? id,
    String? groupId,
    String? title,
    String? description,
    double? amount,
    String? currencyCode,
    String? category,
    String? paidBy,
    List<String>? participantIds,
    ExpenseSplitType? splitType,
    Map<String, double>? splits,
    String? createdBy,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Expense(
      id: id ?? this.id,
      groupId: groupId ?? this.groupId,
      title: title ?? this.title,
      description: description ?? this.description,
      amount: amount ?? this.amount,
      currencyCode: currencyCode ?? this.currencyCode,
      category: category ?? this.category,
      paidBy: paidBy ?? this.paidBy,
      participantIds: participantIds ?? this.participantIds,
      splitType: splitType ?? this.splitType,
      splits: splits ?? this.splits,
      createdBy: createdBy ?? this.createdBy,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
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
