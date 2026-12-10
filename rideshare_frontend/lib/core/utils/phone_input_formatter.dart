import 'package:flutter/services.dart';

/// Pakistani mobile number: digits only, max 11 (03XXXXXXXXX).
class PhoneInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    var digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    if (digits.startsWith('92')) digits = '0${digits.substring(2)}';
    if (digits.length > 11) digits = digits.substring(0, 11);
    return TextEditingValue(
      text: digits,
      selection: TextSelection.collapsed(offset: digits.length),
    );
  }
}
