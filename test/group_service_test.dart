import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/models/group.dart';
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

  void setCurrentUser(User? user) {
    _currentUser = user;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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

class _FakeQueryDocumentSnapshot
    implements QueryDocumentSnapshot<Map<String, dynamic>> {
  _FakeQueryDocumentSnapshot({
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

class _FakeDocumentReference
    implements DocumentReference<Map<String, dynamic>> {
  _FakeDocumentReference({
    required this.id,
    required _FakeCollectionReference parentCollection,
  }) : _parentCollection = parentCollection;

  @override
  final String id;

  final _FakeCollectionReference _parentCollection;

  FirebaseException? errorOnGet;
  FirebaseException? errorOnSet;
  FirebaseException? errorOnUpdate;
  FirebaseException? errorOnDelete;
  Map<String, dynamic>? lastSetData;
  Map<String, dynamic>? lastUpdateData;
  int deleteCallCount = 0;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    if (errorOnGet != null) throw errorOnGet!;
    return _FakeDocumentSnapshot(id: id, data: _parentCollection.store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    if (errorOnSet != null) throw errorOnSet!;
    lastSetData = Map<String, dynamic>.from(data);
    _parentCollection.store[id] = Map<String, dynamic>.from(data);
    _parentCollection.notifyListeners();
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    if (errorOnUpdate != null) throw errorOnUpdate!;
    if (!_parentCollection.store.containsKey(id)) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
    }
    final mapped = <String, dynamic>{
      for (final entry in data.entries) entry.key.toString(): entry.value,
    };
    lastUpdateData = mapped;
    _parentCollection.store[id] = {..._parentCollection.store[id]!, ...mapped};
    _parentCollection.notifyListeners();
  }

  @override
  Future<void> delete() async {
    if (errorOnDelete != null) throw errorOnDelete!;
    deleteCallCount++;
    _parentCollection.store.remove(id);
    _parentCollection.notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuery implements Query<Map<String, dynamic>> {
  _FakeQuery({
    required this.collection,
    required this.memberFilter,
  });

  final _FakeCollectionReference collection;
  final String memberFilter;

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _matchingDocs() {
    return collection.store.entries
        .where((entry) {
          final members = entry.value['memberIds'];
          return members is List && members.contains(memberFilter);
        })
        .map(
          (entry) => _FakeQueryDocumentSnapshot(
            id: entry.key,
            data: entry.value,
          ),
        )
        .toList(growable: false);
  }

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    if (collection.errorOnQuery != null) throw collection.errorOnQuery!;
    return _FakeQuerySnapshot(_matchingDocs());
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
        controller.add(_FakeQuerySnapshot(_matchingDocs()));
      }
    }

    collection._listeners.add(emit);
    Future<void>.microtask(emit);
    controller.onCancel = () {
      collection._listeners.remove(emit);
    };
    return controller.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCollectionReference
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, _FakeDocumentReference> refs = {};
  final List<void Function()> _listeners = [];
  int _nextId = 1;
  FirebaseException? errorOnQuery;

  void notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final docId = path ?? 'group-${_nextId++}';
    return refs.putIfAbsent(
      docId,
      () => _FakeDocumentReference(id: docId, parentCollection: this),
    );
  }

  _FakeDocumentReference fakeDoc(String id) =>
      doc(id) as _FakeDocumentReference;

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
    return _FakeQuery(
      collection: this,
      memberFilter: arrayContains as String,
    );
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

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _FakeFirebaseFirestore fakeDb;
  late _FakeFirebaseAuth fakeAuth;
  late GroupService service;

  setUp(() {
    fakeDb = _FakeFirebaseFirestore();
    fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser(uid: 'user-1'));
    service = GroupService(firestore: fakeDb, firebaseAuth: fakeAuth);
  });

  group('GroupService.createGroup', () {
    test('creates group with trimmed fields, uppercase currency, and creator as first member',
        () async {
      final group = await service.createGroup(
        name: '  Northern Trip  ',
        description: '  Hunza and Skardu expenses  ',
        currencyCode: 'usd',
      );

      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      final stored = col.store[group.id];
      expect(stored, isNotNull);
      expect(stored!['id'], group.id);
      expect(stored['name'], 'Northern Trip');
      expect(stored['description'], 'Hunza and Skardu expenses');
      expect(stored['currencyCode'], 'USD');
      expect(stored['createdBy'], 'user-1');
      expect(stored['memberIds'], ['user-1']);
      expect(stored['createdAt'], FieldValue.serverTimestamp());
      expect(stored['updatedAt'], FieldValue.serverTimestamp());
    });

    test('rejects empty or whitespace-only group name', () async {
      expect(
        () => service.createGroup(name: '   ', currencyCode: 'PKR'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'Please enter a group name.',
          ),
        ),
      );
    });

    test('rejects unauthenticated requests', () async {
      fakeAuth.setCurrentUser(null);
      expect(
        () => service.createGroup(name: 'Trip', currencyCode: 'PKR'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.code,
            'code',
            'unauthenticated',
          ),
        ),
      );
    });

    test('maps Firestore errors to GroupServiceException', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.fakeDoc('group-1').errorOnSet = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'permission-denied',
      );

      expect(
        () => service.createGroup(name: 'Roommates', currencyCode: 'PKR'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );
    });
  });

  group('GroupService.getUserGroups', () {
    test('returns only groups where current user UID is in memberIds', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.store['g1'] = {
        'id': 'g1',
        'name': 'User 1 Group',
        'description': '',
        'currencyCode': 'PKR',
        'createdBy': 'user-1',
        'memberIds': ['user-1', 'user-2'],
        'createdAt': Timestamp.fromDate(DateTime(2026, 6, 1)),
        'updatedAt': Timestamp.fromDate(DateTime(2026, 6, 2)),
      };
      col.store['g2'] = {
        'id': 'g2',
        'name': 'Shared Group',
        'description': 'Dinner',
        'currencyCode': 'EUR',
        'createdBy': 'user-2',
        'memberIds': ['user-2', 'user-1'],
        'createdAt': Timestamp.fromDate(DateTime(2026, 6, 3)),
        'updatedAt': Timestamp.fromDate(DateTime(2026, 6, 4)),
      };
      col.store['g3'] = {
        'id': 'g3',
        'name': 'Other People Group',
        'description': '',
        'currencyCode': 'USD',
        'createdBy': 'user-3',
        'memberIds': ['user-3'],
      };

      final groups = await service.getUserGroups();
      expect(groups.length, 2);
      expect(groups.map((g) => g.id).toList(), ['g2', 'g1']);
    });

    test('handles Firestore query errors', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.errorOnQuery = FirebaseException(
        plugin: 'cloud_firestore',
        code: 'unavailable',
      );

      expect(
        () => service.getUserGroups(),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.code,
            'code',
            'unavailable',
          ),
        ),
      );
    });
  });

  group('GroupService.updateGroup', () {
    test('updates editable fields for creator without changing createdBy or memberIds',
        () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.store['g1'] = {
        'id': 'g1',
        'name': 'Old Name',
        'description': 'Old desc',
        'currencyCode': 'PKR',
        'createdBy': 'user-1',
        'memberIds': ['user-1', 'user-2'],
      };

      final updated = await service.updateGroup(
        groupId: 'g1',
        name: '  New Name  ',
        description: '  New desc  ',
        currencyCode: 'gbp',
      );

      expect(updated.name, 'New Name');
      expect(updated.description, 'New desc');
      expect(updated.currencyCode, 'GBP');
      expect(updated.createdBy, 'user-1');
      expect(updated.memberIds, ['user-1', 'user-2']);

      final doc = col.fakeDoc('g1');
      expect(doc.lastUpdateData!['updatedAt'], FieldValue.serverTimestamp());
      expect(doc.lastUpdateData!.containsKey('createdBy'), isFalse);
      expect(doc.lastUpdateData!.containsKey('memberIds'), isFalse);
    });

    test('rejects update by non-creator', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.store['g1'] = {
        'id': 'g1',
        'name': 'Team Lunch',
        'description': '',
        'currencyCode': 'PKR',
        'createdBy': 'user-2',
        'memberIds': ['user-2', 'user-1'],
      };

      expect(
        () => service.updateGroup(
          groupId: 'g1',
          name: 'Hacked',
          currencyCode: 'USD',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'Only the group creator can edit this group.',
          ),
        ),
      );
    });
  });

  group('GroupService.deleteGroup', () {
    test('deletes group document when called by creator', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.store['g1'] = {
        'id': 'g1',
        'name': 'Temp Group',
        'description': '',
        'currencyCode': 'PKR',
        'createdBy': 'user-1',
        'memberIds': ['user-1'],
      };

      await service.deleteGroup('g1');
      expect(col.store.containsKey('g1'), isFalse);
      expect(col.fakeDoc('g1').deleteCallCount, 1);
    });

    test('rejects deletion by non-creator', () async {
      final col = fakeDb.fakeCollection(GroupService.groupsCollection);
      col.store['g1'] = {
        'id': 'g1',
        'name': 'Protected Group',
        'description': '',
        'currencyCode': 'PKR',
        'createdBy': 'user-2',
        'memberIds': ['user-2', 'user-1'],
      };

      expect(
        () => service.deleteGroup('g1'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'Only the group creator can delete this group.',
          ),
        ),
      );
      expect(col.store.containsKey('g1'), isTrue);
    });
  });

  group('Group.fromMap', () {
    test('safely handles missing optional fields and uses document id', () {
      final group = Group.fromMap(
        const {
          'id': 'wrong-id',
          'name': 'Hostel',
          'createdBy': 'u1',
        },
        id: 'real-doc-id',
      );

      expect(group.id, 'real-doc-id');
      expect(group.name, 'Hostel');
      expect(group.description, '');
      expect(group.currencyCode, 'PKR');
      expect(group.memberIds, isEmpty);
      expect(group.createdAt, isNull);
    });
  });
}
