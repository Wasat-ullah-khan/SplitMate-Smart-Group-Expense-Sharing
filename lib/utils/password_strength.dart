/// Password strength tiers displayed in the live strength indicator.
enum PasswordStrengthLevel {
  veryWeak,
  weak,
  fair,
  strong,
  veryStrong;

  /// Human-readable label for this strength level.
  String get label {
    switch (this) {
      case PasswordStrengthLevel.veryWeak:
        return 'Very Weak';
      case PasswordStrengthLevel.weak:
        return 'Weak';
      case PasswordStrengthLevel.fair:
        return 'Fair';
      case PasswordStrengthLevel.strong:
        return 'Strong';
      case PasswordStrengthLevel.veryStrong:
        return 'Very Strong';
    }
  }
}

/// Individual mandatory password rule and whether it is currently satisfied.
class PasswordRequirement {
  const PasswordRequirement({
    required this.label,
    required this.isMet,
  });

  final String label;
  final bool isMet;
}

/// Result of evaluating a password against security rules and predictability.
class PasswordStrengthResult {
  const PasswordStrengthResult({
    required this.level,
    required this.progress,
    required this.score,
    required this.requirements,
    required this.warnings,
    required this.meetsAllRequirements,
    required this.isPredictable,
    required this.containsPersonalInfo,
  });

  final PasswordStrengthLevel level;
  final double progress;
  final int score;
  final List<PasswordRequirement> requirements;
  final List<String> warnings;
  final bool meetsAllRequirements;
  final bool isPredictable;
  final bool containsPersonalInfo;

  /// Whether the password passes all mandatory rules and reaches at least Strong.
  bool get isAcceptableForRegistration =>
      meetsAllRequirements && level.index >= PasswordStrengthLevel.strong.index;
}

/// Deterministic, testable password strength and predictability evaluator.
class PasswordStrength {
  PasswordStrength._();

  static const int minLength = 8;

  static final RegExp _uppercaseRegex = RegExp(r'[A-Z]');
  static final RegExp _lowercaseRegex = RegExp(r'[a-z]');
  static final RegExp _numberRegex = RegExp(r'[0-9]');
  static final RegExp _specialCharRegex = RegExp(r'[^A-Za-z0-9\s]');
  static final RegExp _whitespaceRegex = RegExp(r'\s');
  static final RegExp _repeatedRunRegex = RegExp(r'(.)\1{3,}');
  static final RegExp _repeatedPatternRegex = RegExp(r'(.{2,4})\1{2,}');
  static final RegExp _nonAlphaRegex = RegExp(r'[^a-z]');
  static final RegExp _tokenSplitRegex = RegExp(r'[^a-z0-9]+');
  static final RegExp _yearPatternRegex = RegExp(r'(19|20)\d{2}');

  static const List<String> _commonWords = [
    'password',
    'passwd',
    'passphrase',
    'welcome',
    'admin',
    'administrator',
    'qwerty',
    'asdfgh',
    'zxcvbn',
    'letmein',
    'iloveyou',
    'monkey',
    'dragon',
    'football',
    'baseball',
    'sunshine',
    'princess',
    'master',
    'shadow',
    'superman',
    'trustno',
    'batman',
    'access',
    'splitmate',
    'secret',
    'default',
    'changeme',
    'login',
    'guest',
    'summer',
    'winter',
    'spring',
    'autumn',
    'hello',
    'testing',
    'test',
    'user',
  ];

  static const List<String> _keyboardPatterns = [
    'qwerty',
    'wertyu',
    'ertyui',
    'rtyuio',
    'tyuiop',
    'asdfgh',
    'sdfghj',
    'dfghjk',
    'fghjkl',
    'zxcvbn',
    'xcvbnm',
    'qazwsx',
    'wsxedc',
    '1qaz',
    '2wsx',
    '3edc',
  ];

