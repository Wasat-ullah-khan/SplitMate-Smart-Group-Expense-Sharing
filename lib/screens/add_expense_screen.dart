import 'package:flutter/material.dart';

import '../models/expense.dart';
import '../models/group.dart';
import '../models/user_profile.dart';
import '../services/auth_service.dart';
import '../services/expense_service.dart';
import '../services/firestore_service.dart';
import '../utils/validators.dart';
import '../widgets/app_navigation_drawer.dart';
import '../widgets/auth_status_banner.dart';
import '../widgets/common_app_bar.dart';
import '../widgets/custom_button.dart';
import '../widgets/custom_text_field.dart';
import '../widgets/loading_indicator.dart';

/// Form screen for adding a new expense or editing an existing one.
class AddExpenseScreen extends StatefulWidget {
  const AddExpenseScreen({
    super.key,
    required this.group,
    this.existingExpense,
    required this.authService,
    required this.firestoreService,
    required this.expenseService,
    this.onToggleTheme,
  });

  final Group group;
  final Expense? existingExpense;
  final AuthService authService;
  final FirestoreService firestoreService;
  final ExpenseService expenseService;
  final VoidCallback? onToggleTheme;

  bool get isEditing => existingExpense != null;

  @override
  State<AddExpenseScreen> createState() => _AddExpenseScreenState();
}

