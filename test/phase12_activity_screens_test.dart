import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestUser implements User {
  _TestUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => 'ali@example.com';

  @override
  String? get displayName => 'Ali Khan';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService(this._currentUser);

  final User? _currentUser;
  final _ctrl = StreamController<User?>.broadcast();

  @override
  Stream<User?> get authStateChanges {
    late final StreamController<User?> out;
    StreamSubscription<User?>? sub;
    out = StreamController<User?>(
      onListen: () {
        out.add(_currentUser);
        sub = _ctrl.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  User? get currentUser => _currentUser;

  void dispose() => _ctrl.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];

  @override
  Future<void> createUserProfile({
    required String uid,
    required String displayName,
    required String email,
  }) async {
    profiles[uid] = UserProfile(uid: uid, displayName: displayName, email: email);
  }
}

class _FakeGroupService extends GroupService {
  final List<Group> groups = [];
  GroupServiceException? streamError;

  @override
  Future<Group?> getGroup(String groupId) async {
    for (final g in groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  @override
  Stream<List<Group>> watchUserGroups() {
    if (streamError != null) {
      return Stream.error(streamError!);
    }
    return Stream.value(List<Group>.from(groups));
  }
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      List<Expense>.from(byGroup[groupId] ?? const []);

  @override
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async {
    for (final e in byGroup[groupId] ?? const <Expense>[]) {
      if (e.id == expenseId) return e;
    }
    return null;
  }

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) =>
      Stream.value(List<Expense>.from(byGroup[groupId] ?? const []));
}

class _FakeSettlementService extends SettlementService {
  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) =>
      Stream.value(const []);

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) =>
      Stream.value(const []);
}

class _FakeActivityService extends ActivityService {
  final Map<String, List<GroupActivity>> byGroup = {};
  ActivityServiceException? streamError;

  @override
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
  }) {
    if (streamError != null) {
      return Stream.error(streamError!);
    }
    return Stream.value(
      List<GroupActivity>.from(byGroup[groupId] ?? const []),
    );
  }

  @override
  Future<List<GroupActivity>> getGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
    DateTime? startAfterCreatedAt,
  }) async {
    return List<GroupActivity>.from(byGroup[groupId] ?? const []);
  }
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late _FakeActivityService activityService;
  late SettingsService settingsService;
  late Group group1;
  late Group group2;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService(_TestUser(uid: 'ali'));
    firestoreService = _FakeFirestoreService()
      ..profiles['ali'] = const UserProfile(
        uid: 'ali',
        displayName: 'Ali Khan',
        email: 'ali@example.com',
      );
    group1 = Group(
      id: 'g1',
      name: 'Northern Trip',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali'],
      createdAt: DateTime(2026, 12, 1),
    );
    group2 = Group(
      id: 'g2',
      name: 'Flatmates',
      currencyCode: 'USD',
      createdBy: 'ali',
      memberIds: const ['ali'],
      createdAt: DateTime(2026, 12, 2),
    );
    groupService = _FakeGroupService()..groups.addAll([group1, group2]);
    expenseService = _FakeExpenseService()
      ..byGroup['g1'] = [
        Expense(
          id: 'e1',
          groupId: 'g1',
          title: 'Highway Fuel',
          amount: 3000,
          currencyCode: 'PKR',
          category: 'Transport',
          paidBy: 'ali',
          participantIds: const ['ali'],
          splits: const {'ali': 3000},
          splitType: ExpenseSplitType.equal,
          createdBy: 'ali',
          createdAt: DateTime(2026, 12, 20),
        ),
      ];
    settlementService = _FakeSettlementService();
    activityService = _FakeActivityService()
      ..byGroup['g1'] = [
        GroupActivity(
          activityId: 'a3',
          groupId: 'g1',
          actorUid: 'ali',
          actorDisplayName: 'Ali Khan',
          actionType: ActivityActionType.expenseDeleted,
          targetType: ActivityTargetType.expense,
          targetId: 'e-deleted',
          description: 'Ali Khan deleted expense "Old Snacks".',
          createdAt: DateTime.now().subtract(const Duration(minutes: 5)),
        ),
        GroupActivity(
          activityId: 'a2',
          groupId: 'g1',
          actorUid: 'ali',
          actorDisplayName: 'Ali Khan',
          actionType: ActivityActionType.expenseAdded,
          targetType: ActivityTargetType.expense,
          targetId: 'e1',
          description: 'Ali Khan added expense "Highway Fuel" (PKR 3,000.00).',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        GroupActivity(
          activityId: 'a1',
          groupId: 'g1',
          actorUid: 'ali',
          actorDisplayName: 'Ali Khan',
          actionType: ActivityActionType.settlementRecorded,
          targetType: ActivityTargetType.settlement,
          targetId: 's1',
          description: 'Ali Khan recorded settlement: Ahmed paid Ali PKR 500.00.',
          createdAt: DateTime.now().subtract(const Duration(days: 1)),
        ),
      ]
      ..byGroup['g2'] = const [];
    settingsService = SettingsService();
  });

  tearDown(() => authService.dispose());

  Widget buildApp(ThemeMode mode) {
    return SplitMateApp(
      themeController: ThemeController(mode, settingsService),
      settingsService: settingsService,
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
      activityService: activityService,
    );
  }

  testWidgets('global ActivityScreen switches groups, shows timeline and empty state, and follows top-level AppBar layout', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp(ThemeMode.light));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.activity);
    await tester.pumpAndSettle();

    // Top-level layout: Menu, NO Back arrow
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);
    expect(find.text('Activity Timeline'), findsOneWidget);
    expect(
      find.text('Ali Khan added expense "Highway Fuel" (PKR 3,000.00).'),
      findsOneWidget,
    );

    // Switch to g2 (no activity) -> Empty state
    await tester.tap(find.byKey(const ValueKey('activity_group_g1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flatmates (USD)').last);
    await tester.pumpAndSettle();
    expect(find.text('No Activity Yet'), findsOneWidget);
  });

  testWidgets('global ActivityScreen shows error state with Retry and recovers cleanly', (
    tester,
  ) async {
    activityService.streamError =
        const ActivityServiceException('Activity offline.');
    await tester.pumpWidget(buildApp(ThemeMode.light));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.activity);
    await tester.pumpAndSettle();

    expect(find.text('Activity offline.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    activityService.streamError = null;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Activity Timeline'), findsOneWidget);
  });

  testWidgets('GroupDetailsScreen Activity chip renders timeline, handles deleted expense safely, and navigates to Expense Details', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp(ThemeMode.light));
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupDetails, arguments: group1);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(ChoiceChip, 'Activity'));
    await tester.pumpAndSettle();
    expect(find.text('Activity Timeline'), findsOneWidget);

    // Deleted expense shows safe SnackBar without crashing
    await tester.tap(find.text('Ali Khan deleted expense "Old Snacks".'));
    await tester.pumpAndSettle();
    expect(find.textContaining('deleted'), findsWidgets);

    // Active expense opens Expense Details
    await tester.tap(
      find.text('Ali Khan added expense "Highway Fuel" (PKR 3,000.00).'),
    );
    await tester.pumpAndSettle();
    expect(find.text('Expense Details'), findsOneWidget);
    expect(find.text('Highway Fuel'), findsOneWidget);
  });

  testWidgets('ActivityScreen renders cleanly at 320x640 and 360x800 in light and dark themes', (
    tester,
  ) async {
    for (final size in [const Size(320, 640), const Size(360, 800)]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp(mode));
        await tester.pumpAndSettle();

        final navigator = tester.state<NavigatorState>(find.byType(Navigator));
        navigator.pushNamed(AppRoutes.activity);
        await tester.pumpAndSettle();
        expect(
          tester.takeException(),
          isNull,
          reason: 'ActivityScreen overflowed at $size in $mode',
        );
      }
    }
  });
}
