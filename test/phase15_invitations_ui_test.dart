import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/app_notification.dart';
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
  @override
  Future<List<Never>> getGroupExpenses(String groupId) async => const [];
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

class _FakeNotificationService extends NotificationService {
  @override
  Stream<List<AppNotification>> watchCurrentUserNotifications({
    int limit = NotificationService.defaultLimit,
  }) =>
      Stream.value(const []);

  @override
  Stream<int> watchUnreadCount({int limit = 100}) => Stream.value(0);
}

class _LiveInvitationService extends InvitationService {
  _LiveInvitationService({required this.targetGroup});

  final Group targetGroup;
  GroupInvitation? currentInvitation;
  final List<JoinRequest> requests = [];
  final _invController = StreamController<GroupInvitation?>.broadcast();
  final _reqController = StreamController<List<JoinRequest>>.broadcast();
  bool failNextWatch = false;
  int regenerateCalls = 0;
  int revokeCalls = 0;
  int approveCalls = 0;
  int rejectCalls = 0;

  void _emitInv(GroupInvitation? inv) {
    currentInvitation = inv;
    if (!_invController.isClosed) _invController.add(inv);
  }

  void _emitReqs() {
    if (!_reqController.isClosed) {
      _reqController.add(List<JoinRequest>.from(requests));
    }
  }

