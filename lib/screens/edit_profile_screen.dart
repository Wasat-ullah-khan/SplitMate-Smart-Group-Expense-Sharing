import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';

/// Allows the authenticated user to edit their own display name and keeps
/// Firebase Authentication and Firestore `users/{uid}` synchronized.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({
    super.key,
    required this.authService,
    required this.firestoreService,
    this.initialDisplayName,
    this.onToggleTheme,
  });

  final AuthService authService;
  final FirestoreService firestoreService;
  final String? initialDisplayName;
  final VoidCallback? onToggleTheme;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;

  bool _isSaving = false;
  String? _errorMessage;
  String? _pendingFirestoreSyncName;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDisplayName?.trim().isNotEmpty == true
        ? widget.initialDisplayName!.trim()
        : (widget.authService.currentUser?.displayName?.trim() ?? '');
    _nameController = TextEditingController(text: initial);
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving) return;
    FocusScope.of(context).unfocus();

    if (!_formKey.currentState!.validate()) {
      return;
    }

    final user = widget.authService.currentUser;
    if (user == null) {
      setState(() {
        _errorMessage = 'Please sign in to edit your profile.';
      });
      return;
    }

    final trimmedName = _nameController.text.trim();
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    final authAlreadyUpdated = _pendingFirestoreSyncName == trimmedName;

    try {
      if (!authAlreadyUpdated) {
        await widget.authService.updateDisplayName(trimmedName);
        _pendingFirestoreSyncName = trimmedName;
      }

      await widget.firestoreService.updateUserProfile(
        uid: user.uid,
        displayName: trimmedName,
      );
      _pendingFirestoreSyncName = null;

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated successfully.')),
      );
      Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = e.message;
      });
    } on FirestoreServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage =
            'Your account name was updated, but syncing with Firestore failed: ${e.message} Tap Retry Sync to finish updating.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = _pendingFirestoreSyncName != null
            ? 'Your account name was updated, but syncing with Firestore failed. Tap Retry Sync to finish updating.'
            : 'Could not update your profile. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final needsSyncRetry = _pendingFirestoreSyncName != null;

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Edit Profile',
        showBackButton: true,
        showDrawerButton: true,
        onToggleTheme: widget.onToggleTheme,
      ),
      endDrawer: AppNavigationDrawer(
        currentDestination: AppDrawerDestination.profile,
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
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Update Display Name',
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Changes will be synchronized across your account and Firestore profile.',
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
                        CustomTextField(
                          label: 'Display Name',
                          hintText: 'Enter your full name',
                          controller: _nameController,
                          enabled: !_isSaving,
                          textCapitalization: TextCapitalization.words,
                          prefixIcon: Icons.person_outline_rounded,
                          validator: Validators.fullName,
                          onFieldSubmitted: (_) => _save(),
                        ),
                        const SizedBox(height: 20),
                        CustomButton(
                          label: needsSyncRetry ? 'Retry Sync' : 'Save Changes',
                          icon: needsSyncRetry
                              ? Icons.sync_rounded
                              : Icons.check_rounded,
                          isLoading: _isSaving,
                          onPressed: _isSaving ? null : _save,
                        ),
                        const SizedBox(height: 10),
                        CustomButton(
                          label: 'Cancel',
                          isOutlined: true,
                          onPressed: _isSaving
                              ? null
                              : () => Navigator.of(context).pop(false),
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
