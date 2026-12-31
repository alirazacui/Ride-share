"""
Branded emails. Every email has a template with our own default text, which an
admin can change in the panel (Email templates). The look is shared: EmailBrand.

A body is HTML with {{ values }} and four short forms:
  [code]..[/code]  [button link]..[/button]  [box]..[/box]  [note]..[/note]
A body that contains <html> is a whole page of its own and gets no frame.
"""
import re
from dataclasses import dataclass, field
from html import unescape

from django.utils.html import escape, strip_tags, urlize

from .mail import deliver, send_now
from .models import EmailBrand, EmailTemplate

P_CODE = ('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" '
          'style="margin:20px 0"><tr><td align="center" style="background:{tint};border:2px dashed '
          '{accent};border-radius:16px;padding:18px 8px;font-size:34px;line-height:40px;'
          'font-weight:800;letter-spacing:10px;color:{primary}">{text}</td></tr></table>')
P_BUTTON = ('<table role="presentation" cellpadding="0" cellspacing="0" style="margin:22px auto">'
            '<tr><td align="center" bgcolor="{primary}" style="border-radius:14px">'
            '<a href="{link}" style="display:inline-block;padding:14px 32px;font-size:16px;'
            'font-weight:700;color:#ffffff;text-decoration:none">{text}</a></td></tr></table>')
P_BOX = ('<table role="presentation" width="100%" cellpadding="0" cellspacing="0" '
         'style="margin:16px 0"><tr><td style="background:{tint};border-left:4px solid {accent};'
         'border-radius:12px;padding:14px 18px;font-size:15px;line-height:24px">{text}</td></tr>'
         '</table>')
P_NOTE = '<p style="font-size:13px;line-height:20px;color:#5f6b66">{text}</p>'


@dataclass(frozen=True)
class Default:
    name: str
    when: str
    subject: str
    heading: str
    body: str
    sample: dict
    needs: tuple = ()           # values the email is useless without
    can_disable: bool = True
    tone: str = field(default='')  # 'danger' for the red SOS header


_PERSON = {'first_name': 'Ayesha', 'name': 'Ayesha Khan', 'email': 'ayesha@example.com'}
_RIDE = {'driver': 'Hamza Tariq', 'route': 'Multan Cantt → BZU Multan', 'when': '02 Jan, 8:15 AM',
         'vehicle': 'White Honda City, LEA-2101', 'pickup': 'Chowk Kumharanwala'}

