import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/settlement.dart';
import '../models/settlement_request.dart';
import '../models/user_profile.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/settlement_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Displays real-time pending/rejected settlement requests and approved
/// settlement history for a SplitMate group.
///
/// Group admins (`group.createdBy`) can approve or reject pending requests with
/// confirmation dialogs; non-admin members can view statuses and submit requests.
class SettlementHistoryScreen extends StatefulWidget {
  const SettlementHistoryScreen({
    super.key,
    required this.group,
    required this.authService,
    required this.firestoreService,
    required this.settlementService,
    this.onToggleTheme,
  });

  final Group group;
  final AuthService authService;
  final FirestoreService firestoreService;
  final SettlementService settlementService;
  final VoidCallback? onToggleTheme;

  @override
  State<SettlementHistoryScreen> createState() =>
      _SettlementHistoryScreenState();
}

class _SettlementHistoryScreenState extends State<SettlementHistoryScreen> {
  late Stream<List<Settlement>> _settlementsStream;
  late Stream<List<SettlementRequest>> _requestsStream;
  final Map<String, UserProfile?> _memberProfiles = {};
  final Set<String> _requestedUids = {};
  String? _processingRequestId;
  String? _actionErrorMessage;

  bool get _isAdmin {
    final uid = widget.authService.currentUser?.uid.trim() ?? '';
    return uid.isNotEmpty && uid == widget.group.createdBy.trim();
  }

  @override
  void initState() {
    super.initState();
    _settlementsStream =
        widget.settlementService.watchGroupSettlements(widget.group.id);
    _requestsStream =
        widget.settlementService.watchGroupSettlementRequests(widget.group.id);
    _loadProfiles(widget.group.memberIds);
  }

  Future<void> _loadProfiles(List<String> uids) async {
    final missing = uids
        .map((u) => u.trim())
        .where((u) => u.isNotEmpty && !_requestedUids.contains(u))
        .toList(growable: false);
    if (missing.isEmpty) return;

    _requestedUids.addAll(missing);
    for (final uid in missing) {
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

  void _ensureProfiles({
    required List<Settlement> settlements,
    required List<SettlementRequest> requests,
  }) {
    final uids = <String>[];
    for (final s in settlements) {
      uids.add(s.paidBy);
      uids.add(s.receivedBy);
      uids.add(s.createdBy);
      if (s.requestedBy != null) uids.add(s.requestedBy!);
    }
    for (final r in requests) {
      uids.add(r.paidBy);
      uids.add(r.receivedBy);
      uids.add(r.requestedBy);
      if (r.reviewedBy != null) uids.add(r.reviewedBy!);
    }
    final hasMissing = uids.any(
      (u) => u.trim().isNotEmpty && !_requestedUids.contains(u.trim()),
    );
    if (!hasMissing) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadProfiles(uids);
    });
  }

  void _retry() {
    setState(() {
      _actionErrorMessage = null;
      _settlementsStream =
          widget.settlementService.watchGroupSettlements(widget.group.id);
      _requestsStream = widget.settlementService
          .watchGroupSettlementRequests(widget.group.id);
    });
  }