  /// Evaluates [password] without modifying it.
  ///
  /// Optional [fullName] and [email] are used to detect personal information.
  static PasswordStrengthResult evaluate(
    String password, {
    String? fullName,
    String? email,
  }) {
    if (password.isEmpty) {
      return const PasswordStrengthResult(
        level: PasswordStrengthLevel.veryWeak,
        progress: 0,
        score: 0,
        requirements: [
          PasswordRequirement(label: 'At least 8 characters', isMet: false),
          PasswordRequirement(
            label: 'At least one uppercase letter (A-Z)',
            isMet: false,
          ),
          PasswordRequirement(
            label: 'At least one lowercase letter (a-z)',
            isMet: false,
          ),
          PasswordRequirement(
            label: 'At least one number (0-9)',
            isMet: false,
          ),
          PasswordRequirement(
            label: 'At least one special character (!@#\$%^&*)',
            isMet: false,
          ),
          PasswordRequirement(label: 'No spaces or whitespace', isMet: false),
          PasswordRequirement(
            label: 'Does not contain your name or email username',
            isMet: false,
          ),
        ],
        warnings: [],
        meetsAllRequirements: false,
        isPredictable: false,
        containsPersonalInfo: false,
      );
    }

    final hasMinLength = password.length >= minLength;
    final hasUppercase = _uppercaseRegex.hasMatch(password);
    final hasLowercase = _lowercaseRegex.hasMatch(password);
    final hasNumber = _numberRegex.hasMatch(password);
    final hasSpecialChar = _specialCharRegex.hasMatch(password);
    final noWhitespace = !_whitespaceRegex.hasMatch(password);
    final containsPersonal = _containsPersonalInfo(
      password,
      fullName: fullName,
      email: email,
    );
    final noPersonalInfo = !containsPersonal;

    final requirements = [
      PasswordRequirement(
        label: 'At least 8 characters',
        isMet: hasMinLength,
      ),
      PasswordRequirement(
        label: 'At least one uppercase letter (A-Z)',
        isMet: hasUppercase,
      ),
      PasswordRequirement(
        label: 'At least one lowercase letter (a-z)',
        isMet: hasLowercase,
      ),
      PasswordRequirement(
        label: 'At least one number (0-9)',
        isMet: hasNumber,
      ),
      PasswordRequirement(
        label: 'At least one special character (!@#\$%^&*)',
        isMet: hasSpecialChar,
      ),
      PasswordRequirement(
        label: 'No spaces or whitespace',
        isMet: noWhitespace,
      ),
      PasswordRequirement(
        label: 'Does not contain your name or email username',
        isMet: noPersonalInfo,
      ),
    ];

    final meetsAllRequirements = requirements.every((req) => req.isMet);

    // Inspect normalized copies solely for pattern/predictability detection.
    final lower = password.toLowerCase();
    final leetNormalized = _normalizeLeet(lower);
    final alphaOnly = lower.replaceAll(_nonAlphaRegex, '');
    final leetAlphaOnly = leetNormalized.replaceAll(_nonAlphaRegex, '');

    final hasCommonPassword = _hasCommonWord(lower, alphaOnly, leetAlphaOnly);
    final hasKeyboardPattern = _hasKeyboardPattern(lower);
    final hasNumberSequence = _hasSequentialRun(lower, isNumeric: true);
    final hasAlphaSequence = _hasSequentialRun(lower, isNumeric: false);
    final hasRepeatedChars = _hasRepeatedCharacters(password);
    final hasRepeatedPattern = _repeatedPatternRegex.hasMatch(lower);

    final warnings = <String>[];
    if (containsPersonal) {
      warnings.add(
        'Avoid using your name or email username inside your password.',
      );
    }
    if (hasCommonPassword) {
      warnings.add(
        'Avoid common passwords or simple variations like "Password123!" or "Welcome@2027".',
      );
    }
    if (hasKeyboardPattern) {
      warnings.add('Avoid keyboard patterns such as "qwerty" or "asdfgh".');
    }
    if (hasNumberSequence) {
      warnings.add('Avoid sequential numbers such as "1234" or "123456".');
    }
    if (hasAlphaSequence) {
      warnings.add('Avoid alphabetical sequences such as "abcd" or "abcdef".');
    }
    if (hasRepeatedChars) {
      warnings.add('Avoid repeating the same character many times.');
    }
    if (hasRepeatedPattern) {
      warnings.add('Avoid repeated patterns such as "ababab".');
    }
    if (hasCommonPassword && _yearPatternRegex.hasMatch(password)) {
      warnings.add('Adding a year to a common word does not make it strong.');
    }

    final isPredictable = hasCommonPassword ||
        hasKeyboardPattern ||
        hasNumberSequence ||
        hasAlphaSequence ||
        hasRepeatedChars ||
        hasRepeatedPattern;

    // 1. Base score from length.
    var score = 0;
    if (password.length < minLength) {
      score += 5;
    } else if (password.length <= 11) {
      score += 20;
    } else if (password.length <= 15) {
      score += 35;
    } else {
      score += 45;
    }

    // 2. Character variety.
    if (hasUppercase) score += 10;
    if (hasLowercase) score += 10;
    if (hasNumber) score += 10;
    if (hasSpecialChar) score += 10;

    // 3. Unique character diversity bonus.
    final uniqueCount = password.split('').toSet().length;
    final uniqueRatio = uniqueCount / password.length;
    if (password.length >= 12 && uniqueRatio >= 0.75) {
      score += 15;
    } else if (password.length >= 8 && uniqueRatio >= 0.60) {
      score += 10;
    } else if (password.length >= 8 && uniqueRatio >= 0.45) {
      score += 5;
    }

    // 4. Penalties for predictability, repetition, personal info, and spaces.
    if (hasCommonPassword) score -= 45;
    if (hasKeyboardPattern) score -= 30;
    if (hasNumberSequence) score -= 20;
    if (hasAlphaSequence) score -= 20;
    if (hasRepeatedChars) score -= 30;
    if (hasRepeatedPattern) score -= 30;
    if (containsPersonal) score -= 35;
    if (!noWhitespace) score -= 10;

    score = score.clamp(0, 100);

    var level = _levelFromScore(score);

    // Hard caps ensure weak/predictable or non-compliant passwords are never rated Strong.
    if (!hasMinLength) {
      level = PasswordStrengthLevel.veryWeak;
    } else if (hasCommonPassword ||
        hasKeyboardPattern ||
        hasRepeatedChars ||
        hasRepeatedPattern ||
        containsPersonal) {
      if (level.index > PasswordStrengthLevel.weak.index) {
        level = PasswordStrengthLevel.weak;
      }
    } else if (hasNumberSequence ||
        hasAlphaSequence ||
        !meetsAllRequirements) {
      if (level.index > PasswordStrengthLevel.fair.index) {
        level = PasswordStrengthLevel.fair;
      }
    }

    return PasswordStrengthResult(
      level: level,
      progress: _progressFromLevel(level),
      score: score,
      requirements: requirements,
      warnings: warnings,
      meetsAllRequirements: meetsAllRequirements,
      isPredictable: isPredictable,
      containsPersonalInfo: containsPersonal,
    );
  }