DEFAULTS = {
    'verify_email': Default(
        'Sign-up code', 'Someone signs up, or asks for a new code.',
        'Your RideShare code: verify your email', 'Welcome aboard, {{ first_name }}!',
        '<p>You are one step away from sharing your first ride. Enter this code in the app:</p>\n'
        '<p>Your RideShare code is:</p>\n[code]{{ code }}[/code]\n'
        '<p>It works for <b>{{ minutes }} minutes</b>.</p>\n'
        '[note]Never give this code to anyone, also not to someone who says they are from '
        'RideShare. If you did not sign up, you can ignore this email.[/note]',
        {**_PERSON, 'code': '482913', 'minutes': 5}, ('code',), False),
    'reset_password': Default(
        'Password reset code', 'Someone taps "Forgot password?".',
        'Reset your RideShare password', 'Choose a new password',
        '<p>Hi {{ first_name }}, we received a request to change your password.</p>\n'
        '<p>Your RideShare code is:</p>\n[code]{{ code }}[/code]\n'
        '<p>It works for <b>{{ minutes }} minutes</b>.</p>\n'
        '[note]Was it not you? Then ignore this email: your password stays as it is.[/note]',
        {**_PERSON, 'code': '750264', 'minutes': 5}, ('code',), False),
    'account_created': Default(
        'Account made by an admin', 'An admin creates an account for someone.',
        'Your RideShare account is ready', 'Your account is ready',
        '<p>Hi {{ first_name }}, our team created a RideShare account for <b>{{ email }}</b>.</p>\n'
        '[box]1. Open the app<br>2. Tap "Forgot password?" on the login page<br>'
        '3. Enter this email and choose your password[/box]\n'
        '[note]If you did not ask for this, please ignore this email.[/note]', _PERSON),
    'profile_verified': Default(
        'Profile approved', 'An admin approves a profile.',
        'You are verified on RideShare', 'You are verified! 🎉',
        '<p>Good news, {{ first_name }}: your profile has been verified. You can now book '
        'rides.</p>\n[box]Open <b>Explore</b> in the app, enter where you start and where you go, '
        'and choose a ride on your way.[/box]', _PERSON),
    'profile_rejected': Default(
        'Profile not approved', 'An admin rejects a profile.',
        'Your RideShare profile needs a change', 'Please check your profile',
        '<p>Hi {{ first_name }}, we could not approve your profile yet:</p>\n'
        '[box]{{ reason }}[/box]\n<p>Please update it in the app and send it again.</p>',
        {**_PERSON, 'reason': 'The picture of the CNIC is not sharp.'}, ('reason',)),
    'driver_verified': Default(
        'Driver approved', 'An admin approves a driving license.',
        'You can drive with RideShare', 'Welcome, driver!',
        '<p>{{ first_name }}, your driver details have been verified.</p>\n'
        '[box]Add your vehicle in the app. As soon as it is checked, you can offer rides and share '
        'the cost of petrol.[/box]', _PERSON),
    'driver_rejected': Default(
        'Driver not approved', 'An admin rejects a driving license.',
        'Your driver details need a change', 'Please check your driver details',
        '<p>Hi {{ first_name }}, we could not approve your driver details yet:</p>\n'
        '[box]{{ reason }}[/box]\n<p>Please update them in the app and send them again.</p>',
        {**_PERSON, 'reason': 'The license has expired.'}, ('reason',)),
    'account_banned': Default(
        'Account closed', 'An admin bans an account.',
        'Your RideShare account is closed', 'Your account is closed',
        '<p>Hi {{ first_name }}, our team closed your RideShare account:</p>\n'
        '[box]{{ reason }}[/box]\n<p>If you think this is a mistake, answer this email.</p>',
        {**_PERSON, 'reason': 'Several confirmed reports.'}, ('reason',)),
    'booking_confirmed': Default(
        'Seat confirmed', 'A driver accepts a booking.',
        'Your seat is confirmed: {{ route }}', 'Your seat is confirmed',
        '<p>{{ first_name }}, <b>{{ driver }}</b> is taking you along.</p>\n'
        '[box]<b>{{ route }}</b><br>{{ when }}<br>Pickup: {{ pickup }}<br>{{ vehicle }}<br>'
        '{{ seats }} seat(s), <b>{{ fare }}</b> in total[/box]\n'
        '<p>Check the plate number, and give the driver your pickup code only when you are at the '
        'car.</p>', {**_PERSON, **_RIDE, 'seats': 1, 'fare': 'Rs. 85'}),
    'ride_cancelled': Default(
        'Ride cancelled', 'A driver cancels a ride with your seat on it.',
        'Your ride was cancelled: {{ route }}', 'This ride will not happen',
        '<p>Sorry, {{ first_name }}. The ride <b>{{ route }}</b> on {{ when }} was cancelled.</p>\n'
        '[box]{{ reason }}[/box]\n<p>You pay nothing. Open the app to find another ride.</p>',
        {**_PERSON, **_RIDE, 'reason': 'The driver cancelled the ride.'}),
    'payment_receipt': Default(
        'Payment receipt', 'A driver confirms that the money arrived.',
        'Your receipt: {{ amount }} to {{ driver }}', 'Thank you for riding!',
        '<p>{{ first_name }}, {{ driver }} received your payment.</p>\n[code]{{ amount }}[/code]\n'
        '[box]<b>{{ route }}</b><br>{{ when }}<br>Booking #{{ booking }}, paid by '
        '{{ method }}[/box]\n<p>Rate your driver in the app. It helps the next passenger.</p>',
        {**_PERSON, **_RIDE, 'amount': 'Rs. 85', 'booking': 1042, 'method': 'cash'}),
    'sos_contact': Default(
        'SOS to the emergency contact', 'Someone presses SOS.',
        'EMERGENCY: {{ name }} needs help', '{{ name }} needs help',
        '<p>Dear {{ contact }},</p>\n<p><b>{{ name }}</b> pressed the emergency (SOS) button in '
        'RideShare on {{ when }}. You are saved as their emergency contact. '
        '<b>Please call them now.</b></p>\n[button {{ link }}]Follow them live[/button]\n'
        '[box]{{ details }}[/box]\n<p>If they may be in danger, call the police on <b>15</b> or '
        'rescue on <b>1122</b>. The RideShare team has been alerted too.</p>',
        {'contact': 'Bilal', 'name': 'Ayesha Khan', 'when': '02 Jan 2027, 8:40 AM',
         'link': 'https://example.com/sos/abc/',
         'details': 'Phone: 03001234567\nRide: Multan Cantt → BZU Multan\nDriver: Hamza Tariq'},
        ('link', 'details'), False, 'danger'),
    'sos_team': Default(
        'SOS to the team', 'Someone presses SOS.',
        'SOS #{{ number }}: {{ name }}', 'SOS: call {{ name }} now',
        '<p>{{ name }} pressed SOS.</p>\n[box]Phone: <b>{{ phone }}</b>[/box]\n'
        '[button {{ link }}]Open SOS Emergencies[/button]',
        {'number': 12, 'name': 'Ayesha Khan', 'phone': '03001234567',
         'link': 'https://example.com/panel/sos/'}, ('name', 'phone'), False, 'danger'),
    'sos_safe': Default(
        'SOS is over', 'The person marks themselves safe.',
        '{{ name }} is safe', '{{ name }} is safe',
        '<p>{{ name }} has marked themselves safe in RideShare. You may still want to call '
        'them.</p>', {'name': 'Ayesha Khan'}, (), False),
    'safe_arrival': Default(
        'Arrived safely', 'A ride brings the person to one of their safe places.',
        '{{ name }} arrived at {{ place }}', '{{ name }} is there',
        '<p>Dear {{ contact }},</p>\n<p>{{ name }} arrived at <b>{{ place }}</b> at {{ time }} with '
        'a RideShare ride. You do not have to do anything.</p>',
        {'contact': 'Bilal', 'name': 'Ayesha Khan', 'place': 'Home', 'time': '6:45 PM'},
        (), False),
    'check_on': Default(
        'Has not arrived', 'A ride should have ended long ago and nobody confirmed it.',
        'Please check on {{ name }}', 'Please check on {{ name }}',
        '<p>Dear {{ contact }},</p>\n<p>{{ name }} is on a RideShare trip that should have ended '
        'some time ago, and has not confirmed arriving. They may simply have forgotten. Please '
        'call them.</p>\n[box]{{ details }}[/box]\n<p>If you cannot reach them and are worried, '
        'call the police on <b>15</b>.</p>',
        {'contact': 'Bilal', 'name': 'Ayesha Khan',
         'details': 'Phone: 03001234567\nRide: Multan Cantt → BZU Multan\nDriver: Hamza Tariq'},
        ('details',), False),
}

