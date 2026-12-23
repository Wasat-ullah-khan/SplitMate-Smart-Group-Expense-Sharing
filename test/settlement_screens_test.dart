import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:splitmate/app.dart';
import 'package:splitmate/models/expense.dart';
import 'package:splitmate/models/group.dart';
import 'package:splitmate/models/settlement.dart';
import 'package:splitmate/models/settlement_request.dart';
import 'package:splitmate/models/user_profile.dart';
import 'package:splitmate/navigation/app_routes.dart';
import 'package:splitmate/services/auth_service.dart';
import 'package:splitmate/services/expense_service.dart';
import 'package:splitmate/services/firestore_service.dart';
import 'package:splitmate/services/group_service.dart';
import 'package:splitmate/services/settlement_service.dart';

class _TestUser implements User {
  _TestUser({required this.uid});

  @override
  final String uid;

  @override
  String? get email => '$uid@example.com';

  @override
  String? get displayName => uid == 'ali' ? 'Ali' : 'Ahmed';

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

  void setUser(User? user) {
    _currentUser = user;
    _controller.add(user);
  }

  void dispose() => _controller.close();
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
  final Map<String, Group> groups = {};

  @override
  Future<Group?> getGroup(String groupId) async => groups[groupId];
}

class _FakeExpenseService extends ExpenseService {
  final Map<String, List<Expense>> _byGroup = {};

  void setExpenses(String groupId, List<Expense> list) {
    _byGroup[groupId] = List<Expense>.from(list);
  }

  @override
  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    return Stream.value(List<Expense>.from(_byGroup[groupId] ?? const []));
  }
}

class _FakeSettlementService extends SettlementService {
  _FakeSettlementService({required this.currentUid});

  String currentUid;
  final Map<String, List<Settlement>> _settlementsByGroup = {};
  final Map<String, List<SettlementRequest>> _requestsByGroup = {};
  final Map<String, StreamController<List<Settlement>>> _setControllers = {};
  final Map<String, StreamController<List<SettlementRequest>>> _reqControllers = {};

  StreamController<List<Settlement>> _setCtrl(String groupId) =>
      _setControllers.putIfAbsent(
        groupId,
        () => StreamController<List<Settlement>>.broadcast(),
      );

  StreamController<List<SettlementRequest>> _reqCtrl(String groupId) =>
      _reqControllers.putIfAbsent(
        groupId,
        () => StreamController<List<SettlementRequest>>.broadcast(),
      );

  void setSettlements(String groupId, List<Settlement> list) {
    _settlementsByGroup[groupId] = List<Settlement>.from(list);
    final c = _setControllers[groupId];
    if (c != null && !c.isClosed) {
      c.add(List<Settlement>.from(list));
    }
  }

  void setRequests(String groupId, List<SettlementRequest> list) {
    _requestsByGroup[groupId] = List<SettlementRequest>.from(list);
    final c = _reqControllers[groupId];
    if (c != null && !c.isClosed) {
      c.add(List<SettlementRequest>.from(list));
    }
  }

