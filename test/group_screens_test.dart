import 'dart:async';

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

class _TestUser implements User {
  _TestUser({
    required this.uid,
    this.displayName = 'Ali Khan',
  });

  @override
  final String uid;

  @override
  String? get email => 'user@example.com';

  @override
  final String? displayName;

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

  void dispose() {
    _controller.close();
  }
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];
}

class _FakeGroupService extends GroupService {
  final Map<String, Group> groups = {};
  final _streamController = StreamController<List<Group>>.broadcast();
  int _nextId = 1;
  bool emitOnListen = true;
  GroupServiceException? errorOnCreate;
  GroupServiceException? errorOnDelete;
  String? lastDeletedGroupId;

  void emitGroups(List<Group> list) {
    _streamController.add(list);
  }

  @override
  Stream<List<Group>> watchUserGroups() {
    if (emitOnListen) {
      Future<void>.microtask(() {
        if (!_streamController.isClosed) {
          _streamController.add(groups.values.toList(growable: false));
        }
      });
    }
    return _streamController.stream;
  }

  @override
  Future<Group> createGroup({
    required String name,
    String? description,
    required String currencyCode,
  }) async {
    if (errorOnCreate != null) throw errorOnCreate!;
    final id = 'grp-${_nextId++}';
    final group = Group(
      id: id,
      name: name.trim(),
      description: (description ?? '').trim(),
      currencyCode: currencyCode.trim().toUpperCase(),
      createdBy: 'uid-1',
      memberIds: const ['uid-1'],
      createdAt: DateTime(2026, 12, 22),
    );
    groups[id] = group;
    emitGroups(groups.values.toList(growable: false));
    return group;
  }

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];

  @override
  Future<Group> updateGroup({
    required String groupId,
    required String name,
    String? description,
    required String currencyCode,
  }) async {
    final existing = groups[groupId]!;
    final updated = existing.copyWith(
      name: name.trim(),
      description: (description ?? '').trim(),
      currencyCode: currencyCode.trim().toUpperCase(),
    );
    groups[groupId] = updated;
    emitGroups(groups.values.toList(growable: false));
    return updated;
  }

  @override
  Future<void> deleteGroup(String groupId) async {
    if (errorOnDelete != null) throw errorOnDelete!;
    lastDeletedGroupId = groupId;
    groups.remove(groupId);
    emitGroups(groups.values.toList(growable: false));
  }

  void dispose() {
    _streamController.close();
  }
}

