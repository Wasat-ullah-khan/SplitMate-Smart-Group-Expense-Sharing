import 'package:flutter/material.dart';

import '../models/group.dart';
import '../navigation/app_routes.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';

/// Form screen for creating a new SplitMate group in Firestore.
class CreateGroupScreen extends StatefulWidget {
  const CreateGroupScreen({
    super.key,
    required this.groupService,
    this.authService,
    this.firestoreService,
    this.onToggleTheme,
  });

  final GroupService groupService;
  final AuthService? authService;
  final FirestoreService? firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  String _selectedCurrency = 'PKR';
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      final createdGroup = await widget.groupService.createGroup(
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        currencyCode: _selectedCurrency,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Group "${createdGroup.name}" created successfully.'),
        ),
      );
      Navigator.of(context).pushReplacementNamed(
        AppRoutes.groupDetails,
        arguments: createdGroup,
      );
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Could not create the group. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Create Group',
        showBackButton: true,
        showDrawerButton: widget.authService != null,
        onToggleTheme: widget.onToggleTheme,
      ),
      endDrawer: widget.authService == null
          ? null
          : AppNavigationDrawer(
              currentDestination: AppDrawerDestination.groups,
              isChildScreen: true,
              authService: widget.authService!,
              firestoreService: widget.firestoreService,
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Start a new group',
                          style: theme.textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'You will be added automatically as the first member and group admin.',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 24),
                        if (_errorMessage != null) ...[
                          AuthStatusBanner(
                            message: _errorMessage!,
                            isError: true,
                          ),
                          const SizedBox(height: 16),
                        ],
                        CustomTextField(
                          label: 'Group Name',
                          hintText: 'e.g. Weekend Trip to Murree',
                          controller: _nameController,
                          validator: Validators.groupName,
                          prefixIcon: Icons.group_outlined,
                          enabled: !_isSubmitting,
                          textInputAction: TextInputAction.next,
                          textCapitalization: TextCapitalization.words,
                          maxLength: Validators.maxGroupNameLength,
                        ),
                        const SizedBox(height: 16),
                        CustomTextField(
                          label: 'Description (Optional)',
                          hintText: 'Add a short note about this group',
                          controller: _descriptionController,
                          validator: Validators.groupDescription,
                          prefixIcon: Icons.notes_rounded,
                          enabled: !_isSubmitting,
                          keyboardType: TextInputType.multiline,
                          textCapitalization: TextCapitalization.sentences,
                          minLines: 2,
                          maxLines: 4,
                          maxLength: Validators.maxGroupDescriptionLength,
                        ),
                        const SizedBox(height: 16),
                        DropdownButtonFormField<String>(
                          initialValue: _selectedCurrency,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Currency',
                            prefixIcon: Icon(
                              Icons.currency_exchange_rounded,
                              size: 20,
                            ),
                          ),
                          items: kSupportedCurrencies
                              .map(
                                (option) => DropdownMenuItem<String>(
                                  value: option.code,
                                  child: Text(option.displayLabel),
                                ),
                              )
                              .toList(growable: false),
                          onChanged: _isSubmitting
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() {
                                      _selectedCurrency = value;
                                    });
                                  }
                                },
                        ),
                        const SizedBox(height: 24),
                        CustomButton(
                          label: 'Create Group',
                          icon: Icons.add_rounded,
                          isLoading: _isSubmitting,
                          onPressed: _handleSubmit,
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