  @override
  Stream<List<Settlement>> watchGroupSettlements(String groupId) {
    final ctrl = _setCtrl(groupId);
    late final StreamController<List<Settlement>> out;
    StreamSubscription<List<Settlement>>? sub;
    out = StreamController<List<Settlement>>(
      onListen: () {
        out.add(List<Settlement>.from(_settlementsByGroup[groupId] ?? const []));
        sub = ctrl.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Stream<List<SettlementRequest>> watchGroupSettlementRequests(String groupId) {
    final ctrl = _reqCtrl(groupId);
    late final StreamController<List<SettlementRequest>> out;
    StreamSubscription<List<SettlementRequest>>? sub;
    out = StreamController<List<SettlementRequest>>(
      onListen: () {
        out.add(
          List<SettlementRequest>.from(_requestsByGroup[groupId] ?? const []),
        );
        sub = ctrl.stream.listen(out.add, onError: out.addError);
      },
      onCancel: () async => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  Future<Settlement> recordSettlementAsAdmin({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
    int maxRevisionRetries = 2,
  }) async {
    final settlement = Settlement(
      id: 'direct-${(_settlementsByGroup[groupId]?.length ?? 0) + 1}',
      groupId: groupId,
      paidBy: paidBy,
      receivedBy: receivedBy,
      amount: roundAmount(amount),
      currencyCode: 'PKR',
      note: (note ?? '').trim(),
      status: SettlementStatus.approved,
      source: SettlementSource.adminDirect,
      createdBy: currentUid,
      createdAt: DateTime(2026, 12, 23, 15, 50),
    );
    setSettlements(groupId, [settlement, ...?_settlementsByGroup[groupId]]);
    return settlement;
  }

  @override
  Future<SettlementRequest> submitSettlementRequest({
    required String groupId,
    required String paidBy,
    required String receivedBy,
    required double amount,
    String? note,
  }) async {
    final req = SettlementRequest(
      id: 'req-${(_requestsByGroup[groupId]?.length ?? 0) + 1}',
      groupId: groupId,
      paidBy: paidBy,
      receivedBy: receivedBy,
      amount: roundAmount(amount),
      currencyCode: 'PKR',
      note: (note ?? '').trim(),
      status: SettlementRequestStatus.pending,
      requestedBy: currentUid,
      requestedAt: DateTime(2026, 12, 23, 15, 30),
    );
    setRequests(groupId, [req, ...?_requestsByGroup[groupId]]);
    return req;
  }

  @override
  Future<Settlement> approveSettlementRequest({
    required String groupId,
    required String requestId,
    int maxRevisionRetries = 2,
  }) async {
    final list = _requestsByGroup[groupId] ?? const [];
    final req = list.firstWhere((r) => r.id == requestId);
    final updatedReqs = list
        .map(
          (r) => r.id == requestId
              ? r.copyWith(
                  status: SettlementRequestStatus.approved,
                  reviewedBy: currentUid,
                  reviewedAt: DateTime(2026, 12, 23, 15, 45),
                )
              : r,
        )
        .toList(growable: false);
    setRequests(groupId, updatedReqs);

    final settlement = Settlement(
      id: req.id,
      groupId: groupId,
      paidBy: req.paidBy,
      receivedBy: req.receivedBy,
      amount: req.amount,
      currencyCode: req.currencyCode,
      note: req.note,
      status: SettlementStatus.approved,
      source: SettlementSource.memberRequest,
      requestId: req.id,
      requestedBy: req.requestedBy,
      createdBy: currentUid,
      createdAt: DateTime(2026, 12, 23, 15, 45),
    );
    setSettlements(groupId, [settlement, ...?_settlementsByGroup[groupId]]);
    return settlement;
  }

  @override
  Future<void> rejectSettlementRequest({
    required String groupId,
    required String requestId,
    String? reason,
  }) async {
    final list = _requestsByGroup[groupId] ?? const [];
    final updatedReqs = list
        .map(
          (r) => r.id == requestId
              ? r.copyWith(
                  status: SettlementRequestStatus.rejected,
                  reviewedBy: currentUid,
                  reviewedAt: DateTime(2026, 12, 23, 15, 45),
                  rejectionReason: reason,
                )
              : r,
        )
        .toList(growable: false);
    setRequests(groupId, updatedReqs);
  }

  void dispose() {
    for (final c in _setControllers.values) {
      c.close();
    }
    for (final c in _reqControllers.values) {
      c.close();
    }
  }
}

void main() {
  late _FakeAuthService authService;
  late _FakeFirestoreService firestoreService;
  late _FakeGroupService groupService;
  late _FakeExpenseService expenseService;
  late _FakeSettlementService settlementService;
  late Group group;

  setUp(() {
    authService = _FakeAuthService(initialUser: _TestUser(uid: 'ali'));
    firestoreService = _FakeFirestoreService()
      ..profiles['ali'] = const UserProfile(
        uid: 'ali',
        displayName: 'Ali',
        email: 'ali@example.com',
      )
      ..profiles['ahmed'] = const UserProfile(
        uid: 'ahmed',
        displayName: 'Ahmed',
        email: 'ahmed@example.com',
      );
    group = const Group(
      id: 'g1',
      name: 'Flatmates',
      currencyCode: 'PKR',
      createdBy: 'ali',
      memberIds: ['ali', 'ahmed'],
    );
    groupService = _FakeGroupService()..groups['g1'] = group;
    expenseService = _FakeExpenseService()
      ..setExpenses('g1', [
        const Expense(
          id: 'e1',
          groupId: 'g1',
          title: 'Rent',
          amount: 1000,
          currencyCode: 'PKR',
          category: 'Rent',
          paidBy: 'ali',
          participantIds: ['ali', 'ahmed'],
          splitType: ExpenseSplitType.equal,
          splits: {'ali': 500, 'ahmed': 500},
          createdBy: 'ali',
        ),
      ]);
    settlementService = _FakeSettlementService(currentUid: 'ali');
  });

  tearDown(() {
    authService.dispose();
    settlementService.dispose();
  });

  Widget buildApp() {
    return SplitMateApp(
      authService: authService,
      firestoreService: firestoreService,
      groupService: groupService,
      expenseService: expenseService,
      settlementService: settlementService,
    );
  }

  testWidgets('Member submits pending request without changing balances until admin approves', (
    tester,
  ) async {
    authService.setUser(_TestUser(uid: 'ahmed'));
    settlementService.currentUid = 'ahmed';

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: group);
    await tester.pumpAndSettle();

    expect(find.text('Ahmed owes Ali PKR 500.00.'), findsOneWidget);

    await tester.tap(find.text('Submit Settlement Request'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount (PKR)'),
      '200',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note (Optional)'),
      'Partial transfer',
    );

    final submitBtn = find.text('Submit Settlement Request');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    // Confirm dialog
    expect(find.text('Submit'), findsOneWidget);
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();

    // Balance is STILL 500.00 because request is pending!
    expect(find.text('Ahmed owes Ali PKR 500.00.'), findsOneWidget);

    // Non-admin opens Settlements & Requests -> sees Pending, NO Approve/Reject
    await tester.tap(find.text('Settlements & Requests'));
    await tester.pumpAndSettle();
    expect(find.text('Your Pending Requests (1)'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);
    expect(find.text('Approve'), findsNothing);
    expect(find.text('Reject'), findsNothing);
  });

  testWidgets('Admin approves pending request and balances update live', (
    tester,
  ) async {
    settlementService.setRequests('g1', [
      SettlementRequest(
        id: 'req-1',
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 200,
        currencyCode: 'PKR',
        note: 'Cash paid',
        status: SettlementRequestStatus.pending,
        requestedBy: 'ahmed',
        requestedAt: DateTime(2026, 12, 23, 15, 30),
      ),
    ]);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: group);
    await tester.pumpAndSettle();

    expect(find.text('Ahmed owes Ali PKR 500.00.'), findsOneWidget);

    await tester.tap(find.text('Settlements & Requests'));
    await tester.pumpAndSettle();

    expect(find.text('Pending Settlement Requests (1)'), findsOneWidget);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();

    // Confirm approval dialog
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Approve'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Completed Settlements (1)'), findsOneWidget);
    expect(find.text('Approved Request'), findsOneWidget);
    expect(find.text('Ahmed paid Ali — PKR 200.00'), findsOneWidget);
    expect(
      find.text('Requested by Ahmed • Approved by Ali'),
      findsOneWidget,
    );

    // Navigate back to Balances -> updated to 300.00
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('Ahmed owes Ali PKR 300.00.'), findsOneWidget);
  });

  testWidgets('Admin records settlement directly without pending request and updates balances immediately', (
    tester,
  ) async {
    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.groupBalances, arguments: group);
    await tester.pumpAndSettle();

    expect(find.text('Ahmed owes Ali PKR 500.00.'), findsOneWidget);
    expect(find.text('Record Settlement'), findsOneWidget);
    expect(find.text('Submit Settlement Request'), findsNothing);

    await tester.tap(find.text('Record Settlement'));
    await tester.pumpAndSettle();

    expect(
      find.text(
        'As group admin, this settlement will be recorded immediately and update balances right away.',
      ),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Amount (PKR)'),
      '200',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Note (Optional)'),
      'Cash handed over',
    );

    final recordBtn = find.widgetWithText(ElevatedButton, 'Record Settlement');
    await tester.ensureVisible(recordBtn);
    await tester.tap(recordBtn);
    await tester.pumpAndSettle();

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(ElevatedButton, 'Record'),
      ),
    );
    await tester.pumpAndSettle();

    // Balance updated immediately
    expect(find.text('Ahmed owes Ali PKR 300.00.'), findsOneWidget);

    // Open history: shows Completed Settlements with 'Recorded by Admin', no pending requests
    await tester.tap(find.text('Settlements & Requests'));
    await tester.pumpAndSettle();
    expect(find.text('Pending Settlement Requests (1)'), findsNothing);
    expect(find.text('Completed Settlements (1)'), findsOneWidget);
    expect(find.text('Recorded by Admin'), findsOneWidget);
    expect(find.text('Recorded by Ali'), findsOneWidget);
    expect(find.text('Ahmed paid Ali — PKR 200.00'), findsOneWidget);
  });

  testWidgets('Admin rejects pending request and history separates rejected from completed settlements', (
    tester,
  ) async {
    settlementService.setSettlements('g1', [
      Settlement(
        id: 'direct-1',
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 150,
        currencyCode: 'PKR',
        status: SettlementStatus.approved,
        source: SettlementSource.adminDirect,
        createdBy: 'ali',
        createdAt: DateTime(2026, 12, 23, 14, 0),
      ),
    ]);
    settlementService.setRequests('g1', [
      SettlementRequest(
        id: 'req-1',
        groupId: 'g1',
        paidBy: 'ahmed',
        receivedBy: 'ali',
        amount: 100,
        currencyCode: 'PKR',
        status: SettlementRequestStatus.pending,
        requestedBy: 'ahmed',
        requestedAt: DateTime(2026, 12, 23, 15, 0),
      ),
    ]);

    await tester.pumpWidget(buildApp());
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed(AppRoutes.settlementHistory, arguments: group);
    await tester.pumpAndSettle();

    expect(find.text('Pending Settlement Requests (1)'), findsOneWidget);
    expect(find.text('Completed Settlements (1)'), findsOneWidget);

    await tester.tap(find.text('Reject'));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'Transfer not found',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(TextButton, 'Reject'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Completed Settlements (1)'), findsOneWidget);
    expect(find.text('Rejected Requests (1)'), findsOneWidget);
    expect(find.text('Reason: Transfer not found'), findsOneWidget);
  });
}
