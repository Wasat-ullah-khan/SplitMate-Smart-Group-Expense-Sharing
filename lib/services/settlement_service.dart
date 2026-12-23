import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/settlement.dart';
import '../models/settlement_request.dart';
import '../utils/validators.dart';
import 'balance_service.dart';
import 'expense_service.dart';
import 'group_service.dart';

/// Exception thrown by [SettlementService] containing a user-friendly message.
class SettlementServiceException implements Exception {
  const SettlementServiceException(this.message, {this.code});

  final String message;
  final String? code;

  @override
  String toString() => message;
}

class _RevisionConflictException implements Exception {
  const _RevisionConflictException();
}

/// Service wrapping Cloud Firestore operations for admin-approved settlement
/// requests (`groups/{groupId}/settlementRequests/{requestId}`) and approved
/// settlements (`groups/{groupId}/settlements/{settlementId}`).
class SettlementService {
  SettlementService({
    FirebaseFirestore? firestore,
    FirebaseAuth? firebaseAuth,
    GroupService? groupService,
    BalanceService? balanceService,
  })  : _firestore = firestore,
        _firebaseAuth = firebaseAuth,
        _groupService = groupService ??
            GroupService(firestore: firestore, firebaseAuth: firebaseAuth),
        _balanceService = balanceService ?? const BalanceService();

  /// Subcollection storing approved settlement payments.
  static const String settlementsSubcollection = 'settlements';

  /// Subcollection storing auditable settlement requests (pending/approved/rejected).
  static const String settlementRequestsSubcollection = 'settlementRequests';

  final FirebaseFirestore? _firestore;
  final FirebaseAuth? _firebaseAuth;
  final GroupService _groupService;
  final BalanceService _balanceService;

  FirebaseFirestore get _db => _firestore ?? FirebaseFirestore.instance;
  FirebaseAuth get _auth => _firebaseAuth ?? FirebaseAuth.instance;

  DocumentReference<Map<String, dynamic>> _groupDoc(String groupId) {
    return _db.collection(GroupService.groupsCollection).doc(groupId.trim());
  }

  CollectionReference<Map<String, dynamic>> _expensesCollection(
    String groupId,
  ) {
    return _groupDoc(groupId).collection(ExpenseService.expensesSubcollection);
  }

  CollectionReference<Map<String, dynamic>> _settlementsCollection(
    String groupId,
  ) {
    return _groupDoc(groupId).collection(settlementsSubcollection);
  }

  CollectionReference<Map<String, dynamic>> _requestsCollection(
    String groupId,
  ) {
    return _groupDoc(groupId).collection(settlementRequestsSubcollection);
  }

  String _requireCurrentUid() {
    final user = _auth.currentUser;
    if (user == null || user.uid.trim().isEmpty) {
      throw const SettlementServiceException(
        'Please sign in to manage settlements.',
        code: 'unauthenticated',
      );
    }
    return user.uid.trim();
  }

  Future<Group> _requireMemberGroup(String groupId) async {
    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      throw const SettlementServiceException(
        'Invalid group ID.',
        code: 'invalid-argument',
      );
    }

