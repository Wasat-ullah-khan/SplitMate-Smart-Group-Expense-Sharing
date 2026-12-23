import 'package:flutter/material.dart';

import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../utils/password_strength.dart';
import '../utils/validators.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/password_strength_indicator.dart';

/// Registration screen for creating a new SplitMate account with Firebase Auth.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    required this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final VoidCallback onToggleTheme;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fullNameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _isLoading = false;
  String? _errorMessage;

  PasswordStrengthResult get _passwordStrength => PasswordStrength.evaluate(
        _passwordController.text,
        fullName: _fullNameController.text,
        email: _emailController.text,
      );

  bool get _canSubmit {
    if (_isLoading) return false;
    final nameValid = Validators.fullName(_fullNameController.text) == null;
    final emailValid = Validators.email(_emailController.text) == null;
    final passwordAcceptable = _passwordStrength.isAcceptableForRegistration;
    final confirmValid = Validators.confirmPassword(
          _confirmPasswordController.text,
          _passwordController.text,
        ) ==
        null;
    return nameValid && emailValid && passwordAcceptable && confirmValid;
  }

  @override
  void dispose() {
    _fullNameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _onFieldChanged(String _) {
    setState(() {});
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate() ||
        !_passwordStrength.isAcceptableForRegistration) {
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final normalizedEmail = Validators.normalizeEmail(_emailController.text);
      final trimmedName = _fullNameController.text.trim();

      final user = await widget.authService.registerWithEmailAndPassword(
        fullName: trimmedName,
        email: normalizedEmail,
        password: _passwordController.text,
      );

      if (user == null) {
        if (!mounted) return;
        setState(() {
          _errorMessage = 'Could not create your account. Please try again.';
          _isLoading = false;
        });
        return;
      }

      await widget.firestoreService.ensureUserProfileExists(
        user: user,
        fallbackDisplayName: trimmedName,
        fallbackEmail: normalizedEmail,
      );

      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.message;
        _isLoading = false;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage =
            'Your account was created, but we could not save your profile: ${e.message}';
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Could not create your account. Please try again.';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final strengthResult = _passwordStrength;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Create Account',
        onToggleTheme: widget.onToggleTheme,
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            return SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: constraints.maxHeight - 40,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.person_add_alt_1_rounded,
                            size: 30,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Join SplitMate',
                          style: theme.textTheme.headlineMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Create an account to start organizing shared expenses.',
                          style: theme.textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 20),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(20),
                            child: Form(
                              key: _formKey,
                              autovalidateMode:
                                  AutovalidateMode.onUserInteraction,
                              child: AutofillGroup(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    if (_errorMessage != null) ...[
                                      AuthStatusBanner(
                                        message: _errorMessage!,
                                        isError: true,
                                      ),
                                      const SizedBox(height: 14),
                                    ],
                                    CustomTextField(
                                      label: 'Full Name',
                                      hintText: 'Enter your full name',
                                      controller: _fullNameController,
                                      enabled: !_isLoading,
                                      textCapitalization:
                                          TextCapitalization.words,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [AutofillHints.name],
                                      prefixIcon: Icons.person_outline_rounded,
                                      validator: Validators.fullName,
                                      onChanged: _onFieldChanged,
                                    ),
                                    const SizedBox(height: 14),
                                    CustomTextField(
                                      label: 'Email Address',
                                      hintText: 'you@example.com',
                                      controller: _emailController,
                                      enabled: !_isLoading,
                                      keyboardType: TextInputType.emailAddress,
                                      textCapitalization:
                                          TextCapitalization.none,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.email,
                                      ],
                                      prefixIcon: Icons.email_outlined,
                                      validator: Validators.email,
                                      onChanged: _onFieldChanged,
                                    ),
                                    const SizedBox(height: 14),
                                    CustomTextField(
                                      label: 'Password',
                                      hintText: 'Create a strong password',
                                      controller: _passwordController,
                                      enabled: !_isLoading,
                                      obscureText: _obscurePassword,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.next,
                                      autofillHints: const [
                                        AutofillHints.newPassword,
                                      ],
                                      prefixIcon: Icons.lock_outline_rounded,
                                      validator: (value) => Validators.password(
                                        value,
                                        fullName: _fullNameController.text,
                                        email: _emailController.text,
                                      ),
                                      onChanged: _onFieldChanged,
                                      suffixIcon: IconButton(
                                        tooltip: _obscurePassword
                                            ? 'Show password'
                                            : 'Hide password',
                                        onPressed: _isLoading
                                            ? null
                                            : () {
                                                setState(() {
                                                  _obscurePassword =
                                                      !_obscurePassword;
                                                });
                                              },
                                        icon: Icon(
                                          _obscurePassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    PasswordStrengthIndicator(
                                      result: strengthResult,
                                      hasInput:
                                          _passwordController.text.isNotEmpty,
                                    ),
                                    const SizedBox(height: 14),
                                    CustomTextField(
                                      label: 'Confirm Password',
                                      hintText: 'Re-enter your password',
                                      controller: _confirmPasswordController,
                                      enabled: !_isLoading,
                                      obscureText: _obscureConfirmPassword,
                                      autocorrect: false,
                                      enableSuggestions: false,
                                      textInputAction: TextInputAction.done,
                                      autofillHints: const [
                                        AutofillHints.newPassword,
                                      ],
                                      prefixIcon: Icons.lock_reset_rounded,
                                      validator: (value) =>
                                          Validators.confirmPassword(
                                        value,
                                        _passwordController.text,
                                      ),
                                      onChanged: _onFieldChanged,
                                      onFieldSubmitted: (_) {
                                        if (_canSubmit) {
                                          _submit();
                                        }
                                      },
                                      suffixIcon: IconButton(
                                        tooltip: _obscureConfirmPassword
                                            ? 'Show password'
                                            : 'Hide password',
                                        onPressed: _isLoading
                                            ? null
                                            : () {
                                                setState(() {
                                                  _obscureConfirmPassword =
                                                      !_obscureConfirmPassword;
                                                });
                                              },
                                        icon: Icon(
                                          _obscureConfirmPassword
                                              ? Icons.visibility_outlined
                                              : Icons.visibility_off_outlined,
                                          size: 20,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 20),
                                    CustomButton(
                                      label: 'Create Account',
                                      icon: Icons.person_add_alt_1_rounded,
                                      isLoading: _isLoading,
                                      onPressed: _canSubmit ? _submit : null,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          alignment: WrapAlignment.center,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Already have an account?',
                              style: theme.textTheme.bodyMedium,
                            ),
                            TextButton(
                              onPressed: _isLoading
                                  ? null
                                  : () {
                                      Navigator.pushReplacementNamed(
                                        context,
                                        AppRoutes.login,
                                      );
                                    },
                              child: const Text('Login'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
