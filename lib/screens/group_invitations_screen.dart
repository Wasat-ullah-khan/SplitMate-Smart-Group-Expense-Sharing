import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/group.dart';
import '../models/group_invitation.dart';
import '../models/join_request.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/invitation_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/loading_indicator.dart';

/// Admin-only child screen for managing a group's shareable invitation code
/// and reviewing pending/historical join requests.
class GroupInvitationsScreen extends StatefulWidget {
  const GroupInvitationsScreen({
    super.key,
    required this.group,
    required this.authService,
    required this.firestoreService,
    required this.invitationService,
    this.onToggleTheme,
  });

  final Group group;
  final AuthService authService;
  final FirestoreService firestoreService;
  final InvitationService invitationService;
  final VoidCallback? onToggleTheme;

  @override
  State<GroupInvitationsScreen> createState() => _GroupInvitationsScreenState();
}

class _GroupInvitationsScreenState extends State<GroupInvitationsScreen> {
  Stream<GroupInvitation?>? _invitationStream;
  Stream<List<JoinRequest>>? _requestsStream;

  bool _isMutatingCode = false;
  final Set<String> _busyRequestIds = {};
  String? _statusMessage;
  bool _statusIsError = false;

  bool get _isAdmin {
    final currentUid = widget.authService.currentUser?.uid.trim() ?? '';
    return currentUid.isNotEmpty && currentUid == widget.group.createdBy.trim();
  }

  @override
  void initState() {
    super.initState();
    if (_isAdmin) {
      _subscribeStreams();
    }
  }

  void _subscribeStreams() {
    _invitationStream =
        widget.invitationService.watchLatestGroupInvitation(widget.group.id);
    _requestsStream =
        widget.invitationService.watchGroupJoinRequests(widget.group.id);
  }

  void _retry() {
    setState(() {
      _subscribeStreams();
    });
  }