    try {
      final group = await _groupService.getGroup(trimmedGroupId);
      if (group == null) {
        throw const SettlementServiceException(
          'This group could not be found.',
          code: 'not-found',
        );
      }
      final uid = _requireCurrentUid();
      if (!group.memberIds.contains(uid)) {
        throw const SettlementServiceException(
          'You do not have permission to access settlements for this group.',
          code: 'permission-denied',
        );
      }
      return group;
    } on GroupServiceException catch (e) {
      throw SettlementServiceException(e.message, code: e.code);
    }
  }

  /// Validates that [amount] is finite, positive, and has at most 2 decimals.
  static void validateAmount(double amount) {
    if (!amount.isFinite || amount <= 0) {
      throw const SettlementServiceException(
        'Settlement amount must be greater than zero.',
        code: 'invalid-argument',
      );
    }

    final scaled = amount * 100;
    if ((scaled - scaled.roundToDouble()).abs() > 1e-6) {
      throw const SettlementServiceException(
        'Settlement amount can have at most 2 decimal places.',
        code: 'invalid-argument',
      );
    }

    if (amountToMinorUnits(amount) <= 0) {
      throw const SettlementServiceException(
        'Settlement amount must be greater than zero.',
        code: 'invalid-argument',
      );
    }
  }

  /// Validates a proposed settlement against [group], current [expenses], and
  /// approved [settlements] using [BalanceService].
  ///
  /// Rejects if the group has a settlement inconsistency from edited/deleted
  /// expenses, if participants are invalid or identical, or if the amount
  /// exceeds either member's remaining outstanding balance.
  void validateSettlement({
    required Group group,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
    required List<Expense> expenses,
    required List<Settlement> settlements,
  }) {
    final payerUid = paidBy.trim();
    final receiverUid = receivedBy.trim();

    if (payerUid.isEmpty || !group.memberIds.contains(payerUid)) {
      throw const SettlementServiceException(
        'Please select a valid group member who paid.',
        code: 'invalid-argument',
      );
    }
    if (receiverUid.isEmpty || !group.memberIds.contains(receiverUid)) {
      throw const SettlementServiceException(
        'Please select a valid group member who received the payment.',
        code: 'invalid-argument',
      );
    }
    if (payerUid == receiverUid) {
      throw const SettlementServiceException(
        'Payer and receiver cannot be the same member.',
        code: 'invalid-argument',
      );
    }

    validateAmount(amount);

    final trimmedNote = (note ?? '').trim();
    final noteError = Validators.expenseDescription(trimmedNote);
    if (noteError != null) {
      throw SettlementServiceException(noteError, code: 'invalid-argument');
    }

    final summary = _balanceService.calculateGroupBalances(
      group: group,
      expenses: expenses,
      settlements: settlements,
    );

    if (summary.hasSettlementInconsistency) {
      throw const SettlementServiceException(
        'Group balances have a settlement inconsistency after an expense change. Please review balances before recording new settlements.',
        code: 'failed-precondition',
      );
    }

    final payerBalance = summary.memberBalances
        .where((b) => b.uid == payerUid)
        .firstOrNull;
    final receiverBalance = summary.memberBalances
        .where((b) => b.uid == receiverUid)
        .firstOrNull;

    final payerNetMinor = payerBalance?.netBalanceMinor ?? 0;
    final receiverNetMinor = receiverBalance?.netBalanceMinor ?? 0;

    if (payerNetMinor >= 0) {
      throw const SettlementServiceException(
        'The selected payer does not currently owe money in this group.',
        code: 'failed-precondition',
      );
    }

    if (receiverNetMinor <= 0) {
      throw const SettlementServiceException(
        'The selected receiver is not currently owed money in this group.',
        code: 'failed-precondition',
      );
    }

    final amountMinor = amountToMinorUnits(amount);
    final payerOwesMinor = -payerNetMinor;
    if (amountMinor > payerOwesMinor) {
      throw SettlementServiceException(
        'Settlement amount exceeds what the payer owes (${formatAmount(minorUnitsToAmount(payerOwesMinor), group.currencyCode)}).',
        code: 'failed-precondition',
      );
    }
    if (amountMinor > receiverNetMinor) {
      throw SettlementServiceException(
        'Settlement amount exceeds what the receiver is owed (${formatAmount(minorUnitsToAmount(receiverNetMinor), group.currencyCode)}).',
        code: 'failed-precondition',
      );
    }
  }

  /// Records a settlement directly as an approved payment. Only the group
  /// creator (`group.createdBy`) may call this.
  ///
  /// Does NOT create a pending request in `settlementRequests`. Uses the
  /// group's `accountingRevision` inside a Firestore transaction to prevent
  /// stale balance calculations and retries up to [maxRevisionRetries] if an
  /// expense or approval concurrently increments the revision.
  Future<Settlement> recordSettlementAsAdmin({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
    int maxRevisionRetries = 2,
  }) async {
    final uid = _requireCurrentUid();
    final payerUid = paidBy.trim();
    final receiverUid = receivedBy.trim();
    final trimmedNote = (note ?? '').trim();

    for (var attempt = 0; attempt <= maxRevisionRetries; attempt++) {
      final group = await _requireMemberGroup(groupId);
      if (group.createdBy.trim() != uid) {
        throw const SettlementServiceException(
          'Only the group admin can record settlements directly.',
          code: 'permission-denied',
        );
      }

      final expectedRevision = group.accountingRevision;

      try {
        final groupRef = _groupDoc(group.id);
        final settlementRef = _settlementsCollection(group.id).doc();

        final expensesSnapshot = await _expensesCollection(group.id).get();
        final settlementsSnapshot = await _settlementsCollection(group.id).get();

        final expenses = expensesSnapshot.docs
            .map((doc) => Expense.fromDocument(doc, groupId: group.id))
            .toList(growable: false);
        final approvedSettlements = settlementsSnapshot.docs
            .map((doc) => Settlement.fromDocument(doc, groupId: group.id))
            .where((s) => s.status == SettlementStatus.approved)
            .toList(growable: false);

        validateSettlement(
          group: group,
          paidBy: payerUid,
          receivedBy: receiverUid,
          amount: amount,
          note: trimmedNote,
          expenses: expenses,
          settlements: approvedSettlements,
        );

        final settlement = Settlement(
          id: settlementRef.id,
          groupId: group.id,
          paidBy: payerUid,
          receivedBy: receiverUid,
          amount: roundAmount(amount),
          currencyCode: group.currencyCode,
          note: trimmedNote,
          status: SettlementStatus.approved,
          source: SettlementSource.adminDirect,
          createdBy: uid,
        );

        await _db.runTransaction<void>((transaction) async {
          final freshGroupSnap = await transaction.get(groupRef);
          if (!freshGroupSnap.exists) {
            throw const SettlementServiceException(
              'This group could not be found.',
              code: 'not-found',
            );
          }

          final freshGroup = Group.fromDocument(freshGroupSnap);
          if (freshGroup.createdBy.trim() != uid) {
            throw const SettlementServiceException(
              'Only the group admin can record settlements directly.',
              code: 'permission-denied',
            );
          }

          if (freshGroup.accountingRevision != expectedRevision) {
            throw const _RevisionConflictException();
          }

          if (!freshGroup.memberIds.contains(payerUid) ||
              !freshGroup.memberIds.contains(receiverUid)) {
            throw const SettlementServiceException(
              'Both participants must still belong to this group.',
              code: 'failed-precondition',
            );
          }

          transaction.set(settlementRef, settlement.toCreateMap());
          transaction.update(groupRef, <String, dynamic>{
            'accountingRevision': expectedRevision + 1,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        });

        return settlement;
      } on _RevisionConflictException {
        if (attempt >= maxRevisionRetries) {
          throw const SettlementServiceException(
            'Group balances changed while recording this settlement. Please review the updated balances and try again.',
            code: 'aborted',
          );
        }
        continue;
      } on FirebaseException catch (e) {
        throw SettlementServiceException(mapSettlementError(e), code: e.code);
      } on SettlementServiceException {
        rethrow;
      } catch (_) {
        throw const SettlementServiceException(
          'Could not record the settlement. Please try again.',
        );
      }
    }

    throw const SettlementServiceException(
      'Group balances changed while recording this settlement. Please try again.',
      code: 'aborted',
    );
  }

  /// Submits a pending settlement request for admin review. Does NOT affect
  /// group balances until approved by the group creator (`group.createdBy`).
  Future<SettlementRequest> submitSettlementRequest({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
  }) async {
    final uid = _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    final payerUid = paidBy.trim();
    final receiverUid = receivedBy.trim();
    final trimmedNote = (note ?? '').trim();

    try {
      final expensesSnapshot = await _expensesCollection(group.id).get();
      final settlementsSnapshot = await _settlementsCollection(group.id).get();
      final requestsSnapshot = await _requestsCollection(group.id).get();

      final expenses = expensesSnapshot.docs
          .map((doc) => Expense.fromDocument(doc, groupId: group.id))
          .toList(growable: false);
      final approvedSettlements = settlementsSnapshot.docs
          .map((doc) => Settlement.fromDocument(doc, groupId: group.id))
          .where((s) => s.status == SettlementStatus.approved)
          .toList(growable: false);

      validateSettlement(
        group: group,
        paidBy: payerUid,
        receivedBy: receiverUid,
        amount: amount,
        note: trimmedNote,
        expenses: expenses,
        settlements: approvedSettlements,
      );

      final amountMinor = amountToMinorUnits(amount);
      final existingRequests = requestsSnapshot.docs
          .map((doc) => SettlementRequest.fromDocument(doc, groupId: group.id));
      final hasDuplicatePending = existingRequests.any(
        (req) =>
            req.status == SettlementRequestStatus.pending &&
            req.paidBy == payerUid &&
            req.receivedBy == receiverUid &&
            amountToMinorUnits(req.amount) == amountMinor,
      );
      if (hasDuplicatePending) {
        throw const SettlementServiceException(
          'A pending settlement request for this exact payment already exists.',
          code: 'already-exists',
        );
      }

      final docRef = _requestsCollection(group.id).doc();
      final request = SettlementRequest(
        id: docRef.id,
        groupId: group.id,
        paidBy: payerUid,
        receivedBy: receiverUid,
        amount: roundAmount(amount),
        currencyCode: group.currencyCode,
        note: trimmedNote,
        status: SettlementRequestStatus.pending,
        requestedBy: uid,
      );
      await docRef.set(request.toCreateMap());
      return request;
    } on FirebaseException catch (e) {
      throw SettlementServiceException(mapSettlementError(e), code: e.code);
    } on SettlementServiceException {
      rethrow;
    } catch (_) {
      throw const SettlementServiceException(
        'Could not submit the settlement request. Please try again.',
      );
    }
  }

  /// Approves a pending settlement request. Only the group creator
  /// (`group.createdBy`) may call this.
  ///
  /// Uses the group's `accountingRevision` to guard against stale balance
  /// snapshots: if an expense or another approval modified `accountingRevision`
  /// before the transaction commits, the transaction aborts, reloads fresh
  /// snapshots, recalculates balances, and retries up to [maxRevisionRetries].
  Future<Settlement> approveSettlementRequest({
    required String groupId,
    required String requestId,
    int maxRevisionRetries = 2,
  }) async {
    final uid = _requireCurrentUid();
    final trimmedRequestId = requestId.trim();
    if (trimmedRequestId.isEmpty) {
      throw const SettlementServiceException(
        'Invalid settlement request ID.',
        code: 'invalid-argument',
      );
    }

    for (var attempt = 0; attempt <= maxRevisionRetries; attempt++) {
      final group = await _requireMemberGroup(groupId);
      if (group.createdBy.trim() != uid) {
        throw const SettlementServiceException(
          'Only the group admin can approve settlement requests.',
          code: 'permission-denied',
        );
      }

      final expectedRevision = group.accountingRevision;

      try {
        final groupRef = _groupDoc(group.id);
        final requestRef = _requestsCollection(group.id).doc(trimmedRequestId);
        final settlementRef =
            _settlementsCollection(group.id).doc(trimmedRequestId);

        final expensesSnapshot = await _expensesCollection(group.id).get();
        final settlementsSnapshot = await _settlementsCollection(group.id).get();
        final requestSnapshot = await requestRef.get();

        if (!requestSnapshot.exists) {
          throw const SettlementServiceException(
            'This settlement request could not be found.',
            code: 'not-found',
          );
        }

        final request = SettlementRequest.fromDocument(
          requestSnapshot,
          groupId: group.id,
        );

        if (request.status != SettlementRequestStatus.pending) {
          throw SettlementServiceException(
            'This settlement request has already been ${request.status.label.toLowerCase()}.',
            code: 'failed-precondition',
          );
        }

        if (request.currencyCode.trim().toUpperCase() !=
            group.currencyCode.trim().toUpperCase()) {
          throw const SettlementServiceException(
            'Settlement request currency does not match the group currency.',
            code: 'failed-precondition',
          );
        }

        final expenses = expensesSnapshot.docs
            .map((doc) => Expense.fromDocument(doc, groupId: group.id))
            .toList(growable: false);
        final approvedSettlements = settlementsSnapshot.docs
            .map((doc) => Settlement.fromDocument(doc, groupId: group.id))
            .where((s) => s.status == SettlementStatus.approved)
            .toList(growable: false);

        validateSettlement(
          group: group,
          paidBy: request.paidBy,
          receivedBy: request.receivedBy,
          amount: request.amount,
          note: request.note,
          expenses: expenses,
          settlements: approvedSettlements,
        );

        final settlement = Settlement(
          id: settlementRef.id,
          groupId: group.id,
          paidBy: request.paidBy,
          receivedBy: request.receivedBy,
          amount: roundAmount(request.amount),
          currencyCode: group.currencyCode,
          note: request.note,
          status: SettlementStatus.approved,
          source: SettlementSource.memberRequest,
          requestId: request.id,
          requestedBy: request.requestedBy,
          createdBy: uid,
        );

        await _db.runTransaction<void>((transaction) async {
          final freshGroupSnap = await transaction.get(groupRef);
          if (!freshGroupSnap.exists) {
            throw const SettlementServiceException(
              'This group could not be found.',
              code: 'not-found',
            );
          }

          final freshGroup = Group.fromDocument(freshGroupSnap);
          if (freshGroup.createdBy.trim() != uid) {
            throw const SettlementServiceException(
              'Only the group admin can approve settlement requests.',
              code: 'permission-denied',
            );
          }

          if (freshGroup.accountingRevision != expectedRevision) {
            throw const _RevisionConflictException();
          }

          if (!freshGroup.memberIds.contains(request.paidBy) ||
              !freshGroup.memberIds.contains(request.receivedBy)) {
            throw const SettlementServiceException(
              'Both participants must still belong to this group.',
              code: 'failed-precondition',
            );
          }

          final freshRequestSnap = await transaction.get(requestRef);
          if (!freshRequestSnap.exists) {
            throw const SettlementServiceException(
              'This settlement request could not be found.',
              code: 'not-found',
            );
          }
          final freshRequest = SettlementRequest.fromDocument(
            freshRequestSnap,
            groupId: group.id,
          );
          if (freshRequest.status != SettlementRequestStatus.pending) {
            throw SettlementServiceException(
              'This settlement request has already been ${freshRequest.status.label.toLowerCase()}.',
              code: 'failed-precondition',
            );
          }

          final existingSettlementSnap = await transaction.get(settlementRef);
          if (existingSettlementSnap.exists) {
            throw const SettlementServiceException(
              'This settlement request has already been approved.',
              code: 'already-exists',
            );
          }

          transaction.update(requestRef, <String, dynamic>{
            'status': SettlementRequestStatus.approved.name,
            'reviewedBy': uid,
            'reviewedAt': FieldValue.serverTimestamp(),
            'approvedSettlementId': settlementRef.id,
          });
          transaction.set(settlementRef, settlement.toCreateMap());
          transaction.update(groupRef, <String, dynamic>{
            'accountingRevision': expectedRevision + 1,
            'updatedAt': FieldValue.serverTimestamp(),
          });
        });

        return settlement;
      } on _RevisionConflictException {
        if (attempt >= maxRevisionRetries) {
          throw const SettlementServiceException(
            'Group balances changed while approving this settlement. Please review the updated balances and try again.',
            code: 'aborted',
          );
        }
        continue;
      } on FirebaseException catch (e) {
        throw SettlementServiceException(mapSettlementError(e), code: e.code);
      } on SettlementServiceException {
        rethrow;
      } catch (_) {
        throw const SettlementServiceException(
          'Could not approve the settlement request. Please try again.',
        );
      }
    }

    throw const SettlementServiceException(
      'Group balances changed while approving this settlement. Please try again.',
      code: 'aborted',
    );
  }

  /// Rejects a pending settlement request without modifying balances. Only the
  /// group creator (`group.createdBy`) may call this. Rejected requests are
  /// preserved for auditability.
  Future<void> rejectSettlementRequest({
    required String groupId,
    required String requestId,
    String? reason,
  }) async {
    final uid = _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);
    if (group.createdBy.trim() != uid) {
      throw const SettlementServiceException(
        'Only the group admin can reject settlement requests.',
        code: 'permission-denied',
      );
    }

    final trimmedRequestId = requestId.trim();
    if (trimmedRequestId.isEmpty) {
      throw const SettlementServiceException(
        'Invalid settlement request ID.',
        code: 'invalid-argument',
      );
    }

    final trimmedReason = (reason ?? '').trim();
    final reasonError = Validators.expenseDescription(trimmedReason);
    if (reasonError != null) {
      throw SettlementServiceException(reasonError, code: 'invalid-argument');
    }

    try {
      final groupRef = _groupDoc(group.id);
      final requestRef = _requestsCollection(group.id).doc(trimmedRequestId);

      await _db.runTransaction<void>((transaction) async {
        final freshGroupSnap = await transaction.get(groupRef);
        if (!freshGroupSnap.exists) {
          throw const SettlementServiceException(
            'This group could not be found.',
            code: 'not-found',
          );
        }
        final freshGroup = Group.fromDocument(freshGroupSnap);
        if (freshGroup.createdBy.trim() != uid) {
          throw const SettlementServiceException(
            'Only the group admin can reject settlement requests.',
            code: 'permission-denied',
          );
        }

        final freshRequestSnap = await transaction.get(requestRef);
        if (!freshRequestSnap.exists) {
          throw const SettlementServiceException(
            'This settlement request could not be found.',
            code: 'not-found',
          );
        }
        final freshRequest = SettlementRequest.fromDocument(
          freshRequestSnap,
          groupId: group.id,
        );
        if (freshRequest.status != SettlementRequestStatus.pending) {
          throw SettlementServiceException(
            'This settlement request has already been ${freshRequest.status.label.toLowerCase()}.',
            code: 'failed-precondition',
          );
        }

        transaction.update(requestRef, <String, dynamic>{
          'status': SettlementRequestStatus.rejected.name,
          'reviewedBy': uid,
          'reviewedAt': FieldValue.serverTimestamp(),
          'rejectionReason': trimmedReason.isEmpty ? null : trimmedReason,
        });
      });
    } on FirebaseException catch (e) {
      throw SettlementServiceException(mapSettlementError(e), code: e.code);
    } on SettlementServiceException {
      rethrow;
    } catch (_) {
      throw const SettlementServiceException(
        'Could not reject the settlement request. Please try again.',
      );
    }
  }

  /// Retrieves all approved settlements for [groupId], sorted newest first.
  /// Legacy settlement documents without a `status` field are treated as approved.
  Future<List<Settlement>> getGroupSettlements(String groupId) async {
    _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);

    try {
      final snapshot = await _settlementsCollection(group.id).get();
      return _sortSettlements(
        snapshot.docs
            .map((doc) => Settlement.fromDocument(doc, groupId: group.id))
            .where((s) => s.status == SettlementStatus.approved)
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw SettlementServiceException(mapSettlementError(e), code: e.code);
    } on SettlementServiceException {
      rethrow;
    } catch (_) {
      throw const SettlementServiceException(
        'Could not load settlement history. Please try again.',
      );
    }
  }

  /// Streams real-time approved settlements for [groupId], sorted newest first.
  Stream<List<Settlement>> watchGroupSettlements(String groupId) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on SettlementServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const SettlementServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return Stream.fromFuture(_requireMemberGroup(trimmedGroupId)).asyncExpand(
      (group) {
        if (!group.memberIds.contains(uid)) {
          return Stream.error(
            const SettlementServiceException(
              'You do not have permission to view settlements for this group.',
              code: 'permission-denied',
            ),
          );
        }

        return _settlementsCollection(group.id)
            .snapshots()
            .map(
              (snapshot) => _sortSettlements(
                snapshot.docs
                    .map((doc) => Settlement.fromDocument(doc, groupId: group.id))
                    .where((s) => s.status == SettlementStatus.approved)
                    .toList(growable: false),
              ),
            )
            .handleError((Object error) {
          if (error is FirebaseException) {
            throw SettlementServiceException(
              mapSettlementError(error),
              code: error.code,
            );
          }
          if (error is SettlementServiceException) {
            throw error;
          }
          throw const SettlementServiceException(
            'Could not listen for settlement updates. Please try again.',
          );
        });
      },
    );
  }

  /// Retrieves all settlement requests for [groupId], sorted newest first.
  Future<List<SettlementRequest>> getGroupSettlementRequests(
    String groupId,
  ) async {
    _requireCurrentUid();
    final group = await _requireMemberGroup(groupId);

    try {
      final snapshot = await _requestsCollection(group.id).get();
      return _sortRequests(
        snapshot.docs
            .map(
              (doc) => SettlementRequest.fromDocument(doc, groupId: group.id),
            )
            .toList(growable: false),
      );
    } on FirebaseException catch (e) {
      throw SettlementServiceException(mapSettlementError(e), code: e.code);
    } on SettlementServiceException {
      rethrow;
    } catch (_) {
      throw const SettlementServiceException(
        'Could not load settlement requests. Please try again.',
      );
    }
  }

  /// Streams real-time settlement requests for [groupId], sorted newest first.
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) {
    final String uid;
    try {
      uid = _requireCurrentUid();
    } on SettlementServiceException catch (e) {
      return Stream.error(e);
    }

    final trimmedGroupId = groupId.trim();
    if (trimmedGroupId.isEmpty) {
      return Stream.error(
        const SettlementServiceException(
          'Invalid group ID.',
          code: 'invalid-argument',
        ),
      );
    }

    return Stream.fromFuture(_requireMemberGroup(trimmedGroupId)).asyncExpand(
      (group) {
        if (!group.memberIds.contains(uid)) {
          return Stream.error(
            const SettlementServiceException(
              'You do not have permission to view settlement requests for this group.',
              code: 'permission-denied',
            ),
          );
        }

        return _requestsCollection(group.id)
            .snapshots()
            .map(
              (snapshot) => _sortRequests(
                snapshot.docs
                    .map(
                      (doc) => SettlementRequest.fromDocument(
                        doc,
                        groupId: group.id,
                      ),
                    )
                    .toList(growable: false),
              ),
            )
            .handleError((Object error) {
          if (error is FirebaseException) {
            throw SettlementServiceException(
              mapSettlementError(error),
              code: error.code,
            );
          }
          if (error is SettlementServiceException) {
            throw error;
          }
          throw const SettlementServiceException(
            'Could not listen for settlement request updates. Please try again.',
          );
        });
      },
    );
  }

  List<Settlement> _sortSettlements(List<Settlement> settlements) {
    final sorted = List<Settlement>.from(settlements);
    sorted.sort((a, b) {
      final aDate = a.createdAt;
      final bDate = b.createdAt;
      if (aDate != null && bDate != null) {
        return bDate.compareTo(aDate);
      }
      if (aDate != null) return -1;
      if (bDate != null) return 1;
      return b.id.compareTo(a.id);
    });
    return sorted;
  }

  List<SettlementRequest> _sortRequests(List<SettlementRequest> requests) {
    final sorted = List<SettlementRequest>.from(requests);
    sorted.sort((a, b) {
      final aDate = a.requestedAt;
      final bDate = b.requestedAt;
      if (aDate != null && bDate != null) {
        return bDate.compareTo(aDate);
      }
      if (aDate != null) return -1;
      if (bDate != null) return 1;
      return b.id.compareTo(a.id);
    });
    return sorted;
  }

  /// Converts a [FirebaseException] from Firestore into a readable message.
  static String mapSettlementError(FirebaseException exception) {
    switch (exception.code) {
      case 'permission-denied':
        return 'You do not have permission to perform this action on the settlement.';
      case 'not-found':
        return 'This group or settlement could not be found.';
      case 'unavailable':
        return 'The database service is temporarily unavailable. Please try again.';
      case 'deadline-exceeded':
        return 'The request timed out. Please check your connection and try again.';
      case 'unauthenticated':
        return 'Please sign in again to manage settlements.';
      case 'invalid-argument':
        return 'Invalid settlement information provided.';
      case 'aborted':
        return 'The group balances changed during approval. Please try again.';
      default:
        return exception.message ??
            'A database error occurred. Please try again.';
    }
  }
}
