from django import forms

from accounts.models import BlockedCNIC, User
from common.validators import cnic_validator
from notifications import emails
from notifications.models import EmailBrand, EmailTemplate
from rides.models import FareSettings


class BlacklistForm(forms.Form):
    cnic = forms.CharField(
        label='Citizen CNIC', max_length=15, validators=[cnic_validator],
        widget=forms.TextInput(attrs={'placeholder': 'e.g. 42101-1234567-1'}))
    reason = forms.CharField(
        label='Enforcement reason', max_length=500,
        widget=forms.Textarea(attrs={'rows': 3, 'placeholder': 'e.g. Forged documents'}))

    def clean_cnic(self):
        cnic = self.cleaned_data['cnic'].strip()
        if BlockedCNIC.objects.filter(cnic=cnic).exists():
            raise forms.ValidationError('This CNIC is already blacklisted.')
        return cnic


class FareSettingsForm(forms.ModelForm):
    class Meta:
        model = FareSettings
        exclude = ('updated_at',)


class AccountForm(forms.ModelForm):
    """Same fields as signing up and completing the profile (FR-2.2)."""

    class Meta:
        model = User
        fields = ('first_name', 'last_name', 'email', 'cnic', 'phone', 'gender', 'address',
                  'profile_photo', 'cnic_front', 'cnic_back')
        widgets = {'address': forms.Textarea(attrs={'rows': 2}),
                   'cnic': forms.TextInput(attrs={'placeholder': '42101-1234567-1'}),
                   'phone': forms.TextInput(attrs={'placeholder': '03001234567'})}
        help_texts = {name: 'Optional. The person can add it in the app.'
                      for name in ('profile_photo', 'cnic_front', 'cnic_back')}

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        for name in ('first_name', 'cnic'):
            self.fields[name].required = True

    def clean_email(self):
        email = self.cleaned_data['email'].lower()
        if User.objects.filter(email=email).exists():
            raise forms.ValidationError('An account with this email already exists.')
        return email

    def clean_cnic(self):
        cnic = self.cleaned_data['cnic']
        if BlockedCNIC.objects.filter(cnic=cnic).exists():
            raise forms.ValidationError('This CNIC is blacklisted.')
        return cnic


class EmailBrandForm(forms.ModelForm):
    class Meta:
        model = EmailBrand
        fields = ('design', 'primary', 'accent', 'name', 'tagline', 'footer')
        widgets = {'design': forms.RadioSelect,
                   'primary': forms.TextInput(attrs={'type': 'color'}),
                   'accent': forms.TextInput(attrs={'type': 'color'}),
                   'footer': forms.Textarea(attrs={'rows': 3})}


class EmailTemplateForm(forms.ModelForm):
    class Meta:
        model = EmailTemplate
        fields = ('subject', 'heading', 'body', 'enabled')
        widgets = {'body': forms.Textarea(attrs={'rows': 18, 'spellcheck': 'false'})}

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self.default = emails.DEFAULTS[self.instance.key]
        if not self.default.can_disable:
            del self.fields['enabled']

    def clean(self):
        data = super().clean()
        texts = [data.get(name, '') for name in ('subject', 'heading', 'body')]
        unknown = emails.unknown_values(self.instance.key, *texts)
        if unknown:
            raise forms.ValidationError(
                'This email has no value called ' + ', '.join(f'{{{{ {n} }}}}' for n in unknown)
                + '. Pick one from the list.')
        missing = [n for n in self.default.needs if n not in emails.values_in(*texts)]
        if missing:
            raise forms.ValidationError(
                'Please keep ' + ', '.join(f'{{{{ {n} }}}}' for n in missing)
                + ' in the text: without it this email is of no use.')
        return data
