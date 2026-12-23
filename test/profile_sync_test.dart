import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';

class _TestUser implements User {
  _TestUser({
    required this.uid,
    this.email,
    this.displayName,
  });

  @override
  final String uid;

  @override
  final String? email;

  @override
  final String? displayName;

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

class _FakeUserDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeUserDocRef({
    required this.id,
    required this.store,
    required this.setCounts,
  });

  @override
  final String id;

  final Map<String, Map<String, dynamic>> store;
  final Map<String, int> setCounts;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id: id, data: store[id]);
  }

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    setCounts[id] = (setCounts[id] ?? 0) + 1;
    store[id] = Map<String, dynamic>.from(data);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUsersQuery implements Query<Map<String, dynamic>> {
  _FakeUsersQuery({
    required this.store,
    required this.emailFilter,
  });

  final Map<String, Map<String, dynamic>> store;
  final String emailFilter;

  @override
  Query<Map<String, dynamic>> limit(int limit) => this;

  @override
  Future<QuerySnapshot<Map<String, dynamic>>> get([GetOptions? options]) async {
    final docs = store.entries
        .where((e) => e.value['email'] == emailFilter)
        .map((e) => _FakeQueryDocSnapshot(id: e.key, data: e.value))
        .toList(growable: false);
    return _FakeQuerySnapshot(docs);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeUsersCollection
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, int> setCounts = {};

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'auto-${store.length + 1}';
    return _FakeUserDocRef(id: id, store: store, setCounts: setCounts);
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
    return _FakeUsersQuery(
      store: store,
      emailFilter: isEqualTo as String? ?? '',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeGroupDocRef({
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
  Future<void> update(Map<Object, Object?> data) async {
    final existing = Map<String, dynamic>.from(store[id] ?? const {});
    for (final entry in data.entries) {
      final key = entry.key.toString();
      final value = entry.value;
      if (key == 'memberIds' && value is FieldValue) {
        // Apply arrayUnion simulation by reading test field helper below.
      } else {
        existing[key] = value;
      }
    }
    store[id] = existing;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeGroupsCollection
    implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'g-1';
    return _FakeGroupDocRef(id: id, store: store);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestore implements FirebaseFirestore {
  final users = _FakeUsersCollection();
  final groups = _FakeGroupsCollection();

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    if (collectionPath == FirestoreService.usersCollection) return users;
    if (collectionPath == GroupService.groupsCollection) return groups;
    throw UnimplementedError('Unexpected collection: $collectionPath');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuth implements FirebaseAuth {
  _FakeAuth({User? currentUser}) : _currentUser = currentUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;

  @override
  User? get currentUser => _currentUser;

  @override
  Stream<User?> authStateChanges() => _controller.stream;

  void setUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  void dispose() => _controller.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;
  int signOutCalls = 0;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

  @override
  User? get currentUser => _currentUser;

  void emitUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Future<User?> signInWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    final user = _TestUser(
      uid: 'legacy-1',
      email: email,
      displayName: 'Legacy User',
    );
    emitUser(user);
    return user;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    emitUser(null);
  }

  void dispose() => _controller.close();
}

void main() {
  late _FakeFirestore fakeDb;
  late FirestoreService firestoreService;

  setUp(() {
    fakeDb = _FakeFirestore();
    firestoreService = FirestoreService(firestore: fakeDb);
  });

  group('FirestoreService.ensureUserProfileExists', () {
    test('1 & 6. existing profile is returned without overwriting', () async {
      fakeDb.users.store['u1'] = {
        'uid': 'u1',
        'displayName': 'Existing Custom Name',
        'email': 'existing@example.com',
      };
      final user = _TestUser(
        uid: 'u1',
        displayName: 'New Auth Name',
        email: 'changed@example.com',
      );

      final profile = await firestoreService.ensureUserProfileExists(user: user);

      expect(profile.uid, 'u1');
      expect(profile.displayName, 'Existing Custom Name');
      expect(profile.email, 'existing@example.com');
      expect(fakeDb.users.setCounts['u1'], isNull);
    });

    test('2. missing profile for existing Auth user is created with timestamps and no password', () async {
      final user = _TestUser(
        uid: 'legacy-1',
        displayName: 'Legacy User',
        email: '  Legacy@Example.COM  ',
      );

      final profile = await firestoreService.ensureUserProfileExists(user: user);

      expect(profile.uid, 'legacy-1');
      expect(profile.displayName, 'Legacy User');
      expect(profile.email, 'legacy@example.com');

      final stored = fakeDb.users.store['legacy-1']!;
      expect(stored['uid'], 'legacy-1');
      expect(stored['displayName'], 'Legacy User');
      expect(stored['email'], 'legacy@example.com');
      expect(stored.containsKey('password'), isFalse);
      expect(stored['createdAt'], isA<FieldValue>());
      expect(stored['updatedAt'], isA<FieldValue>());
    });

    test('3. missing display name is stored safely as empty string without inventing a name', () async {
      final user = _TestUser(
        uid: 'no-name',
        displayName: null,
        email: 'noname@example.com',
      );

      final profile = await firestoreService.ensureUserProfileExists(user: user);

      expect(profile.displayName, isEmpty);
      expect(profile.email, 'noname@example.com');
    });

    test('4. missing email is stored safely as empty string', () async {
      final user = _TestUser(
        uid: 'no-email',
        displayName: 'No Email User',
        email: null,
      );

      final profile = await firestoreService.ensureUserProfileExists(user: user);

      expect(profile.displayName, 'No Email User');
      expect(profile.email, isEmpty);
    });

    test('5. repeated synchronization does not duplicate or overwrite profile', () async {
      final user = _TestUser(
        uid: 'u-repeat',
        displayName: 'Repeat User',
        email: 'repeat@example.com',
      );

      await firestoreService.ensureUserProfileExists(user: user);
      await firestoreService.ensureUserProfileExists(user: user);
      await firestoreService.ensureUserProfileExists(user: user);

      expect(fakeDb.users.setCounts['u-repeat'], 1);
      expect(fakeDb.users.store.length, 1);
    });

    test('7. registration flow uses fallbackDisplayName when auth displayName is empty', () async {
      final user = _TestUser(
        uid: 'new-user',
        displayName: '',
        email: 'NEW@EXAMPLE.COM',
      );

      final profile = await firestoreService.ensureUserProfileExists(
        user: user,
        fallbackDisplayName: 'Sara Ahmed',
        fallbackEmail: 'new@example.com',
      );

      expect(profile.displayName, 'Sara Ahmed');
      expect(profile.email, 'new@example.com');
    });

    test('9. synchronized legacy account can be found via normalized findUserByEmail', () async {
      final legacyUser = _TestUser(
        uid: 'legacy-find',
        displayName: 'Tariq Ali',
        email: 'Tariq@Example.COM',
      );

      await firestoreService.ensureUserProfileExists(user: legacyUser);

      final found = await firestoreService.findUserByEmail('  tariq@example.com ');
      expect(found, isNotNull);
      expect(found!.uid, 'legacy-find');
      expect(found.displayName, 'Tariq Ali');
      expect(found.email, 'tariq@example.com');
    });

    test('10 & 11. GroupService.addMemberByEmail finds synced legacy account and rejects unknown email', () async {
      final creator = _TestUser(
        uid: 'creator-1',
        displayName: 'Creator',
        email: 'creator@example.com',
      );
      final legacyUser = _TestUser(
        uid: 'legacy-2',
        displayName: 'Legacy Friend',
        email: 'Friend@Example.COM',
      );

      await firestoreService.ensureUserProfileExists(user: creator);
      await firestoreService.ensureUserProfileExists(user: legacyUser);

      final group = const Group(
        id: 'g1',
        name: 'Trip',
        currencyCode: 'PKR',
        createdBy: 'creator-1',
        memberIds: ['creator-1'],
      );
      fakeDb.groups.store['g1'] = {
        'id': group.id,
        'name': group.name,
        'description': '',
        'currencyCode': group.currencyCode,
        'createdBy': group.createdBy,
        'memberIds': List<String>.from(group.memberIds),
      };

      final fakeAuth = _FakeAuth(currentUser: creator);
      final groupService = GroupService(
        firestore: fakeDb,
        firebaseAuth: fakeAuth,
        firestoreService: firestoreService,
      );

      final added = await groupService.addMemberByEmail(
        groupId: 'g1',
        email: '  FRIEND@example.com  ',
      );
      expect(added.uid, 'legacy-2');
      expect(added.email, 'friend@example.com');

      expect(
        () => groupService.addMemberByEmail(
          groupId: 'g1',
          email: 'nobody@example.com',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'No SplitMate account found with this email.',
          ),
        ),
      );

      fakeAuth.dispose();
    });
  });

  group('AuthGate automatic session synchronization', () {
    testWidgets('8. restored authenticated session automatically creates missing Firestore profile', (
      tester,
    ) async {
      final legacyUser = _TestUser(
        uid: 'restored-1',
        displayName: 'Restored User',
        email: 'Restored@Example.COM',
      );
      final authService = _FakeAuthService(initialUser: legacyUser);

      await tester.pumpWidget(
        SplitMateApp(
          authService: authService,
          firestoreService: firestoreService,
        ),
      );
      await tester.pumpAndSettle();

      expect(fakeDb.users.store.containsKey('restored-1'), isTrue);
      expect(fakeDb.users.store['restored-1']!['email'], 'restored@example.com');
      expect(find.text('Welcome, Restored User'), findsOneWidget);

      authService.dispose();
    });

    testWidgets('AuthGate handles sync failure with Retry without infinite loop', (
      tester,
    ) async {
      final user = _TestUser(
        uid: 'fail-1',
        displayName: 'Retry User',
        email: 'retry@example.com',
      );
      final authService = _FakeAuthService(initialUser: user);
      final failingService = _RetryingFakeFirestoreService();

      await tester.pumpWidget(
        SplitMateApp(
          authService: authService,
          firestoreService: failingService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Temporary sync failure.'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(failingService.calls, 1);

      failingService.shouldFail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(find.text('Welcome, Retry User'), findsOneWidget);
      expect(failingService.calls, 2);

      authService.dispose();
    });
  });
}

class _RetryingFakeFirestoreService extends FirestoreService {
  bool shouldFail = true;
  int calls = 0;
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];

  @override
  Future<UserProfile> ensureUserProfileExists({
    required dynamic user,
    String? fallbackDisplayName,
    String? fallbackEmail,
  }) async {
    calls++;
    if (shouldFail) {
      throw const FirestoreServiceException(
        'Temporary sync failure.',
        code: 'unavailable',
      );
    }
    final profile = UserProfile(
      uid: user.uid as String,
      displayName: (user.displayName as String?) ?? '',
      email: (user.email as String?) ?? '',
    );
    profiles[profile.uid] = profile;
    return profile;
  }
}
