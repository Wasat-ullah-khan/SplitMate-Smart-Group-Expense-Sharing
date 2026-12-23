import 'package:flutter/material.dart';

import '../models/group.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/invitation_service.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';

/// Top-level screen allowing authenticated users to validate an invitation code
/// and submit a pending join request for admin approval.
class JoinGroupScreen extends StatefulWidget {
  const JoinGroupScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.invitationService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final InvitationService invitationService;
  final VoidCallback? onToggleTheme;

  @override
  State<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends State<JoinGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _codeController = TextEditingController();

  bool _isValidating = false;
  bool _isSubmitting = false;
  String? _errorMessage;
  String? _successMessage;
  ValidatedInvitation? _validated;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _validateCode() async {
    if (_isValidating || _isSubmitting) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _errorMessage = null;
      _successMessage = null;
      _validated = null;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isValidating = true;
    });

    try {
      final result = await widget.invitationService
          .validateInvitationCode(_codeController.text);
      if (!mounted) return;
      setState(() {
        _validated = result;
        _isValidating = false;
      });
    } on InvitationServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isValidating = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not validate this code. Please try again.';
        _isValidating = false;
      });
    }
  }

  Future<void> _submitJoinRequest() async {
    final validated = _validated;
    if (validated == null || _isSubmitting || _isValidating) return;

    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      await widget.invitationService
          .submitJoinRequest(validated.invitation.inviteCode);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _validated = null;
        _codeController.clear();
        _successMessage =
            'Join request sent to "${validated.group.name}"! Please wait for the group admin to approve it.';
      });
    } on InvitationServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isSubmitting = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not submit join request. Please try again.';
        _isSubmitting = false;
      });
    }
  }

  String _formatDate(DateTime? date) {
    if (date == null) return 'No expiry';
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
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final validated = _validated;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Join Group',
        showBackButton: false,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      drawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.joinGroup,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(22),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.group_add_rounded,
                                    color: colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Enter Invitation Code',
                                        style: theme.textTheme.titleLarge,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Request access to an existing SplitMate group.',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 20),
                            if (_errorMessage != null) ...[
                              AuthStatusBanner(
                                message: _errorMessage!,
                                isError: true,
                              ),
                              const SizedBox(height: 14),
                            ],
                            if (_successMessage != null) ...[
                              AuthStatusBanner(
                                message: _successMessage!,
                                isError: false,
                              ),
                              const SizedBox(height: 14),
                            ],
                            CustomTextField(
                              controller: _codeController,
                              label: 'Invitation Code',
                              hintText: 'e.g. K7M9-P4R2',
                              prefixIcon: Icons.vpn_key_outlined,
                              enabled: !_isValidating && !_isSubmitting,
                              textInputAction: TextInputAction.done,
                              onChanged: (_) {
                                if (_validated != null) {
                                  setState(() {
                                    _validated = null;
                                  });
                                }
                              },
                              onFieldSubmitted: (_) => _validateCode(),
                              validator: (value) {
                                final normalized =
                                    InvitationService.normalizeCode(value ?? '');
                                if (normalized.isEmpty) {
                                  return 'Please enter an invitation code.';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 16),
                            CustomButton(
                              label: 'Validate Code',
                              icon: Icons.verified_outlined,
                              isLoading: _isValidating,
                              onPressed: (_isValidating || _isSubmitting)
                                  ? null
                                  : _validateCode,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (validated != null) ...[
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  validated.group.name,
                                  style: theme.textTheme.titleLarge,
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.12),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    validated.group.currencyCode,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (validated.group.description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(
                                validated.group.description,
                                style: theme.textTheme.bodyMedium,
                              ),
                            ],
                            const SizedBox(height: 12),
                            const Divider(height: 1),
                            const SizedBox(height: 12),
                            Text(
                              'Currency: ${currencyDisplayLabel(validated.group.currencyCode)}',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${validated.group.memberIds.length} ${validated.group.memberIds.length == 1 ? 'member' : 'members'} • Expires ${_formatDate(validated.invitation.expiresAt)}',
                              style: theme.textTheme.bodySmall,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'You will not be added immediately. The group admin must approve your request.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontStyle: FontStyle.italic,
                              ),
                            ),
                            const SizedBox(height: 16),
                            CustomButton(
                              label: 'Request to Join',
                              icon: Icons.send_rounded,
                              isLoading: _isSubmitting,
                              onPressed:
                                  _isSubmitting ? null : _submitJoinRequest,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