  String _memberName(String uid) {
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

  String _formatDateTime(DateTime? date) {
    if (date == null) return 'Pending';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final monthName = months[date.month - 1];
    final hour12 = date.hour % 12 == 0 ? 12 : date.hour % 12;
    final minute = date.minute.toString().padLeft(2, '0');
    final period = date.hour >= 12 ? 'PM' : 'AM';
    return '${date.day} $monthName ${date.year} • $hour12:$minute $period';
  }

  void _openRecordSettlement() {
    Navigator.of(context).pushNamed(
      AppRoutes.recordSettlement,
      arguments: widget.group,
    );
  }

  Future<void> _confirmApprove(SettlementRequest request) async {
    if (_processingRequestId != null || !_isAdmin) return;

    final payerName = _memberName(request.paidBy);
    final receiverName = _memberName(request.receivedBy);
    final formatted = formatAmount(request.amount, request.currencyCode);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Approve Settlement'),
        content: Text(
          'Approve $payerName paying $receiverName $formatted? This will update group balances.',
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
            child: const Text('Approve'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() {
      _processingRequestId = request.id;
      _actionErrorMessage = null;
    });

    try {
      await widget.settlementService.approveSettlementRequest(
        groupId: widget.group.id,
        requestId: request.id,
      );
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Settlement of $formatted approved.')),
      );
    } on SettlementServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
        _actionErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
        _actionErrorMessage =
            'Could not approve the settlement request. Please try again.';
      });
    }
  }

  Future<void> _confirmReject(SettlementRequest request) async {
    if (_processingRequestId != null || !_isAdmin) return;

    final payerName = _memberName(request.paidBy);
    final receiverName = _memberName(request.receivedBy);
    final formatted = formatAmount(request.amount, request.currencyCode);

    final result = await showDialog<({bool confirmed, String reason})>(
      context: context,
      builder: (_) => _RejectSettlementDialog(
        payerName: payerName,
        receiverName: receiverName,
        formattedAmount: formatted,
      ),
    );

    if (result == null || !result.confirmed || !mounted) return;
    final reason = result.reason;

    setState(() {
      _processingRequestId = request.id;
      _actionErrorMessage = null;
    });

    try {
      await widget.settlementService.rejectSettlementRequest(
        groupId: widget.group.id,
        requestId: request.id,
        reason: reason,
      );
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Settlement request rejected.')),
      );
    } on SettlementServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
        _actionErrorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _processingRequestId = null;
        _actionErrorMessage =
            'Could not reject the settlement request. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final currentUid = widget.authService.currentUser?.uid.trim() ?? '';

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Settlements & Requests',
        showBackButton: true,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
        actions: [
          IconButton(
            tooltip: _isAdmin ? 'Record Settlement' : 'Request Settlement',
            onPressed: _openRecordSettlement,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      endDrawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.groups,
        isChildScreen: true,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: StreamBuilder<List<SettlementRequest>>(
          stream: _requestsStream,
          builder: (context, reqSnap) {
            return StreamBuilder<List<Settlement>>(
              stream: _settlementsStream,
              builder: (context, setSnap) {
                final waitingRequests =
                    reqSnap.connectionState == ConnectionState.waiting &&
                        !reqSnap.hasData &&
                        !reqSnap.hasError;
                final waitingSettlements =
                    setSnap.connectionState == ConnectionState.waiting &&
                        !setSnap.hasData &&
                        !setSnap.hasError;

                if (waitingRequests || waitingSettlements) {
                  return const LoadingIndicator(
                    message: 'Loading settlement history...',
                  );
                }

                if (reqSnap.hasError || setSnap.hasError) {
                  final error = reqSnap.error ?? setSnap.error;
                  final message = error is SettlementServiceException
                      ? error.message
                      : 'Could not load settlement history. Please try again.';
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
                                AuthStatusBanner(
                                  message: message,
                                  isError: true,
                                ),
                                const SizedBox(height: 16),
                                CustomButton(
                                  label: 'Retry',
                                  icon: Icons.refresh_rounded,
                                  isOutlined: true,
                                  onPressed: _retry,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                final allRequests =
                    reqSnap.data ?? const <SettlementRequest>[];
                final approvedSettlements =
                    setSnap.data ?? const <Settlement>[];
                _ensureProfiles(
                  settlements: approvedSettlements,
                  requests: allRequests,
                );

                final pendingRequests = allRequests
                    .where((r) => r.status == SettlementRequestStatus.pending)
                    .toList(growable: false);
                final visiblePending = _isAdmin
                    ? pendingRequests
                    : pendingRequests
                        .where(
                          (r) =>
                              r.requestedBy == currentUid ||
                              r.paidBy == currentUid ||
                              r.receivedBy == currentUid,
                        )
                        .toList(growable: false);
                final rejectedRequests = allRequests
                    .where((r) => r.status == SettlementRequestStatus.rejected)
                    .toList(growable: false);

                if (visiblePending.isEmpty &&
                    approvedSettlements.isEmpty &&
                    rejectedRequests.isEmpty) {
                  return Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: Card(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.12),
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.handshake_outlined,
                                    size: 40,
                                    color: colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                Text(
                                  'No Settlements Yet',
                                  style: theme.textTheme.headlineMedium,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Submitted settlement requests and approved payments for ${widget.group.name} will appear here.',
                                  style: theme.textTheme.bodyMedium,
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 24),
                                CustomButton(
                                  label: _isAdmin
                                      ? 'Record Settlement'
                                      : 'Submit Settlement Request',
                                  icon: _isAdmin
                                      ? Icons.handshake_outlined
                                      : Icons.send_rounded,
                                  onPressed: _openRecordSettlement,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }

                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      children: [
                        if (_actionErrorMessage != null) ...[
                          AuthStatusBanner(
                            message: _actionErrorMessage!,
                            isError: true,
                          ),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _isAdmin
                                    ? 'Admin Review & History'
                                    : 'Settlement Activity',
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            SizedBox(
                              height: 40,
                              child: ElevatedButton.icon(
                                onPressed: _openRecordSettlement,
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 40),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                ),
                                icon: const Icon(Icons.add_rounded, size: 18),
                                label: Text(_isAdmin ? 'Record' : 'Request'),
                              ),
                            ),
                          ],
                        ),
                        if (visiblePending.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            _isAdmin
                                ? 'Pending Settlement Requests (${visiblePending.length})'
                                : 'Your Pending Requests (${visiblePending.length})',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 10),
                          for (final req in visiblePending) ...[
                            _RequestCard(
                              request: req,
                              payerName: _memberName(req.paidBy),
                              receiverName: _memberName(req.receivedBy),
                              requesterName: _memberName(req.requestedBy),
                              formattedAmount:
                                  formatAmount(req.amount, req.currencyCode),
                              dateLabel: _formatDateTime(req.requestedAt),
                              isAdmin: _isAdmin,
                              isProcessing: _processingRequestId == req.id,
                              disableActions: _processingRequestId != null,
                              onApprove: () => _confirmApprove(req),
                              onReject: () => _confirmReject(req),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                        const SizedBox(height: 16),
                        Text(
                          'Completed Settlements (${approvedSettlements.length})',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 10),
                        if (approvedSettlements.isEmpty)
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                'No completed settlements yet.',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          )
                        else
                          for (final settlement in approvedSettlements) ...[
                            _SettlementCard(
                              payerName: _memberName(settlement.paidBy),
                              receiverName: _memberName(settlement.receivedBy),
                              sourceLabel: settlement.source.label,
                              attributionLine: settlement.source ==
                                          SettlementSource.memberRequest &&
                                      settlement.requestedBy != null
                                  ? 'Requested by ${_memberName(settlement.requestedBy!)} • Approved by ${_memberName(settlement.createdBy)}'
                                  : 'Recorded by ${_memberName(settlement.createdBy)}',
                              formattedAmount: formatAmount(
                                settlement.amount,
                                settlement.currencyCode,
                              ),
                              dateLabel: _formatDateTime(settlement.createdAt),
                              note: settlement.note,
                            ),
                            const SizedBox(height: 10),
                          ],
                        if (rejectedRequests.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text(
                            'Rejected Requests (${rejectedRequests.length})',
                            style: theme.textTheme.titleLarge,
                          ),
                          const SizedBox(height: 10),
                          for (final req in rejectedRequests) ...[
                            _RequestCard(
                              request: req,
                              payerName: _memberName(req.paidBy),
                              receiverName: _memberName(req.receivedBy),
                              requesterName: _memberName(req.requestedBy),
                              formattedAmount:
                                  formatAmount(req.amount, req.currencyCode),
                              dateLabel: _formatDateTime(
                                req.reviewedAt ?? req.requestedAt,
                              ),
                              isAdmin: false,
                              isProcessing: false,
                              disableActions: true,
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ],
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

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.payerName,
    required this.receiverName,
    required this.requesterName,
    required this.formattedAmount,
    required this.dateLabel,
    required this.isAdmin,
    required this.isProcessing,
    required this.disableActions,
    this.onApprove,
    this.onReject,
  });

  final SettlementRequest request;
  final String payerName;
  final String receiverName;
  final String requesterName;
  final String formattedAmount;
  final String dateLabel;
  final bool isAdmin;
  final bool isProcessing;
  final bool disableActions;
  final VoidCallback? onApprove;
  final VoidCallback? onReject;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final status = request.status;
    final statusColor = switch (status) {
      SettlementRequestStatus.pending => colorScheme.secondary,
      SettlementRequestStatus.approved => colorScheme.primary,
      SettlementRequestStatus.rejected => colorScheme.error,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '$payerName → $receiverName — $formattedAmount',
                  style: theme.textTheme.titleMedium,
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    status.label,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Requested by $requesterName • $dateLabel',
              style: theme.textTheme.bodyMedium,
            ),
            if (request.note.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Note: ${request.note}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
            if (status == SettlementRequestStatus.rejected &&
                request.rejectionReason != null) ...[
              const SizedBox(height: 6),
              Text(
                'Reason: ${request.rejectionReason}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colorScheme.error,
                ),
              ),
            ],
            if (isAdmin && status == SettlementRequestStatus.pending) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: disableActions ? null : onReject,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: colorScheme.error,
                        side: BorderSide(color: colorScheme.error),
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Reject'),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: disableActions ? null : onApprove,
                      style: ElevatedButton.styleFrom(
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      icon: isProcessing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check_rounded, size: 18),
                      label: const FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Approve'),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RejectSettlementDialog extends StatefulWidget {
  const _RejectSettlementDialog({
    required this.payerName,
    required this.receiverName,
    required this.formattedAmount,
  });

  final String payerName;
  final String receiverName;
  final String formattedAmount;

  @override
  State<_RejectSettlementDialog> createState() =>
      _RejectSettlementDialogState();
}

class _RejectSettlementDialogState extends State<_RejectSettlementDialog> {
  final _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject Settlement'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Reject ${widget.payerName} paying ${widget.receiverName} ${widget.formattedAmount}?',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reasonController,
              decoration: const InputDecoration(
                labelText: 'Reason (Optional)',
                hintText: 'e.g. Payment not received yet',
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            (confirmed: false, reason: ''),
          ),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(
            (confirmed: true, reason: _reasonController.text.trim()),
          ),
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
          ),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}

class _SettlementCard extends StatelessWidget {
  const _SettlementCard({
    required this.payerName,
    required this.receiverName,
    required this.sourceLabel,
    required this.attributionLine,
    required this.formattedAmount,
    required this.dateLabel,
    required this.note,
  });

  final String payerName;
  final String receiverName;
  final String sourceLabel;
  final String attributionLine;
  final String formattedAmount;
  final String dateLabel;
  final String note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colorScheme.primary.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.handshake_outlined,
                color: colorScheme.primary,
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '$payerName paid $receiverName — $formattedAmount',
                        style: theme.textTheme.titleMedium,
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: colorScheme.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          sourceLabel,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    attributionLine,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    dateLabel,
                    style: theme.textTheme.bodySmall,
                  ),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Note: $note',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