_VALUE = re.compile(r'\{\{\s*(\w+)\s*\}\}')


def current(key):
    """The saved template, or our default as an unsaved one."""
    default = DEFAULTS[key]
    return EmailTemplate.objects.filter(key=key).first() or EmailTemplate(
        key=key, subject=default.subject, heading=default.heading, body=default.body)


def values_in(*texts):
    return {name for text in texts for name in _VALUE.findall(text)}


def unknown_values(key, *texts):
    return sorted(values_in(*texts) - set(DEFAULTS[key].sample))


def _html_value(value):
    # The bracket: what a user typed must not become one of our short forms.
    return urlize(str(value), autoescape=True).replace('\n', '<br>').replace('[', '&#91;')


def _fill(text, values, as_html):
    def put(match):
        value = values.get(match[1], '')
        if not as_html:
            return ' '.join(str(value).split())
        # Inside a tag or a [button ..] the value is an address, not text.
        before = text[:match.start()]
        in_tag = before.rfind('<') > before.rfind('>') or before.rfind('[') > before.rfind(']')
        return escape(value) if in_tag else _html_value(value)
    return _VALUE.sub(put, text)


def _expand(body, look):
    def block(pattern):
        return lambda m: pattern.format(text=m[1], **look)
    body = re.sub(r'\[code\](.*?)\[/code\]', block(P_CODE), body, flags=re.S)
    body = re.sub(r'\[box\](.*?)\[/box\]', block(P_BOX), body, flags=re.S)
    body = re.sub(r'\[note\](.*?)\[/note\]', block(P_NOTE), body, flags=re.S)
    return re.sub(r'\[button\s+([^\]\s]*)\s*\](.*?)\[/button\]',
                  lambda m: P_BUTTON.format(link=m[1], text=m[2], **look), body, flags=re.S)


