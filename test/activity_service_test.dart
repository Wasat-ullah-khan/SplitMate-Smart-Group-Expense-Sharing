import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';

class _FakeUser implements User {
  _FakeUser({required this.uid, this.displayName, this.email});

  @override
  final String uid;

  @override
  final String? displayName;

  @override
  final String? email;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseAuth implements FirebaseAuth {
  _FakeFirebaseAuth({User? currentUser}) : _user = currentUser;

  User? _user;

  void setUser(User? user) => _user = user;

  @override
  User? get currentUser => _user;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];

  @override
  Future<UserProfile?> findUserByEmail(String email) async {
    final normalized = email.trim().toLowerCase();
    for (final profile in profiles.values) {
      if (profile.email.trim().toLowerCase() == normalized) {
        return profile;
      }
    }
    return null;
  }
}

class _FakeDocSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this.id, Map<String, dynamic>? raw)
      : _data = raw == null ? null : Map<String, dynamic>.from(raw);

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

// ignore: subtype_of_sealed_class
class _FakeQueryDocSnapshot extends _FakeDocSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocSnapshot(super.id, Map<String, dynamic> super.raw);

  @override
  Map<String, dynamic> data() => super.data()!;
}

// ignore: subtype_of_sealed_class
class _FakeQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  _FakeQuerySnapshot(this.docs);

  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _FakeDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef({
    required this.id,
    required this.path,
    required this.store,
    required this.db,
  });

  @override
  final String id;

  @override
  final String path;

  final Map<String, Map<String, dynamic>> store;
  final _FakeFirestore db;
  final Map<String, _FakeCollection> subcollections = {};

  Map<String, dynamic> _materialize(Map<String, dynamic> input) {
    final result = <String, dynamic>{};
    for (final entry in input.entries) {
      final v = entry.value;
      if (v is FieldValue &&
          (entry.key == 'createdAt' ||
              entry.key == 'updatedAt' ||
              entry.key == 'requestedAt' ||
              entry.key == 'reviewedAt')) {
        result[entry.key] = Timestamp.fromDate(db.nextTimestamp());
      } else {
        result[entry.key] = v;
      }
    }
    return result;
  }

  void applySet(Map<String, dynamic> data) {
    store[id] = _materialize(data);
    db.notifyChanged(path);
  }

  void applyUpdate(Map<String, dynamic> data) {
    final existing = store[id];
    if (existing == null) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
    }
    final next = Map<String, dynamic>.from(existing);
    for (final entry in data.entries) {
      final v = entry.value;
      if (entry.key == 'accountingRevision' && v is FieldValue) {
        next[entry.key] = ((next[entry.key] as num?)?.toInt() ?? 0) + 1;
      } else if (entry.key == 'memberIds' && v is FieldValue) {
        // Store the FieldValue marker; tests sync memberIds explicitly because
        // cloud_firestore's FieldValue hides arrayUnion/arrayRemove payloads.
        next['_lastMemberFieldValue'] = v;
      } else if (v is FieldValue) {
        next[entry.key] = Timestamp.fromDate(db.nextTimestamp());
      } else {
        next[entry.key] = v;
      }
    }
    store[id] = next;
    db.notifyChanged(path);
  }

  void applyDelete() {
    store.remove(id);
    db.notifyChanged(path);
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id, store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    applySet(data);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    applyUpdate({
      for (final e in data.entries) e.key.toString(): e.value,
    });
  }

  @override
  Future<void> delete() async {
    applyDelete();
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return subcollections.putIfAbsent(
      collectionPath,
      () => _FakeCollection(
        collectionPath: '$path/$collectionPath',
        prefix: collectionPath,
        db: db,
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class, must_be_immutable
class _FakeQuery implements Query<Map<String, dynamic>> {
  _FakeQuery({
    _FakeCollection? collection,
    this.orderDesc = false,
    this.orderField,
    this.limitCount,
    this.startAfterDate,
  }) : _collection = collection;

  final _FakeCollection? _collection;
  _FakeCollection get collection => _collection!;
  final String? orderField;
  final bool orderDesc;
  final int? limitCount;
  final DateTime? startAfterDate;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _evaluateDocs() {
    var entries = collection.store.entries.toList(growable: false);
    if (orderField == 'createdAt') {
      entries.sort((a, b) {
        final aTs = a.value['createdAt'];
        final bTs = b.value['createdAt'];
        final aDate = aTs is Timestamp ? aTs.toDate() : null;
        final bDate = bTs is Timestamp ? bTs.toDate() : null;
        if (aDate != null && bDate != null) {
          final cmp =
              orderDesc ? bDate.compareTo(aDate) : aDate.compareTo(bDate);
          if (cmp != 0) return cmp;
        }
        return orderDesc ? b.key.compareTo(a.key) : a.key.compareTo(b.key);
      });
    }
    if (startAfterDate != null && orderField == 'createdAt') {
      entries = entries.where((entry) {
        final ts = entry.value['createdAt'];
        if (ts is! Timestamp) return false;
        final date = ts.toDate();
        return orderDesc
            ? date.isBefore(startAfterDate!)
            : date.isAfter(startAfterDate!);
      }).toList(growable: false);
    }
    if (limitCount != null && entries.length > limitCount!) {
      entries = entries.take(limitCount!).toList(growable: false);
    }
    return entries
        .map((e) => _FakeQueryDocSnapshot(e.key, e.value))
        .toList(growable: false);
  }

  @override
  Query<Map<String, dynamic>> orderBy(Object field, {bool descending = false}) {
    return _FakeQuery(
      collection: collection,
      orderField: field.toString(),
      orderDesc: descending,
      limitCount: limitCount,
      startAfterDate: startAfterDate,
    );
  }

  @override
  Query<Map<String, dynamic>> startAfter(Iterable<Object?> values) {
    final first = values.first;
    final date = first is Timestamp
        ? first.toDate()
        : (first is DateTime ? first : null);
    return _FakeQuery(
      collection: collection,
      orderField: orderField,
      orderDesc: orderDesc,
      limitCount: limitCount,
      startAfterDate: date,
    );
  }

  @override
  Query<Map<String, dynamic>> limit(int limit) {
    return _FakeQuery(
      collection: collection,
      orderField: orderField,
      orderDesc: orderDesc,
      limitCount: limit,
      startAfterDate: startAfterDate,
    );
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    return _FakeQuerySnapshot(_evaluateDocs());
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    late final StreamController<QuerySnapshot<Map<String, dynamic>>> out;
    StreamSubscription<void>? sub;
    out = StreamController<QuerySnapshot<Map<String, dynamic>>>(
      onListen: () {
        out.add(_FakeQuerySnapshot(_evaluateDocs()));
        sub = collection.changes.listen((_) {
          if (!out.isClosed) {
            out.add(_FakeQuerySnapshot(_evaluateDocs()));
          }
        });
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class, must_be_immutable
class _FakeCollection extends _FakeQuery
    implements CollectionReference<Map<String, dynamic>> {
  _FakeCollection({
    required this.collectionPath,
    required this.prefix,
    required this.db,
  });

  final String collectionPath;
  final String prefix;
  final _FakeFirestore db;
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, _FakeDocRef> refs = {};
  final _changesController = StreamController<void>.broadcast();
  int _nextId = 1;

  Stream<void> get changes => _changesController.stream;

  void notifyChanged() {
    if (!_changesController.isClosed) {
      _changesController.add(null);
    }
  }

  @override
  _FakeCollection get collection => this;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = (path == null || path.isEmpty) ? '$prefix-${_nextId++}' : path;
    return refs.putIfAbsent(
      id,
      () => _FakeDocRef(
        id: id,
        path: '$collectionPath/$id',
        store: store,
        db: db,
      ),
    );
  }

  void dispose() => _changesController.close();
}

class _FakeWriteBatch implements WriteBatch {
  final List<void Function()> _ops = [];

  @override
  void set<T>(
    DocumentReference<T> document,
    T data, [
    SetOptions? options,
  ]) {
    final ref = document as _FakeDocRef;
    final map = Map<String, dynamic>.from(data as Map);
    _ops.add(() => ref.applySet(map));
  }

  @override
  void update<T>(
    DocumentReference<T> document,
    T data,
  ) {
    final ref = document as _FakeDocRef;
    final raw = data as Map;
    final map = <String, dynamic>{
      for (final e in raw.entries) e.key.toString(): e.value,
    };
    _ops.add(() => ref.applyUpdate(map));
  }

  @override
  void delete(DocumentReference<Object?> document) {
    final ref = document as _FakeDocRef;
    _ops.add(ref.applyDelete);
  }

  @override
  Future<void> commit() async {
    for (final op in _ops) {
      op();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransaction implements Transaction {
  final List<void Function()> _ops = [];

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
    final ref = documentReference as _FakeDocRef;
    final map = Map<String, dynamic>.from(data as Map);
    _ops.add(() => ref.applySet(map));
    return this;
  }

  @override
  Transaction update(
    DocumentReference<Object?> documentReference,
    Map<Object, Object?> data,
  ) {
    final ref = documentReference as _FakeDocRef;
    final map = <String, dynamic>{
      for (final e in data.entries) e.key.toString(): e.value,
    };
    _ops.add(() => ref.applyUpdate(map));
    return this;
  }

  @override
  Transaction delete(DocumentReference<Object?> documentReference) {
    final ref = documentReference as _FakeDocRef;
    _ops.add(ref.applyDelete);
    return this;
  }

  void commit() {
    for (final op in _ops) {
      op();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestore implements FirebaseFirestore {
  final Map<String, _FakeCollection> collections = {};
  DateTime _clock = DateTime(2026, 12, 23, 10, 0, 0);

  DateTime nextTimestamp() {
    _clock = _clock.add(const Duration(seconds: 10));
    return _clock;
  }

  void notifyChanged(String docPath) {
    for (final col in collections.values) {
      if (docPath.startsWith('${col.collectionPath}/')) {
        col.notifyChanged();
      }
      for (final ref in col.refs.values) {
        for (final sub in ref.subcollections.values) {
          if (docPath.startsWith('${sub.collectionPath}/')) {
            sub.notifyChanged();
          }
        }
      }
    }
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return collections.putIfAbsent(
      collectionPath,
      () => _FakeCollection(
        collectionPath: collectionPath,
        prefix: collectionPath,
        db: this,
      ),
    );
  }

  @override
  WriteBatch batch() => _FakeWriteBatch();

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final tx = _FakeTransaction();
    final result = await transactionHandler(tx);
    tx.commit();
    return result;
  }

  void dispose() {
    for (final col in collections.values) {
      col.dispose();
      for (final ref in col.refs.values) {
        for (final sub in ref.subcollections.values) {
          sub.dispose();
        }
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirestore db;
  late _FakeFirebaseAuth auth;
  late _FakeFirestoreService firestoreService;
  late ActivityService activityService;
  late GroupService groupService;
  late ExpenseService expenseService;
  late SettlementService settlementService;

  setUp(() {
    db = _FakeFirestore();
    auth = _FakeFirebaseAuth(
      currentUser: _FakeUser(
        uid: 'ali',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
      ),
    );
    firestoreService = _FakeFirestoreService()
      ..profiles['ali'] = const UserProfile(
        uid: 'ali',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
      )
      ..profiles['ahmed'] = const UserProfile(
        uid: 'ahmed',
        displayName: 'Ahmed Raza',
        email: 'ahmed@example.com',
      );
    activityService = ActivityService(
      firestore: db,
      firebaseAuth: auth,
      firestoreService: firestoreService,
    );
    groupService = GroupService(
      firestore: db,
      firebaseAuth: auth,
      firestoreService: firestoreService,
      activityService: activityService,
    );
    expenseService = ExpenseService(
      firestore: db,
      firebaseAuth: auth,
      groupService: groupService,
      activityService: activityService,
    );
    settlementService = SettlementService(
      firestore: db,
      firebaseAuth: auth,
      groupService: groupService,
      activityService: activityService,
    );
  });

  tearDown(() {
    db.dispose();
  });

  group('GroupActivity model', () {
    test('serializes and deserializes all fields and handles all 10 action types', () {
      for (final action in ActivityActionType.values) {
        expect(ActivityActionType.fromString(action.code), action);
      }
      for (final target in ActivityTargetType.values) {
        expect(ActivityTargetType.fromString(target.code), target);
      }

      final createdAt = DateTime(2026, 12, 23, 12, 30);
      final activity = GroupActivity(
        activityId: 'act-1',
        groupId: 'grp-1',
        actorUid: 'ali',
        actorDisplayName: 'Ali Khan',
        actionType: ActivityActionType.expenseAdded,
        targetType: ActivityTargetType.expense,
        targetId: 'exp-1',
        description: GroupActivity.buildDescription(
          actionType: ActivityActionType.expenseAdded,
          actorDisplayName: 'Ali Khan',
          subjectName: 'Dinner',
          formattedAmount: 'PKR 1,500.00',
        ),
        createdAt: createdAt,
      );

      final createMap = activity.toCreateMap();
      expect(createMap['activityId'], 'act-1');
      expect(createMap['groupId'], 'grp-1');
      expect(createMap['actorUid'], 'ali');
      expect(createMap['actorDisplayName'], 'Ali Khan');
      expect(createMap['actionType'], 'EXPENSE_ADDED');
      expect(createMap['targetType'], 'EXPENSE');
      expect(createMap['targetId'], 'exp-1');
      expect(createMap['createdAt'], isA<FieldValue>());

      final parsed = GroupActivity.fromMap(
        {
          ...createMap,
          'createdAt': Timestamp.fromDate(createdAt),
        },
        activityId: 'act-1',
      );
      expect(parsed.activityId, 'act-1');
      expect(parsed.actionType, ActivityActionType.expenseAdded);
      expect(parsed.targetType, ActivityTargetType.expense);
      expect(parsed.createdAt, createdAt);
    });

    test('handles missing optional fields and malformed values safely', () {
      final parsed = GroupActivity.fromMap(const {}, activityId: 'act-missing');
      expect(parsed.activityId, 'act-missing');
      expect(parsed.actorDisplayName, 'Member');
      expect(parsed.actionType, ActivityActionType.groupCreated);
      expect(parsed.targetType, ActivityTargetType.group);
      expect(parsed.description, isNotEmpty);
      expect(parsed.createdAt, isNull);
    });
  });

  group('ActivityService ordering, streams, pagination, and permissions', () {
    test('creates, retrieves newest-first, paginates, streams live updates, and blocks non-members', () async {
      final group = await groupService.createGroup(
        name: 'Trip',
        currencyCode: 'PKR',
      );

      await activityService.createActivity(
        groupId: group.id,
        actionType: ActivityActionType.expenseAdded,
        targetType: ActivityTargetType.expense,
        targetId: 'e1',
        description: 'Added expense 1',
      );
      await activityService.createActivity(
        groupId: group.id,
        actionType: ActivityActionType.expenseUpdated,
        targetType: ActivityTargetType.expense,
        targetId: 'e1',
        description: 'Updated expense 1',
      );

      final page1 = await activityService.getGroupActivities(group.id, limit: 2);
      expect(page1.length, 2);
      expect(page1[0].description, 'Updated expense 1');
      expect(page1[1].description, 'Added expense 1');

      final page2 = await activityService.getGroupActivities(
        group.id,
        limit: 2,
        startAfterCreatedAt: page1.last.createdAt,
      );
      expect(page2.length, 1);
      expect(page2.first.actionType, ActivityActionType.groupCreated);

      // Live stream emits newest-first and updates automatically
      final streamEvents = <List<GroupActivity>>[];
      final sub = activityService
          .watchGroupActivities(group.id, limit: 10)
          .listen(streamEvents.add);
      await Future<void>.delayed(Duration.zero);
      expect(streamEvents.last.length, 3);

      await activityService.createActivity(
        groupId: group.id,
        actionType: ActivityActionType.expenseDeleted,
        targetType: ActivityTargetType.expense,
        targetId: 'e1',
        description: 'Deleted expense 1',
      );
      await Future<void>.delayed(Duration.zero);
      expect(streamEvents.last.length, 4);
      expect(streamEvents.last.first.actionType, ActivityActionType.expenseDeleted);
      await sub.cancel();

      // Non-member cannot read activities
      auth.setUser(_FakeUser(uid: 'outsider', displayName: 'Outsider'));
      await expectLater(
        () => activityService.getGroupActivities(group.id),
        throwsA(isA<ActivityServiceException>()),
      );
    });
  });

  group('Automatic atomic activity recording across all 10 events', () {
    test('records group, member, expense, and settlement events and preserves history on delete', () async {
      // 1. GROUP_CREATED
      final group = await groupService.createGroup(
        name: 'Roommates',
        currencyCode: 'PKR',
      );

      // 2. MEMBER_ADDED
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'ahmed@example.com',
      );
      // Mirror FieldValue.arrayUnion(['ahmed']) in the in-memory fake store.
      (db.collection('groups') as _FakeCollection).store[group.id]!['memberIds'] =
          ['ali', 'ahmed'];

      // 3. EXPENSE_ADDED
      final expense = await expenseService.addExpense(
        groupId: group.id,
        title: 'Groceries',
        amount: 2000,
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      // 4. EXPENSE_UPDATED
      await expenseService.updateExpense(
        groupId: group.id,
        expenseId: expense.id,
        title: 'Groceries Updated',
        amount: 2400,
        category: 'Groceries',
        paidBy: 'ali',
        participantIds: const ['ali', 'ahmed'],
        splitType: ExpenseSplitType.equal,
      );

      // 5. SETTLEMENT_REQUESTED (as normal member ahmed)
      auth.setUser(
        _FakeUser(uid: 'ahmed', displayName: 'Ahmed Raza', email: 'ahmed@example.com'),
      );
      final req1 = await settlementService.submitSettlementRequest(
        groupId: group.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 300,
      );
      final req2 = await settlementService.submitSettlementRequest(
        groupId: group.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
      );

      // Failed operation must NOT record an activity
      final countBeforeFailure =
          (await activityService.getGroupActivities(group.id, limit: 50)).length;
      await expectLater(
        () => settlementService.submitSettlementRequest(
          groupId: group.id,
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 50000,
        ),
        throwsA(isA<SettlementServiceException>()),
      );
      final countAfterFailure =
          (await activityService.getGroupActivities(group.id, limit: 50)).length;
      expect(countAfterFailure, countBeforeFailure);

      // 6. SETTLEMENT_APPROVED (as admin ali)
      auth.setUser(
        _FakeUser(uid: 'ali', displayName: 'Ali Khan', email: 'ali@example.com'),
      );
      final approved = await settlementService.approveSettlementRequest(
        groupId: group.id,
        requestId: req1.id,
      );
      expect(approved.source, SettlementSource.memberRequest);

      // 7. SETTLEMENT_REJECTED (as admin ali)
      await settlementService.rejectSettlementRequest(
        groupId: group.id,
        requestId: req2.id,
        reason: 'Not received yet',
      );

      // 8. SETTLEMENT_RECORDED (direct admin recording)
      final direct = await settlementService.recordSettlementAsAdmin(
        groupId: group.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 100,
      );
      expect(direct.source, SettlementSource.adminDirect);

      // 9. EXPENSE_DELETED (must NOT delete prior activity records)
      await expenseService.deleteExpense(
        groupId: group.id,
        expenseId: expense.id,
      );

      // 10. MEMBER_REMOVED
      await groupService.removeMember(
        groupId: group.id,
        memberUid: 'ahmed',
      );

      final all = await activityService.getGroupActivities(group.id, limit: 50);
      final types = all.map((a) => a.actionType).toSet();
      expect(types, {
        ActivityActionType.groupCreated,
        ActivityActionType.memberAdded,
        ActivityActionType.memberRemoved,
        ActivityActionType.expenseAdded,
        ActivityActionType.expenseUpdated,
        ActivityActionType.expenseDeleted,
        ActivityActionType.settlementRequested,
        ActivityActionType.settlementApproved,
        ActivityActionType.settlementRejected,
        ActivityActionType.settlementRecorded,
      });
      // Exact count: 1 group + 1 add + 1 expAdd + 1 expUpd + 2 req + 1 app + 1 rej + 1 rec + 1 expDel + 1 rem = 11
      expect(all.length, 11);
      // No duplicate IDs
      expect(all.map((a) => a.activityId).toSet().length, all.length);
      // Newest first check
      expect(all.first.actionType, ActivityActionType.memberRemoved);
      expect(all.last.actionType, ActivityActionType.groupCreated);
    });
  });
}