class _AddExpenseScreenState extends State<AddExpenseScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final Map<String, TextEditingController> _customShareControllers = {};

  String _selectedCategory = kExpenseCategories.first;
  String? _paidBy;
  final Set<String> _selectedParticipants = {};
  ExpenseSplitType _splitType = ExpenseSplitType.equal;

  Map<String, UserProfile?> _memberProfiles = {};
  bool _isLoadingMembers = true;
  bool _isSubmitting = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    final existing = widget.existingExpense;
    if (existing != null) {
      _titleController.text = existing.title;
      _amountController.text = existing.amount.toStringAsFixed(2);
      _descriptionController.text = existing.description;
      _selectedCategory = kExpenseCategories.contains(existing.category)
          ? existing.category
          : kExpenseCategories.first;
      _paidBy = widget.group.memberIds.contains(existing.paidBy)
          ? existing.paidBy
          : _defaultPayer();
      _selectedParticipants.addAll(
        existing.participantIds.where(widget.group.memberIds.contains),
      );
      _splitType = existing.splitType;
      for (final uid in widget.group.memberIds) {
        final controller = TextEditingController();
        final share = existing.splits[uid];
        if (existing.splitType == ExpenseSplitType.custom && share != null) {
          controller.text = share.toStringAsFixed(2);
        }
        controller.addListener(_onFormValuesChanged);
        _customShareControllers[uid] = controller;
      }
    } else {
      _paidBy = _defaultPayer();
      for (final uid in widget.group.memberIds) {
        final controller = TextEditingController();
        controller.addListener(_onFormValuesChanged);
        _customShareControllers[uid] = controller;
      }
    }

    _amountController.addListener(_onFormValuesChanged);
    _loadMemberProfiles();
  }

  String? _defaultPayer() {
    final currentUid = widget.authService.currentUser?.uid;
    if (currentUid != null && widget.group.memberIds.contains(currentUid)) {
      return currentUid;
    }
    return widget.group.memberIds.isNotEmpty
        ? widget.group.memberIds.first
        : null;
  }

  void _onFormValuesChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _loadMemberProfiles() async {
    final profiles = <String, UserProfile?>{};
    for (final uid in widget.group.memberIds) {
      try {
        profiles[uid] = await widget.firestoreService.getUserProfile(uid);
      } catch (_) {
        profiles[uid] = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _memberProfiles = profiles;
      _isLoadingMembers = false;
    });
  }

  @override
  void dispose() {
    _amountController.removeListener(_onFormValuesChanged);
    _titleController.dispose();
    _amountController.dispose();
    _descriptionController.dispose();
    for (final controller in _customShareControllers.values) {
      controller.removeListener(_onFormValuesChanged);
      controller.dispose();
    }
    super.dispose();
  }

  String _memberDisplayName(String uid) {
    final raw = _memberProfiles[uid]?.displayName.trim() ?? '';
    return raw.isNotEmpty ? raw : 'Member';
  }

  double? _parsedAmount() {
    final parsed = double.tryParse(_amountController.text.trim());
    if (parsed == null || !parsed.isFinite || parsed <= 0) {
      return null;
    }
    return roundAmount(parsed);
  }

  List<String> get _orderedParticipants => widget.group.memberIds
      .where(_selectedParticipants.contains)
      .toList(growable: false);

  Map<String, double> _parseCustomSplits() {
    final map = <String, double>{};
    for (final uid in _orderedParticipants) {
      final text = _customShareControllers[uid]?.text.trim() ?? '';
      if (text.isEmpty) {
        map[uid] = 0;
        continue;
      }
      final value = double.tryParse(text);
      if (value != null && value.isFinite) {
        map[uid] = roundAmount(value);
      }
    }
    return map;
  }

  String? _validateCustomSharesBeforeSubmit(double totalAmount) {
    final participants = _orderedParticipants;
    if (participants.isEmpty) {
      return 'Please select at least one participant.';
    }

    final parsedSplits = <String, double>{};
    for (final uid in participants) {
      final raw = _customShareControllers[uid]?.text.trim() ?? '';
      if (raw.isEmpty) {
        return 'Please enter a share for every selected participant.';
      }
      final value = double.tryParse(raw);
      if (value == null || !value.isFinite) {
        return 'Please enter a valid numeric share for ${_memberDisplayName(uid)}.';
      }
      if (value < 0) {
        return 'Participant shares cannot be negative.';
      }
      final parts = raw.split('.');
      if (parts.length == 2 && parts[1].length > 2) {
        return 'Shares can have at most 2 decimal places.';
      }
      parsedSplits[uid] = roundAmount(value);
    }

    final remaining = customSplitRemaining(
      totalAmount: totalAmount,
      participantIds: participants,
      customSplits: parsedSplits,
    );
    if (amountToMinorUnits(remaining) != 0) {
      final absRem = remaining.abs().toStringAsFixed(2);
      final detail = remaining > 0
          ? '${widget.group.currencyCode} $absRem remaining to assign.'
          : '${widget.group.currencyCode} $absRem over the total amount.';
      return 'Custom split shares must equal the total expense. $detail';
    }
    return null;
  }

  Future<void> _handleSubmit() async {
    if (_isSubmitting) return;

    final isValid = _formKey.currentState?.validate() ?? false;
    if (!isValid) return;

    final paidBy = _paidBy;
    if (paidBy == null || paidBy.isEmpty) {
      setState(() {
        _errorMessage = 'Please select who paid this expense.';
      });
      return;
    }

    final participants = _orderedParticipants;
    if (participants.isEmpty) {
      setState(() {
        _errorMessage = 'Please select at least one participant.';
      });
      return;
    }

    final amount = _parsedAmount();
    if (amount == null) {
      setState(() {
        _errorMessage = 'Please enter a valid positive amount.';
      });
      return;
    }

    Map<String, double>? customSplits;
    if (_splitType == ExpenseSplitType.custom) {
      final customError = _validateCustomSharesBeforeSubmit(amount);
      if (customError != null) {
        setState(() {
          _errorMessage = customError;
        });
        return;
      }
      customSplits = _parseCustomSplits();
    }

    FocusScope.of(context).unfocus();
    setState(() {
      _isSubmitting = true;
      _errorMessage = null;
    });

    try {
      if (widget.isEditing) {
        final updated = await widget.expenseService.updateExpense(
          groupId: widget.group.id,
          expenseId: widget.existingExpense!.id,
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          amount: amount,
          category: _selectedCategory,
          paidBy: paidBy,
          participantIds: participants,
          splitType: _splitType,
          customSplits: customSplits,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Expense updated successfully.')),
        );
        Navigator.of(context).pop(updated);
      } else {
        final created = await widget.expenseService.addExpense(
          groupId: widget.group.id,
          title: _titleController.text.trim(),
          description: _descriptionController.text.trim(),
          amount: amount,
          category: _selectedCategory,
          paidBy: paidBy,
          participantIds: participants,
          splitType: _splitType,
          customSplits: customSplits,
        );
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Expense "${created.title}" added.')),
        );
        Navigator.of(context).pop(created);
      }
    } on ExpenseServiceException catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _errorMessage = 'Could not save the expense. Please try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = widget.group.currencyCode;
    final amount = _parsedAmount();
    final participants = _orderedParticipants;

    final equalSplits = (amount != null && participants.isNotEmpty)
        ? calculateEqualSplits(
            totalAmount: amount,
            participantIds: participants,
          )
        : const <String, double>{};

    final remaining = (amount != null && _splitType == ExpenseSplitType.custom)
        ? customSplitRemaining(
            totalAmount: amount,
            participantIds: participants,
            customSplits: _parseCustomSplits(),
          )
        : null;

    return Scaffold(
      appBar: CommonAppBar(
        title: widget.isEditing ? 'Edit Expense' : 'Add Expense',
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
        child: _isLoadingMembers
            ? const LoadingIndicator(message: 'Loading group members...')
            : Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 540),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Form(
                          key: _formKey,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                widget.isEditing
                                    ? 'Update expense details'
                                    : 'New expense in ${widget.group.name}',
                                style: theme.textTheme.headlineMedium,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Currency: $currency',
                                style: theme.textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 20),
                              if (_errorMessage != null) ...[
                                AuthStatusBanner(
                                  message: _errorMessage!,
                                  isError: true,
                                ),
                                const SizedBox(height: 16),
                              ],
                              CustomTextField(
                                label: 'Expense Title',
                                hintText: 'e.g. Dinner at Monal',
                                controller: _titleController,
                                validator: Validators.expenseTitle,
                                prefixIcon: Icons.receipt_long_outlined,
                                enabled: !_isSubmitting,
                                textInputAction: TextInputAction.next,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                maxLength: Validators.maxExpenseTitleLength,
                              ),
                              const SizedBox(height: 16),
                              CustomTextField(
                                label: 'Amount ($currency)',
                                hintText: '0.00',
                                controller: _amountController,
                                validator: Validators.expenseAmount,
                                prefixIcon: Icons.payments_outlined,
                                enabled: !_isSubmitting,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                textInputAction: TextInputAction.next,
                              ),
                              const SizedBox(height: 16),
                              CustomTextField(
                                label: 'Description (Optional)',
                                hintText: 'Add details about this expense',
                                controller: _descriptionController,
                                validator: Validators.expenseDescription,
                                prefixIcon: Icons.notes_rounded,
                                enabled: !_isSubmitting,
                                keyboardType: TextInputType.multiline,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                minLines: 2,
                                maxLines: 3,
                                maxLength:
                                    Validators.maxExpenseDescriptionLength,
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                initialValue: _selectedCategory,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Category',
                                  prefixIcon: Icon(
                                    Icons.category_outlined,
                                    size: 20,
                                  ),
                                ),
                                items: kExpenseCategories
                                    .map(
                                      (cat) => DropdownMenuItem<String>(
                                        value: cat,
                                        child: Text(cat),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: _isSubmitting
                                    ? null
                                    : (value) {
                                        if (value != null) {
                                          setState(() {
                                            _selectedCategory = value;
                                          });
                                        }
                                      },
                              ),
                              const SizedBox(height: 16),
                              DropdownButtonFormField<String>(
                                initialValue: _paidBy,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Paid By',
                                  prefixIcon: Icon(
                                    Icons.person_outline_rounded,
                                    size: 20,
                                  ),
                                ),
                                items: widget.group.memberIds
                                    .map(
                                      (uid) => DropdownMenuItem<String>(
                                        value: uid,
                                        child: Text(_memberDisplayName(uid)),
                                      ),
                                    )
                                    .toList(growable: false),
                                onChanged: _isSubmitting
                                    ? null
                                    : (value) {
                                        if (value != null) {
                                          setState(() {
                                            _paidBy = value;
                                          });
                                        }
                                      },
                              ),
                              const SizedBox(height: 20),
                              Text(
                                'Participants',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Select who shared this expense (the payer does not have to be included).',
                                style: theme.textTheme.bodyMedium,
                              ),
                              const SizedBox(height: 8),
                              ...widget.group.memberIds.map((uid) {
                                final isSelected =
                                    _selectedParticipants.contains(uid);
                                return CheckboxListTile(
                                  contentPadding: EdgeInsets.zero,
                                  controlAffinity:
                                      ListTileControlAffinity.leading,
                                  value: isSelected,
                                  title: Text(_memberDisplayName(uid)),
                                  subtitle: _splitType ==
                                              ExpenseSplitType.equal &&
                                          isSelected &&
                                          equalSplits.containsKey(uid)
                                      ? Text(
                                          'Share: ${formatAmount(equalSplits[uid]!, currency)}',
                                          style: TextStyle(
                                            color: theme.colorScheme.primary,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        )
                                      : null,
                                  onChanged: _isSubmitting
                                      ? null
                                      : (checked) {
                                          setState(() {
                                            if (checked == true) {
                                              _selectedParticipants.add(uid);
                                            } else {
                                              _selectedParticipants.remove(uid);
                                            }
                                            _errorMessage = null;
                                          });
                                        },
                                );
                              }),
                              const SizedBox(height: 16),
                              Text(
                                'Split Type',
                                style: theme.textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              SegmentedButton<ExpenseSplitType>(
                                segments: const [
                                  ButtonSegment(
                                    value: ExpenseSplitType.equal,
                                    label: Text('Equal'),
                                    icon: Icon(Icons.balance_outlined),
                                  ),
                                  ButtonSegment(
                                    value: ExpenseSplitType.custom,
                                    label: Text('Custom'),
                                    icon: Icon(Icons.tune_rounded),
                                  ),
                                ],
                                selected: {_splitType},
                                onSelectionChanged: _isSubmitting
                                    ? null
                                    : (selection) {
                                        setState(() {
                                          _splitType = selection.first;
                                          _errorMessage = null;
                                        });
                                      },
                              ),
                              if (_splitType == ExpenseSplitType.custom &&
                                  participants.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                ...participants.map((uid) {
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 12),
                                    child: CustomTextField(
                                      label:
                                          '${_memberDisplayName(uid)} share ($currency)',
                                      hintText: '0.00',
                                      controller: _customShareControllers[uid],
                                      enabled: !_isSubmitting,
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                        decimal: true,
                                      ),
                                    ),
                                  );
                                }),
                                if (remaining != null)
                                  AuthStatusBanner(
                                    message: amountToMinorUnits(remaining) == 0
                                        ? 'Split total matches ${formatAmount(amount!, currency)}.'
                                        : remaining > 0
                                            ? 'Remaining to assign: ${formatAmount(remaining, currency)}'
                                            : 'Over total by: ${formatAmount(remaining.abs(), currency)}',
                                    isError: amountToMinorUnits(remaining) != 0,
                                  ),
                              ],
                              const SizedBox(height: 24),
                              CustomButton(
                                label: widget.isEditing
                                    ? 'Save Changes'
                                    : 'Save Expense',
                                icon: Icons.check_rounded,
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
