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
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/services/activity_service.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/notification_service.dart';
import 'package:splitmate/services/settings_service.dart';
import 'package:splitmate/services/settlement_service.dart';
import 'package:splitmate/theme/theme_controller.dart';

class _TestMetadata implements UserMetadata {
  @override
  DateTime? get creationTime => DateTime(2026, 1, 10);

  @override
  DateTime? get lastSignInTime => DateTime(2026, 12, 23);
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

  void dispose() => _controller.close();
}

class _FakeFirestoreService extends FirestoreService {
  final Map<String, UserProfile> profiles = {};

  @override
  Future<UserProfile?> getUserProfile(String uid) async => profiles[uid];
}

class _FakeGroupService extends GroupService {
  final List<Group> groups = [];

  @override
  Future<List<Group>> getUserGroups() async => List<Group>.from(groups);

  @override
  Future<Group?> getGroup(String groupId) async {
    for (final g in groups) {
      if (g.id == groupId) return g;
    }
    return null;
  }

  @override
  Stream<List<Group>> watchUserGroups() =>
      Stream.value(List<Group>.from(groups));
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
  @override
  Stream<List<GroupActivity>> watchGroupActivities(
    String groupId, {
    int limit = ActivityService.defaultPageSize,
  }) =>
      Stream.value(const []);
}

class _LiveNotificationService extends NotificationService {
  final List<AppNotification> items = [];
  final _controller = StreamController<List<AppNotification>>.broadcast();
  bool failNextWatch = false;
  bool stayLoading = false;

  void emit(List<AppNotification> next) {
    items
      ..clear()
      ..addAll(next);
    if (!_controller.isClosed) {
      _controller.add(List<AppNotification>.from(items));
    }
  }

