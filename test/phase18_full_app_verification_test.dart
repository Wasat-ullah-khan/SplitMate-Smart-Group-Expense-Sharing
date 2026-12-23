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
import 'package:splitmate/navigation/app_routes.dart';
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
  _FakeGroupService(this._auth);

  final _FakeAuthService _auth;
  final List<Group> allGroups = [];
  final _controller = StreamController<List<Group>>.broadcast();
  int activeListeners = 0;

  List<Group> _groupsForCurrentUser() {
    final uid = _auth.currentUser?.uid.trim() ?? '';
    if (uid.isEmpty) return const <Group>[];
    return allGroups
        .where((g) => g.memberIds.contains(uid))
        .toList(growable: false);
  }

  void emit() => _controller.add(_groupsForCurrentUser());

  @override
  Stream<List<Group>> watchUserGroups() {
    late final StreamController<List<Group>> out;
    StreamSubscription<List<Group>>? sub;
    out = StreamController<List<Group>>(
      onListen: () {
        activeListeners++;
        out.add(_groupsForCurrentUser());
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
  Future<List<Group>> getUserGroups() async => _groupsForCurrentUser();

  @override
  Future<Group?> getGroup(String groupId) async {
    for (final g in allGroups) {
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

  @override
  Future<Expense?> getExpense({
    required String groupId,
    required String expenseId,
  }) async {
    final list = byGroup[groupId] ?? const <Expense>[];
    for (final e in list) {
      if (e.id == expenseId) return e;
    }
    return null;
  }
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
      Stream.value(
        (byGroup[groupId] ?? const <GroupActivity>[])
            .take(limit)
            .toList(growable: false),
      );

  @override
  Future<List<GroupActivity>> getGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
    DateTime? startAfterCreatedAt,
  }) async =>
      byGroup[groupId] ?? const <GroupActivity>[];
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
  final Map<String, GroupInvitation?> invitationsByGroup = {};
  final Map<String, List<JoinRequest>> requestsByGroup = {};

  @override
  Stream<GroupInvitation?> watchLatestGroupInvitation(String groupId) =>
      Stream.value(invitationsByGroup[groupId]);

  @override
  Stream<List<JoinRequest>> watchGroupJoinRequests(String groupId) =>
      Stream.value(requestsByGroup[groupId] ?? const <JoinRequest>[]);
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
  late Expense hotelExpense;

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
      description: 'Northern areas group expenses',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    usdGroup = Group(
      id: 'g-usd',
      name: 'NYC Conference',
      description: 'Shared travel bills',
      currencyCode: 'USD',
      createdBy: 'sara',
      memberIds: const ['sara', 'ahmed'],
      createdAt: DateTime(2026, 12, 2),
    );
    hotelExpense = Expense(
      id: 'e1',
      groupId: 'g-pkr',
      title: 'Hotel Stay',
      amount: 2000,
      currencyCode: 'PKR',
      category: 'Accommodation',
      paidBy: 'ali',
      splitType: ExpenseSplitType.equal,
      participantIds: const ['ali', 'ahmed'],
      splits: const {'ali': 1000, 'ahmed': 1000},
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 10),
    );

    groupService = _FakeGroupService(authService)
      ..allGroups.addAll([pkrGroup, usdGroup]);
    expenseService = _FakeExpenseService()
      ..byGroup['g-pkr'] = [hotelExpense]
      ..byGroup['g-usd'] = [
        Expense(
          id: 'e2',
          groupId: 'g-usd',
          title: 'Airport Taxi',
          amount: 80,
          currencyCode: 'USD',
          category: 'Transport',
          paidBy: 'sara',
          splitType: ExpenseSplitType.equal,
          participantIds: const ['sara', 'ahmed'],
          splits: const {'sara': 40, 'ahmed': 40},
          createdBy: 'sara',
          createdAt: DateTime(2026, 12, 11),
        ),
      ];
    settlementService = _FakeSettlementService()
      ..settlements['g-pkr'] = [
        Settlement(
          id: 's1',
          groupId: 'g-pkr',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 400,
          currencyCode: 'PKR',
          status: SettlementStatus.approved,
          source: SettlementSource.adminDirect,
          createdBy: 'ali',
          createdAt: DateTime(2026, 12, 15),
        ),
      ]
      ..requests['g-pkr'] = [
        SettlementRequest(
          id: 'sr-1',
          groupId: 'g-pkr',
          paidBy: 'ahmed',
          receivedBy: 'ali',
          amount: 200,
          currencyCode: 'PKR',
          requestedBy: 'ahmed',
          status: SettlementRequestStatus.pending,
          requestedAt: DateTime(2026, 12, 20),
        ),
      ];
    activityService = _FakeActivityService();
    notificationService = _FakeNotificationService();
    invitationService = _FakeInvitationService()
      ..invitationsByGroup['g-pkr'] = GroupInvitation(
        invitationId: 'K7M9-P4R2',
        groupId: 'g-pkr',
        groupName: 'Hunza Trip',
        inviteCode: 'K7M9-P4R2',
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 20),
        expiresAt: DateTime(2027, 1, 5),
        isActive: true,
      )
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

  Future<void> openNotificationsScreen(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
  }

  Future<void> openActivityScreen(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Open navigation menu'));
    await tester.pumpAndSettle();
    final item = find.descendant(
      of: find.byType(NavigationDrawer),
      matching: find.text('Activity'),
    );
    await tester.ensureVisible(item);
    await tester.pumpAndSettle();
    await tester.tap(item);
    await tester.pumpAndSettle();
  }

  group('Phase 18/20 dedicated screen tap routing regressions', () {
    testWidgets(
      'tapping expenseAdded notification in NotificationsScreen marks read and opens ExpenseDetailsScreen',
      (tester) async {
        notificationService.items = [
          AppNotification(
            notificationId: 'n-exp-add',
            recipientUid: 'ali',
            groupId: 'g-pkr',
            groupName: 'Hunza Trip',
            actorUid: 'ahmed',
            actorDisplayName: 'Ahmed Raza',
            notificationType: NotificationType.expenseAdded,
            title: 'New Expense Added',
            message: 'Ahmed added Hotel Stay.',
            createdAt: DateTime(2026, 12, 23),
            isRead: false,
            targetType: ActivityTargetType.expense,
            targetId: 'e1',
          ),
        ];

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        await openNotificationsScreen(tester);

        final tile = find.text('New Expense Added');
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(notificationService.markedRead, contains('n-exp-add'));
        expect(find.text('Expense Details'), findsOneWidget);
        expect(find.text('Hotel Stay'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping expenseDeleted notification in NotificationsScreen shows SnackBar and opens ExpenseHistoryScreen',
      (tester) async {
        notificationService.items = [
          AppNotification(
            notificationId: 'n-exp-del',
            recipientUid: 'ali',
            groupId: 'g-pkr',
            groupName: 'Hunza Trip',
            actorUid: 'ahmed',
            actorDisplayName: 'Ahmed Raza',
            notificationType: NotificationType.expenseDeleted,
            title: 'Expense Deleted',
            message: 'Ahmed deleted Old Lunch.',
            createdAt: DateTime(2026, 12, 23),
            isRead: false,
            targetType: ActivityTargetType.expense,
            targetId: 'e-deleted',
          ),
        ];

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        await openNotificationsScreen(tester);

        final tile = find.text('Expense Deleted');
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(notificationService.markedRead, contains('n-exp-del'));
        expect(find.text('This expense was deleted.'), findsOneWidget);
        expect(find.text('Expense History'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping joinRequested notification as non-admin opens GroupDetailsScreen, not GroupInvitationsScreen',
      (tester) async {
        authService.setUser(
          _TestUser(
            uid: 'ahmed',
            email: 'ahmed@example.com',
            displayName: 'Ahmed Raza',
          ),
        );
        notificationService.items = [
          AppNotification(
            notificationId: 'n-join-nonadmin',
            recipientUid: 'ahmed',
            groupId: 'g-pkr',
            groupName: 'Hunza Trip',
            actorUid: 'bilal',
            actorDisplayName: 'Bilal Shah',
            notificationType: NotificationType.joinRequested,
            title: 'New Join Request',
            message: 'Bilal requested to join "Hunza Trip".',
            createdAt: DateTime(2026, 12, 23),
            isRead: false,
            targetType: ActivityTargetType.member,
            targetId: 'jr-1',
          ),
        ];

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        await openNotificationsScreen(tester);

        final tile = find.text('New Join Request');
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.text('Invites & Requests'), findsNothing);
        expect(find.text('Group Details'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping settlementApproved activity in ActivityScreen opens SettlementHistoryScreen',
      (tester) async {
        activityService.byGroup['g-pkr'] = [
          GroupActivity(
            activityId: 'a-set-app',
            groupId: 'g-pkr',
            actorUid: 'ali',
            actorDisplayName: 'Ali Khan',
            actionType: ActivityActionType.settlementApproved,
            targetType: ActivityTargetType.settlement,
            targetId: 's1',
            description: 'Ali Khan approved a settlement of PKR 400.00.',
            createdAt: DateTime(2026, 12, 23),
          ),
        ];

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        await openActivityScreen(tester);

        final tile = find.text('Ali Khan approved a settlement of PKR 400.00.');
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.text('Settlements & Requests'), findsOneWidget);
      },
    );

    testWidgets(
      'tapping expenseDeleted activity in ActivityScreen shows SnackBar without crashing',
      (tester) async {
        activityService.byGroup['g-pkr'] = [
          GroupActivity(
            activityId: 'a-exp-del',
            groupId: 'g-pkr',
            actorUid: 'ali',
            actorDisplayName: 'Ali Khan',
            actionType: ActivityActionType.expenseDeleted,
            targetType: ActivityTargetType.expense,
            targetId: 'e-deleted',
            description: 'Ali Khan deleted expense "Old Lunch".',
            createdAt: DateTime(2026, 12, 23),
          ),
        ];

        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        await openActivityScreen(tester);

        final tile = find.text('Ali Khan deleted expense "Old Lunch".');
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(
          find.text('This expense was deleted and can no longer be opened.'),
          findsOneWidget,
        );
        expect(find.text('Activity'), findsOneWidget);
      },
    );
  });

  group('Phase 18 responsive & theme matrix (Phases 12-16 screens)', () {
    final viewports = <Size>[
      const Size(320, 640),
      const Size(360, 800),
      const Size(390, 844),
      const Size(412, 915),
    ];

    for (final size in viewports) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        testWidgets(
          'Phase 12-16 screens render cleanly at ${size.width.toInt()}x${size.height.toInt()} (${mode.name})',
          (tester) async {
            activityService.byGroup['g-pkr'] = [
              GroupActivity(
                activityId: 'a-1',
                groupId: 'g-pkr',
                actorUid: 'ali',
                actorDisplayName: 'Ali Khan',
                actionType: ActivityActionType.expenseAdded,
                targetType: ActivityTargetType.expense,
                targetId: 'e1',
                description: 'Ali Khan added expense "Hotel Stay".',
                createdAt: DateTime(2026, 12, 23),
              ),
            ];
            notificationService.items = [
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
                createdAt: DateTime(2026, 12, 23),
                isRead: false,
                targetType: ActivityTargetType.member,
                targetId: 'jr-1',
              ),
            ];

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
            expect(
              tester.takeException(),
              isNull,
              reason: 'Dashboard failed at $size in $mode',
            );

            final routes = <({String route, Object? args})>[
              (route: AppRoutes.activity, args: null),
              (route: AppRoutes.settlementAssistant, args: null),
              (route: AppRoutes.notifications, args: null),
              (route: AppRoutes.joinGroup, args: null),
              (route: AppRoutes.groupInvitations, args: pkrGroup),
            ];

            final navigator =
                tester.state<NavigatorState>(find.byType(Navigator));
            for (final entry in routes) {
              navigator.pushNamed(entry.route, arguments: entry.args);
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason:
                    'Route ${entry.route} overflowed or threw at $size in $mode',
              );
              navigator.pop();
              await tester.pumpAndSettle();
            }
          },
        );
      }
    }
  });

  group('Phase 18 account switching & stream cleanup', () {
    testWidgets(
      'logout cancels User A streams and User B sees only their own groups',
      (tester) async {
        // User A (ali) only belongs to Hunza Trip (PKR)
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        expect(find.text('Hunza Trip'), findsWidgets);
        expect(find.text('NYC Conference'), findsNothing);
        expect(groupService.activeListeners, 1);

        // Logout -> cancels streams & hides protected dashboard data
        final logoutBtn = find.widgetWithText(OutlinedButton, 'Logout');
        await tester.ensureVisible(logoutBtn);
        await tester.tap(logoutBtn);
        await tester.pumpAndSettle();
        expect(authService.signOutCalls, 1);
        expect(groupService.activeListeners, 0);
        expect(find.text('Hunza Trip'), findsNothing);

        // Log in as User B (sara) -> only belongs to NYC Conference (USD)
        authService.setUser(
          _TestUser(
            uid: 'sara',
            email: 'sara@example.com',
            displayName: 'Sara Malik',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Welcome, Sara Malik'), findsOneWidget);
        expect(find.text('NYC Conference'), findsWidgets);
        expect(find.text('Hunza Trip'), findsNothing);
      },
    );
  });
}
