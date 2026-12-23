import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/group_balance.dart';
import '../models/settlement.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/balance_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../services/settlement_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/loading_indicator.dart';

/// Form screen for recording a settlement directly (when logged in as the
/// group admin) or submitting a pending settlement request for admin approval
/// (when logged in as a regular group member).
class RecordSettlementScreen extends StatefulWidget {
  const RecordSettlementScreen({
    super.key,
    required this.group,
    required this.authService,
    required this.firestoreService,
    required this.expenseService,
    required this.settlementService,
    this.balanceService = const BalanceService(),
    this.initialPaidBy,
    this.initialReceivedBy,
    this.initialAmount,
    this.onToggleTheme,
  });

  final Group group;
  final AuthService authService;
  final FirestoreService firestoreService;
  final ExpenseService expenseService;
  final SettlementService settlementService;
  final BalanceService balanceService;
  final String? initialPaidBy;
  final String? initialReceivedBy;
  final double? initialAmount;
  final VoidCallback? onToggleTheme;

  @override
  State<RecordSettlementScreen> createState() => _RecordSettlementScreenState();
}

class _RecordSettlementScreenState extends State<RecordSettlementScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  late Stream<List<Expense>> _expensesStream;
  late Stream<List<Settlement>> _settlementsStream;
  final Map<String, UserProfile?> _memberProfiles = {};

  String? _paidBy;
  String? _receivedBy;
  bool _initializedSelection = false;
  bool _isSaving = false;
  String? _errorMessage;

  bool get _isAdmin {
    final creatorUid = widget.group.createdBy.trim();
    final currentUid = widget.authService.currentUser?.uid.trim() ?? '';
    return creatorUid.isNotEmpty && currentUid == creatorUid;
  }

  List<String> get _memberUids {
    final ordered = <String>[];
    if (widget.group.createdBy.trim().isNotEmpty) {
      ordered.add(widget.group.createdBy.trim());
    }
    for (final raw in widget.group.memberIds) {
      final uid = raw.trim();
      if (uid.isNotEmpty && !ordered.contains(uid)) {
        ordered.add(uid);
      }
    }
    return ordered;
  }

  @override
  void initState() {
    super.initState();
    final initialAmount = widget.initialAmount;
    if (initialAmount != null && initialAmount.isFinite && initialAmount > 0) {
      _amountController.text = roundAmount(initialAmount).toStringAsFixed(2);
    }
    _expensesStream = widget.expenseService.watchGroupExpenses(widget.group.id);
    _settlementsStream =
        widget.settlementService.watchGroupSettlements(widget.group.id);
    _loadMemberProfiles();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadMemberProfiles() async {
    for (final uid in _memberUids) {
      try {
        _memberProfiles[uid] =
            await widget.firestoreService.getUserProfile(uid);
      } catch (_) {
        _memberProfiles[uid] = null;
      }
    }
    if (!mounted) return;
    setState(() {});
  }

  String _memberLabel(String uid) {
    final profile = _memberProfiles[uid];
    final currentUser = widget.authService.currentUser;
    final profileName = profile?.displayName.trim() ?? '';
    if (profileName.isNotEmpty) return profileName;
    if (currentUser != null && currentUser.uid == uid) {
      final authName = currentUser.displayName?.trim() ?? '';
      if (authName.isNotEmpty) return authName;
    }
    final profileEmail = profile?.email.trim() ?? '';
    if (profileEmail.isNotEmpty) return profileEmail;
    return 'Member';
  }

  void _initializeDefaultMembers(GroupBalanceSummary summary) {
    if (_initializedSelection) return;
    _initializedSelection = true;

    final uids = _memberUids;
    if (uids.length < 2) return;

    final debtors =
        summary.memberBalances.where((b) => b.netBalanceMinor < 0).toList();
    final creditors =
        summary.memberBalances.where((b) => b.netBalanceMinor > 0).toList();

    final prefillPaidBy = widget.initialPaidBy?.trim();
    final prefillReceivedBy = widget.initialReceivedBy?.trim();
    final hasPrefillPaid =
        prefillPaidBy != null && uids.contains(prefillPaidBy);
    final hasPrefillReceived =
        prefillReceivedBy != null && uids.contains(prefillReceivedBy);

    if (hasPrefillPaid &&
        hasPrefillReceived &&
        prefillPaidBy != prefillReceivedBy) {
      _paidBy = prefillPaidBy;
      _receivedBy = prefillReceivedBy;
      return;
    }

    if (hasPrefillPaid) {
      _paidBy = prefillPaidBy;
      _receivedBy = creditors
          .map((b) => b.uid)
          .firstWhere(
            (u) => u != _paidBy,
            orElse: () =>
                uids.firstWhere((u) => u != _paidBy, orElse: () => ''),
          );
      return;
    }

    if (hasPrefillReceived) {
      _receivedBy = prefillReceivedBy;
      _paidBy = debtors
          .map((b) => b.uid)
          .firstWhere(
            (u) => u != _receivedBy,
            orElse: () =>
                uids.firstWhere((u) => u != _receivedBy, orElse: () => ''),
          );
      return;
    }

    _paidBy = debtors.isNotEmpty ? debtors.first.uid : uids.first;
    _receivedBy = creditors.isNotEmpty
        ? creditors.first.uid
        : uids.firstWhere((u) => u != _paidBy, orElse: () => uids.last);
    if (_paidBy == _receivedBy) {
      _receivedBy = uids.firstWhere((u) => u != _paidBy, orElse: () => '');
    }
  }

  MemberBalance? _balanceFor(GroupBalanceSummary summary, String? uid) {
    if (uid == null) return null;
    for (final b in summary.memberBalances) {
      if (b.uid == uid) return b;
    }
    return null;
  }

  void _retryStreams() {
    setState(() {
      _expensesStream =
          widget.expenseService.watchGroupExpenses(widget.group.id);
      _settlementsStream =
          widget.settlementService.watchGroupSettlements(widget.group.id);
    });
  }

  Future<void> _submit(GroupBalanceSummary summary) async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _errorMessage = null;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final paidBy = _paidBy?.trim() ?? '';
    final receivedBy = _receivedBy?.trim() ?? '';
    if (paidBy.isEmpty || receivedBy.isEmpty) {
      setState(() {
        _errorMessage = 'Please select both payer and receiver.';
      });
      return;
    }
    if (paidBy == receivedBy) {
      setState(() {
        _errorMessage = 'Payer and receiver cannot be the same member.';
      });
      return;
    }

    final amount = double.tryParse(_amountController.text.trim());
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() {
        _errorMessage = 'Please enter a valid positive amount.';
      });
      return;
    }

    final payerNet = _balanceFor(summary, paidBy)?.netBalanceMinor ?? 0;
    final receiverNet = _balanceFor(summary, receivedBy)?.netBalanceMinor ?? 0;
    if (payerNet >= 0) {
      setState(() {
        _errorMessage =
            'The selected payer does not currently owe money in this group.';
      });
      return;
    }
    if (receiverNet <= 0) {
      setState(() {
        _errorMessage =
            'The selected receiver is not currently owed money in this group.';
      });
      return;
    }

    final amountMinor = amountToMinorUnits(amount);
    if (amountMinor > -payerNet) {
      setState(() {
        _errorMessage =
            'Settlement amount exceeds what the payer owes (${formatAmount(minorUnitsToAmount(-payerNet), widget.group.currencyCode)}).';
      });
      return;
    }
    if (amountMinor > receiverNet) {
      setState(() {
        _errorMessage =
            'Settlement amount exceeds what the receiver is owed (${formatAmount(minorUnitsToAmount(receiverNet), widget.group.currencyCode)}).';
      });
      return;
    }

    if (summary.hasSettlementInconsistency) {
      setState(() {
        _errorMessage = _isAdmin
            ? 'Group balances require accounting review before new settlements can be recorded.'
            : 'Group balances require accounting review before new settlement requests can be submitted.';
      });
      return;
    }

    final isAdmin = _isAdmin;
    final formatted =
        formatAmount(roundAmount(amount), widget.group.currencyCode);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          isAdmin ? 'Record Settlement' : 'Submit Settlement Request',
        ),
        content: Text(
          isAdmin
              ? 'Record ${_memberLabel(paidBy)} paying ${_memberLabel(receivedBy)} $formatted immediately? This will update group balances right away.'
              : 'Submit a request for ${_memberLabel(paidBy)} paying ${_memberLabel(receivedBy)} $formatted? It will remain Pending until the group admin approves it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 18),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(isAdmin ? 'Record' : 'Submit'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      if (isAdmin) {
        await widget.settlementService.recordSettlementAsAdmin(
          groupId: widget.group.id,
          paidBy: paidBy,
          receivedBy: receivedBy,
          amount: amount,
          note: _noteController.text.trim(),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Settlement of $formatted recorded.'),
          ),
        );
      } else {
        await widget.settlementService.submitSettlementRequest(
          groupId: widget.group.id,
          paidBy: paidBy,
          receivedBy: receivedBy,
          amount: amount,
          note: _noteController.text.trim(),
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Settlement request for $formatted submitted (Pending admin approval).',
            ),
          ),
        );
      }
      Navigator.of(context).pop(true);
    } on SettlementServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Could not record the settlement. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final memberUids = _memberUids;

    return Scaffold(
      appBar: CommonAppBar(
        title: _isAdmin ? 'Record Settlement' : 'Request Settlement',
        showBackButton: true,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      endDrawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.groups,
        isChildScreen: true,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: StreamBuilder<List<Expense>>(
          stream: _expensesStream,
          builder: (context, expSnap) {
            if (expSnap.connectionState == ConnectionState.waiting &&
                !expSnap.hasData &&
                !expSnap.hasError) {
              return const LoadingIndicator(
                message: 'Loading current balances...',
              );
            }
            if (expSnap.hasError) {
              return _ErrorView(
                message: expSnap.error is ExpenseServiceException
                    ? (expSnap.error as ExpenseServiceException).message
                    : 'Could not load group expenses.',
                onRetry: _retryStreams,
              );
            }

            return StreamBuilder<List<Settlement>>(
              stream: _settlementsStream,
              builder: (context, setSnap) {
                if (setSnap.connectionState == ConnectionState.waiting &&
                    !setSnap.hasData &&
                    !setSnap.hasError) {
                  return const LoadingIndicator(
                    message: 'Loading current balances...',
                  );
                }
                if (setSnap.hasError) {
                  return _ErrorView(
                    message: setSnap.error is SettlementServiceException
                        ? (setSnap.error as SettlementServiceException).message
                        : 'Could not load settlement history.',
                    onRetry: _retryStreams,
                  );
                }

                final expenses = expSnap.data ?? const <Expense>[];
                final settlements = setSnap.data ?? const <Settlement>[];
                final summary = widget.balanceService.calculateGroupBalances(
                  group: widget.group,
                  expenses: expenses,
                  settlements: settlements,
                );
                _initializeDefaultMembers(summary);

                final payerBalance = _balanceFor(summary, _paidBy);
                final receiverBalance = _balanceFor(summary, _receivedBy);
                final payerOwesMinor = (payerBalance?.netBalanceMinor ?? 0) < 0
                    ? -(payerBalance!.netBalanceMinor)
                    : 0;
                final receiverGetsMinor =
                    (receiverBalance?.netBalanceMinor ?? 0) > 0
                        ? receiverBalance!.netBalanceMinor
                        : 0;

                return Center(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(20),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Card(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Form(
                            key: _formKey,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  widget.group.name,
                                  style: theme.textTheme.titleLarge,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Currency: ${currencyDisplayLabel(widget.group.currencyCode)}',
                                  style: theme.textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 16),
                                if (_errorMessage != null) ...[
                                  AuthStatusBanner(
                                    message: _errorMessage!,
                                    isError: true,
                                  ),
                                  const SizedBox(height: 14),
                                ],
                                if (memberUids.length < 2)
                                  const AuthStatusBanner(
                                    message:
                                        'Add at least two members to record a settlement.',
                                    isError: true,
                                  )
                                else ...[
                                  DropdownButtonFormField<String>(
                                    key: ValueKey('paidBy_$_paidBy'),
                                    initialValue: _paidBy,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Paid By',
                                      prefixIcon: Icon(Icons.person_outline),
                                    ),
                                    items: memberUids
                                        .map(
                                          (uid) => DropdownMenuItem(
                                            value: uid,
                                            child: Text(
                                              _memberLabel(uid),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(growable: false),
                                    onChanged: _isSaving
                                        ? null
                                        : (value) {
                                            setState(() {
                                              _paidBy = value;
                                              if (_receivedBy == value) {
                                                _receivedBy = memberUids
                                                    .firstWhere(
                                                      (u) => u != value,
                                                      orElse: () => '',
                                                    );
                                              }
                                            });
                                          },
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Please select who paid.';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    payerOwesMinor > 0
                                        ? 'Remaining amount owed: ${formatAmount(minorUnitsToAmount(payerOwesMinor), widget.group.currencyCode)}'
                                        : 'This member does not owe money.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: payerOwesMinor > 0
                                          ? colorScheme.error
                                          : theme.textTheme.bodyMedium?.color,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  DropdownButtonFormField<String>(
                                    key: ValueKey('receivedBy_$_receivedBy'),
                                    initialValue: _receivedBy,
                                    isExpanded: true,
                                    decoration: const InputDecoration(
                                      labelText: 'Received By',
                                      prefixIcon: Icon(
                                        Icons.person_add_alt_outlined,
                                      ),
                                    ),
                                    items: memberUids
                                        .where((uid) => uid != _paidBy)
                                        .map(
                                          (uid) => DropdownMenuItem(
                                            value: uid,
                                            child: Text(
                                              _memberLabel(uid),
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                        )
                                        .toList(growable: false),
                                    onChanged: _isSaving
                                        ? null
                                        : (value) {
                                            setState(() {
                                              _receivedBy = value;
                                            });
                                          },
                                    validator: (value) {
                                      if (value == null || value.isEmpty) {
                                        return 'Please select who received.';
                                      }
                                      if (value == _paidBy) {
                                        return 'Payer and receiver must be different.';
                                      }
                                      return null;
                                    },
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    receiverGetsMinor > 0
                                        ? 'Remaining amount to receive: ${formatAmount(minorUnitsToAmount(receiverGetsMinor), widget.group.currencyCode)}'
                                        : 'This member is not owed money.',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: receiverGetsMinor > 0
                                          ? colorScheme.primary
                                          : theme.textTheme.bodyMedium?.color,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  CustomTextField(
                                    label:
                                        'Amount (${widget.group.currencyCode})',
                                    hintText: '0.00',
                                    controller: _amountController,
                                    enabled: !_isSaving,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                      decimal: true,
                                    ),
                                    prefixIcon: Icons.payments_outlined,
                                    validator: Validators.expenseAmount,
                                  ),
                                  const SizedBox(height: 16),
                                  CustomTextField(
                                    label: 'Note (Optional)',
                                    hintText: 'e.g. Monthly shared expenses',
                                    controller: _noteController,
                                    enabled: !_isSaving,
                                    maxLines: 2,
                                    prefixIcon: Icons.notes_rounded,
                                    validator: Validators.expenseDescription,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _isAdmin
                                        ? 'As group admin, this settlement will be recorded immediately and update balances right away.'
                                        : 'Requests remain Pending until approved by the group admin.',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 16),
                                  CustomButton(
                                    label: _isAdmin
                                        ? 'Record Settlement'
                                        : 'Submit Settlement Request',
                                    icon: _isAdmin
                                        ? Icons.check_rounded
                                        : Icons.send_rounded,
                                    isLoading: _isSaving,
                                    onPressed: (_isSaving ||
                                            summary.hasSettlementInconsistency)
                                        ? null
                                        : () => _submit(summary),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  AuthStatusBanner(message: message, isError: true),
                  const SizedBox(height: 16),
                  CustomButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    isOutlined: true,
                    onPressed: onRetry,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