  void _setFeedback(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusIsError = isError;
    });
  }

  Future<void> _generateCode() async {
    if (_isMutatingCode) return;
    setState(() {
      _isMutatingCode = true;
      _statusMessage = null;
    });
    try {
      final inv = await widget.invitationService
          .generateInvitation(groupId: widget.group.id);
      _setFeedback('Invitation code ${inv.inviteCode} is ready to share.');
    } on InvitationServiceException catch (e) {
      _setFeedback(e.message, isError: true);
    } catch (_) {
      _setFeedback('Could not generate invitation code.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isMutatingCode = false;
        });
      }
    }
  }

  Future<void> _regenerateCode() async {
    if (_isMutatingCode) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Regenerate Code'),
        content: const Text(
          'This will revoke the current invitation code and create a new one. Anyone with the old code will no longer be able to use it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Regenerate'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isMutatingCode = true;
      _statusMessage = null;
    });
    try {
      final inv = await widget.invitationService
          .regenerateInvitation(groupId: widget.group.id);
      _setFeedback('New invitation code ${inv.inviteCode} generated.');
    } on InvitationServiceException catch (e) {
      _setFeedback(e.message, isError: true);
    } catch (_) {
      _setFeedback('Could not regenerate invitation code.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isMutatingCode = false;
        });
      }
    }
  }

  Future<void> _revokeCode() async {
    if (_isMutatingCode) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Revoke Code'),
        content: const Text(
          'Are you sure you want to revoke this invitation code? Users will no longer be able to submit join requests with it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(dialogContext).colorScheme.error,
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Revoke'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _isMutatingCode = true;
      _statusMessage = null;
    });
    try {
      await widget.invitationService.revokeInvitation(groupId: widget.group.id);
      _setFeedback('Invitation code revoked.');
    } on InvitationServiceException catch (e) {
      _setFeedback(e.message, isError: true);
    } catch (_) {
      _setFeedback('Could not revoke invitation code.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _isMutatingCode = false;
        });
      }
    }
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Copied invitation code $code')),
    );
  }

  Future<void> _approveRequest(JoinRequest request) async {
    if (_busyRequestIds.contains(request.requestId)) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Approve Join Request'),
        content: Text(
          'Add ${request.requesterName} to "${widget.group.name}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 42),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Approve'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busyRequestIds.add(request.requestId);
      _statusMessage = null;
    });
    try {
      await widget.invitationService.approveJoinRequest(
        groupId: widget.group.id,
        requestId: request.requestId,
      );
      _setFeedback('${request.requesterName} was added to the group.');
    } on InvitationServiceException catch (e) {
      _setFeedback(e.message, isError: true);
    } catch (_) {
      _setFeedback('Could not approve join request.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _busyRequestIds.remove(request.requestId);
        });
      }
    }
  }

  Future<void> _rejectRequest(JoinRequest request) async {
    if (_busyRequestIds.contains(request.requestId)) return;
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _RejectJoinRequestDialog(
        requesterName: request.requesterName,
        groupName: widget.group.name,
      ),
    );
    if (reason == null || !mounted) return;

    setState(() {
      _busyRequestIds.add(request.requestId);
      _statusMessage = null;
    });
    try {
      await widget.invitationService.rejectJoinRequest(
        groupId: widget.group.id,
        requestId: request.requestId,
        reason: reason.isEmpty ? null : reason,
      );
      _setFeedback('Rejected join request from ${request.requesterName}.');
    } on InvitationServiceException catch (e) {
      _setFeedback(e.message, isError: true);
    } catch (_) {
      _setFeedback('Could not reject join request.', isError: true);
    } finally {
      if (mounted) {
        setState(() {
          _busyRequestIds.remove(request.requestId);
        });
      }
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'Pending timestamp';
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
    final local = date.toLocal();
    final hour12 = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${local.day} ${months[local.month - 1]} ${local.year} • $hour12:$minute $period';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Invites & Requests',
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
        child: !_isAdmin
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: const AuthStatusBanner(
                      message:
                          'Only the group admin can manage invitation codes and review join requests.',
                      isError: true,
                    ),
                  ),
                ),
              )
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (_statusMessage != null) ...[
                          AuthStatusBanner(
                            message: _statusMessage!,
                            isError: _statusIsError,
                          ),
                          const SizedBox(height: 12),
                        ],
                        _buildInvitationCard(theme),
                        const SizedBox(height: 16),
                        _buildJoinRequestsCard(theme),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  Widget _buildInvitationCard(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final activeColor =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final warningColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: StreamBuilder<GroupInvitation?>(
          stream: _invitationStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LoadingIndicator(message: 'Loading invitation code...'),
              );
            }
            if (snapshot.hasError) {
              final err = snapshot.error;
              final msg = err is InvitationServiceException
                  ? err.message
                  : 'Could not load invitation code.';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthStatusBanner(message: msg, isError: true),
                  const SizedBox(height: 12),
                  CustomButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    isOutlined: true,
                    onPressed: _retry,
                  ),
                ],
              );
            }

            final invitation = snapshot.data;
            final status = invitation?.statusAt();
            final statusColor = switch (status) {
              InvitationStatus.active => activeColor,
              InvitationStatus.expired => warningColor,
              InvitationStatus.revoked => colorScheme.error,
              null => colorScheme.onSurfaceVariant,
            };

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Invitation Code',
                      style: theme.textTheme.titleLarge,
                    ),
                    if (status != null)
                      _Badge(label: status.label, color: statusColor),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Share this code so registered SplitMate users can request to join "${widget.group.name}".',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 14),
                if (invitation == null)
                  CustomButton(
                    label: 'Generate Code',
                    icon: Icons.vpn_key_outlined,
                    isLoading: _isMutatingCode,
                    onPressed: _isMutatingCode ? null : _generateCode,
                  )
                else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest
                          .withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: statusColor.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SelectableText(
                          invitation.inviteCode,
                          style: theme.textTheme.headlineSmall?.copyWith(
                            letterSpacing: 2.2,
                            fontWeight: FontWeight.w700,
                            color: status == InvitationStatus.active
                                ? colorScheme.primary
                                : colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (status == InvitationStatus.active)
                          TextButton.icon(
                            onPressed: () => _copyCode(invitation.inviteCode),
                            icon: const Icon(Icons.copy_rounded, size: 18),
                            label: const Text('Copy Code'),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    status == InvitationStatus.active
                        ? 'Expires ${_formatDate(invitation.expiresAt)}'
                        : (status == InvitationStatus.expired
                            ? 'Expired on ${_formatDate(invitation.expiresAt)}'
                            : 'This code was revoked.'),
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 14),
                  if (status == InvitationStatus.active)
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: _isMutatingCode ? null : _regenerateCode,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                          label: const Text('Regenerate'),
                        ),
                        TextButton.icon(
                          onPressed: _isMutatingCode ? null : _revokeCode,
                          style: TextButton.styleFrom(
                            foregroundColor: colorScheme.error,
                          ),
                          icon: const Icon(Icons.block_rounded, size: 18),
                          label: const Text('Revoke'),
                        ),
                      ],
                    )
                  else
                    CustomButton(
                      label: 'Generate Code',
                      icon: Icons.vpn_key_outlined,
                      isLoading: _isMutatingCode,
                      onPressed: _isMutatingCode ? null : _generateCode,
                    ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildJoinRequestsCard(ThemeData theme) {
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final positiveColor =
        isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
    final warningColor =
        isDark ? const Color(0xFFFBBF24) : const Color(0xFFB45309);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: StreamBuilder<List<JoinRequest>>(
          stream: _requestsStream,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: LoadingIndicator(message: 'Loading join requests...'),
              );
            }
            if (snapshot.hasError) {
              final err = snapshot.error;
              final msg = err is InvitationServiceException
                  ? err.message
                  : 'Could not load join requests.';
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthStatusBanner(message: msg, isError: true),
                  const SizedBox(height: 12),
                  CustomButton(
                    label: 'Retry',
                    icon: Icons.refresh_rounded,
                    isOutlined: true,
                    onPressed: _retry,
                  ),
                ],
              );
            }

            final all = snapshot.data ?? const <JoinRequest>[];
            final pending = all
                .where((r) => r.status == JoinRequestStatus.pending)
                .toList();
            final history = all
                .where((r) => r.status != JoinRequestStatus.pending)
                .toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Join Requests',
                      style: theme.textTheme.titleLarge,
                    ),
                    if (pending.isNotEmpty)
                      _Badge(
                        label: '${pending.length} pending',
                        color: warningColor,
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                if (all.isEmpty)
                  Text(
                    'No join requests yet. Share your invitation code to invite members.',
                    style: theme.textTheme.bodyMedium,
                  )
                else ...[
                  if (pending.isNotEmpty) ...[
                    Text(
                      'Pending Approval',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final req in pending) ...[
                      _buildRequestTile(
                        theme: theme,
                        request: req,
                        badgeColor: warningColor,
                        isPending: true,
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Previous Requests',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final req in history) ...[
                      _buildRequestTile(
                        theme: theme,
                        request: req,
                        badgeColor: req.status == JoinRequestStatus.approved
                            ? positiveColor
                            : colorScheme.error,
                        isPending: false,
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildRequestTile({
    required ThemeData theme,
    required JoinRequest request,
    required Color badgeColor,
    required bool isPending,
  }) {
    final colorScheme = theme.colorScheme;
    final isBusy = _busyRequestIds.contains(request.requestId);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colorScheme.outlineVariant.withValues(alpha: 0.6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                request.requesterName,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              _Badge(label: request.status.label, color: badgeColor),
            ],
          ),
          if (request.requesterEmail.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              request.requesterEmail,
              style: theme.textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 4),
          Text(
            'Requested ${_formatDate(request.requestedAt)}',
            style: theme.textTheme.bodySmall,
          ),
          if (!isPending && request.reviewedAt != null) ...[
            const SizedBox(height: 2),
            Text(
              'Reviewed ${_formatDate(request.reviewedAt)}',
              style: theme.textTheme.bodySmall,
            ),
          ],
          if ((request.rejectionReason ?? '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Reason: ${request.rejectionReason}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.error,
              ),
            ),
          ],
          if (isPending) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: isBusy ? null : () => _rejectRequest(request),
                  style: TextButton.styleFrom(
                    foregroundColor: colorScheme.error,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: const Text('Reject'),
                ),
                ElevatedButton(
                  onPressed: isBusy ? null : () => _approveRequest(request),
                  style: ElevatedButton.styleFrom(
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: isBusy
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Approve'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({
    required this.label,
    required this.color,
  });

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _RejectJoinRequestDialog extends StatefulWidget {
  const _RejectJoinRequestDialog({
    required this.requesterName,
    required this.groupName,
  });

  final String requesterName;
  final String groupName;

  @override
  State<_RejectJoinRequestDialog> createState() =>
      _RejectJoinRequestDialogState();
}

class _RejectJoinRequestDialogState extends State<_RejectJoinRequestDialog> {
  final TextEditingController _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Reject Join Request'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Decline ${widget.requesterName}\'s request to join "${widget.groupName}"?',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reasonController,
            maxLength: 160,
            decoration: const InputDecoration(
              labelText: 'Reason (optional)',
              hintText: 'Add a short note...',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(null),
          child: const Text('Cancel'),
        ),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: Theme.of(context).colorScheme.error,
            minimumSize: const Size(0, 42),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          onPressed: () =>
              Navigator.of(context).pop(_reasonController.text.trim()),
          child: const Text('Reject'),
        ),
      ],
    );
  }
}