  static PasswordStrengthLevel _levelFromScore(int score) {
    if (score < 25) return PasswordStrengthLevel.veryWeak;
    if (score < 45) return PasswordStrengthLevel.weak;
    if (score < 65) return PasswordStrengthLevel.fair;
    if (score < 85) return PasswordStrengthLevel.strong;
    return PasswordStrengthLevel.veryStrong;
  }

  static double _progressFromLevel(PasswordStrengthLevel level) {
    switch (level) {
      case PasswordStrengthLevel.veryWeak:
        return 0.2;
      case PasswordStrengthLevel.weak:
        return 0.4;
      case PasswordStrengthLevel.fair:
        return 0.6;
      case PasswordStrengthLevel.strong:
        return 0.8;
      case PasswordStrengthLevel.veryStrong:
        return 1.0;
    }
  }

  static String _normalizeLeet(String input) {
    const replacements = {
      '0': 'o',
      '1': 'l',
      '3': 'e',
      '4': 'a',
      '5': 's',
      '7': 't',
      '@': 'a',
      '\$': 's',
      '!': 'i',
    };

    final buffer = StringBuffer();
    for (var i = 0; i < input.length; i++) {
      final char = input[i];
      buffer.write(replacements[char] ?? char);
    }
    return buffer.toString();
  }