  @override
  Stream<GroupInvitation?> watchLatestGroupInvitation(String groupId) {
    if (failNextWatch) {
      failNextWatch = false;
      return Stream.error(
        const InvitationServiceException('Could not load invitation.'),
      );
    }
    late final StreamController<GroupInvitation?> out;
    StreamSubscription<GroupInvitation?>? sub;
    out = StreamController<GroupInvitation?>(
      onListen: () {
        out.add(currentInvitation);
        sub = _invController.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Stream<List<JoinRequest>> watchGroupJoinRequests(String groupId) {
    late final StreamController<List<JoinRequest>> out;
    StreamSubscription<List<JoinRequest>>? sub;
    out = StreamController<List<JoinRequest>>(
      onListen: () {
        out.add(List<JoinRequest>.from(requests));
        sub = _reqController.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<GroupInvitation> generateInvitation({
    required String groupId,
    Duration? expiry,
  }) async {
    final inv = GroupInvitation(
      invitationId: 'K7M9-P4R2',
      groupId: groupId,
      groupName: targetGroup.name,
      inviteCode: 'K7M9-P4R2',
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 23),
      expiresAt: DateTime(2026, 12, 30),
      isActive: true,
    );
    _emitInv(inv);
    return inv;
  }

  @override
  Future<GroupInvitation> regenerateInvitation({
    required String groupId,
    Duration? expiry,
  }) async {
    regenerateCalls++;
    final inv = GroupInvitation(
      invitationId: 'W2X3-Y4Z5',
      groupId: groupId,
      groupName: targetGroup.name,
      inviteCode: 'W2X3-Y4Z5',
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 23),
      expiresAt: DateTime(2026, 12, 30),
      isActive: true,
    );
    _emitInv(inv);
    return inv;
  }

  @override
  Future<void> revokeInvitation({required String groupId}) async {
    revokeCalls++;
    _emitInv(currentInvitation?.copyWith(isActive: false));
  }

  @override
  Future<ValidatedInvitation> validateInvitationCode(String rawCode) async {
    final code = InvitationService.normalizeCode(rawCode);
    if (currentInvitation == null || currentInvitation!.inviteCode != code) {
      throw const InvitationServiceException('Invalid invitation code.');
    }
    if (!currentInvitation!.isActive) {
      throw const InvitationServiceException('This invitation code has been revoked.');
    }
    return ValidatedInvitation(invitation: currentInvitation!, group: targetGroup);
  }

  @override
  Future<JoinRequest> submitJoinRequest(String rawCode) async {
    await validateInvitationCode(rawCode);
    final req = JoinRequest(
      requestId: 'req-${requests.length + 1}',
      groupId: targetGroup.id,
      groupName: targetGroup.name,
      requesterUid: 'ahmed',
      requesterName: 'Ahmed Raza',
      requesterEmail: 'ahmed@example.com',
      requestedAt: DateTime(2026, 12, 23),
      status: JoinRequestStatus.pending,
    );
    requests.add(req);
    _emitReqs();
    return req;
  }

  @override
  Future<void> approveJoinRequest({
    required String groupId,
    required String requestId,
  }) async {
    approveCalls++;
    final idx = requests.indexWhere((r) => r.requestId == requestId);
    if (idx != -1) {
      requests[idx] = requests[idx].copyWith(
        status: JoinRequestStatus.approved,
        reviewedBy: 'ali',
        reviewedAt: DateTime(2026, 12, 23),
      );
      _emitReqs();
    }
  }

  @override
  Future<void> rejectJoinRequest({
    required String groupId,
    required String requestId,
    String? reason,
  }) async {
    rejectCalls++;
    final idx = requests.indexWhere((r) => r.requestId == requestId);
    if (idx != -1) {
      requests[idx] = requests[idx].copyWith(
        status: JoinRequestStatus.rejected,
        reviewedBy: 'ali',
        reviewedAt: DateTime(2026, 12, 23),
        rejectionReason: reason,
      );
      _emitReqs();
    }
  }

  void dispose() {
    _invController.close();
    _reqController.close();
  }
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
  late _FakeNotificationService notificationService;
  late _LiveInvitationService invitationService;
  late SettingsService settingsService;
  late Group group;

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
      ..profiles['ali'] = UserProfile(uid: 'ali', displayName: 'Ali Khan', email: 'ali@example.com');
    group = Group(
      id: 'grp-1',
      name: 'Hunza Trip',
      description: 'Summer getaway',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: const ['ali'],
      createdAt: DateTime(2026, 12, 1),
    );
    groupService = _FakeGroupService()..groups.add(group);
    expenseService = _FakeExpenseService();
    settlementService = _FakeSettlementService();
    activityService = _FakeActivityService();
    notificationService = _FakeNotificationService();
    invitationService = _LiveInvitationService(targetGroup: group);
    settingsService = SettingsService();
  });

  tearDown(() {
    authService.dispose();
    invitationService.dispose();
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

  testWidgets('JoinGroupScreen validates empty/invalid codes, previews valid group, and submits request', (
    tester,
  ) async {
    firestoreService.profiles['ahmed'] = UserProfile(
      uid: 'ahmed',
      displayName: 'Ahmed Raza',
      email: 'ahmed@example.com',
    );
    authService.setUser(
      _TestUser(uid: 'ahmed', email: 'ahmed@example.com', displayName: 'Ahmed Raza'),
    );
    invitationService.currentInvitation = GroupInvitation(
      invitationId: 'K7M9-P4R2',
      groupId: group.id,
      groupName: group.name,
      inviteCode: 'K7M9-P4R2',
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 23),
      expiresAt: DateTime(2026, 12, 30),
      isActive: true,
    );

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'Join Group');

    // Top-level screen has NO Back arrow
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('Enter Invitation Code'), findsOneWidget);

    // Empty validation
    await tester.tap(find.text('Validate Code'));
    await tester.pumpAndSettle();
    expect(find.text('Please enter an invitation code.'), findsOneWidget);

    // Invalid code error
    await tester.enterText(find.byType(TextFormField), 'BAD1-CODE');
    await tester.tap(find.text('Validate Code'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid invitation code.'), findsOneWidget);

    // Valid code preview + submit confirmation
    await tester.enterText(find.byType(TextFormField), 'k7m9 p4r2');
    await tester.tap(find.text('Validate Code'));
    await tester.pumpAndSettle();
    expect(find.text('Hunza Trip'), findsOneWidget);
    expect(find.text('Request to Join'), findsOneWidget);

    await tester.tap(find.text('Request to Join'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Join request sent to "Hunza Trip"'), findsOneWidget);
    expect(invitationService.requests, hasLength(1));
  });

  testWidgets('admin manages invitation code and approves/rejects join requests from Group Details Invites chip', (
    tester,
  ) async {
    invitationService.requests.addAll([
      JoinRequest(
        requestId: 'req-1',
        groupId: group.id,
        groupName: group.name,
        requesterUid: 'ahmed',
        requesterName: 'Ahmed Raza',
        requesterEmail: 'ahmed@example.com',
        requestedAt: DateTime(2026, 12, 23),
        status: JoinRequestStatus.pending,
      ),
      JoinRequest(
        requestId: 'req-2',
        groupId: group.id,
        groupName: group.name,
        requesterUid: 'bilal',
        requesterName: 'Bilal Shah',
        requesterEmail: 'bilal@example.com',
        requestedAt: DateTime(2026, 12, 22),
        status: JoinRequestStatus.pending,
      ),
    ]);

    await tester.pumpWidget(buildApp());
    await tester.pumpAndSettle();
    await _openDrawer(tester);
    await _selectDrawerItem(tester, 'My Groups');
    await tester.tap(find.text('Hunza Trip'));
    await tester.pumpAndSettle();

    // Admin sees Invites chip
    await tester.tap(find.widgetWithText(ActionChip, 'Invites'));
    await tester.pumpAndSettle();

    // Child screen has Back + Menu
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byTooltip('Open navigation menu'), findsOneWidget);

    // Generate code
    await tester.tap(find.text('Generate Code'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(SelectableText, 'K7M9-P4R2'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);

    // Regenerate with confirmation
    await tester.tap(find.text('Regenerate'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Regenerate'),
      ),
    );
    await tester.pumpAndSettle();
    expect(invitationService.regenerateCalls, 1);
    expect(find.widgetWithText(SelectableText, 'W2X3-Y4Z5'), findsOneWidget);

    // Revoke with confirmation
    await tester.tap(find.text('Revoke'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Revoke'),
      ),
    );
    await tester.pumpAndSettle();
    expect(invitationService.revokeCalls, 1);
    expect(find.text('Revoked'), findsOneWidget);

    // Approve first request
    final approveButtons = find.widgetWithText(ElevatedButton, 'Approve');
    await tester.ensureVisible(approveButtons.first);
    await tester.tap(approveButtons.first);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Approve'),
      ),
    );
    await tester.pumpAndSettle();
    expect(invitationService.approveCalls, 1);
    expect(find.text('Approved'), findsOneWidget);

    // Reject second request with optional reason
    final rejectBtn = find.widgetWithText(TextButton, 'Reject').first;
    await tester.ensureVisible(rejectBtn);
    await tester.tap(rejectBtn);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)),
      'Group is full',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Reject'),
      ),
    );
    await tester.pumpAndSettle();
    expect(invitationService.rejectCalls, 1);
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.text('Reason: Group is full'), findsOneWidget);
  });

  testWidgets('renders cleanly with zero overflow in light/dark themes at 320x640 and 360x800', (
    tester,
  ) async {
    invitationService.currentInvitation = GroupInvitation(
      invitationId: 'K7M9-P4R2',
      groupId: group.id,
      groupName: group.name,
      inviteCode: 'K7M9-P4R2',
      createdBy: 'ali',
      createdAt: DateTime(2026, 12, 23),
      expiresAt: DateTime(2026, 12, 30),
      isActive: true,
    );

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
        await _openDrawer(tester);
        await _selectDrawerItem(tester, 'Join Group');
        expect(tester.takeException(), isNull);

        await _openDrawer(tester);
        await _selectDrawerItem(tester, 'My Groups');
        await tester.tap(find.text('Hunza Trip'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ActionChip, 'Invites'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });
}