  @override
  Stream<List<AppNotification>> watchCurrentUserNotifications({
    int limit = NotificationService.defaultLimit,
  }) {
    if (stayLoading) {
      return const Stream<List<AppNotification>>.empty();
    }
    if (failNextWatch) {
      failNextWatch = false;
      return Stream.error(
        const NotificationServiceException('Failed to load notifications.'),
      );
    }
    late final StreamController<List<AppNotification>> out;
    StreamSubscription<List<AppNotification>>? sub;
    out = StreamController<List<AppNotification>>(
      onListen: () {
        out.add(List<AppNotification>.from(items));
        sub = _controller.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Stream<int> watchUnreadCount({int limit = 100}) {
    late final StreamController<int> out;
    StreamSubscription<List<AppNotification>>? sub;
    out = StreamController<int>(
      onListen: () {
        out.add(items.where((i) => !i.isRead).length);
        sub = _controller.stream.listen(
          (list) => out.add(list.where((i) => !i.isRead).length),
          onError: out.addError,
        );
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<void> markAsRead(String notificationId) async {
    emit(
      items
          .map(
            (i) => i.notificationId == notificationId
                ? i.copyWith(isRead: true)
                : i,
          )
          .toList(),
    );
  }

  @override
  Future<void> markAllAsRead() async {
    emit(items.map((i) => i.copyWith(isRead: true)).toList());
  }

  @override
  Future<void> deleteNotification(String notificationId) async {
    emit(items.where((i) => i.notificationId != notificationId).toList());
  }

  void dispose() => _controller.close();
}

Future<void> _openDrawer(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Open navigation menu'));
  await tester.pumpAndSettle();
}

Future<void> _selectDrawerItem(WidgetTester tester, String label) async {
  final finder = find.descendant(
    of: find.byType(NavigationDrawer),
    matching: find.text(label),
  );
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late _FakeActivityService activityService;
  late _LiveNotificationService notificationService;
  late SettingsService settingsService;
  late Group sampleGroup;
  late Expense sampleExpense;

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
      );
    sampleGroup = Group(
      id: 'grp-1',
      name: 'Murree Trip',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali', 'ahmed'],
      createdAt: DateTime(2026, 12, 1),
    );
    sampleExpense = Expense(
      id: 'exp-1',
      groupId: 'grp-1',
      title: 'Hotel Booking',
      amount: 5000,
      currencyCode: 'PKR',
      category: 'Travel',
      paidBy: 'ali',
      participantIds: const ['ali', 'ahmed'],
      splits: const {'ali': 2500, 'ahmed': 2500},
      splitType: ExpenseSplitType.equal,
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 20),
    );
    groupService = _FakeGroupService()..groups.add(sampleGroup);
    expenseService = _FakeExpenseService()
      ..byGroup[sampleGroup.id] = [sampleExpense];
    settlementService = _FakeSettlementService();
    activityService = _FakeActivityService();
    notificationService = _LiveNotificationService();
    settingsService = SettingsService();
  });

  tearDown(() {
    authService.dispose();
    notificationService.dispose();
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
    );
  }

  AppNotification makeNotification({
    required String id,
    NotificationType type = NotificationType.expenseAdded,
    String title = 'New Expense',
    String message = 'Ahmed added "Hotel Booking" (PKR 5000.00).',
    String groupId = 'grp-1',
    String groupName = 'Murree Trip',
    String targetId = 'exp-1',
    bool isRead = false,
  }) {
    return AppNotification(
      notificationId: id,
      recipientUid: 'ali',
      groupId: groupId,
      groupName: groupName,
      actorUid: 'ahmed',
      actorDisplayName: 'Ahmed Raza',
      notificationType: type,
      title: title,
      message: message,
      createdAt: DateTime(2026, 12, 23, 10, 0),
      isRead: isRead,
      targetType: ActivityTargetType.expense,
      targetId: targetId,
    );
  }

  testWidgets('drawer shows live unread badge and Notifications center shows unread distinction and Mark All as Read', (
    tester,
  ) async {
    notificationService.items.addAll([
      makeNotification(id: 'n-1', isRead: false),
      makeNotification(
        id: 'n-2',
        type: NotificationType.settlementRecorded,
        title: 'Settlement Recorded',
        message: 'Ahmed paid Ali PKR 1000.00.',
        isRead: true,
      ),
    ]);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();

    await _openDrawer(tester);
    expect(find.byType(Badge), findsWidgets);
    expect(
      find.descendant(
        of: find.byType(NavigationDrawer),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    await _selectDrawerItem(tester, 'Notifications');
    expect(find.text('1 unread'), findsOneWidget);
    expect(find.byKey(const ValueKey('unread_dot_n-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('unread_dot_n-2')), findsNothing);
    expect(find.byTooltip('Back'), findsNothing);

    await tester.tap(find.text('Mark All as Read'));
    await tester.pumpAndSettle();

    expect(find.text('All caught up'), findsOneWidget);
    expect(find.byKey(const ValueKey('unread_dot_n-1')), findsNothing);
    expect(find.text('Mark All as Read'), findsNothing);
  });

  testWidgets('tapping expense and settlement notifications marks read and navigates, and handles deleted targets safely', (
    tester,
  ) async {
    notificationService.items.addAll([
      makeNotification(id: 'n-exp', isRead: false, targetId: 'exp-1'),
      makeNotification(
        id: 'n-set',
        type: NotificationType.settlementRecorded,
        title: 'Settlement Recorded',
        message: 'Settlement recorded.',
        targetId: 'set-1',
        isRead: false,
      ),
      makeNotification(
        id: 'n-missing-exp',
        title: 'Updated Expense',
        message: 'Old expense update.',
        targetId: 'exp-deleted',
        isRead: false,
      ),
      makeNotification(
        id: 'n-missing-grp',
        title: 'Old Group',
        message: 'Group deleted.',
        groupId: 'grp-deleted',
        isRead: false,
      ),
    ]);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Notifications');

    // Expense notification -> Expense Details
    await tester.tap(find.text('New Expense'));
    await tester.pumpAndSettle();
    expect(find.text('Expense Details'), findsOneWidget);
    expect(
      notificationService.items.firstWhere((n) => n.notificationId == 'n-exp').isRead,
      isTrue,
    );
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // Settlement notification -> Settlement History
    await tester.tap(find.text('Settlement Recorded'));
    await tester.pumpAndSettle();
    expect(find.text('Settlements & Requests'), findsOneWidget);
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    // Deleted expense -> helpful SnackBar
    await tester.tap(find.text('Updated Expense'));
    await tester.pumpAndSettle();
    expect(find.text('This expense is no longer available.'), findsOneWidget);

    ScaffoldMessenger.of(tester.element(find.text('Old Group')))
        .clearSnackBars();
    await tester.pumpAndSettle();

    // Deleted group -> helpful SnackBar
    await tester.tap(find.text('Old Group'));
    await tester.pumpAndSettle();
    expect(find.text('This group is no longer available.'), findsOneWidget);
  });

  testWidgets('supports loading, error with Retry, and empty states', (
    tester,
  ) async {
    notificationService.stayLoading = true;
    await tester.pumpWidget(buildApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await _openDrawer(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationDrawer),
        matching: find.text('Notifications'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Loading notifications...'), findsOneWidget);

    // Switch to error state on a fresh app instance
    notificationService.stayLoading = false;
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    notificationService.failNextWatch = true;
    await _selectDrawerItem(tester, 'Notifications');
    expect(find.text('Failed to load notifications.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Retry recovers to empty state
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('No Notifications Yet'), findsOneWidget);
  });

  testWidgets('renders cleanly with zero overflow in light/dark themes at 320x640 and 360x800', (
    tester,
  ) async {
    notificationService.items.addAll([
      makeNotification(id: 'n-1', isRead: false),
      makeNotification(
        id: 'n-2',
        type: NotificationType.memberAdded,
        title: 'Member Added',
        message: 'Ali added Bilal Shah to "Murree Trip".',
        isRead: true,
      ),
    ]);

    for (final size in [const Size(320, 640), const Size(360, 800)]) {
      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(buildApp(mode: mode));
        await tester.pumpAndSettle();
        await _openDrawer(tester);
        await _selectDrawerItem(tester, 'Notifications');
        expect(
          tester.takeException(),
          isNull,
          reason: 'NotificationsScreen overflowed at $size in $mode',
        );
      }
    }
  });
}
