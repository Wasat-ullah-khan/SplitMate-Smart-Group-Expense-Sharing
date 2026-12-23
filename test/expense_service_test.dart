import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/group_service.dart';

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

class _FakeGroupService extends GroupService {
  final Map<String, Group> groups = {};

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];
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

class _FakeExpenseDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeExpenseDocRef({
    required this.id,
    required _FakeExpensesCollection parent,
  }) : _parent = parent;

  @override
  final String id;

  final _FakeExpensesCollection _parent;
  Map<String, dynamic>? lastUpdateData;
  int deleteCount = 0;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id: id, data: _parent.store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    _parent.store[id] = Map<String, dynamic>.from(data);
    _parent.notifyListeners();
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final existing = _parent.store[id];
    if (existing == null) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
    }
    final mapped = <String, dynamic>{
      for (final entry in data.entries) entry.key.toString(): entry.value,
    };
    lastUpdateData = mapped;
    _parent.store[id] = {...existing, ...mapped};
    _parent.notifyListeners();
  }

  @override
  Future<void> delete() async {
    deleteCount++;
    _parent.store.remove(id);
    _parent.notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeExpensesCollection
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, _FakeExpenseDocRef> refs = {};
  final List<void Function()> _listeners = [];
  int _nextId = 1;

  void notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _allDocs() {
    return store.entries
        .map((e) => _FakeQueryDocSnapshot(id: e.key, data: e.value))
        .toList(growable: false);
  }

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'exp-${_nextId++}';
    return refs.putIfAbsent(
      id,
      () => _FakeExpenseDocRef(id: id, parent: this),
    );
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    return _FakeQuerySnapshot(_allDocs());
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    final controller =
        StreamController<QuerySnapshot<Map<String, dynamic>>>.broadcast();
    void emit() {
      if (!controller.isClosed) {
        controller.add(_FakeQuerySnapshot(_allDocs()));
      }
    }

    _listeners.add(emit);
    Future<void>.microtask(emit);
    controller.onCancel = () => _listeners.remove(emit);
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupDocRef implements DocumentReference<Map<String, dynamic>> {
  final Map<String, _FakeExpensesCollection> subcollections = {};
  int accountingRevision = 0;

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return subcollections.putIfAbsent(path, _FakeExpensesCollection.new);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (data.containsKey('accountingRevision')) {
      accountingRevision++;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWriteBatch implements WriteBatch {
  final List<Future<void> Function()> _ops = [];

  @override
  void set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]) {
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

class _FakeGroupsCollection
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, _FakeGroupDocRef> docs = {};

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'g-1';
    return docs.putIfAbsent(id, _FakeGroupDocRef.new);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseFirestore implements FirebaseFirestore {
  final _FakeGroupsCollection groupsCol = _FakeGroupsCollection();

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) => groupsCol;

  @override
  WriteBatch batch() => _FakeWriteBatch();

  _FakeExpensesCollection expensesFor(String groupId) {
    return groupsCol
        .doc(groupId)
        .collection(ExpenseService.expensesSubcollection) as _FakeExpensesCollection;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirebaseFirestore fakeDb;
  late _FakeFirebaseAuth fakeAuth;
  late _FakeGroupService fakeGroups;
  late ExpenseService service;

  const testGroup = Group(
    id: 'g1',
    name: 'Hunza Trip',
    currencyCode: 'PKR',
    createdBy: 'u1',
    memberIds: ['u1', 'u2', 'u3'],
  );

  setUp(() {
    fakeDb = _FakeFirebaseFirestore();
    fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser(uid: 'u1'));
    fakeGroups = _FakeGroupService()..groups['g1'] = testGroup;
    service = ExpenseService(
      firestore: fakeDb,
      firebaseAuth: fakeAuth,
      groupService: fakeGroups,
    );
  });

  group('Expense model & split calculations', () {
    test('serializes and deserializes correctly with document id', () {
      final created = DateTime(2026, 12, 20, 18, 30);
      final expense = Expense(
        id: 'e1',
        groupId: 'g1',
        title: 'Dinner',
        description: 'BBQ night',
        amount: 3000.0,
        currencyCode: 'pkr',
        category: 'Food',
        paidBy: 'u1',
        participantIds: const ['u1', 'u2'],
        splitType: ExpenseSplitType.equal,
        splits: const {'u1': 1500.0, 'u2': 1500.0},
        createdBy: 'u1',
      );

      final map = expense.toCreateMap();
      expect(map['currencyCode'], 'PKR');
      expect(map['splitType'], 'equal');
      expect(map['createdAt'], FieldValue.serverTimestamp());
      expect(map['updatedAt'], FieldValue.serverTimestamp());

      final restored = Expense.fromMap(
        {
          ...map,
          'id': 'wrong-id',
          'createdAt': Timestamp.fromDate(created),
          'updatedAt': Timestamp.fromDate(created),
        },
        id: 'real-id',
      );
      expect(restored.id, 'real-id');
      expect(restored.title, 'Dinner');
      expect(restored.amount, 3000.0);
      expect(restored.splitType, ExpenseSplitType.equal);
      expect(restored.splits, {'u1': 1500.0, 'u2': 1500.0});
      expect(restored.createdAt, created);
    });

    test('equal split handles rounding so shares sum exactly to total', () {
      final splits = calculateEqualSplits(
        totalAmount: 100.0,
        participantIds: const ['u1', 'u2', 'u3'],
      );
      expect(splits['u1'], 33.34);
      expect(splits['u2'], 33.33);
      expect(splits['u3'], 33.33);
      final totalCents =
          splits.values.fold<int>(0, (acc, v) => acc + amountToMinorUnits(v));
      expect(totalCents, amountToMinorUnits(100.0));
    });

    test('customSplitRemaining computes exact positive/zero/negative difference',
        () {
      expect(
        customSplitRemaining(
          totalAmount: 100.0,
          participantIds: const ['u1', 'u2'],
          customSplits: const {'u1': 60.0, 'u2': 25.0},
        ),
        15.0,
      );
      expect(
        customSplitRemaining(
          totalAmount: 100.0,
          participantIds: const ['u1', 'u2'],
          customSplits: const {'u1': 60.0, 'u2': 40.0},
        ),
        0.0,
      );
      expect(
        customSplitRemaining(
          totalAmount: 100.0,
          participantIds: const ['u1', 'u2'],
          customSplits: const {'u1': 70.0, 'u2': 50.0},
        ),
        -20.0,
      );
    });
  });

  group('ExpenseService CRUD & validation', () {
    test('adds equal-split expense under groups/{groupId}/expenses', () async {
      final created = await service.addExpense(
        groupId: 'g1',
        title: '  Fuel  ',
        description: '  Petrol  ',
        amount: 100.0,
        category: 'Transport',
        paidBy: 'u2',
        participantIds: const ['u1', 'u2', 'u3'],
        splitType: ExpenseSplitType.equal,
      );

      expect(created.currencyCode, 'PKR');
      expect(created.title, 'Fuel');
      expect(created.paidBy, 'u2');
      expect(created.createdBy, 'u1');
      expect(created.splits, {'u1': 33.34, 'u2': 33.33, 'u3': 33.33});

      final stored = fakeDb.expensesFor('g1').store[created.id];
      expect(stored, isNotNull);
      expect(stored!['createdAt'], FieldValue.serverTimestamp());
    });

    test('adds custom-split expense and rejects mismatched total', () async {
      final created = await service.addExpense(
        groupId: 'g1',
        title: 'Groceries',
        amount: 500.0,
        category: 'Groceries',
        paidBy: 'u1',
        participantIds: const ['u2', 'u3'],
        splitType: ExpenseSplitType.custom,
        customSplits: const {'u2': 300.0, 'u3': 200.0},
      );
      expect(created.splits, {'u2': 300.0, 'u3': 200.0});
      expect(created.participantIds.contains('u1'), isFalse);

      expect(
        () => service.addExpense(
          groupId: 'g1',
          title: 'Bad Split',
          amount: 500.0,
          category: 'Food',
          paidBy: 'u1',
          participantIds: const ['u1', 'u2'],
          splitType: ExpenseSplitType.custom,
          customSplits: const {'u1': 200.0, 'u2': 200.0},
        ),
        throwsA(isA<ExpenseServiceException>()),
      );
    });

    test('rejects empty participants and invalid amounts', () async {
      expect(
        () => service.addExpense(
          groupId: 'g1',
          title: 'No Participants',
          amount: 100.0,
          category: 'Food',
          paidBy: 'u1',
          participantIds: const [],
          splitType: ExpenseSplitType.equal,
        ),
        throwsA(isA<ExpenseServiceException>()),
      );

      expect(
        () => service.addExpense(
          groupId: 'g1',
          title: 'Zero Amount',
          amount: 0,
          category: 'Food',
          paidBy: 'u1',
          participantIds: const ['u1'],
          splitType: ExpenseSplitType.equal,
        ),
        throwsA(isA<ExpenseServiceException>()),
      );
    });

    test('retrieves expense and streams real-time history sorted newest first',
        () async {
      final col = fakeDb.expensesFor('g1');
      col.store['e1'] = {
        'id': 'e1',
        'groupId': 'g1',
        'title': 'Older',
        'amount': 100.0,
        'currencyCode': 'PKR',
        'category': 'Food',
        'paidBy': 'u1',
        'participantIds': ['u1'],
        'splitType': 'equal',
        'splits': {'u1': 100.0},
        'createdBy': 'u1',
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 1)),
      };
      col.store['e2'] = {
        'id': 'e2',
        'groupId': 'g1',
        'title': 'Newer',
        'amount': 200.0,
        'currencyCode': 'PKR',
        'category': 'Bills',
        'paidBy': 'u2',
        'participantIds': ['u1', 'u2'],
        'splitType': 'equal',
        'splits': {'u1': 100.0, 'u2': 100.0},
        'createdBy': 'u1',
        'createdAt': Timestamp.fromDate(DateTime(2026, 12, 5)),
      };

      final single = await service.getExpense(groupId: 'g1', expenseId: 'e1');
      expect(single?.title, 'Older');

      final history = await service.watchGroupExpenses('g1').first;
      expect(history.map((e) => e.id).toList(), ['e2', 'e1']);
    });

    test('updates and deletes only when called by expense creator', () async {
      final created = await service.addExpense(
        groupId: 'g1',
        title: 'Hotel',
        amount: 4000.0,
        category: 'Travel',
        paidBy: 'u1',
        participantIds: const ['u1', 'u2'],
        splitType: ExpenseSplitType.equal,
      );

      final updated = await service.updateExpense(
        groupId: 'g1',
        expenseId: created.id,
        title: 'Hotel Updated',
        amount: 4200.0,
        category: 'Travel',
        paidBy: 'u2',
        participantIds: const ['u1', 'u2'],
        splitType: ExpenseSplitType.equal,
      );
      expect(updated.title, 'Hotel Updated');
      expect(updated.splits, {'u1': 2100.0, 'u2': 2100.0});

      // Switch to non-creator member
      fakeAuth.setCurrentUser(_FakeUser(uid: 'u2'));
      expect(
        () => service.updateExpense(
          groupId: 'g1',
          expenseId: created.id,
          title: 'Blocked',
          amount: 100.0,
          category: 'Food',
          paidBy: 'u2',
          participantIds: const ['u2'],
          splitType: ExpenseSplitType.equal,
        ),
        throwsA(isA<ExpenseServiceException>()),
      );
      expect(
        () => service.deleteExpense(groupId: 'g1', expenseId: created.id),
        throwsA(isA<ExpenseServiceException>()),
      );

      // Creator deletes successfully
      fakeAuth.setCurrentUser(_FakeUser(uid: 'u1'));
      await service.deleteExpense(groupId: 'g1', expenseId: created.id);
      expect(fakeDb.expensesFor('g1').store.containsKey(created.id), isFalse);
    });

    test('rejects unauthenticated and non-member access', () async {
      fakeAuth.setCurrentUser(null);
      expect(
        () => service.getGroupExpenses('g1'),
        throwsA(
          isA<ExpenseServiceException>().having(
            (e) => e.code,
            'code',
            'unauthenticated',
          ),
        ),
      );

      fakeAuth.setCurrentUser(_FakeUser(uid: 'outsider'));
      expect(
        () => service.getGroupExpenses('g1'),
        throwsA(
          isA<ExpenseServiceException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
    });
  });
}
