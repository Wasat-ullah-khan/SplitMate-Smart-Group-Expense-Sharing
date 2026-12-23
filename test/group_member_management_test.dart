import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';

class _FakeUser implements User {
  _FakeUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => 'creator@example.com';

  @override
  String? get displayName => 'Creator User';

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

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;

  @override
  Stream<User?> get authStateChanges => _controller.stream;

  @override
  User? get currentUser => _currentUser;

  void emitUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  void dispose() => _controller.close();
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

class _FakeDocRef implements DocumentReference<Map<String, dynamic>> {
  _FakeDocRef({
    required this.id,
    required _FakeCollection parentCollection,
  }) : _parentCollection = parentCollection;

  @override
  final String id;

  final _FakeCollection _parentCollection;
  Map<String, dynamic>? lastUpdateData;

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    return _FakeDocSnapshot(id: id, data: _parentCollection.store[id]);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final existing = _parentCollection.store[id];
    if (existing == null) {
      throw FirebaseException(plugin: 'cloud_firestore', code: 'not-found');
    }
    final mapped = <String, dynamic>{
      for (final entry in data.entries) entry.key.toString(): entry.value,
    };
    lastUpdateData = mapped;
    final next = Map<String, dynamic>.from(existing);
    final rawMemberUpdate = mapped['memberIds'];
    if (rawMemberUpdate is FieldValue) {
      final currentMembers =
          List<String>.from((next['memberIds'] as List?) ?? const <String>[]);
      if (_parentCollection.lastArrayUnionValues != null) {
        for (final val in _parentCollection.lastArrayUnionValues!) {
          if (!currentMembers.contains(val)) {
            currentMembers.add(val);
          }
        }
        next['memberIds'] = currentMembers;
      }
      if (_parentCollection.lastArrayRemoveValues != null) {
        currentMembers
            .removeWhere(_parentCollection.lastArrayRemoveValues!.contains);
        next['memberIds'] = currentMembers;
      }
    }
    next['updatedAt'] = mapped['updatedAt'];
    _parentCollection.store[id] = next;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCollection implements CollectionReference<Map<String, dynamic>> {
  final Map<String, Map<String, dynamic>> store = {};
  final Map<String, _FakeDocRef> refs = {};
  List<String>? lastArrayUnionValues;
  List<String>? lastArrayRemoveValues;

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'g1';
    return refs.putIfAbsent(
      id,
      () => _FakeDocRef(id: id, parentCollection: this),
    );
  }

  _FakeDocRef fakeDoc(String id) => doc(id) as _FakeDocRef;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirebaseFirestore implements FirebaseFirestore {
  final Map<String, _FakeCollection> collections = {};

  @override
  CollectionReference<Map<String, dynamic>> collection(String path) {
    return collections.putIfAbsent(path, _FakeCollection.new);
  }

  _FakeCollection fakeCollection(String path) =>
      collection(path) as _FakeCollection;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};
  final Map<String, FirestoreServiceException> getErrors = {};
  String? lastSearchedEmail;

  @override
  Future<void> createUserProfile({
    required String uid,
    required String displayName,
    required String email,
  }) async {
    if (profiles.containsKey(uid)) return;
    profiles[uid] = UserProfile(
      uid: uid,
      displayName: displayName,
      email: email.trim().toLowerCase(),
    );
  }

  @override
  Future<UserProfile?> getUserProfile(String uid) async {
    final error = getErrors[uid];
    if (error != null) throw error;
    return profiles[uid];
  }

  @override
  Future<UserProfile?> findUserByEmail(String email) async {
    final normalized = email.trim().toLowerCase();
    lastSearchedEmail = normalized;
    for (final profile in profiles.values) {
      if (profile.email.trim().toLowerCase() == normalized) {
        return profile;
      }
    }
    return null;
  }
}

class _FakeGroupServiceForUi extends GroupService {
  _FakeGroupServiceForUi({
    required this.firestoreService,
    required this.currentUid,
  });

