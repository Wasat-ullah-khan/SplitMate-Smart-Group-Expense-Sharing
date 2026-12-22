import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/services/firestore_service.dart';

class _FakeDocumentSnapshot implements DocumentSnapshot<Map<String, dynamic>> {
  _FakeDocumentSnapshot({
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

class _FakeDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocumentReference({
    required this.id,
    required this.store,
    required this.controller,
  });

  @override
  final String id;

  final Map<String, Map<String, dynamic>> store;
  final StreamController<DocumentSnapshot<Map<String, dynamic>>> controller;

  FirebaseException? errorOnGet;
  FirebaseException? errorOnSet;
  FirebaseException? errorOnUpdate;
  int setCallCount = 0;
  int updateCallCount = 0;
  Map<String, dynamic>? lastSetData;
  Map<String, dynamic>? lastUpdateData;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    if (errorOnGet != null) throw errorOnGet!;
    return _FakeDocumentSnapshot(id: id, data: store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (errorOnSet != null) throw errorOnSet!;
    setCallCount++;
    lastSetData = Map<String, dynamic>.from(data);
    store[id] = Map<String, dynamic>.from(data);
    controller.add(_FakeDocumentSnapshot(id: id, data: store[id]));
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (errorOnUpdate != null) throw errorOnUpdate!;
    if (!store.containsKey(id)) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
    }
    updateCallCount++;
    final mapped = <String, dynamic>{
      for (final entry in data.entries) entry.key.toString(): entry.value,
    };
    lastUpdateData = mapped;
    store[id] = {...store[id]!, ...mapped};
    controller.add(_FakeDocumentSnapshot(id: id, data: store[id]));
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, _FakeDocumentReference> refs = {};
  final Map<String, StreamController<DocumentSnapshot<Map<String, dynamic>>>>
      controllers = {};

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final docId = path ?? 'auto-id';
    final controller = controllers.putIfAbsent(
      docId,
      () => StreamController<DocumentSnapshot<Map<String, dynamic>>>.broadcast(),
    );
    return refs.putIfAbsent(
      docId,
      () => _FakeDocumentReference(
        id: docId,
        store: store,
        controller: controller,
      ),
    );
  }

  _FakeDocumentReference fakeDoc(String id) => doc(id) as _FakeDocumentReference;

  Future<void> dispose() async {
    for (final controller in controllers.values) {
      await controller.close();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseFirestore implements FirebaseFirestore {
  final Map<String, _FakeCollectionReference> collections = {};

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return collections.putIfAbsent(
      collectionPath,
      _FakeCollectionReference.new,
    );
  }

  _FakeCollectionReference fakeCollection(String path) =>
      collection(path) as _FakeCollectionReference;

  Future<void> dispose() async {
    for (final col in collections.values) {
      await col.dispose();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirebaseFirestore fakeDb;
  late FirestoreService service;

  setUp(() {
    fakeDb = _FakeFirebaseFirestore();
    service = FirestoreService(firestore: fakeDb);
  });

  tearDown(() async {
    await fakeDb.dispose();
  });

  group('FirestoreService.createUserProfile', () {
    test('creates user profile document at users/{uid} with server timestamps',
        () async {
      await service.createUserProfile(
        uid: 'user-123',
        displayName: '  Sara Ahmed  ',
        email: '  Sara.Ahmed@Example.COM  ',
      );

      final users = fakeDb.fakeCollection(FirestoreService.usersCollection);
      final data = users.store['user-123'];
      expect(data, isNotNull);
      expect(data!['uid'], 'user-123');
      expect(data['displayName'], 'Sara Ahmed');
      expect(data['email'], 'sara.ahmed@example.com');
      expect(data['createdAt'], FieldValue.serverTimestamp());
      expect(data['updatedAt'], FieldValue.serverTimestamp());
      expect(data.containsKey('password'), isFalse);
    });

    test('does not overwrite or duplicate an existing profile document',
        () async {
      await service.createUserProfile(
        uid: 'user-123',
        displayName: 'Sara Ahmed',
        email: 'sara@example.com',
      );

      await service.createUserProfile(
        uid: 'user-123',
        displayName: 'Different Name',
        email: 'other@example.com',
      );

      final doc = fakeDb
          .fakeCollection(FirestoreService.usersCollection)
          .fakeDoc('user-123');
      expect(doc.setCallCount, 1);
      expect(doc.store['user-123']!['displayName'], 'Sara Ahmed');
      expect(doc.store['user-123']!['email'], 'sara@example.com');
    });

    test('throws FirestoreServiceException for empty uid', () async {
      expect(
        () => service.createUserProfile(
          uid: '   ',
          displayName: 'Sara',
          email: 'sara@example.com',
        ),
        throwsA(isA<FirestoreServiceException>()),
      );
    });

    test('maps FirebaseException into FirestoreServiceException', () async {
      final doc = fakeDb
          .fakeCollection(FirestoreService.usersCollection)
          .fakeDoc('user-123');
      doc.errorOnSet = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      expect(
        () => service.createUserProfile(
          uid: 'user-123',
          displayName: 'Sara',
          email: 'sara@example.com',
        ),
        throwsA(
          isA<FirestoreServiceException>().having(
            (e) => e.message,
            'message',
            'You do not have permission to access this profile.',
          ),
        ),
      );
    });
  });

  group('FirestoreService.getUserProfile', () {
    test('returns parsed UserProfile when document exists', () async {
      final created = DateTime(2026, 5, 1, 10, 30);
      final updated = DateTime(2026, 5, 2, 12, 0);
      fakeDb.fakeCollection(FirestoreService.usersCollection).store['u1'] = {
        'uid': 'u1',
        'displayName': 'Ali Khan',
        'email': 'ali@example.com',
        'createdAt': Timestamp.fromDate(created),
        'updatedAt': Timestamp.fromDate(updated),
      };

      final profile = await service.getUserProfile('u1');
      expect(profile, isNotNull);
      expect(profile!.uid, 'u1');
      expect(profile.displayName, 'Ali Khan');
      expect(profile.email, 'ali@example.com');
      expect(profile.createdAt, created);
      expect(profile.updatedAt, updated);
    });

    test('returns null when document does not exist', () async {
      final profile = await service.getUserProfile('missing-user');
      expect(profile, isNull);
    });
  });

  group('FirestoreService.updateUserProfile', () {
    test('updates editable fields and refreshes updatedAt server timestamp',
        () async {
      final created = Timestamp.fromDate(DateTime(2026, 5, 1));
      final users = fakeDb.fakeCollection(FirestoreService.usersCollection);
      users.store['u1'] = {
        'uid': 'u1',
        'displayName': 'Ali Khan',
        'email': 'ali@example.com',
        'createdAt': created,
        'updatedAt': created,
      };

      await service.updateUserProfile(
        uid: 'u1',
        displayName: '  Ali M. Khan  ',
        email: '  Ali.New@Example.COM ',
      );

      final doc = users.fakeDoc('u1');
      expect(doc.updateCallCount, 1);
      expect(doc.lastUpdateData!['displayName'], 'Ali M. Khan');
      expect(doc.lastUpdateData!['email'], 'ali.new@example.com');
      expect(doc.lastUpdateData!['updatedAt'], FieldValue.serverTimestamp());
      expect(doc.lastUpdateData!.containsKey('createdAt'), isFalse);
      expect(users.store['u1']!['createdAt'], created);
    });

    test('skips Firestore write when no editable fields are supplied', () async {
      final doc =
          fakeDb.fakeCollection(FirestoreService.usersCollection).fakeDoc('u1');
      await service.updateUserProfile(uid: 'u1');
      expect(doc.updateCallCount, 0);
    });
  });

  group('FirestoreService.watchUserProfile', () {
    test('emits updated UserProfile snapshots and null when missing', () async {
      final doc =
          fakeDb.fakeCollection(FirestoreService.usersCollection).fakeDoc('u1');
      final stream = service.watchUserProfile('u1');
      final events = <Object?>[];
      final subscription = stream.listen(events.add);

      doc.controller.add(_FakeDocumentSnapshot(id: 'u1', data: null));
      doc.controller.add(
        _FakeDocumentSnapshot(
          id: 'u1',
          data: {
            'uid': 'u1',
            'displayName': 'Sara Ahmed',
            'email': 'sara@example.com',
          },
        ),
      );

      await Future<void>.delayed(Duration.zero);
      await subscription.cancel();

      expect(events.length, 2);
      expect(events[0], isNull);
      expect(events[1], isNotNull);
    });
  });
}
