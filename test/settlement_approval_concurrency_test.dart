import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/services/balance_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';

class _FakeUser implements User {
  _FakeUser({required this.uid});

  @override
  final String uid;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  _FakeFirebaseAuth({User? currentUser}) : _currentUser = currentUser;

  User? _currentUser;

  @override
  User? get currentUser => _currentUser;

  void setCurrentUser(User? user) => _currentUser = user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot({
    required this.id,
    required Map<String, dynamic>? data,
  }) : _data = data == null ? null : Map<String, dynamic>.from(data);

  @override
  final String id;

  final Map<String, dynamic>? _data;

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQueryDocSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocSnapshot({
    required this.id,
    required Map<String, dynamic> data,
  }) : _data = Map<String, dynamic>.from(data);

  @override
  final String id;

  final Map<String, dynamic> _data;

  @override
  bool get exists => true;

  @override
  Map<String, dynamic> data() => Map<String, dynamic>.from(_data);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSubDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeSubDocRef({
    required this.id,
    required this.store,
  });

  @override
  final String id;

  final Map<String, Map<String, dynamic>> store;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id: id, data: store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    store[id] = Map<String, dynamic>.from(data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final existing = store[id] ?? <String, dynamic>{};
    final mapped = <String, dynamic>{
      for (final e in data.entries) e.key.toString(): e.value,
    };
    store[id] = {...existing, ...mapped};
  }