def _plain(body, heading):
    """The same email for programs that show no HTML."""
    text = re.sub(r'<(style|script|head)\b.*?</\1>', '', body, flags=re.S | re.I)
    text = re.sub(r'\[button\s+([^\]\s]*)\s*\](.*?)\[/button\]', r'\2: \1\n', text, flags=re.S)
    text = re.sub(r'is:</p>\s*\[code\]', 'is: ', text)
    text = re.sub(r'\[/?(code|box|note)\]', '\n', text)
    text = re.sub(r'<br\s*/?>|</(p|tr|h\d|li|div)>', '\n', text, flags=re.I)
    lines = [' '.join(line.split()) for line in unescape(strip_tags(text)).splitlines()]
    return re.sub(r'\n{3,}', '\n\n', '\n'.join([heading, '', *lines])).strip()


def render(key, values, template=None, brand=None):
    """(subject, plain text, html)"""
    template = template or current(key)
    brand = brand or EmailBrand.load()
    look = brand.look(danger=DEFAULTS[key].tone == 'danger')
    subject = _fill(template.subject, values, as_html=False)
    heading = _fill(template.heading, values, as_html=False)
    body = _fill(template.body, values, as_html=True)
    text = _plain(body, heading)
    if re.search(r'<html\b', body, re.I):
        return subject, text, _expand(body, look)
    footer = escape(brand.footer).replace('\n', '<br>')
    if brand.footer:
        text += f'\n\n-- \n{brand.footer}'
    html = LAYOUT
    for name, value in {**look, 'subject': escape(subject), 'heading': escape(heading),
                        'tagline': escape(brand.tagline), 'footer': footer,
                        'brand': escape(brand.name), 'body': _expand(body, look)}.items():
        html = html.replace(f'%%{name}%%', value)
    return subject, text, html


def send(key, recipients, values, expires=None, direct=False):
    """
    `direct`: not queued, for the SOS, which tells the user whether it really went
    out. Returns False when an admin switched this email off.
    """
    template = current(key)
    if not template.enabled and DEFAULTS[key].can_disable:
        return False
    subject, text, html = render(key, values, template)
    if direct:
        return send_now(subject, text, recipients, html) > 0
    deliver(subject, text, recipients, expires=expires, html=html)
    return True


# Tables and inline styles, because email programs ignore most of modern CSS.
LAYOUT = """<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light"><title>%%subject%%</title></head>
<body style="margin:0;padding:0;background:%%page%%">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="%%page%%">
<tr><td align="center" style="padding:28px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background:#ffffff;border-radius:24px;overflow:hidden;font-family:'Plus Jakarta Sans','Segoe UI',Roboto,Helvetica,Arial,sans-serif;color:#10231c">
<tr><td bgcolor="%%header%%" style="background:%%header%%;background-image:%%gradient%%;padding:24px 28px 30px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr>
<td width="86"><img src="cid:logo" width="60" height="30" alt="" style="display:block;background:#ffffff;border-radius:12px;padding:7px 6px"></td>
<td style="font-size:17px;font-weight:800;color:%%on_header%%">%%brand%%<br><span style="font-size:12px;font-weight:500;color:%%on_header_soft%%">%%tagline%%</span></td>
</tr></table>
<h1 style="margin:26px 0 0;font-size:27px;line-height:34px;font-weight:800;color:%%on_header%%">%%heading%%</h1>
</td></tr>
<tr><td height="5" bgcolor="%%accent%%" style="font-size:0;line-height:5px">&nbsp;</td></tr>
<tr><td style="padding:20px 28px 26px;font-size:16px;line-height:25px">%%body%%</td></tr>
<tr><td bgcolor="%%tint%%" style="padding:18px 28px;font-size:12px;line-height:19px;color:#5f6b66;text-align:center">%%footer%%</td></tr>
</table></td></tr></table></body></html>"""
