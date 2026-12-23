import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../utils/password_strength.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/password_strength_indicator.dart';

/// Allows authenticated users to change their password after reauthenticating
/// with their current password. Reuses existing [PasswordStrength] logic.
class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({
    super.key,
    required this.authService,
    this.firestoreService,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService? firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscureCurrent = true;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  bool _isSaving = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void dispose() {
    _currentPasswordController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  PasswordStrengthResult get _strength {
    final user = widget.authService.currentUser;
    return PasswordStrength.evaluate(
      _newPasswordController.text,
      fullName: user?.displayName,
      email: user?.email,
    );
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    setState(() {
      _errorMessage = null;
      _successMessage = null;
    });

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final current = _currentPasswordController.text;
    final next = _newPasswordController.text;
    if (current == next) {
      setState(() {
        _errorMessage =
            'New password must be different from your current password.';
      });
      return;
    }

    if (!_strength.isAcceptableForRegistration) {
      setState(() {
        _errorMessage =
            'Please choose a stronger password (Strong or Very Strong).';
      });
      return;
    }

    setState(() {
      _isSaving = true;
    });

    try {
      await widget.authService.changePassword(
        currentPassword: current,
        newPassword: next,
      );
      if (!mounted) return;
      _currentPasswordController.clear();
      _newPasswordController.clear();
      _confirmPasswordController.clear();
      setState(() {
        _isSaving = false;
        _successMessage = 'Your password has been updated successfully.';
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Could not change your password. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = widget.authService.currentUser;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Change Password',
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
                          'Update Your Password',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Enter your current password to verify your identity before choosing a new password.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 18),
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
                          label: 'Current Password',
                          hintText: 'Enter your current password',
                          controller: _currentPasswordController,
                          enabled: !_isSaving,
                          obscureText: _obscureCurrent,
                          autocorrect: false,
                          enableSuggestions: false,
                          prefixIcon: Icons.lock_outline_rounded,
                          validator: (v) =>
                              Validators.password(v, requireMinLength: false),
                          suffixIcon: IconButton(
                            tooltip: _obscureCurrent
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: _isSaving
                                ? null
                                : () => setState(
                                      () => _obscureCurrent = !_obscureCurrent,
                                    ),
                            icon: Icon(
                              _obscureCurrent
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 14),
                        CustomTextField(
                          label: 'New Password',
                          hintText: 'Create a strong new password',
                          controller: _newPasswordController,
                          enabled: !_isSaving,
                          obscureText: _obscureNew,
                          autocorrect: false,
                          enableSuggestions: false,
                          prefixIcon: Icons.lock_reset_rounded,
                          onChanged: (_) => setState(() {}),
                          validator: (v) => Validators.password(
                            v,
                            fullName: user?.displayName,
                            email: user?.email,
                          ),
                          suffixIcon: IconButton(
                            tooltip:
                                _obscureNew ? 'Show password' : 'Hide password',
                            onPressed: _isSaving
                                ? null
                                : () => setState(
                                      () => _obscureNew = !_obscureNew,
                                    ),
                            icon: Icon(
                              _obscureNew
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        PasswordStrengthIndicator(
                          result: _strength,
                          hasInput: _newPasswordController.text.isNotEmpty,
                        ),
                        const SizedBox(height: 14),
                        CustomTextField(
                          label: 'Confirm New Password',
                          hintText: 'Re-enter your new password',
                          controller: _confirmPasswordController,
                          enabled: !_isSaving,
                          obscureText: _obscureConfirm,
                          autocorrect: false,
                          enableSuggestions: false,
                          prefixIcon: Icons.lock_reset_rounded,
                          validator: (v) => Validators.confirmPassword(
                            v,
                            _newPasswordController.text,
                          ),
                          suffixIcon: IconButton(
                            tooltip: _obscureConfirm
                                ? 'Show password'
                                : 'Hide password',
                            onPressed: _isSaving
                                ? null
                                : () => setState(
                                      () => _obscureConfirm = !_obscureConfirm,
                                    ),
                            icon: Icon(
                              _obscureConfirm
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        CustomButton(
                          label: 'Update Password',
                          icon: Icons.check_rounded,
                          isLoading: _isSaving,
                          onPressed: _isSaving ? null : _submit,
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