  @override
  Future<void> delete() async {
    store.remove(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeSubCollection
    implements CollectionReference<Map<String, dynamic>> {
  _FakeSubCollection([this.prefix = 'doc']);

  final String prefix;
  final Map<String, Map<String, dynamic>> store = {};
  int _nextId = 1;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? '$prefix-${_nextId++}';
    return _FakeSubDocRef(id: id, store: store);
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    final docs = store.entries
        .map((e) => _FakeQueryDocSnapshot(id: e.key, data: e.value))
        .toList(growable: false);
    return _FakeQuerySnapshot(docs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeGroupDocRef({
    required this.id,
    required this.groupsStore,
  });

  @override
  final String id;

  final Map<String, Map<String, dynamic>> groupsStore;
  final Map<String, _FakeSubCollection> subcollections = {};

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return subcollections.putIfAbsent(path, () => _FakeSubCollection(path));
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id: id, data: groupsStore[id]);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final current = Map<String, dynamic>.from(groupsStore[id] ?? const {});
    for (final entry in data.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (key == 'accountingRevision' && value is FieldValue) {
        current['accountingRevision'] =
            ((current['accountingRevision'] as num?)?.toInt() ?? 0) + 1;
      } else {
        current[key] = value;
      }
    }
    groupsStore[id] = current;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupsCollection
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> groupsStore = {};
  final Map<String, _FakeGroupDocRef> docRefs = {};

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'g1';
    return docRefs.putIfAbsent(
      id,
      () => _FakeGroupDocRef(id: id, groupsStore: groupsStore),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWriteBatch implements WriteBatch {
  final List<Future<void> Function()> _ops = [];

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    _ops.add(() => document.set(data, options));
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    _ops.add(() => document.update(data as Map<Object, Object?>));
  }

  @override
  void delete(DocumentReference<Object?> document) {
    _ops.add(() => document.delete());
  }

  @override
  Future<void> commit() async {
    for (final op in _ops) {
      await op();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransaction implements Transaction {
  final List<Future<void> Function()> _writes = [];

  @override
  Future<DocumentSnapshot<T>> get<T extends Object?>(
    DocumentReference<T> documentReference,
  ) {
    return documentReference.get();
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    _writes.add(() => documentReference.set(data, options));
    return this;
  }

  @override
  Transaction update(
    DocumentReference<Object?> documentReference,
    Map<Object, Object?> data,
  ) {
    _writes.add(() => documentReference.update(data));
    return this;
  }

  Future<void> commit() async {
    for (final w in _writes) {
      await w();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestore implements FirebaseFirestore {
  final _FakeGroupsCollection groupsCol = _FakeGroupsCollection();
  Future<void> Function()? onBeforeTransaction;
  Future<void> _txLock = Future<void>.value();

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => groupsCol;

  @override
  WriteBatch batch() => _FakeWriteBatch();

  @override
  Future<T> runTransaction<T>(
    Future<T> Function(Transaction transaction) transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final prev = _txLock;
    final completer = Completer<void>();
    _txLock = completer.future;
    await prev;
    try {
      if (onBeforeTransaction != null) {
        await onBeforeTransaction!();
      }
      final tx = _FakeTransaction();
      final result = await transactionHandler(tx);
      await tx.commit();
      return result;
    } finally {
      completer.complete();
    }
  }

  _FakeSubCollection expensesFor(String groupId) => groupsCol
      .doc(groupId)
      .collection(ExpenseService.expensesSubcollection) as _FakeSubCollection;

  _FakeSubCollection settlementsFor(String groupId) => groupsCol
      .doc(groupId)
      .collection(SettlementService.settlementsSubcollection) as _FakeSubCollection;

  _FakeSubCollection requestsFor(String groupId) => groupsCol
      .doc(groupId)
      .collection(SettlementService.settlementRequestsSubcollection)
      as _FakeSubCollection;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirestore db;
  late _FakeFirebaseAuth auth;
  late GroupService groupService;
  late ExpenseService expenseService;
  late SettlementService settlementService;

  setUp(() {
    db = _FakeFirestore();
    auth = _FakeFirebaseAuth(currentUser: _FakeUser(uid: 'ali'));
    db.groupsCol.groupsStore['g1'] = {
      'id': 'g1',
      'name': 'Roommates',
      'description': '',
      'currencyCode': 'PKR',
      'createdBy': 'ali',
      'memberIds': ['ali', 'ahmed', 'bilal'],
      'accountingRevision': 0,
    };
    groupService = GroupService(firestore: db, firebaseAuth: auth);
    expenseService = ExpenseService(
      firestore: db,
      firebaseAuth: auth,
      groupService: groupService,
    );
    settlementService = SettlementService(
      firestore: db,
      firebaseAuth: auth,
      groupService: groupService,
    );
  });

  group('Phase 6 Upgrade — Admin Approval, Concurrency & Compatibility', () {
    test('1-4. Member submits pending request; pending/rejected do not affect balances; approved affects once', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Dinner',
        amount: 1000,
        category: 'Food',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      // Non-member cannot submit
      auth.setCurrentUser(_FakeUser(uid: 'outsider'));
      await expectLater(
        () => settlementService.submitSettlementRequest(
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
        ),
        throwsA(isA<SettlementServiceException>()),
      );

      // Member Ahmed submits valid request
      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final req = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
        note: 'Partial',
      );
      expect(req.status, SettlementRequestStatus.pending);

      // Duplicate pending request is rejected
      await expectLater(
        () => settlementService.submitSettlementRequest(
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.code,
            'code',
            'already-exists',
          ),
        ),
      );

      // Pending request does not affect balances
      expect(db.settlementsFor('g1').store, isEmpty);

      // Non-admin cannot approve or reject
      await expectLater(
        () => settlementService.approveSettlementRequest(
          groupId: 'g1',
          requestId: req.id,
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      await expectLater(
        () => settlementService.rejectSettlementRequest(
          groupId: 'g1',
          requestId: req.id,
          reason: 'Test',
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );

      // Admin approves request -> creates settlement once & increments revision
      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      final approved = await settlementService.approveSettlementRequest(
        groupId: 'g1',
        requestId: req.id,
      );
      expect(approved.id, req.id);
      expect(approved.status, SettlementStatus.approved);
      expect(db.settlementsFor('g1').store.length, 1);

      // Duplicate approval is rejected
      await expectLater(
        () => settlementService.approveSettlementRequest(
          groupId: 'g1',
          requestId: req.id,
        ),
        throwsA(isA<SettlementServiceException>()),
      );

      // Rejected request stays in requests store and never creates settlement
      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final req2 = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 300,
      );
      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      await settlementService.rejectSettlementRequest(
        groupId: 'g1',
        requestId: req2.id,
        reason: 'Not received yet',
      );
      expect(
        db.requestsFor('g1').store[req2.id]!['status'],
        'rejected',
      );
      expect(db.settlementsFor('g1').store.length, 1);
    });

    test('13. Two simultaneous approval attempts only allow one to succeed', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Rent',
        amount: 1000,
        category: 'Rent',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final req = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 500,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      final results = await Future.wait([
        settlementService
            .approveSettlementRequest(groupId: 'g1', requestId: req.id)
            .then<Object?>((v) => v)
            .catchError((Object e) => e),
        settlementService
            .approveSettlementRequest(groupId: 'g1', requestId: req.id)
            .then<Object?>((v) => v)
            .catchError((Object e) => e),
      ]);

      final successes = results.whereType<Settlement>().length;
      final failures = results.whereType<SettlementServiceException>().length;
      expect(successes, 1);
      expect(failures, 1);
      expect(db.settlementsFor('g1').store.length, 1);
    });

    test('14 & 15. Expense mutation during approval triggers revision conflict, reloads, and rejects now-excessive request', () async {
      final exp = await expenseService.addExpense(
        groupId: 'g1',
        title: 'Groceries',
        amount: 1000,
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final req = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 500,
      );

      // Simulate expense being edited to 400 (Ahmed now only owes 200!) right
      // before the approval transaction commits.
      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      var injected = false;
      db.onBeforeTransaction = () async {
        if (!injected) {
          injected = true;
          db.onBeforeTransaction = null;
          await expenseService.updateExpense(
            groupId: 'g1',
            expenseId: exp.id,
            title: 'Groceries',
            amount: 400,
            category: 'Groceries',
            paidBy: 'ali',
            participantIds: ['ali', 'ahmed'],
            splitType: ExpenseSplitType.equal,
          );
        }
      };

      await expectLater(
        () => settlementService.approveSettlementRequest(
          groupId: 'g1',
          requestId: req.id,
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.message,
            'message',
            contains('exceeds what the payer owes'),
          ),
        ),
      );
      expect(db.settlementsFor('g1').store, isEmpty);
      expect(db.requestsFor('g1').store[req.id]!['status'], 'pending');
    });

    test('15b. Revision conflict where request remains valid retries with fresh calculation and succeeds', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Utilities',
        amount: 1000,
        category: 'Bills',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final req = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 300,
      );

      // Simulate an unrelated expense added for Bilal (Ahmed still owes 500)
      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      var injected = false;
      db.onBeforeTransaction = () async {
        if (!injected) {
          injected = true;
          db.onBeforeTransaction = null;
          await expenseService.addExpense(
            groupId: 'g1',
            title: 'Internet',
            amount: 200,
            category: 'Bills',
            paidBy: 'ali',
            participantIds: ['ali', 'bilal'],
            splitType: ExpenseSplitType.equal,
          );
        }
      };

      final settlement = await settlementService.approveSettlementRequest(
        groupId: 'g1',
        requestId: req.id,
      );
      expect(settlement.amount, 300);
      expect(db.settlementsFor('g1').store.length, 1);
    });

    test('17. Legacy settlement records without status field remain compatible and count as approved', () async {
      db.settlementsFor('g1').store['legacy-s1'] = {
        'id': 'legacy-s1',
        'groupId': 'g1',
        'paidBy': 'ahmed',
        'receivedBy': 'ali',
        'amount': 250.0,
        'currencyCode': 'PKR',
        'note': 'Old Phase 6 payment',
        'createdBy': 'ahmed',
      };

      final settlements = await settlementService.getGroupSettlements('g1');
      expect(settlements, hasLength(1));
      expect(settlements.first.status, SettlementStatus.approved);
      expect(settlements.first.source, SettlementSource.adminDirect);

      final summary = const BalanceService().calculateGroupBalances(
        group: Group.fromMap(db.groupsCol.groupsStore['g1']!, id: 'g1'),
        expenses: [
          const Expense(
            id: 'e1',
            groupId: 'g1',
            title: 'Dinner',
            amount: 1000,
            currencyCode: 'PKR',
            category: 'Food',
            paidBy: 'ali',
            participantIds: ['ali', 'ahmed'],
            splitType: ExpenseSplitType.equal,
            splits: {'ali': 500, 'ahmed': 500},
            createdBy: 'ali',
          ),
        ],
        settlements: settlements,
      );
      expect(
        summary.memberBalances.firstWhere((b) => b.uid == 'ahmed').netBalanceMinor,
        -25000,
      );
    });

    test('Admin records a settlement directly without creating a pending request and updates balances immediately', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Dinner',
        amount: 1000,
        category: 'Food',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );
      final revBefore =
          (db.groupsCol.groupsStore['g1']!['accountingRevision'] as num).toInt();

      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      final direct = await settlementService.recordSettlementAsAdmin(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
        note: 'Direct cash received',
      );

      expect(direct.status, SettlementStatus.approved);
      expect(direct.source, SettlementSource.adminDirect);
      expect(direct.createdBy, 'ali');
      expect(direct.requestId, isNull);
      expect(db.requestsFor('g1').store, isEmpty);
      expect(db.settlementsFor('g1').store.length, 1);
      expect(
        (db.groupsCol.groupsStore['g1']!['accountingRevision'] as num).toInt(),
        revBefore + 1,
      );

      final settlements = await settlementService.getGroupSettlements('g1');
      final expenses = await expenseService.getGroupExpenses('g1');
      final summary = const BalanceService().calculateGroupBalances(
        group: Group.fromMap(db.groupsCol.groupsStore['g1']!, id: 'g1'),
        expenses: expenses,
        settlements: settlements,
      );
      expect(
        summary.memberBalances.firstWhere((b) => b.uid == 'ahmed').netBalanceMinor,
        -30000,
      );
      expect(
        summary.memberBalances.firstWhere((b) => b.uid == 'ali').netBalanceMinor,
        30000,
      );
    });

    test('Non-admin cannot record a settlement directly', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Dinner',
        amount: 1000,
        category: 'Food',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      await expectLater(
        () => settlementService.recordSettlementAsAdmin(
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
      expect(db.settlementsFor('g1').store, isEmpty);
    });

    test('Expense mutation during direct admin settlement triggers revision conflict and rejects excessive amount', () async {
      final exp = await expenseService.addExpense(
        groupId: 'g1',
        title: 'Groceries',
        amount: 1000,
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      var injected = false;
      db.onBeforeTransaction = () async {
        if (!injected) {
          injected = true;
          db.onBeforeTransaction = null;
          await expenseService.updateExpense(
            groupId: 'g1',
            expenseId: exp.id,
            title: 'Groceries',
            amount: 300,
            category: 'Groceries',
            paidBy: 'ali',
            participantIds: ['ali', 'ahmed'],
            splitType: ExpenseSplitType.equal,
          );
        }
      };

      await expectLater(
        () => settlementService.recordSettlementAsAdmin(
          groupId: 'g1',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 400,
        ),
        throwsA(
          isA<SettlementServiceException>().having(
            (e) => e.message,
            'message',
            contains('exceeds what the payer owes'),
          ),
        ),
      );
      expect(db.settlementsFor('g1').store, isEmpty);
    });

    test('Both direct admin settlements and approved member requests appear once in completed history; rejected stay excluded', () async {
      await expenseService.addExpense(
        groupId: 'g1',
        title: 'Rent',
        amount: 1000,
        category: 'Rent',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      // Direct admin settlement: 200
      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      final direct = await settlementService.recordSettlementAsAdmin(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
      );

      // Member request approved by admin: 200
      auth.setCurrentUser(_FakeUser(uid: 'ahmed'));
      final reqApproved = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
      );
      // Member request rejected by admin: 100
      final reqRejected = await settlementService.submitSettlementRequest(
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 100,
      );

      auth.setCurrentUser(_FakeUser(uid: 'ali'));
      final approved = await settlementService.approveSettlementRequest(
        groupId: 'g1',
        requestId: reqApproved.id,
      );
      await settlementService.rejectSettlementRequest(
        groupId: 'g1',
        requestId: reqRejected.id,
        reason: 'Not received',
      );

      expect(approved.source, SettlementSource.memberRequest);
      expect(approved.requestedBy, 'ahmed');
      expect(approved.createdBy, 'ali');

      final completed = await settlementService.getGroupSettlements('g1');
      expect(completed, hasLength(2));
      expect(completed.map((s) => s.id).toSet(), {direct.id, approved.id});
      expect(
        completed.where((s) => s.source == SettlementSource.adminDirect),
        hasLength(1),
      );
      expect(
        completed.where((s) => s.source == SettlementSource.memberRequest),
        hasLength(1),
      );

      final expenses = await expenseService.getGroupExpenses('g1');
      final summary = const BalanceService().calculateGroupBalances(
        group: Group.fromMap(db.groupsCol.groupsStore['g1']!, id: 'g1'),
        expenses: expenses,
        settlements: completed,
      );
      // 500 owed - 200 direct - 200 approved = 100 remaining (rejected 100 ignored)
      expect(
        summary.memberBalances.firstWhere((b) => b.uid == 'ahmed').netBalanceMinor,
        -10000,
      );
    });
  });
}
