import 'package:flutter/material.dart';

import '../models/group.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../services/group_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/loading_indicator.dart';

/// Form screen for editing an existing group's name, description, and currency.
class EditGroupScreen extends StatefulWidget {
  const EditGroupScreen({
    super.key,
    required this.groupId,
    this.initialGroup,
    required this.groupService,
    this.authService,
    this.firestoreService,
    this.onToggleTheme,
  });

  final String groupId;
  final Group? initialGroup;
  final GroupService groupService;
  final AuthService? authService;
  final FirestoreService? firestoreService;
  final VoidCallback? onToggleTheme;

  @override
  State<EditGroupScreen> createState() => _EditGroupScreenState();
}

class _EditGroupScreenState extends State<EditGroupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();

  String _selectedCurrency = 'PKR';
  bool _isLoading = false;
  bool _isSaving = false;
  String? _loadError;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    if (widget.initialGroup != null) {
      _applyGroup(widget.initialGroup!);
    } else {
      _loadGroup();
    }
  }

  void _applyGroup(Group group) {
    _nameController.text = group.name;
    _descriptionController.text = group.description;
    final code = group.currencyCode.toUpperCase();
    final isSupported = kSupportedCurrencies.any((c) => c.code == code);
    _selectedCurrency = isSupported ? code : 'PKR';
  }

  Future<void> _loadGroup() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });

    try {
      final group = await widget.groupService.getGroup(widget.groupId);
      if (!mounted) return;
      if (group == null) {
        setState(() {
          _isLoading = false;
          _loadError = 'This group could not be found.';
        });
        return;
      }
      _applyGroup(group);
      setState(() {
        _isLoading = false;
      });
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _loadError = 'Could not load group information. Please try again.';
      });
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _handleSave() async {
    if (_isSaving) return;

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    FocusScope.of(context).unfocus();
    setState(() {
      _isSaving = true;
      _errorMessage = null;
    });

    try {
      await widget.groupService.updateGroup(
        groupId: widget.groupId,
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim(),
        currencyCode: _selectedCurrency,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Group updated successfully.')),
      );
      Navigator.of(context).pop(true);
    } on GroupServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSaving = false;
        _errorMessage = 'Could not update the group. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: CommonAppBar(
        title: 'Edit Group',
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
        child: _isLoading
            ? const LoadingIndicator(message: 'Loading group...')
            : _loadError != null
                ? Center(
                    child: Padding(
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
                                  message: _loadError!,
                                  isError: true,
                                ),
                                const SizedBox(height: 16),
                                CustomButton(
                                  label: 'Retry',
                                  icon: Icons.refresh_rounded,
                                  isOutlined: true,
                                  onPressed: _loadGroup,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : Center(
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
                                    'Update group details',
                                    style: theme.textTheme.headlineMedium,
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Changes will be saved for all group members.',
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
                                    controller: _nameController,
                                    validator: Validators.groupName,
                                    prefixIcon: Icons.group_outlined,
                                    enabled: !_isSaving,
                                    textInputAction: TextInputAction.next,
                                    textCapitalization:
                                        TextCapitalization.words,
                                    maxLength: Validators.maxGroupNameLength,
                                  ),
                                  const SizedBox(height: 16),
                                  CustomTextField(
                                    label: 'Description (Optional)',
                                    controller: _descriptionController,
                                    validator: Validators.groupDescription,
                                    prefixIcon: Icons.notes_rounded,
                                    enabled: !_isSaving,
                                    keyboardType: TextInputType.multiline,
                                    textCapitalization:
                                        TextCapitalization.sentences,
                                    minLines: 2,
                                    maxLines: 4,
                                    maxLength:
                                        Validators.maxGroupDescriptionLength,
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
                                    onChanged: _isSaving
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
                                    label: 'Save Changes',
                                    icon: Icons.check_rounded,
                                    isLoading: _isSaving,
                                    onPressed: _handleSave,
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