  static bool _hasCommonWord(
    String lower,
    String alphaOnly,
    String leetAlphaOnly,
  ) {
    for (final word in _commonWords) {
      if (alphaOnly == word || leetAlphaOnly == word) {
        return true;
      }
      if (word.length >= 5 &&
          (lower.contains(word) ||
              alphaOnly.contains(word) ||
              leetAlphaOnly.contains(word))) {
        return true;
      }
      if (word.length < 5 &&
          (alphaOnly.startsWith(word) || leetAlphaOnly.startsWith(word))) {
        return true;
      }
    }
    return false;
  }

  static bool _hasKeyboardPattern(String lower) {
    for (final pattern in _keyboardPatterns) {
      final reversed = pattern.split('').reversed.join();
      if (lower.contains(pattern) || lower.contains(reversed)) {
        return true;
      }
    }
    return false;
  }

  static bool _hasSequentialRun(String lower, {required bool isNumeric}) {
    const minRunLength = 4;
    if (lower.length < minRunLength) return false;

    var ascending = 1;
    var descending = 1;

    for (var i = 1; i < lower.length; i++) {
      final prev = lower.codeUnitAt(i - 1);
      final curr = lower.codeUnitAt(i);
      final prevValid = isNumeric ? _isDigit(prev) : _isLowerLetter(prev);
      final currValid = isNumeric ? _isDigit(curr) : _isLowerLetter(curr);

      if (prevValid && currValid) {
        if (curr - prev == 1) {
          ascending++;
          descending = 1;
        } else if (prev - curr == 1) {
          descending++;
          ascending = 1;
        } else {
          ascending = 1;
          descending = 1;
        }
      } else {
        ascending = 1;
        descending = 1;
      }

      if (ascending >= minRunLength || descending >= minRunLength) {
        return true;
      }
    }
    return false;
  }

  static bool _hasRepeatedCharacters(String password) {
    if (_repeatedRunRegex.hasMatch(password)) {
      return true;
    }
    if (password.length >= minLength) {
      final uniqueCount = password.split('').toSet().length;
      if (uniqueCount <= 3 || (uniqueCount / password.length) < 0.45) {
        return true;
      }
    }
    return false;
  }

  static bool _containsPersonalInfo(
    String password, {
    String? fullName,
    String? email,
  }) {
    final lower = password.toLowerCase();
    final tokens = <String>{};

    if (fullName != null && fullName.trim().isNotEmpty) {
      final normalizedName = fullName.trim().toLowerCase();
      final compactName = normalizedName.replaceAll(_whitespaceRegex, '');
      if (compactName.length >= 3) {
        tokens.add(compactName);
      }
      for (final part in normalizedName.split(_tokenSplitRegex)) {
        if (part.length >= 3) {
          tokens.add(part);
        }
      }
    }

    if (email != null && email.trim().isNotEmpty) {
      final normalizedEmail = email.trim().toLowerCase();
      final atIndex = normalizedEmail.indexOf('@');
      final localPart =
          atIndex > 0 ? normalizedEmail.substring(0, atIndex) : normalizedEmail;
      if (localPart.length >= 3) {
        tokens.add(localPart);
      }
      for (final part in localPart.split(_tokenSplitRegex)) {
        if (part.length >= 3) {
          tokens.add(part);
        }
      }
    }

    for (final token in tokens) {
      if (lower.contains(token)) {
        return true;
      }
    }
    return false;
  }

  static bool _isDigit(int codeUnit) => codeUnit >= 48 && codeUnit <= 57;

  static bool _isLowerLetter(int codeUnit) => codeUnit >= 97 && codeUnit <= 122;
}
