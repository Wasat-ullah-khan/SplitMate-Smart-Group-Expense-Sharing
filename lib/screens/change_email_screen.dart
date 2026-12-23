import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';

/// Handles email change requests using Firebase Auth's
/// `verifyBeforeUpdateEmail`. Firestore `users/{uid}.email` is only updated
/// after reloading confirms Firebase Authentication has switched to the new
/// verified email.
class ChangeEmailScreen extends StatefulWidget {
  const ChangeEmailScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

class _ChangeEmailScreenState extends State<ChangeEmailScreen> {
  final _formKey = GlobalKey<FormState>();
  final _newEmailController = TextEditingController();
  final _passwordController = TextEditingController();

  bool _obscurePassword = true;
  bool _isSubmitting = false;
  bool _isCheckingVerification = false;
  String? _pendingEmail;
  String? _errorMessage;
  String? _statusMessage;
  bool _emailConfirmed = false;

  @override
  void dispose() {
    _newEmailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _errorMessage = null;
      _statusMessage = null;
      _emailConfirmed = false;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final currentEmail =
        Validators.normalizeEmail(widget.authService.currentUser?.email ?? '');
    final newEmail = Validators.normalizeEmail(_newEmailController.text);
    if (newEmail == currentEmail) {
      setState(() {
        _errorMessage = 'New email must be different from your current email.';
      });
      return;
    }

    setState(() {
      _isSubmitting = true;
    });

    try {
      await widget.authService.requestEmailChange(
        currentPassword: _passwordController.text,
        newEmail: newEmail,
      );
      if (!mounted) return;
      _passwordController.clear();
      setState(() {
        _isSubmitting = false;
        _pendingEmail = newEmail;
        _statusMessage =
            'Verification link sent to $newEmail. Your email has not changed yet. Open the link in your inbox, then tap "Check Verification & Sync".';
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage =
            'Could not send email change verification. Please try again.';
      });
    }
  }

  Future<void> _checkVerificationAndSync() async {
    final pending = _pendingEmail;
    if (_isCheckingVerification || pending == null) return;

    setState(() {
      _isCheckingVerification = true;
      _errorMessage = null;
      _statusMessage = null;
    });

    try {
      final user = await widget.authService.reloadCurrentUser();
      final reloadedEmail = Validators.normalizeEmail(user?.email ?? '');
      if (user == null || reloadedEmail != pending) {
        if (!mounted) return;
        setState(() {
          _isCheckingVerification = false;
          _statusMessage =
              'Verification is still pending for $pending. Please click the verification link in your email and try again.';
        });
        return;
      }

      await widget.firestoreService.updateUserProfile(
        uid: user.uid,
        email: pending,
      );
      if (!mounted) return;
      setState(() {
        _isCheckingVerification = false;
        _pendingEmail = null;
        _emailConfirmed = true;
        _statusMessage =
            'Your email address has been verified and updated to $pending.';
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingVerification = false;
        _errorMessage = e.message;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isCheckingVerification = false;
        _errorMessage =
            'Your email is verified, but updating Firestore failed: ${e.message}';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isCheckingVerification = false;
        _errorMessage = 'Could not verify email status. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentEmail = widget.authService.currentUser?.email?.trim() ?? '';

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Change Email',
        showBackButton: true,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      endDrawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.settings,
        isChildScreen: true,
        authService: widget.authService,
        firestoreService: widget.firestoreService,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Form(
                    key: _formKey,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Change Account Email',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Current email: ${currentEmail.isNotEmpty ? currentEmail : 'Unavailable'}',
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
                        if (_statusMessage != null) ...[
                          AuthStatusBanner(
                            message: _statusMessage!,
                            isError: !_emailConfirmed && _pendingEmail == null,
                          ),
                          const SizedBox(height: 14),
                        ],
                        if (_pendingEmail != null) ...[
                          CustomButton(
                            label: 'Check Verification & Sync',
                            icon: Icons.verified_outlined,
                            isLoading: _isCheckingVerification,
                            onPressed: _isCheckingVerification
                                ? null
                                : _checkVerificationAndSync,
                          ),
                          const SizedBox(height: 16),
                          const Divider(height: 1),
                          const SizedBox(height: 16),
                        ],
                        CustomTextField(
                          label: 'New Email Address',
                          hintText: 'new@example.com',
                          controller: _newEmailController,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.emailAddress,
                          textCapitalization: TextCapitalization.none,
                          autocorrect: false,
                          enableSuggestions: false,
                          prefixIcon: Icons.email_outlined,
                          validator: Validators.email,
                        ),
                        const SizedBox(height: 14),
                        CustomTextField(
                          label: 'Current Password',
                          hintText: 'Confirm with your current password',
                          controller: _passwordController,
                          enabled: !_isSubmitting,
                          obscureText: _obscurePassword,
                          autocorrect: false,
                          enableSuggestions: false,
                          prefixIcon: Icons.lock_outline_rounded,
                          validator: (v) =>
                              Validators.password(v, requireMinLength: false),
                          suffixIcon: IconButton(
                            tooltip: _obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: _isSubmitting
                                ? null
                                : () => setState(
                                      () =>
                                          _obscurePassword = !_obscurePassword,
                                    ),
                            icon: Icon(
                              _obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        CustomButton(
                          label: 'Send Verification Link',
                          icon: Icons.send_outlined,
                          isLoading: _isSubmitting,
                          onPressed: _isSubmitting ? null : _submit,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
