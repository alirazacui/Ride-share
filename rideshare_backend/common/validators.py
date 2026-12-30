import re

from django.conf import settings
from django.core.exceptions import ValidationError
from django.core.validators import RegexValidator

ALLOWED_IMAGE_EXTENSIONS = ('jpg', 'jpeg', 'png')

# Pakistani CNIC: 12345-1234567-1
cnic_validator = RegexValidator(
    regex=r'^\d{5}-\d{7}-\d$',
    message='CNIC must be in the format XXXXX-XXXXXXX-X.',
)

# Pakistani mobile: 03XXXXXXXXX or +923XXXXXXXXX
phone_validator = RegexValidator(
    regex=r'^(\+92|0)3\d{9}$',
    message='Phone must be like 03XXXXXXXXX or +923XXXXXXXXX.',
)


# Bank account, IBAN, JazzCash or Easypaisa number.
account_number_validator = RegexValidator(
    regex=r'^[A-Za-z0-9]{8,34}$',
    message='Enter the account number or IBAN without spaces (8 to 34 letters and digits).',
)


def validate_image_file(file):
    """JPG/PNG only, smaller than RIDESHARE['MAX_IMAGE_SIZE_MB']."""
    max_mb = settings.RIDESHARE['MAX_IMAGE_SIZE_MB']
    ext = file.name.rsplit('.', 1)[-1].lower() if '.' in file.name else ''
    if ext not in ALLOWED_IMAGE_EXTENSIONS:
        raise ValidationError('Only JPG and PNG images are allowed.')
    if file.size > max_mb * 1024 * 1024:
        raise ValidationError(f'Image must be smaller than {max_mb} MB.')


class StrongPasswordValidator:
    """Requires an uppercase letter, a lowercase letter, a digit and a special character."""

    def validate(self, password, user=None):
        rules = [
            (r'[A-Z]', 'one uppercase letter'),
            (r'[a-z]', 'one lowercase letter'),
            (r'\d', 'one number'),
            (r'[^A-Za-z0-9]', 'one special character'),
        ]
        missing = [label for pattern, label in rules if not re.search(pattern, password)]
        if missing:
            raise ValidationError(
                'Password must contain at least ' + ', '.join(missing) + '.',
                code='password_not_strong',
            )

    def get_help_text(self):
        return ('Your password must contain an uppercase letter, a lowercase letter, '
                'a number and a special character.')
