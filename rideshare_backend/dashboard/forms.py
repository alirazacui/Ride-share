from django import forms

from accounts.models import BlockedCNIC, User
from common.validators import cnic_validator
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
