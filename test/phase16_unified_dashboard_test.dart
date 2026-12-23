import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/app_notification.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/group_activity.dart';
import 'package:splitmate/models/group_invitation.dart';
import 'package:splitmate/models/join_request.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/invitation_service.dart';
import 'package:splitmate/services/notification_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestMetadata implements UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 1);

  @override
  DateTime? get lastSignInTime => DateTime(2026, 12, 24);
}

class _TestUser implements User {
  _TestUser({
    required this.uid,
    required this.email,
    required this.displayName,
  });

  @override
  final String uid;

  @override
  String? email;

  @override
  String? displayName;

  @override
  UserMetadata get metadata => _TestMetadata();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAuthService extends AuthService {
  _FakeAuthService({User? initialUser}) : _currentUser = initialUser;

  final _controller = StreamController<User?>.broadcast();
  User? _currentUser;
  int signOutCalls = 0;

  void setUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  @override
  Stream<User?> get authStateChanges {
    late final StreamController<User?> out;
    StreamSubscription<User?>? sub;
    out = StreamController<User?>(
      onListen: () {
        out.add(_currentUser);
        sub = _controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  User? get currentUser => _currentUser;

  @override
  Future<void> signOut() async {
    signOutCalls++;
    setUser(null);
  }

  void dispose() => _controller.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];
}

class _FakeGroupService extends GroupService {
  final List<Group> groups = [];
  final _controller = StreamController<List<Group>>.broadcast();
  int activeListeners = 0;

  void emit() => _controller.add(List<Group>.from(groups));

  @override
  Stream<List<Group>> watchUserGroups() {
    late final StreamController<List<Group>> out;
    StreamSubscription<List<Group>>? sub;
    out = StreamController<List<Group>>(
      onListen: () {
        activeListeners++;
        out.add(List<Group>.from(groups));
        sub = _controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async {
        activeListeners--;
        await sub?.cancel();
      },
    );
    return out.stream;
  }

  @override
  Future<List<Group>> getUserGroups() async => List<Group>.from(groups);

  @override
  Future<Group?> getGroup(String groupId) async {
    for (final g in groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  void dispose() => _controller.close();
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> byGroup = {};

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) =>
      Stream.value(byGroup[groupId] ?? const <Expense>[]);

  @override
  Future<List<Expense>> getGroupExpenses(String groupId) async =>
      byGroup[groupId] ?? const <Expense>[];
}

class _FakeSettlementService extends SettlementService {
  final Map<String, List<Settlement>> settlements = {};
  final Map<String, List<SettlementRequest>> requests = {};

  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) =>
      Stream.value(settlements[groupId] ?? const <Settlement>[]);

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(
    String groupId,
  ) =>
      Stream.value(requests[groupId] ?? const <SettlementRequest>[]);

  @override
  Future<List<Settlement>> getGroupSettlements(String groupId) async =>
      settlements[groupId] ?? const <Settlement>[];

  @override
  Future<List<SettlementRequest>> getGroupSettlementRequests(
    String groupId,
  ) async =>
      requests[groupId] ?? const <SettlementRequest>[];
}

class _FakeActivityService extends ActivityService {
  final Map<String, List<GroupActivity>> byGroup = {};

  @override
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
  }) =>
      Stream.value(byGroup[groupId] ?? const <GroupActivity>[]);
}

class _FakeNotificationService extends NotificationService {
  List<AppNotification> items = [];
  final Set<String> markedRead = {};

  @override
  Stream<int> watchUnreadCount({int limit = 100}) =>
      Stream.value(items.where((n) => !n.isRead).length);

  @override
  Stream<List<AppNotification>> watchCurrentUserNotifications({
    int limit = NotificationService.defaultLimit,
  }) =>
      Stream.value(items.take(limit).toList(growable: false));

  @override
  Future<void> markAsRead(String notificationId) async {
    markedRead.add(notificationId);
    items = [
      for (final n in items)
        if (n.notificationId == notificationId) n.copyWith(isRead: true) else n,
    ];
  }
}

class _FakeInvitationService extends InvitationService {
  final Map<String, List<JoinRequest>> requestsByGroup = {};
  int watchCalls = 0;

  @override
  Stream<GroupInvitation?> watchLatestGroupInvitation(String groupId) =>
      Stream.value(null);

  @override
  Stream<List<JoinRequest>> watchGroupJoinRequests(String groupId) {
    watchCalls++;
    return Stream.value(requestsByGroup[groupId] ?? const <JoinRequest>[]);
  }
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late _FakeActivityService activityService;
  late _FakeNotificationService notificationService;
  late _FakeInvitationService invitationService;
  late SettingsService settingsService;

  late Group pkrGroup;
  late Group usdGroup;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    authService = _FakeAuthService(
      initialUser: _TestUser(
        uid: 'ali',
        email: 'ali@example.com',
        displayName: 'Ali Khan',
      ),
    );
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
      ..profiles['sara'] = UserProfile(
        uid: 'sara',
        displayName: 'Sara Malik',
        email: 'sara@example.com',
      );

    pkrGroup = Group(
      id: 'g-pkr',
      name: 'Hunza Trip',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    usdGroup = Group(
      id: 'g-usd',
      name: 'NYC Conference',
      currencyCode: 'USD',
      createdBy: 'sara',
      memberIds: const ['sara', 'ali'],
      createdAt: DateTime(2026, 12, 2),
    );

    groupService = _FakeGroupService()..groups.addAll([pkrGroup, usdGroup]);
    expenseService = _FakeExpenseService()
      ..byGroup['g-pkr'] = [
        Expense(
          id: 'e1',
          groupId: 'g-pkr',
          title: 'Hotel',
          amount: 1000,
          currencyCode: 'PKR',
          category: 'Accommodation',
          paidBy: 'ali',
          splitType: ExpenseSplitType.equal,
          participantIds: const ['ali', 'ahmed'],
          splits: const {'ali': 500, 'ahmed': 500},
          createdBy: 'ali',
          createdAt: DateTime(2026, 12, 10),
        ),
      ]
      ..byGroup['g-usd'] = [
        Expense(
          id: 'e2',
          groupId: 'g-usd',
          title: 'Dinner',
          amount: 100,
          currencyCode: 'USD',
          category: 'Food',
          paidBy: 'sara',
          splitType: ExpenseSplitType.equal,
          participantIds: const ['sara', 'ali'],
          splits: const {'sara': 50, 'ali': 50},
          createdBy: 'sara',
          createdAt: DateTime(2026, 12, 11),
        ),
      ];
    settlementService = _FakeSettlementService()
      ..requests['g-pkr'] = [
        SettlementRequest(
          id: 'sr-1',
          groupId: 'g-pkr',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 500,
          currencyCode: 'PKR',
          requestedBy: 'ahmed',
          status: SettlementRequestStatus.pending,
          requestedAt: DateTime(2026, 12, 20),
        ),
      ];
    activityService = _FakeActivityService()
      ..byGroup['g-pkr'] = [
        GroupActivity(
          activityId: 'a-1',
          groupId: 'g-pkr',
          actorUid: 'ali',
          actorDisplayName: 'Ali Khan',
          actionType: ActivityActionType.expenseAdded,
          targetType: ActivityTargetType.expense,
          targetId: 'e1',
          description: 'Ali Khan added expense "Hotel" (PKR 1000.00).',
          createdAt: DateTime(2026, 12, 21),
        ),
      ];
    notificationService = _FakeNotificationService()
      ..items = [
        AppNotification(
          notificationId: 'n-1',
          recipientUid: 'ali',
          groupId: 'g-pkr',
          groupName: 'Hunza Trip',
          actorUid: 'ahmed',
          actorDisplayName: 'Ahmed Raza',
          notificationType: NotificationType.joinRequested,
          title: 'New Join Request',
          message: 'Bilal requested to join "Hunza Trip".',
          createdAt: DateTime(2026, 12, 22),
          isRead: false,
          targetType: ActivityTargetType.member,
          targetId: 'jr-1',
        ),
      ];
    invitationService = _FakeInvitationService()
      ..requestsByGroup['g-pkr'] = [
        JoinRequest(
          requestId: 'jr-1',
          groupId: 'g-pkr',
          groupName: 'Hunza Trip',
          requesterUid: 'bilal',
          requesterName: 'Bilal Shah',
          requesterEmail: 'bilal@example.com',
          requestedAt: DateTime(2026, 12, 22),
          status: JoinRequestStatus.pending,
        ),
      ];
    settingsService = SettingsService();
  });

  tearDown(() {
    authService.dispose();
    groupService.dispose();
  });

  Widget buildApp({ThemeMode mode = ThemeMode.light}) {
    final controller = ThemeController(mode, settingsService);
    addTearDown(controller.dispose);
    return SplitMateApp(
      themeController: controller,
      settingsService: settingsService,
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
      activityService: activityService,
      notificationService: notificationService,
      invitationService: invitationService,
    );
  }

  testWidgets('admin sees unified stats, separate currencies, pending join/settlement reviews, activity, notifications, and suggestions', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    // Focused dashboard keeps Financial Overview, Quick Actions, role-aware
    // Pending Actions, and My Groups — and removes duplicated feed previews.
    expect(find.text('Financial Overview'), findsOneWidget);
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Pending Join Requests'), findsOneWidget);
    expect(find.text('Bilal Shah'), findsOneWidget);
    expect(find.text('Pending Settlement Reviews'), findsOneWidget);
    expect(find.text('My Groups'), findsWidgets);

    expect(find.text('Suggested Settlements'), findsNothing);
    expect(find.text('Recent Activity'), findsNothing);
    expect(find.text('Recent Notifications'), findsNothing);
    expect(find.text('Recent Expenses'), findsNothing);
    expect(find.text('Recent Settlements'), findsNothing);

    // Separate currencies (PKR & USD never combined)
    expect(find.textContaining('PKR 500'), findsWidgets);
    expect(find.textContaining('USD 50'), findsWidgets);

    // Header notification bell navigates to dedicated Notifications screen
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Notifications'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    // Tapping Review on Pending Join Request opens GroupInvitationsScreen
    final reviewBtn = find.widgetWithText(TextButton, 'Review').first;
    await tester.ensureVisible(reviewBtn);
    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();
    expect(find.text('Invites & Requests'), findsOneWidget);
  });

  testWidgets('member does not see admin join request controls and only sees own pending settlement request', (
    tester,
  ) async {
    authService.setUser(
      _TestUser(
        uid: 'ahmed',
        email: 'ahmed@example.com',
        displayName: 'Ahmed Raza',
      ),
    );
    groupService.groups
      ..clear()
      ..add(pkrGroup);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    expect(find.text('Pending Join Requests'), findsNothing);
    expect(find.text('Join Requests'), findsNothing);
    expect(invitationService.watchCalls, 0);
    expect(find.text('My Pending Settlements'), findsOneWidget);
  });

  testWidgets('logout cancels active streams cleanly and returns to unauthenticated Welcome screen', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    expect(groupService.activeListeners, 1);

    final logoutBtn = find.widgetWithText(OutlinedButton, 'Logout');
    await tester.ensureVisible(logoutBtn);
    await tester.tap(logoutBtn);
    await tester.pumpAndSettle();

    expect(authService.signOutCalls, 1);
    expect(groupService.activeListeners, 0);
    expect(find.text('Pending Join Requests'), findsNothing);
  });

  testWidgets('unified dashboard renders cleanly in light and dark themes at 320x640 and 360x800', (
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

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.pumpWidget(buildApp(mode: mode));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });
}
