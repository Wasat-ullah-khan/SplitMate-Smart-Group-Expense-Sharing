import 'package:cloud_firestore/cloud_firestore.dart';

/// Represents a supported currency option for SplitMate groups.
class CurrencyOption {
  const CurrencyOption({
    required this.code,
    required this.name,
  });

  final String code;
  final String name;

  String get displayLabel => '$code — $name';
}

/// Supported currencies across the SplitMate group management module.
const List<CurrencyOption> kSupportedCurrencies = [
  CurrencyOption(code: 'PKR', name: 'Pakistani Rupee'),
  CurrencyOption(code: 'USD', name: 'US Dollar'),
  CurrencyOption(code: 'GBP', name: 'British Pound'),
  CurrencyOption(code: 'EUR', name: 'Euro'),
  CurrencyOption(code: 'AED', name: 'UAE Dirham'),
  CurrencyOption(code: 'SAR', name: 'Saudi Riyal'),
];

/// Returns the readable display label for [code], falling back to the uppercased code.
String currencyDisplayLabel(String code) {
  final normalized = code.trim().toUpperCase();
  for (final option in kSupportedCurrencies) {
    if (option.code == normalized) {
      return option.displayLabel;
    }
  }
  return normalized;
}

/// Represents a SplitMate group stored in Firestore at `groups/{groupId}`.
class Group {
  const Group({
    required this.id,
    required this.name,
    this.description = '',
    required this.currencyCode,
    required this.createdBy,
    required this.memberIds,
    this.accountingRevision = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String description;
  final String currencyCode;
  final String createdBy;
  final List<String> memberIds;

  /// Monotonically incremented on every expense mutation or approved settlement
  /// so settlement approval transactions can detect stale balance snapshots.
  final int accountingRevision;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  /// Creates a [Group] from a Firestore document snapshot.
  ///
  /// Always uses [snapshot.id] as the group's [id].
  factory Group.fromDocument(
    DocumentSnapshot<Map<String, dynamic>> snapshot,
  ) {
    final data = snapshot.data() ?? const <String, dynamic>{};
    return Group.fromMap(data, id: snapshot.id);
  }

  /// Creates a [Group] from a plain map and Firestore document [id].
  factory Group.fromMap(
    Map<String, dynamic> data, {
    required String id,
  }) {
    final rawMembers = data['memberIds'];
    final memberIds = rawMembers is Iterable
        ? rawMembers
            .whereType<String>()
            .map((uid) => uid.trim())
            .where((uid) => uid.isNotEmpty)
            .toList(growable: false)
        : const <String>[];

    final rawCurrency = (data['currencyCode'] as String? ?? 'PKR').trim();

    return Group(
      id: id,
      name: (data['name'] as String? ?? '').trim(),
      description: (data['description'] as String? ?? '').trim(),
      currencyCode: rawCurrency.isEmpty ? 'PKR' : rawCurrency.toUpperCase(),
      createdBy: (data['createdBy'] as String? ?? '').trim(),
      memberIds: memberIds,
      accountingRevision: (data['accountingRevision'] as num?)?.toInt() ?? 0,
      createdAt: _parseDateTime(data['createdAt']),
      updatedAt: _parseDateTime(data['updatedAt']),
    );
  }

  /// Converts this group into a Firestore map suitable for initial creation.
  ///
  /// Uses Firestore server timestamps for `createdAt` and `updatedAt`.
  Map<String, dynamic> toCreateMap() {
    return <String, dynamic>{
      'id': id,
      'name': name.trim(),
      'description': description.trim(),
      'currencyCode': currencyCode.trim().toUpperCase(),
      'createdBy': createdBy.trim(),
      'memberIds': List<String>.unmodifiable(memberIds),
      'accountingRevision': accountingRevision,
      'createdAt': FieldValue.serverTimestamp(),
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }

  /// Returns a copy of this group with the provided fields updated.
  Group copyWith({
    String? id,
    String? name,
    String? description,
    String? currencyCode,
    String? createdBy,
    List<String>? memberIds,
    int? accountingRevision,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return Group(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      currencyCode: currencyCode ?? this.currencyCode,
      createdBy: createdBy ?? this.createdBy,
      memberIds: memberIds ?? this.memberIds,
      accountingRevision: accountingRevision ?? this.accountingRevision,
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
