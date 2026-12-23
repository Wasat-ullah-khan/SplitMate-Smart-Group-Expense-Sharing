import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/app_notification.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/group_invitation.dart';
import 'package:splitmate/models/join_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/invitation_service.dart';
import 'package:splitmate/services/notification_service.dart';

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
      if (entry.key == 'memberIds' && v is FieldValue) {
        // Record that a memberIds arrayUnion was applied; tests also support
        // explicit requester UID tracking via db.pendingMemberAdds.
        final pending = db.pendingMemberAdds.remove(id);
        if (pending != null) {
          final current = List<String>.from(
            (next['memberIds'] as List?) ?? const [],
          );
          if (!current.contains(pending)) {
            current.add(pending);
          }
          next['memberIds'] = current;
        }
        next['memberIdsUpdateCount'] =
            ((next['memberIdsUpdateCount'] as num?)?.toInt() ?? 0) + 1;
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
    applyUpdate({for (final e in data.entries) e.key.toString(): e.value});
  }

  @override
  Future<void> delete() async => applyDelete();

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
    this.filters = const {},
  }) : _collection = collection;

  final _FakeCollection? _collection;
  _FakeCollection get collection => _collection!;
  final Map<String, Object?> filters;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _evaluateDocs() {
    var entries = collection.store.entries.toList(growable: false);
    for (final f in filters.entries) {
      entries = entries
          .where((e) => e.value[f.key] == f.value)
          .toList(growable: false);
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
    final nextFilters = Map<String, Object?>.from(filters);
    nextFilters[field.toString()] = isEqualTo;
    return _FakeQuery(collection: collection, filters: nextFilters);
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
  void update<T>(DocumentReference<T> document, T data) {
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
  final Map<String, String> pendingMemberAdds = {};
  DateTime _clock = DateTime(2026, 12, 23, 12, 0);
  Future<void> _txTail = Future<void>.value();

  DateTime nextTimestamp() {
    _clock = _clock.add(const Duration(seconds: 5));
    return _clock;
  }

  void notifyChanged(String docPath) {
    final parts = docPath.split('/');
    if (parts.length == 2) {
      collections[parts[0]]?.notifyChanged();
    } else if (parts.length == 4) {
      collections[parts[0]]
          ?.refs[parts[1]]
          ?.subcollections[parts[2]]
          ?.notifyChanged();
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
    final previous = _txTail;
    final gate = Completer<void>();
    _txTail = gate.future;
    await previous;
    try {
      final tx = _FakeTransaction();
      final result = await transactionHandler(tx);
      tx.commit();
      return result;
    } finally {
      gate.complete();
    }
  }

  List<GroupActivity> activitiesFor(String groupId) {
    final col =
        collections['groups']?.refs[groupId]?.subcollections['activities'];
    if (col == null) return const [];
    return col.store.entries
        .map((e) => GroupActivity.fromMap(e.value, activityId: e.key))
        .toList(growable: false);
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('GroupInvitation and JoinRequest models', () {
    test('GroupInvitation serializes, deserializes, and computes active/expired/revoked status', () {
      final now = DateTime(2026, 12, 23, 12, 0);
      final inv = GroupInvitation(
        invitationId: 'K7M9-P4R2',
        groupId: 'grp-1',
        groupName: 'Trip',
        inviteCode: 'K7M9-P4R2',
        createdBy: 'ali',
        createdAt: now,
        expiresAt: now.add(const Duration(days: 7)),
        isActive: true,
      );
      final map = inv.toCreateMap();
      expect(map['inviteCode'], 'K7M9-P4R2');
      expect(map['createdAt'], isA<FieldValue>());
      expect(map['expiresAt'], isA<Timestamp>());

      final parsed = GroupInvitation.fromMap(map, invitationId: inv.invitationId);
      expect(parsed.statusAt(now), InvitationStatus.active);
      expect(parsed.isValidAt(now), isTrue);
      expect(
        parsed.statusAt(now.add(const Duration(days: 8))),
        InvitationStatus.expired,
      );
      expect(parsed.copyWith(isActive: false).statusAt(now), InvitationStatus.revoked);

      final malformed = GroupInvitation.fromMap(
        {'isActive': 'yes', 'expiresAt': 'invalid'},
        invitationId: 'bad',
      );
      expect(malformed.isActive, isFalse);
      expect(malformed.expiresAt, isNull);
      expect(malformed.statusAt(now), InvitationStatus.revoked);
    });

    test('JoinRequest serializes, deserializes, and parses all statuses safely', () {
      for (final status in JoinRequestStatus.values) {
        expect(JoinRequestStatus.fromString(status.code), status);
      }
      expect(JoinRequestStatus.fromString('UNKNOWN'), JoinRequestStatus.pending);

      final req = JoinRequest(
        requestId: 'req-1',
        groupId: 'grp-1',
        groupName: 'Trip',
        requesterUid: 'ahmed',
        requesterName: 'Ahmed Raza',
        requesterEmail: 'ahmed@example.com',
      );
      final map = req.toCreateMap();
      expect(map['status'], 'PENDING');
      expect(map['requestedAt'], isA<FieldValue>());

      final parsed = JoinRequest.fromMap(
        {
          ...map,
          'status': 'REJECTED',
          'rejectionReason': 'Full group',
          'requestedAt': 'not-a-date',
        },
        requestId: 'req-1',
      );
      expect(parsed.status, JoinRequestStatus.rejected);
      expect(parsed.rejectionReason, 'Full group');
      expect(parsed.requestedAt, isNull);
    });
  });

  group('InvitationService & full integration', () {
    late _FakeFirestore db;
    late _FakeFirebaseAuth auth;
    late _FakeFirestoreService firestoreService;
    late ActivityService activityService;
    late NotificationService notificationService;
    late GroupService groupService;
    late InvitationService invitationService;
    late DateTime currentClock;

    final ali = _FakeUser(uid: 'ali', displayName: 'Ali Khan', email: 'ali@example.com');
    final ahmed = _FakeUser(uid: 'ahmed', displayName: 'Ahmed Raza', email: 'ahmed@example.com');
    final bilal = _FakeUser(uid: 'bilal', displayName: 'Bilal Shah', email: 'bilal@example.com');

    setUp(() {
      currentClock = DateTime(2026, 12, 23, 12, 0);
      db = _FakeFirestore();
      auth = _FakeFirebaseAuth(currentUser: ali);
      firestoreService = _FakeFirestoreService()
        ..profiles['ali'] = UserProfile(uid: 'ali', displayName: 'Ali Khan', email: 'ali@example.com')
        ..profiles['ahmed'] = UserProfile(uid: 'ahmed', displayName: 'Ahmed Raza', email: 'ahmed@example.com')
        ..profiles['bilal'] = UserProfile(uid: 'bilal', displayName: 'Bilal Shah', email: 'bilal@example.com');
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
      invitationService = InvitationService(
        firestore: db,
        firebaseAuth: auth,
        firestoreService: firestoreService,
        activityService: activityService,
        notificationService: notificationService,
        now: () => currentClock,
      );
    });

    test('generates unique formatted secure codes and enforces admin-only management', () async {
      final codes = {for (var i = 0; i < 40; i++) InvitationService.generateSecureCode()};
      expect(codes.length, 40);
      for (final code in codes) {
        expect(code, matches(RegExp(r'^[A-Z2-9]{4}-[A-Z2-9]{4}$')));
      }
      expect(InvitationService.normalizeCode('  k7m9 p4r2 '), 'K7M9-P4R2');

      final group = await groupService.createGroup(name: 'Skardu Trip', currencyCode: 'PKR');
      final inv1 = await invitationService.generateInvitation(groupId: group.id);
      expect(inv1.isValidAt(currentClock), isTrue);

      // Existing valid code is reused by generateInvitation
      final same = await invitationService.generateInvitation(groupId: group.id);
      expect(same.inviteCode, inv1.inviteCode);

      // Regenerate revokes old code and returns new code
      final inv2 = await invitationService.regenerateInvitation(groupId: group.id);
      expect(inv2.inviteCode, isNot(inv1.inviteCode));
      auth.setUser(ahmed);
      await expectLater(
        invitationService.validateInvitationCode(inv1.inviteCode),
        throwsA(isA<InvitationServiceException>()),
      );

      // Non-admin cannot regenerate or revoke
      await expectLater(
        invitationService.regenerateInvitation(groupId: group.id),
        throwsA(isA<InvitationServiceException>()),
      );
      await expectLater(
        invitationService.revokeInvitation(groupId: group.id),
        throwsA(isA<InvitationServiceException>()),
      );

      // Admin revokes code -> code is rejected
      auth.setUser(ali);
      await invitationService.revokeInvitation(groupId: group.id);
      auth.setUser(ahmed);
      await expectLater(
        invitationService.validateInvitationCode(inv2.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('revoked'),
          ),
        ),
      );
    });

    test('rejects invalid and expired codes and existing group members', () async {
      final group = await groupService.createGroup(name: 'Dinner Club', currencyCode: 'PKR');
      final inv = await invitationService.generateInvitation(
        groupId: group.id,
        expiry: const Duration(days: 2),
      );

      // Creator is already a member
      await expectLater(
        invitationService.validateInvitationCode(inv.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('already a member'),
          ),
        ),
      );

      // Invalid code
      auth.setUser(ahmed);
      await expectLater(
        invitationService.validateInvitationCode('ZZZZ-ZZZZ'),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('invalid'),
          ),
        ),
      );

      // Advance clock past expiry
      currentClock = currentClock.add(const Duration(days: 3));
      await expectLater(
        invitationService.validateInvitationCode(inv.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('expired'),
          ),
        ),
      );
    });

    test('complete join request lifecycle: submit, duplicate block, reject, resubmit, approve, activity, notifications', () async {
      final group = await groupService.createGroup(name: 'Naran Trip', currencyCode: 'PKR');
      final inv = await invitationService.generateInvitation(groupId: group.id);

      // Ahmed submits request -> notifies admin Ali, records JOIN_REQUESTED
      auth.setUser(ahmed);
      final req1 = await invitationService.submitJoinRequest(inv.inviteCode);
      expect(req1.status, JoinRequestStatus.pending);
      expect(
        (db.collections['groups']!.store[group.id]!['memberIds'] as List),
        isNot(contains('ahmed')),
      );
      expect(
        db.notificationsFor('ali').where((n) => n.notificationType == NotificationType.joinRequested),
        hasLength(1),
      );
      expect(db.notificationsFor('ahmed'), isEmpty);

      // Duplicate pending request blocked
      await expectLater(
        invitationService.submitJoinRequest(inv.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('pending'),
          ),
        ),
      );

      // Requester cannot approve own request
      await expectLater(
        invitationService.approveJoinRequest(groupId: group.id, requestId: req1.requestId),
        throwsA(isA<InvitationServiceException>()),
      );

      // Admin rejects req1 -> history preserved, no membership change, notifies Ahmed
      auth.setUser(ali);
      await invitationService.rejectJoinRequest(
        groupId: group.id,
        requestId: req1.requestId,
        reason: 'Please confirm your email',
      );
      expect(
        (db.collections['groups']!.store[group.id]!['memberIds'] as List),
        isNot(contains('ahmed')),
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.joinRequestRejected),
        hasLength(1),
      );

      // Rejected user can resubmit while code is still valid
      auth.setUser(ahmed);
      final req2 = await invitationService.submitJoinRequest(inv.inviteCode);
      expect(req2.requestId, isNot(req1.requestId));

      // Admin approves req2 -> adds Ahmed once, records JOIN_REQUEST_APPROVED, notifies Ahmed
      auth.setUser(ali);
      db.pendingMemberAdds[group.id] = 'ahmed';
      await invitationService.approveJoinRequest(groupId: group.id, requestId: req2.requestId);
      expect(
        (db.collections['groups']!.store[group.id]!['memberIds'] as List),
        contains('ahmed'),
      );
      expect(
        db.notificationsFor('ahmed').where((n) => n.notificationType == NotificationType.joinRequestApproved),
        hasLength(1),
      );
      expect(
        db.activitiesFor(group.id).map((a) => a.actionType),
        containsAll([
          ActivityActionType.joinRequested,
          ActivityActionType.joinRequestRejected,
          ActivityActionType.joinRequestApproved,
        ]),
      );

      // Repeated approval rejected
      await expectLater(
        invitationService.approveJoinRequest(groupId: group.id, requestId: req2.requestId),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('already been approved'),
          ),
        ),
      );

      // Full history preserved (both req1 rejected and req2 approved)
      final allRequests = await invitationService.getGroupJoinRequests(group.id);
      expect(allRequests, hasLength(2));

      // Unauthorized user (Bilal) cannot review requests
      auth.setUser(bilal);
      await expectLater(
        invitationService.rejectJoinRequest(groupId: group.id, requestId: req2.requestId),
        throwsA(isA<InvitationServiceException>()),
      );
    });

    test('concurrent submissions by same user create only one pending request, activity, and notification', () async {
      final group = await groupService.createGroup(
        name: 'Swat Valley',
        currencyCode: 'PKR',
      );
      final inv = await invitationService.generateInvitation(groupId: group.id);

      auth.setUser(ahmed);

      final results = await Future.wait<Object>([
        invitationService
            .submitJoinRequest(inv.inviteCode)
            .then<Object>((r) => r, onError: (Object e) => e),
        invitationService
            .submitJoinRequest(inv.inviteCode)
            .then<Object>((r) => r, onError: (Object e) => e),
      ]);

      final successes = results.whereType<JoinRequest>().toList();
      final failures = results.whereType<InvitationServiceException>().toList();

      expect(successes, hasLength(1));
      expect(failures, hasLength(1));
      expect(failures.single.message.toLowerCase(), contains('pending'));

      final reqCol = db
          .collections['groups']
          ?.refs[group.id]
          ?.subcollections[InvitationService.joinRequestsSubcollection];
      expect(reqCol?.store, hasLength(1));
      expect(
        JoinRequest.fromMap(
          reqCol!.store.values.single,
          requestId: reqCol.store.keys.single,
          groupId: group.id,
        ).status,
        JoinRequestStatus.pending,
      );

      final lockCol = db
          .collections['groups']
          ?.refs[group.id]
          ?.subcollections[InvitationService.pendingJoinRequestsSubcollection];
      expect(lockCol?.store.keys, contains('ahmed'));
      expect(lockCol?.store, hasLength(1));

      expect(
        db
            .activitiesFor(group.id)
            .where((a) => a.actionType == ActivityActionType.joinRequested),
        hasLength(1),
      );
      expect(
        db
            .notificationsFor('ali')
            .where((n) => n.notificationType == NotificationType.joinRequested),
        hasLength(1),
      );
    });

    test('rejected user can resubmit while preserving previous rejected request history and ID', () async {
      final group = await groupService.createGroup(
        name: 'Murree Weekend',
        currencyCode: 'PKR',
      );
      final inv = await invitationService.generateInvitation(groupId: group.id);

      // Valid submission creates pending request + lock
      auth.setUser(ahmed);
      final first = await invitationService.submitJoinRequest(inv.inviteCode);
      expect(first.status, JoinRequestStatus.pending);

      // Admin rejects first request -> lock cleared, history kept
      auth.setUser(ali);
      await invitationService.rejectJoinRequest(
        groupId: group.id,
        requestId: first.requestId,
        reason: 'Try again later',
      );

      final lockCol = db
          .collections['groups']
          ?.refs[group.id]
          ?.subcollections[InvitationService.pendingJoinRequestsSubcollection];
      expect(lockCol?.store.containsKey('ahmed') ?? false, isFalse);

      // Rejected user submits a new request with a valid code
      auth.setUser(ahmed);
      final second = await invitationService.submitJoinRequest(inv.inviteCode);
      expect(second.requestId, isNot(first.requestId));
      expect(second.status, JoinRequestStatus.pending);

      // Admin sees both records in history with original IDs preserved
      auth.setUser(ali);
      final history = await invitationService.getGroupJoinRequests(group.id);
      expect(history, hasLength(2));
      final oldRecord =
          history.firstWhere((r) => r.requestId == first.requestId);
      final newRecord =
          history.firstWhere((r) => r.requestId == second.requestId);
      expect(oldRecord.status, JoinRequestStatus.rejected);
      expect(oldRecord.rejectionReason, 'Try again later');
      expect(newRecord.status, JoinRequestStatus.pending);
    });

    test('atomic submission rejects revoked and expired codes with zero side effects', () async {
      final group = await groupService.createGroup(
        name: 'Chitral Tour',
        currencyCode: 'PKR',
      );
      final inv = await invitationService.generateInvitation(
        groupId: group.id,
        expiry: const Duration(days: 2),
      );

      // Pre-validate succeeds while active
      auth.setUser(ahmed);
      final preview = await invitationService.validateInvitationCode(inv.inviteCode);
      expect(preview.group.id, group.id);

      // Admin revokes code before submission executes
      auth.setUser(ali);
      await invitationService.revokeInvitation(groupId: group.id);

      auth.setUser(ahmed);
      await expectLater(
        invitationService.submitJoinRequest(inv.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('revoked'),
          ),
        ),
      );

      // Zero request, lock, activity, or notification side effects
      final reqCol = db
          .collections['groups']
          ?.refs[group.id]
          ?.subcollections[InvitationService.joinRequestsSubcollection];
      final lockCol = db
          .collections['groups']
          ?.refs[group.id]
          ?.subcollections[InvitationService.pendingJoinRequestsSubcollection];
      expect(reqCol?.store ?? const {}, isEmpty);
      expect(lockCol?.store ?? const {}, isEmpty);
      expect(
        db
            .activitiesFor(group.id)
            .where((a) => a.actionType == ActivityActionType.joinRequested),
        isEmpty,
      );
      expect(
        db
            .notificationsFor('ali')
            .where((n) => n.notificationType == NotificationType.joinRequested),
        isEmpty,
      );

      // Admin generates a new code, then clock advances past expiry before submission
      auth.setUser(ali);
      final expInv = await invitationService.generateInvitation(
        groupId: group.id,
        expiry: const Duration(days: 1),
      );
      currentClock = currentClock.add(const Duration(days: 2));

      auth.setUser(ahmed);
      await expectLater(
        invitationService.submitJoinRequest(expInv.inviteCode),
        throwsA(
          predicate<InvitationServiceException>(
            (e) => e.message.toLowerCase().contains('expired'),
          ),
        ),
      );

      expect(reqCol?.store ?? const {}, isEmpty);
      expect(lockCol?.store ?? const {}, isEmpty);
      expect(
        db
            .activitiesFor(group.id)
            .where((a) => a.actionType == ActivityActionType.joinRequested),
        isEmpty,
      );
      expect(
        db
            .notificationsFor('ali')
            .where((n) => n.notificationType == NotificationType.joinRequested),
        isEmpty,
      );
    });
  });
}
