from django import template
from django.utils.html import format_html
from django.utils import timezone
from django.utils.timesince import timesince

register = template.Library()


@register.filter
def media(file_field):
    """URL of an uploaded file, or '' if empty. One place to change when
    pictures move to the storage server (signed links)."""
    try:
        return file_field.url if file_field else ''
    except ValueError:
        return ''


@register.filter
def mask_cnic(cnic):
    """35202-1234567-1 -> 35202-*******-1"""
    if not cnic or len(cnic) != 15:
        return cnic or '—'
    return f'{cnic[:5]}-*******-{cnic[-1]}'


@register.filter
def initials(user):
    name = (user.get_full_name() or user.first_name or user.email or '?').split()
    return ''.join(p[0] for p in name[:2]).upper()


@register.filter
def ago(value):
    if not value:
        return '—'
    return f'{timesince(value, timezone.now()).split(",")[0]} ago'


@register.filter
def hours_since(value):
    if not value:
        return 0
    return int((timezone.now() - value).total_seconds() // 3600)


@register.filter
def pct(part, whole):
    try:
        return min(100, round(100 * float(part) / float(whole))) if whole else 0
    except (TypeError, ValueError):
        return 0


STATUS_PILLS = {
    'VERIFIED': 'mint', 'PENDING': 'amber', 'REJECTED': 'red', 'BANNED': 'dark',
    'INCOMPLETE': 'grey', 'NONE': 'grey',
    'SCHEDULED': 'teal', 'IN_PROGRESS': 'amber', 'COMPLETED': 'mint', 'CANCELLED': 'red',
    'PASSENGER_CONFIRMED': 'amber', 'NOT_RECEIVED': 'red', 'IN_REVIEW': 'red', 'UNPAID': 'dark',
    'OPEN': 'red', 'ACKNOWLEDGED': 'amber', 'RESOLVED': 'mint',
    'WAITING': 'amber', 'UPHELD': 'mint', 'DISMISSED': 'grey',
    'REQUESTED': 'amber', 'ACCEPTED': 'mint', 'EXPIRED': 'grey',
}


@register.inclusion_tag('dashboard/partials/status.html')
def status(value, label=None):
    return {'cls': STATUS_PILLS.get(value, 'grey'),
            'label': label or (value or '—').replace('_', ' ').title()}


@register.simple_tag
def stars(score):
    return format_html(
        '<span role="img" aria-label="{} of 5 stars" style="color:#b45309;letter-spacing:1px">{}</span>',
        score, '★' * score + '☆' * (5 - score))