void main() {
  late _FakeAuthService fakeAuth;
  late _FakeFirestoreService fakeFirestore;
  late _FakeGroupService fakeGroups;

  setUp(() {
    final user = _TestUser(uid: 'uid-1', displayName: 'Ali Khan');
    fakeAuth = _FakeAuthService(initialUser: user);
    fakeFirestore = _FakeFirestoreService();
    fakeFirestore.profiles['uid-1'] = const UserProfile(
      uid: 'uid-1',
      displayName: 'Ali Khan',
      email: 'ali@example.com',
    );
    fakeGroups = _FakeGroupService();
  });

  tearDown(() {
    fakeAuth.dispose();
    fakeGroups.dispose();
  });

  Future<void> pumpAndOpenGroups(WidgetTester tester) async {
    await tester.pumpWidget(
      SplitMateApp(
        authService: fakeAuth,
        firestoreService: fakeFirestore,
        groupService: fakeGroups,
      ),
    );
    fakeAuth.emitUser(fakeAuth.currentUser);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groups);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('My Groups shows loading state then empty state',
      (WidgetTester tester) async {
    fakeGroups.emitOnListen = false;
    await pumpAndOpenGroups(tester);

    expect(find.text('Loading your groups...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    fakeGroups.emitGroups(const []);
    await tester.pumpAndSettle();

    expect(find.text('No Groups Yet'), findsOneWidget);
    expect(find.text('Create Your First Group'), findsOneWidget);
  });

  testWidgets('My Groups displays user groups with creator badge',
      (WidgetTester tester) async {
    fakeGroups.groups['g1'] = const Group(
      id: 'g1',
      name: 'Murree Trip',
      description: 'Fuel and hotel',
      currencyCode: 'PKR',
      createdBy: 'uid-1',
      memberIds: ['uid-1', 'uid-2'],
    );
    fakeGroups.groups['g2'] = const Group(
      id: 'g2',
      name: 'Office Lunch',
      currencyCode: 'USD',
      createdBy: 'uid-2',
      memberIds: ['uid-2', 'uid-1'],
    );

    await pumpAndOpenGroups(tester);
    await tester.pumpAndSettle();

    expect(find.text('Murree Trip'), findsOneWidget);
    expect(find.text('Fuel and hotel'), findsOneWidget);
    expect(find.text('PKR'), findsOneWidget);
    expect(find.text('Creator'), findsOneWidget);
    expect(find.text('Office Lunch'), findsOneWidget);
    expect(find.text('USD'), findsOneWidget);
  });

  testWidgets('Create Group validates input and navigates to Group Details',
      (WidgetTester tester) async {
    await pumpAndOpenGroups(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Create Your First Group'));
    await tester.pumpAndSettle();

    expect(find.text('Create Group'), findsWidgets);

    // Submit empty name
    final createBtn = find.widgetWithText(ElevatedButton, 'Create Group');
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();
    expect(find.text('Please enter a group name.'), findsOneWidget);

    // Submit valid form
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Group Name'),
      'Roommates',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Description (Optional)'),
      'Shared flat bills',
    );
    await tester.ensureVisible(createBtn);
    await tester.tap(createBtn);
    await tester.pumpAndSettle();

    expect(find.text('Group Details'), findsOneWidget);
    expect(find.text('Roommates'), findsOneWidget);
    expect(find.text('Shared flat bills'), findsOneWidget);
    expect(find.text('Group Admin'), findsOneWidget);
    expect(find.text('Ali Khan'), findsOneWidget);
    expect(find.text('Edit Group'), findsOneWidget);
    expect(find.text('Delete Group'), findsOneWidget);
  });

  testWidgets('Group Details hides creator actions for non-creator members',
      (WidgetTester tester) async {
    final sharedGroup = Group(
      id: 'g-shared',
      name: 'Study Group',
      description: 'Notes and snacks',
      currencyCode: 'PKR',
      createdBy: 'uid-other',
      memberIds: const ['uid-other', 'uid-1'],
      createdAt: DateTime(2026, 12, 1),
    );
    fakeGroups.groups[sharedGroup.id] = sharedGroup;

    await tester.pumpWidget(
      SplitMateApp(
        authService: fakeAuth,
        firestoreService: fakeFirestore,
        groupService: fakeGroups,
      ),
    );
    fakeAuth.emitUser(fakeAuth.currentUser);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupDetails, arguments: sharedGroup);
    await tester.pumpAndSettle();

    expect(find.text('Study Group'), findsOneWidget);
    // Missing profile for non-current creator uses explicit fallback, not generic "Member".
    expect(find.text('Name unavailable'), findsOneWidget);
    expect(find.text('Email unavailable'), findsOneWidget);
    expect(find.text('Group Admin'), findsOneWidget);
    // Current user (uid-1) is shown as Member with their own profile.
    expect(find.text('Ali Khan'), findsOneWidget);
    expect(find.text('Member'), findsOneWidget);
    expect(find.text('Add Member'), findsNothing);
    expect(find.text('Edit Group'), findsNothing);
    expect(find.text('Delete Group'), findsNothing);
  });

  testWidgets('Delete Group shows confirmation dialog and deletes on confirm',
      (WidgetTester tester) async {
    final ownGroup = Group(
      id: 'g-own',
      name: 'Picnic',
      currencyCode: 'PKR',
      createdBy: 'uid-1',
      memberIds: const ['uid-1'],
      createdAt: DateTime(2026, 12, 10),
    );
    fakeGroups.groups[ownGroup.id] = ownGroup;

    await pumpAndOpenGroups(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Picnic'));
    await tester.pumpAndSettle();

    final deleteBtn = find.widgetWithText(OutlinedButton, 'Delete Group');
    await tester.ensureVisible(deleteBtn);
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();

    expect(find.text('Cancel'), findsOneWidget);
    expect(
      find.text(
        'Are you sure you want to delete "Picnic"? This group will be permanently removed.',
      ),
      findsOneWidget,
    );

    // Cancel keeps the group
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fakeGroups.lastDeletedGroupId, isNull);

    // Confirm deletes the group and returns to My Groups
    await tester.tap(deleteBtn);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();

    expect(fakeGroups.lastDeletedGroupId, 'g-own');
    expect(find.text('My Groups'), findsOneWidget);
    expect(find.text('No Groups Yet'), findsOneWidget);
  });
}
