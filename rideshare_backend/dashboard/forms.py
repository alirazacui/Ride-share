from django import forms

from accounts.models import BlockedCNIC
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
