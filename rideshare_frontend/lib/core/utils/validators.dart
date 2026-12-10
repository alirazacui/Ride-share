/// Form validation that mirrors the backend rules, so most mistakes are
/// caught before the request is sent.
abstract final class Validators {
  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
  static final _cnic = RegExp(r'^\d{5}-\d{7}-\d$');
  static final _name = RegExp(r"^[A-Za-z][A-Za-z .'-]*$");

  static String? email(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Please enter your email';
    if (!_email.hasMatch(text)) return 'Enter a valid email';
    return null;
  }

  static String? firstName(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Please enter your first name';
    if (text.length < 2) return 'Name is too short';
    if (!_name.hasMatch(text)) return 'Use letters only';
    return null;
  }

  static String? cnic(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Please enter your CNIC';
    if (!_cnic.hasMatch(text)) {
      return 'CNIC must be 13 digits (XXXXX-XXXXXXX-X)';
    }
    return null;
  }

  static final _phone = RegExp(r'^03\d{9}$');

  static String? phone(String? value) {
    final text = value?.trim() ?? '';
    if (text.isEmpty) return 'Please enter your mobile number';
    if (!_phone.hasMatch(text)) return 'Enter a number like 03001234567';
    return null;
  }

  /// Same rules as the backend: 8+ chars, upper, lower, number, special.
  static const passwordRules = <(String, bool Function(String))>[
    ('At least 8 characters', _hasLength),
    ('One uppercase letter', _hasUpper),
    ('One lowercase letter', _hasLower),
    ('One number', _hasDigit),
    ('One special character (e.g. @ # \$ !)', _hasSpecial),
  ];

  static bool _hasLength(String p) => p.length >= 8;
  static bool _hasUpper(String p) => p.contains(RegExp('[A-Z]'));
  static bool _hasLower(String p) => p.contains(RegExp('[a-z]'));
  static bool _hasDigit(String p) => p.contains(RegExp(r'\d'));
  static bool _hasSpecial(String p) => p.contains(RegExp('[^A-Za-z0-9]'));

  static String? newPassword(String? value) {
    final text = value ?? '';
    if (text.isEmpty) return 'Please choose a password';
    for (final (label, passes) in passwordRules) {
      if (!passes(text)) return 'Password needs: ${label.toLowerCase()}';
    }
    return null;
  }
}
