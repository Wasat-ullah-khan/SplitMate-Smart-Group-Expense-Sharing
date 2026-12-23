import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/app_notification.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/notification_service.dart';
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

// ignore: subtype_of_sealed_class
class _FakeDocSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocSnapshot(this.id, Map<String, dynamic>? raw, {this.ref})
      : _data = raw == null ? null : Map<String, dynamic>.from(raw);

  @override
  final String id;

  final _FakeDocRef? ref;
  final Map<String, dynamic>? _data;

  @override
  bool get exists => _data != null;

  @override
  DocumentReference<Map<String, dynamic>> get reference => ref!;

  @override
  Map<String, dynamic>? data() =>
      _data == null ? null : Map<String, dynamic>.from(_data);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

// ignore: subtype_of_sealed_class
class _FakeQueryDocSnapshot extends _FakeDocSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocSnapshot(
    super.id,
    Map<String, dynamic> super.raw, {
    super.ref,
  });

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
  ]) async =>
      _FakeDocSnapshot(id, store[id], ref: this);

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
    this.orderField,
    this.orderDesc = false,
    this.limitCount,
    this.whereIsReadEquals,
  }) : _collection = collection;

  final _FakeCollection? _collection;
  _FakeCollection get collection => _collection!;
  final String? orderField;
  final bool orderDesc;
  final int? limitCount;
  final bool? whereIsReadEquals;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _evaluateDocs() {
    var entries = collection.store.entries.toList(growable: false);
    if (whereIsReadEquals != null) {
      entries = entries
          .where((e) => (e.value['isRead'] ?? false) == whereIsReadEquals)
          .toList(growable: false);
    }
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
    if (limitCount != null && entries.length > limitCount!) {
      entries = entries.take(limitCount!).toList(growable: false);
    }
    return entries
        .map(
          (e) => _FakeQueryDocSnapshot(
            e.key,
            e.value,
            ref: collection.doc(e.key) as _FakeDocRef,
          ),
        )
        .toList(growable: false);
  }

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    final bool? isReadFilter =
        field.toString() == 'isRead' && isEqualTo is bool
            ? isEqualTo
            : whereIsReadEquals;
    return _FakeQuery(
      collection: collection,
      orderField: orderField,
      orderDesc: orderDesc,
      limitCount: limitCount,
      whereIsReadEquals: isReadFilter,
    );
  }

  @override
  Query<Map<String, dynamic>> orderBy(Object field, {bool descending = false}) {
    return _FakeQuery(
      collection: collection,
      orderField: field.toString(),
      orderDesc: descending,
      limitCount: limitCount,
      whereIsReadEquals: whereIsReadEquals,
    );
  }

  @override
  Query<Map<String, dynamic>> limit(int limit) {
    return _FakeQuery(
      collection: collection,
      orderField: orderField,
      orderDesc: orderDesc,
      limitCount: limit,
      whereIsReadEquals: whereIsReadEquals,
    );
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async =>
      _FakeQuerySnapshot(_evaluateDocs());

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
    final map = data as Map<String, dynamic>;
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
  ) async {
    final snap = await (documentReference as _FakeDocRef).get();
    return snap as DocumentSnapshot<T>;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    final ref = documentReference as _FakeDocRef;
    final map = data as Map<String, dynamic>;
    _ops.add(() => ref.applySet(map));
    return this;
  }

  @override
  Transaction update(
    DocumentReference<Object?> documentReference,
    Map<Object, Object?> data,
  ) {
    final ref = documentReference as _FakeDocRef;
    final map = {for (final e in data.entries) e.key.toString(): e.value};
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
  DateTime _clock = DateTime(2026, 12, 23, 12, 0);

  DateTime nextTimestamp() {
    _clock = _clock.add(const Duration(seconds: 5));
    return _clock;
  }

  void notifyChanged(String docPath) {
    final parts = docPath.split('/');
    if (parts.length == 2) {
      collections[parts[0]]?.notifyChanged();
    } else if (parts.length == 4) {
      collections[parts[0]]?.refs[parts[1]]?.subcollections[parts[2]]?.notifyChanged();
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

  List<AppNotification> notificationsFor(String uid) {
    final col = collections['users']?.refs[uid]?.subcollections['notifications'];
    if (col == null) return const [];
    return col.store.entries
        .map(
          (e) => AppNotification.fromMap(
            e.value,
            notificationId: e.key,
            recipientUid: uid,
          ),
        )
        .toList(growable: false);
  }

  void setGroupMembers(String groupId, List<String> memberIds) {
    final doc = collections['groups']?.store[groupId];
    if (doc != null) {
      doc['memberIds'] = List<String>.from(memberIds);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('AppNotification model', () {
    test('serializes, deserializes, and parses all 9 notification types safely', () {
      for (final type in NotificationType.values) {
        final model = AppNotification(
          notificationId: 'n-${type.code}',
          recipientUid: 'ahmed',
          groupId: 'grp-1',
          groupName: 'Trip',
          actorUid: 'ali',
          actorDisplayName: 'Ali',
          activityId: 'act-1',
          notificationType: type,
          title: type.defaultTitle,
          message: 'Test message',
          targetType: ActivityTargetType.expense,
          targetId: 't-1',
        );
        final map = model.toCreateMap();
        expect(map['notificationType'], type.code);
        expect(map['createdAt'], isA<FieldValue>());
        expect(map['isRead'], isFalse);

        final parsed = AppNotification.fromMap(
          {
            ...map,
            'createdAt': Timestamp.fromDate(DateTime(2026, 12, 23, 10, 30)),
          },
          notificationId: model.notificationId,
        );
        expect(parsed.notificationType, type);
        expect(parsed.recipientUid, 'ahmed');
        expect(parsed.groupId, 'grp-1');
        expect(parsed.groupName, 'Trip');
        expect(parsed.activityId, 'act-1');
        expect(parsed.isRead, isFalse);
        expect(parsed.createdAt, DateTime(2026, 12, 23, 10, 30));
      }
    });

    test('handles missing fields, malformed values, invalid timestamps, and unknown types', () {
      final parsed = AppNotification.fromMap(
        {
          'notificationType': 'UNKNOWN_TYPE',
          'targetType': 'UNKNOWN_TARGET',
          'isRead': 'yes',
          'createdAt': 'not-a-date',
          'actorDisplayName': '   ',
        },
        notificationId: 'n-bad',
        recipientUid: 'bilal',
      );
      expect(parsed.notificationId, 'n-bad');
      expect(parsed.recipientUid, 'bilal');
      expect(parsed.notificationType, NotificationType.expenseAdded);
      expect(parsed.targetType, ActivityTargetType.group);
      expect(parsed.actorDisplayName, 'Member');
      expect(parsed.isRead, isFalse);
      expect(parsed.createdAt, isNull);
      expect(parsed.title, NotificationType.expenseAdded.defaultTitle);
      expect(parsed.message, isNotEmpty);
    });
  });

  group('NotificationService & business integration', () {
    late _FakeFirestore db;
    late _FakeFirebaseAuth auth;
    late _FakeFirestoreService firestoreService;
    late ActivityService activityService;
    late NotificationService notificationService;
    late GroupService groupService;
    late ExpenseService expenseService;
    late SettlementService settlementService;

    final ali = _FakeUser(uid: 'ali', displayName: 'Ali Khan', email: 'ali@example.com');
    final ahmed = _FakeUser(uid: 'ahmed', displayName: 'Ahmed Raza', email: 'ahmed@example.com');
    final bilal = _FakeUser(uid: 'bilal', displayName: 'Bilal Shah', email: 'bilal@example.com');

    setUp(() {
      db = _FakeFirestore();
      auth = _FakeFirebaseAuth(currentUser: ali);
      firestoreService = _FakeFirestoreService()
        ..profiles['ali'] = UserProfile(
          uid: 'ali',
          displayName: 'Ali Khan',
          email: 'ali@example.com',
        )
        ..profiles['ahmed'] = UserProfile(
          uid: 'ahmed',
          displayName: 'Ahmed Raza',
          email: 'ahmed@example.com',
        )
        ..profiles['bilal'] = UserProfile(
          uid: 'bilal',
          displayName: 'Bilal Shah',
          email: 'bilal@example.com',
        );
      activityService = ActivityService(
        firestore: db,
        firebaseAuth: auth,
        firestoreService: firestoreService,
      );
      notificationService = NotificationService(
        firestore: db,
        firebaseAuth: auth,
        firestoreService: firestoreService,
      );
      groupService = GroupService(
        firestore: db,
        firebaseAuth: auth,
        firestoreService: firestoreService,
        activityService: activityService,
        notificationService: notificationService,
      );
      expenseService = ExpenseService(
        firestore: db,
        firebaseAuth: auth,
        groupService: groupService,
        activityService: activityService,
        notificationService: notificationService,
      );
      settlementService = SettlementService(
        firestore: db,
        firebaseAuth: auth,
        groupService: groupService,
        activityService: activityService,
        notificationService: notificationService,
      );
    });

    test('resolveRecipients deduplicates and excludes actor', () {
      final result = NotificationService.resolveRecipients(
        candidateUids: ['ali', 'ahmed', 'ahmed', 'bilal', '', '  ', 'ali'],
        actorUid: 'ali',
      );
      expect(result, ['ahmed', 'bilal']);
    });

    test('end-to-end group, member, expense, and settlement notifications obey all recipient and actor rules', () async {
      // G. Group created -> NO notification to creator
      auth.setUser(ali);
      final group = await groupService.createGroup(
        name: 'Murree Trip',
        currencyCode: 'PKR',
      );
      expect(db.notificationsFor('ali'), isEmpty);

      // E. Add Ahmed -> notifies Ahmed (not Ali)
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'ahmed@example.com',
      );
      db.setGroupMembers(group.id, ['ali', 'ahmed']);
      expect(db.notificationsFor('ali'), isEmpty);
      expect(db.notificationsFor('ahmed'), hasLength(1));
      expect(
        db.notificationsFor('ahmed').first.notificationType,
        NotificationType.memberAdded,
      );
      expect(db.notificationsFor('ahmed').first.message, contains('added you'));

      // E. Add Bilal -> notifies Bilal AND existing member Ahmed (not Ali)
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'bilal@example.com',
      );
      db.setGroupMembers(group.id, ['ali', 'ahmed', 'bilal']);
      expect(db.notificationsFor('ali'), isEmpty);
      expect(db.notificationsFor('bilal'), hasLength(1));
      expect(db.notificationsFor('ahmed'), hasLength(2));
      expect(
        db.notificationsFor('ahmed').last.message,
        contains('Bilal Shah'),
      );

      // A. Ali adds expense -> notifies Ahmed & Bilal (not Ali)
      final expense = await expenseService.addExpense(
        groupId: group.id,
        title: 'Dinner',
        amount: 900,
        category: 'Food',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed', 'bilal'],
        splitType: ExpenseSplitType.equal,
      );
      expect(db.notificationsFor('ali'), isEmpty);
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.expenseAdded),
        hasLength(1),
      );
      expect(
        db.notificationsFor('bilal').where((n) => n.notificationType == NotificationType.expenseAdded),
        hasLength(1),
      );

      // A. Ali updates expense -> notifies Ahmed & Bilal (not Ali)
      await expenseService.updateExpense(
        groupId: group.id,
        expenseId: expense.id,
        title: 'Dinner Updated',
        amount: 900,
        category: 'Food',
        paidBy: 'ali',
        participantIds: ['ali', 'ahmed', 'bilal'],
        splitType: ExpenseSplitType.equal,
      );
      expect(db.notificationsFor('ali'), isEmpty);
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.expenseUpdated),
        hasLength(1),
      );

      // B. Ahmed requests settlement -> notifies admin Ali only (not Ahmed or Bilal)
      auth.setUser(ahmed);
      final req1 = await settlementService.submitSettlementRequest(
        groupId: group.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 100,
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.settlementRequested),
        hasLength(1),
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.settlementRequested),
        isEmpty,
      );
      expect(
        db.notificationsFor('bilal').where((n) => n.notificationType == NotificationType.settlementRequested),
        isEmpty,
      );

      // C. Ali approves Ahmed's request -> notifies Ahmed once (deduplicated; Ali excluded)
      auth.setUser(ali);
      await settlementService.approveSettlementRequest(
        groupId: group.id,
        requestId: req1.id,
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.settlementApproved),
        hasLength(1),
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.settlementApproved),
        isEmpty,
      );

      // C. Ahmed submits a second request, Ali rejects -> notifies Ahmed once (Ali excluded)
      auth.setUser(ahmed);
      final req2 = await settlementService.submitSettlementRequest(
        groupId: group.id,
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 100,
      );
      auth.setUser(ali);
      await settlementService.rejectSettlementRequest(
        groupId: group.id,
        requestId: req2.id,
        reason: 'Wrong amount',
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.settlementRejected),
        hasLength(1),
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.settlementRejected),
        isEmpty,
      );

      // D. Direct settlement recorded by admin Ali (Bilal pays Ali) -> notifies Bilal (not Ali)
      await settlementService.recordSettlementAsAdmin(
        groupId: group.id,
        paidBy: 'bilal',
        receivedBy: 'ali',
        amount: 100,
      );
      expect(
        db.notificationsFor('bilal').where((n) => n.notificationType == NotificationType.settlementRecorded),
        hasLength(1),
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.settlementRecorded),
        isEmpty,
      );

      // A. Ali deletes expense -> notifies Ahmed & Bilal (not Ali)
      await expenseService.deleteExpense(
        groupId: group.id,
        expenseId: expense.id,
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.expenseDeleted),
        hasLength(1),
      );
      expect(
        db.notificationsFor('bilal').where((n) => n.notificationType == NotificationType.expenseDeleted),
        hasLength(1),
      );

      // F. Ali removes Bilal -> notifies remaining Ahmed and removed Bilal (not Ali)
      await groupService.removeMember(groupId: group.id, memberUid: 'bilal');
      db.setGroupMembers(group.id, ['ali', 'ahmed']);
      expect(
        db.notificationsFor('bilal').where((n) => n.notificationType == NotificationType.memberRemoved).first.message,
        contains('removed you'),
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.memberRemoved),
        hasLength(1),
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.memberRemoved),
        isEmpty,
      );
    });

    test('read/unread status is independent per user, streams live, marks all read, and deletes', () async {
      final group = await groupService.createGroup(
        name: 'Office Lunch',
        currencyCode: 'PKR',
      );
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'ahmed@example.com',
      );
      db.setGroupMembers(group.id, ['ali', 'ahmed']);
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'bilal@example.com',
      );
      db.setGroupMembers(group.id, ['ali', 'ahmed', 'bilal']);

      // Verify initial live unread counts
      auth.setUser(ahmed);
      expect(await notificationService.watchUnreadCount().first, 2);
      final ahmedList = await notificationService.getCurrentUserNotifications();
      expect(ahmedList, hasLength(2));

      // Mark one as read for Ahmed — Bilal's unread count must remain unchanged!
      await notificationService.markAsRead(ahmedList.first.notificationId);
      expect(await notificationService.watchUnreadCount().first, 1);
      auth.setUser(bilal);
      expect(await notificationService.watchUnreadCount().first, 1);

      // Mark all as read for Ahmed
      auth.setUser(ahmed);
      await notificationService.markAllAsRead();
      expect(await notificationService.watchUnreadCount().first, 0);

      // Bilal is still unread
      auth.setUser(bilal);
      expect(await notificationService.watchUnreadCount().first, 1);

      // Delete notification for Ahmed
      auth.setUser(ahmed);
      await notificationService.deleteNotification(ahmedList.first.notificationId);
      expect(await notificationService.getCurrentUserNotifications(), hasLength(1));
    });

    test('failed or unauthorized operations create zero notifications', () async {
      final group = await groupService.createGroup(
        name: 'Private Group',
        currencyCode: 'PKR',
      );
      await groupService.addMemberByEmail(
        groupId: group.id,
        email: 'ahmed@example.com',
      );
      db.setGroupMembers(group.id, ['ali', 'ahmed']);
      final beforeAhmed = db.notificationsFor('ahmed').length;
      final beforeAli = db.notificationsFor('ali').length;

      // Unauthorized member add attempt by Ahmed
      auth.setUser(ahmed);
      await expectLater(
        groupService.addMemberByEmail(
          groupId: group.id,
          email: 'bilal@example.com',
        ),
        throwsA(isA<GroupServiceException>()),
      );

      // Invalid expense amount by Ali
      auth.setUser(ali);
      await expectLater(
        expenseService.addExpense(
          groupId: group.id,
          title: 'Invalid',
          amount: -10,
          category: 'Food',
          paidBy: 'ali',
          participantIds: ['ali', 'ahmed'],
          splitType: ExpenseSplitType.equal,
        ),
        throwsA(isA<ExpenseServiceException>()),
      );

      expect(db.notificationsFor('ahmed').length, beforeAhmed);
      expect(db.notificationsFor('ali').length, beforeAli);
    });

    test('handles unauthenticated calls and empty history gracefully', () async {
      auth.setUser(null);
      expect(await notificationService.watchUnreadCount().first, 0);
      await expectLater(
        notificationService.getCurrentUserNotifications(),
        throwsA(isA<NotificationServiceException>()),
      );

      auth.setUser(ali);
      expect(await notificationService.getCurrentUserNotifications(), isEmpty);
      expect(await notificationService.watchCurrentUserNotifications().first, isEmpty);
    });
  });
}