  final _FakeFirestoreService firestoreService;
  String currentUid;
  final Map<String, Group> groups = {};
  String? lastRemovedUid;
  GroupServiceException? errorOnAdd;

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];

  @override
  Future<UserProfile> addMemberByEmail({
    required String groupId,
    required String email,
  }) async {
    if (errorOnAdd != null) throw errorOnAdd!;
    final profile = await firestoreService.findUserByEmail(email);
    if (profile == null) {
      throw const GroupServiceException(
        'No SplitMate account found with this email.',
        code: 'not-found',
      );
    }
    final group = groups[groupId]!;
    if (group.memberIds.contains(profile.uid)) {
      throw const GroupServiceException(
        'This user is already a member of this group.',
        code: 'already-exists',
      );
    }
    groups[groupId] = group.copyWith(
      memberIds: [...group.memberIds, profile.uid],
    );
    return profile;
  }

  @override
  Future<void> removeMember({
    required String groupId,
    required String memberUid,
  }) async {
    final group = groups[groupId]!;
    lastRemovedUid = memberUid;
    groups[groupId] = group.copyWith(
      memberIds: group.memberIds.where((id) => id != memberUid).toList(),
    );
  }
}

void main() {
  group('GroupService member management', () {
    late _FakeFirebaseFirestore fakeDb;
    late _FakeFirebaseAuth fakeAuth;
    late _FakeFirestoreService fakeFirestoreService;
    late GroupService service;

    setUp(() {
      fakeDb = _FakeFirebaseFirestore();
      fakeAuth = _FakeFirebaseAuth(currentUser: _FakeUser(uid: 'creator-1'));
      fakeFirestoreService = _FakeFirestoreService()
        ..profiles['creator-1'] = const UserProfile(
          uid: 'creator-1',
          displayName: 'Creator User',
          email: 'creator@example.com',
        )
        ..profiles['user-2'] = const UserProfile(
          uid: 'user-2',
          displayName: 'Sara Ahmed',
          email: 'sara@example.com',
        )
        ..profiles['user-3'] = const UserProfile(
          uid: 'user-3',
          displayName: 'Bilal Khan',
          email: 'bilal@example.com',
        );

      fakeDb.fakeCollection(GroupService.groupsCollection).store['g1'] = {
        'id': 'g1',
        'name': 'Trip',
        'description': '',
        'currencyCode': 'PKR',
        'createdBy': 'creator-1',
        'memberIds': ['creator-1', 'user-2'],
      };

      service = GroupService(
        firestore: fakeDb,
        firebaseAuth: fakeAuth,
        firestoreService: fakeFirestoreService,
      );
    });

    test('adds registered user with normalized email, arrayUnion, and updatedAt',
        () async {
      final added = await service.addMemberByEmail(
        groupId: 'g1',
        email: '  BILAL@Example.COM  ',
      );

      expect(fakeFirestoreService.lastSearchedEmail, 'bilal@example.com');
      expect(added.uid, 'user-3');

      final doc = fakeDb
          .fakeCollection(GroupService.groupsCollection)
          .fakeDoc('g1');
      expect(
        doc.lastUpdateData!['memberIds'],
        FieldValue.arrayUnion(const ['user-3']),
      );
      expect(doc.lastUpdateData!['updatedAt'], FieldValue.serverTimestamp());
    });

    test('shows exact message when no account matches email', () async {
      expect(
        () => service.addMemberByEmail(
          groupId: 'g1',
          email: 'unknown@example.com',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'No SplitMate account found with this email.',
          ),
        ),
      );
    });

    test('prevents adding duplicate member', () async {
      expect(
        () => service.addMemberByEmail(
          groupId: 'g1',
          email: 'sara@example.com',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.code,
            'code',
            'already-exists',
          ),
        ),
      );
    });

    test('prevents adding the group creator again', () async {
      expect(
        () => service.addMemberByEmail(
          groupId: 'g1',
          email: 'creator@example.com',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'The group creator is already a member of this group.',
          ),
        ),
      );
    });

    test('rejects addMemberByEmail from non-creator', () async {
      fakeAuth.setCurrentUser(_FakeUser(uid: 'user-2'));
      expect(
        () => service.addMemberByEmail(
          groupId: 'g1',
          email: 'bilal@example.com',
        ),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'Only the group creator can add members.',
          ),
        ),
      );
    });

    test('removes non-creator member with arrayRemove and updatedAt', () async {
      await service.removeMember(groupId: 'g1', memberUid: 'user-2');

      final doc = fakeDb
          .fakeCollection(GroupService.groupsCollection)
          .fakeDoc('g1');
      expect(
        doc.lastUpdateData!['memberIds'],
        FieldValue.arrayRemove(const ['user-2']),
      );
      expect(doc.lastUpdateData!['updatedAt'], FieldValue.serverTimestamp());
    });

    test('prevents removing group creator', () async {
      expect(
        () => service.removeMember(groupId: 'g1', memberUid: 'creator-1'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'The group creator cannot be removed from the group.',
          ),
        ),
      );
    });

    test('rejects removeMember from non-creator', () async {
      fakeAuth.setCurrentUser(_FakeUser(uid: 'user-2'));
      expect(
        () => service.removeMember(groupId: 'g1', memberUid: 'creator-1'),
        throwsA(
          isA<GroupServiceException>().having(
            (e) => e.message,
            'message',
            'Only the group creator can remove members.',
          ),
        ),
      );
    });
  });

  group('GroupDetailsScreen member management UI', () {
    late _FakeAuthService fakeAuth;
    late _FakeFirestoreService fakeFirestore;
    late _FakeGroupServiceForUi fakeGroups;

    setUp(() {
      fakeAuth = _FakeAuthService(initialUser: _FakeUser(uid: 'creator-1'));
      fakeFirestore = _FakeFirestoreService()
        ..profiles['creator-1'] = const UserProfile(
          uid: 'creator-1',
          displayName: 'Creator User',
          email: 'creator@example.com',
        )
        ..profiles['user-2'] = const UserProfile(
          uid: 'user-2',
          displayName: 'Sara Ahmed',
          email: 'sara@example.com',
        )
        ..profiles['user-3'] = const UserProfile(
          uid: 'user-3',
          displayName: 'Bilal Khan',
          email: 'bilal@example.com',
        );
      fakeGroups = _FakeGroupServiceForUi(
        firestoreService: fakeFirestore,
        currentUid: 'creator-1',
      )..groups['g1'] = const Group(
          id: 'g1',
          name: 'Weekend Trip',
          currencyCode: 'PKR',
          createdBy: 'creator-1',
          memberIds: ['creator-1', 'user-2'],
        );
    });

    tearDown(() {
      fakeAuth.dispose();
    });

    Future<void> openDetails(WidgetTester tester) async {
      await tester.pumpWidget(
        SplitMateApp(
          authService: fakeAuth,
          firestoreService: fakeFirestore,
          groupService: fakeGroups,
        ),
      );
      fakeAuth.emitUser(fakeAuth.currentUser);
      await tester.pumpAndSettle();

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pushNamed(
        AppRoutes.groupDetails,
        arguments: fakeGroups.groups['g1'],
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'displays member names, emails, labels, adds a member, and refreshes list',
      (WidgetTester tester) async {
        await openDetails(tester);

        expect(find.text('Creator User'), findsOneWidget);
        expect(find.text('creator@example.com'), findsOneWidget);
        expect(find.text('Group Admin'), findsOneWidget);
        expect(find.text('Sara Ahmed'), findsOneWidget);
        expect(find.text('sara@example.com'), findsOneWidget);
        expect(find.text('Member'), findsOneWidget);
        expect(find.byTooltip('Remove Creator User'), findsNothing);
        expect(find.byTooltip('Remove Sara Ahmed'), findsOneWidget);

        final addMemberBtn = find.widgetWithText(OutlinedButton, 'Add Member');
        await tester.ensureVisible(addMemberBtn);
        await tester.tap(addMemberBtn);
        await tester.pumpAndSettle();

        // Unknown email shows error inside dialog
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Email Address'),
          'missing@example.com',
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Add Member'));
        await tester.pumpAndSettle();
        expect(
          find.text('No SplitMate account found with this email.'),
          findsOneWidget,
        );

        // Valid registered email adds member and refreshes list
        await tester.enterText(
          find.widgetWithText(TextFormField, 'Email Address'),
          'bilal@example.com',
        );
        await tester.tap(find.widgetWithText(ElevatedButton, 'Add Member'));
        await tester.pumpAndSettle();

        expect(find.text('Bilal Khan'), findsOneWidget);
        expect(find.text('bilal@example.com'), findsOneWidget);
      },
    );

    testWidgets(
      'removes a non-creator member after confirmation and refreshes list',
      (WidgetTester tester) async {
        await openDetails(tester);

        final removeBtn = find.byTooltip('Remove Sara Ahmed');
        await tester.ensureVisible(removeBtn);
        await tester.tap(removeBtn);
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Are you sure you want to remove "Sara Ahmed" from "Weekend Trip"?',
          ),
          findsOneWidget,
        );

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(fakeGroups.lastRemovedUid, isNull);

        await tester.tap(removeBtn);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(TextButton, 'Remove'));
        await tester.pumpAndSettle();

        expect(fakeGroups.lastRemovedUid, 'user-2');
        expect(find.text('Sara Ahmed'), findsNothing);
      },
    );

    testWidgets(
      'uses Firebase Auth fallback when creator is signed-in user with missing Firestore profile',
      (WidgetTester tester) async {
        fakeFirestore.profiles.remove('creator-1');
        await openDetails(tester);

        expect(find.text('Creator User'), findsOneWidget);
        expect(find.text('creator@example.com'), findsOneWidget);
        expect(find.text('Group Admin'), findsOneWidget);
        expect(find.text('Name unavailable'), findsNothing);
      },
    );

    testWidgets(
      'shows other creator profile correctly and never substitutes current user info',
      (WidgetTester tester) async {
        fakeAuth = _FakeAuthService(initialUser: _FakeUser(uid: 'user-2'));
        fakeGroups.currentUid = 'user-2';
        await openDetails(tester);

        // Creator's Firestore profile is displayed with Group Admin badge.
        expect(find.text('Creator User'), findsOneWidget);
        expect(find.text('creator@example.com'), findsOneWidget);
        expect(find.text('Group Admin'), findsOneWidget);
        // Member's own profile is displayed separately with Member badge.
        expect(find.text('Sara Ahmed'), findsOneWidget);
        expect(find.text('sara@example.com'), findsOneWidget);
        expect(find.text('Member'), findsOneWidget);

        // Now remove creator's Firestore profile and verify viewer's auth details are NOT used.
        fakeFirestore.profiles.remove('creator-1');
        await tester.pumpWidget(const SizedBox.shrink());
        await openDetails(tester);

        expect(find.text('Name unavailable'), findsOneWidget);
        expect(find.text('Email unavailable'), findsOneWidget);
        expect(find.text('Group Admin'), findsOneWidget);
        expect(find.text('Creator User'), findsNothing);
      },
    );

    testWidgets(
      'surfaces Firestore error instead of silently swallowing profile read failures',
      (WidgetTester tester) async {
        fakeAuth = _FakeAuthService(initialUser: _FakeUser(uid: 'user-2'));
        fakeGroups.currentUid = 'user-2';
        fakeFirestore.getErrors['creator-1'] = const FirestoreServiceException(
          'You do not have permission to access this profile.',
          code: 'permission-denied',
        );
        await openDetails(tester);

        expect(
          find.text('You do not have permission to access this profile.'),
          findsOneWidget,
        );
        expect(find.text('Retry Loading Members'), findsOneWidget);
        expect(find.text('Sara Ahmed'), findsOneWidget);
        expect(find.text('sara@example.com'), findsOneWidget);
      },
    );
  });
}
