import 'password_strength.dart';

/// Shared form validation helpers for authentication screens.
class Validators {
  Validators._();

  static const int minPasswordLength = PasswordStrength.minLength;
  static const int maxEmailLength = 254;
  static const int maxLocalPartLength = 64;
  static const int maxDomainLabelLength = 63;
  static const int maxGroupNameLength = 60;
  static const int maxGroupDescriptionLength = 250;
  static const int maxFullNameLength = 60;
  static const int maxExpenseTitleLength = 80;
  static const int maxExpenseDescriptionLength = 300;

  static final RegExp _whitespaceRegex = RegExp(r'\s');
  static final RegExp _localPartPattern = RegExp(
    r"^[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+$",
  );
  static final RegExp _domainLabelPattern = RegExp(
    r'^[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?$',
  );
  static final RegExp _tldPattern = RegExp(r'^[A-Za-z]{2,63}$');

  /// Normalizes an email address by trimming outer whitespace and lowercasing.
  static String normalizeEmail(String email) => email.trim().toLowerCase();

  /// Validates that a full name is provided.
  static String? fullName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your full name.';
    }
    if (trimmed.length < 2) {
      return 'Full name must be at least 2 characters.';
    }
    if (trimmed.length > maxFullNameLength) {
      return 'Full name must be $maxFullNameLength characters or fewer.';
    }
    return null;
  }

  /// Validates email structure, local part, domain labels, and TLD.
  static String? email(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter your email address.';
    }
    if (_whitespaceRegex.hasMatch(trimmed)) {
      return 'Email address must not contain spaces.';
    }
    if (trimmed.length > maxEmailLength) {
      return 'Email address is too long.';
    }
    if (trimmed.contains('..')) {
      return 'Email address must not contain consecutive dots.';
    }

    final parts = trimmed.split('@');
    if (parts.length != 2) {
      return 'Please enter a valid email address.';
    }

    final localPart = parts[0];
    final domain = parts[1];

    if (localPart.isEmpty || localPart.length > maxLocalPartLength) {
      return 'Please enter a valid email username.';
    }
    if (localPart.startsWith('.') || localPart.endsWith('.')) {
      return 'Email username cannot start or end with a dot.';
    }
    if (!_localPartPattern.hasMatch(localPart)) {
      return 'Email username contains invalid characters.';
    }

    if (domain.isEmpty || !domain.contains('.')) {
      return 'Please enter a valid email domain.';
    }
    if (domain.startsWith('.') || domain.endsWith('.')) {
      return 'Email domain cannot start or end with a dot.';
    }

    final labels = domain.split('.');
    for (final label in labels) {
      if (label.isEmpty || label.length > maxDomainLabelLength) {
        return 'Please enter a valid email domain.';
      }
      if (!_domainLabelPattern.hasMatch(label)) {
        return 'Please enter a valid email domain.';
      }
    }

    final tld = labels.last;
    if (!_tldPattern.hasMatch(tld)) {
      return 'Please enter a valid email extension (e.g. .com).';
    }

    return null;
  }

  /// Validates a password. Never trims or modifies the input value.
  ///
  /// When [requireMinLength] is `false` (used on Login), only checks that a
  /// password was entered. When `true` (used on Registration), enforces all
  /// mandatory requirements and requires strength of at least Strong.
  static String? password(
    String? value, {
    bool requireMinLength = true,
    String? fullName,
    String? email,
  }) {
    final text = value ?? '';
    if (text.isEmpty) {
      return 'Please enter your password.';
    }
    if (!requireMinLength) {
      return null;
    }

    final result = PasswordStrength.evaluate(
      text,
      fullName: fullName,
      email: email,
    );

    if (!result.meetsAllRequirements) {
      final firstMissing = result.requirements.firstWhere((r) => !r.isMet);
      return firstMissing.label;
    }

    if (!result.isAcceptableForRegistration) {
      if (result.warnings.isNotEmpty) {
        return result.warnings.first;
      }
      return 'Please choose a stronger password (Strong or Very Strong).';
    }

    return null;
  }

  /// Validates that confirm password is provided and matches [original] exactly.
  static String? confirmPassword(String? value, String original) {
    final text = value ?? '';
    if (text.isEmpty) {
      return 'Please confirm your password.';
    }
    if (text != original) {
      return 'Passwords do not match.';
    }
    return null;
  }

  /// Validates that a group name is non-empty after trimming and within length limits.
  static String? groupName(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter a group name.';
    }
    if (trimmed.length > maxGroupNameLength) {
      return 'Group name must be $maxGroupNameLength characters or fewer.';
    }
    return null;
  }

  /// Validates an optional group description's maximum length.
  static String? groupDescription(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > maxGroupDescriptionLength) {
      return 'Description must be $maxGroupDescriptionLength characters or fewer.';
    }
    return null;
  }

  /// Validates that an expense title is non-empty after trimming and within length limits.
  static String? expenseTitle(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter an expense title.';
    }
    if (trimmed.length > maxExpenseTitleLength) {
      return 'Expense title must be $maxExpenseTitleLength characters or fewer.';
    }
    return null;
  }

  /// Validates an optional expense description's maximum length.
  static String? expenseDescription(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.length > maxExpenseDescriptionLength) {
      return 'Description must be $maxExpenseDescriptionLength characters or fewer.';
    }
    return null;
  }

  /// Validates that an expense amount is a positive number with at most 2 decimal places.
  static String? expenseAmount(String? value) {
    final trimmed = value?.trim() ?? '';
    if (trimmed.isEmpty) {
      return 'Please enter an amount.';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) {
      return 'Please enter a valid number.';
    }
    if (parsed <= 0) {
      return 'Amount must be greater than zero.';
    }
    final parts = trimmed.split('.');
    if (parts.length == 2 && parts[1].length > 2) {
      return 'Amount can have at most 2 decimal places.';
    }
    return null;
  }
}
