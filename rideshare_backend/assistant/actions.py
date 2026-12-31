"""
Things the assistant can do for the user. It never does them itself: it returns buttons,
and a tap sends the same request as the app's own screens, with the same checks. So the
assistant can never do more than the user is allowed to do.

A button: {label, method, path, data, done, sure?, show?}
  sure: asked once more before it is sent. show: the part of the reply to display.
"""
import re

from django.db.models import Q
from django.utils import timezone

from bookings import pauses
from bookings.models import Booking, Payment
from bookings.services import (
    can_rate, chat_open, drop_warning, expire_stale_bookings, waiting_for,
)
from rides import tracking
from rides.models import Trip
from rides.services import START_WINDOW

from .live import count, day_time, rs
from .ride_request import NUMBERS

S, P, Party = Booking.Status, Booking.PaymentStatus, Booking.Party
MOST = 4  # buttons for one answer
# "How many" and "how much" ask for a number, not for the way to do something.
HOW = re.compile(r"\b(how(?! many| much| long| far)|kaise|kaisay|kese|tareeqa|tariqa|steps|what is|kya hai|kya hota|why|kyun)\b"
                 r'|کیسے|طریقہ|کیوں|کیا ہے|کیا ہوتا', re.I)


def _mine(user, *states):
    return (user.bookings.filter(status__in=states)
            .select_related('trip__driver', 'trip__route', 'trip__vehicle', 'passenger')
            .order_by('trip__departure_time'))


def _of_my_passengers(user, *states):
    return (Booking.objects.filter(trip__driver=user, status__in=states)
            .select_related('trip__driver', 'trip__route', 'passenger')
            .order_by('trip__departure_time', 'id'))


def _post(label, path, done, data=None, **more):
    return {'label': label, 'method': 'POST', 'path': path, 'data': data or {}, 'done': done,
            **more}


def _numbers(text, low, high):
    digits = text.translate(str.maketrans('۰۱۲۳۴۵۶۷۸۹', '0123456789'))
    found = [int(n) for n in re.findall(r'(?<!\d)\d{1,5}(?!\d)', digits)]
    found += [NUMBERS[w] for w in re.findall(r'\w+', text.lower()) if w in NUMBERS and w != 'do']
    return next((n for n in found if low <= n <= high), None)


def _with(text, actions, screen):
    return {'text': text, 'actions': actions[:MOST], 'screen': screen} if actions else None


# Every function returns None when there is nothing to do; then the general answer is given.
def cancel(user, text):
    if HOW.search(text) and not re.search(r'\bmy\b|\bmeri\b|میری', text, re.I):
        return None
    actions, lines = [], []
    for b in _mine(user, S.REQUESTED, S.ACCEPTED).filter(trip__status='SCHEDULED')[:MOST]:
        hours = pauses.passenger_hours(b)
        lines.append(f'Your seat: {b.trip.route.name}, {day_time(b.trip.departure_time)}.' + (
            f' It leaves soon, so you could not book for {hours} hours after cancelling.'
            if hours else ' Cancelling is free now.'))
        actions.append(_post(
            f'Cancel my seat {day_time(b.trip.departure_time)}', f'/bookings/{b.id}/cancel/',
            'Your seat is cancelled, and the driver knows it.', danger=True,
            sure=f'Cancel your seat {b.trip.route.name}, {day_time(b.trip.departure_time)}?'))
    for t in Trip.objects.filter(driver=user, status='SCHEDULED').select_related(
            'route').order_by('departure_time')[:MOST]:
        hours = pauses.driver_hours(t)
        lines.append(f'Your ride: {t.route.name}, {day_time(t.departure_time)}, '
                     f'{count(t.booked_seats, "seat")} taken.' + (
            f' It leaves soon, so you could not offer rides for {hours} hours after cancelling.'
            if hours else ' Cancelling is free now.'))
        actions.append(_post(
            f'Cancel my ride {day_time(t.departure_time)}', f'/rides/mine/{t.id}/cancel/',
            'Your ride is cancelled, and your passengers know it.',
            {'reason': 'The driver cannot make this journey.'}, danger=True,
            sure=f'Cancel your ride {t.route.name}, {day_time(t.departure_time)}?'))
    return _with('\n'.join(lines[:MOST]), actions, 'rides')


def passengers(user, text):
    """Who sits in my car, and who waits for my answer."""
    expire_stale_bookings()
    lines, actions = [], []
    for b in _of_my_passengers(user, S.REQUESTED).prefetch_related('offers')[:3]:
        name = b.passenger.first_name
        lines.append(f'{b.passenger.full_name} asks for {count(b.number_of_seats, "seat")} '
                     f'{day_time(b.trip.departure_time)}, for {rs(b.fare_per_seat)} a seat.')
        if waiting_for(b) == Party.DRIVER:
            url = f'/bookings/requests/{b.id}'
            actions += [
                _post(f'Accept {name}', f'{url}/accept/', f'{name} is coming with you.'),
                _post(f'Reject {name}', f'{url}/reject/', f'You rejected {name}.', danger=True,
                      sure=f'Reject {name}?')]
    trip = (Trip.objects.filter(driver=user, status__in=('SCHEDULED', 'IN_PROGRESS'))
            .select_related('route').order_by('departure_time').first())
    if trip:
        coming = list(trip.bookings.filter(status__in=(S.ACCEPTED, S.IN_PROGRESS))
                      .select_related('passenger'))
        lines.append(f'{trip.route.name}, {day_time(trip.departure_time)}: '
                     f'{trip.booked_seats} of {trip.total_seats} seats are taken.')
        lines += [f'{b.passenger.full_name}: {count(b.number_of_seats, "seat")}, pickup at '
                  f'{b.pickup_name or "the start"}.' for b in coming[:6]]
    if not lines:
        return {'text': 'You offer no ride at the moment, so you have no passengers.',
                'screen': 'offer'}
    return {'text': '\n'.join(lines), 'actions': actions[:MOST], 'screen': 'rides'}


def pickup_code(user, text):
    if HOW.search(text):
        return None
    now = timezone.now()
    booking = next((b for b in _mine(user, S.ACCEPTED) if b.trip.status == 'IN_PROGRESS' or (
        b.trip.status == 'SCHEDULED' and b.trip.departure_time - START_WINDOW <= now)), None)
    if booking is None:
        later = _mine(user, S.ACCEPTED).filter(trip__departure_time__gt=now).first()
        if later is None:
            return None
        opens = later.trip.departure_time - START_WINDOW
        return {'text': f'Your pickup code opens {day_time(opens)}, 30 minutes before the ride. '
                        'Then ask me again, or open the booking.', 'screen': 'rides'}
    driver = booking.trip.driver.first_name
    return _with(f'Show the code only to {driver}, and only when you are at the car.', [
        _post('Show my pickup code', f'/bookings/{booking.id}/pickup-code/',
              'Your pickup code is {0}', show='code')], 'rides')


def negotiate(user, text):
    if HOW.search(text):
        return None
    fare, actions, lines = _numbers(text, 10, 50000), [], []
    for b in _mine(user, S.REQUESTED).prefetch_related('offers')[:3]:
        if b.offer_by != Party.DRIVER:
            continue
        name = b.trip.driver.first_name
        lines.append(f'{name} asks {rs(b.fare_per_seat)} a seat for {b.trip.route.name}.')
        actions.append(_post(f'Accept {rs(b.fare_per_seat)}', f'/bookings/{b.id}/accept-offer/',
                             'Agreed. Your seat is confirmed.'))
        if fare:
            actions.append(_post(f'Offer {rs(fare)}', f'/bookings/{b.id}/counter/',
                                 f'Your offer is sent to {name}.', {'fare_per_seat': fare}))
    for b in _of_my_passengers(user, S.REQUESTED).exclude(offer_by=Party.DRIVER)[:3]:
        if not b.trip.is_negotiable:
            continue
        name = b.passenger.first_name
        lines.append(f'{name} offers {rs(b.fare_per_seat)} a seat for {b.trip.route.name}.')
        url = f'/bookings/requests/{b.id}'
        actions.append(_post(f'Accept {rs(b.fare_per_seat)}', f'{url}/accept/',
                             f'{name} is coming with you.'))
        if fare:
            actions.append(_post(f'Offer {rs(fare)}', f'{url}/counter/',
                                 f'Your offer is sent to {name}.', {'fare_per_seat': fare}))
    return _with('\n'.join(lines), actions, 'rides')


def money(user, text):
    """Buttons for payments that wait for this user, on both sides."""
    actions = []
    for b in Booking.objects.filter(
            passenger=user, status=S.COMPLETED, payment__isnull=False,
            payment_status__in=(P.PENDING, P.NOT_RECEIVED)).select_related(
                'trip__driver', 'payment')[:2]:
        name, amount = b.trip.driver.first_name, rs(b.payment.amount)
        ways = [(Payment.Method.CASH, 'in cash')]
        if b.trip.driver.has_bank_details:
            ways.append((Payment.Method.BANK, 'by bank'))
        actions += [_post(f'I paid {name} {amount} {how}', f'/bookings/{b.id}/pay/',
                          f'Thank you. We asked {name} to confirm it.', {'method': method},
                          sure=f'Did you give {name} {amount}?') for method, how in ways]
    lines = []
    for b in _of_my_passengers(user, S.COMPLETED).filter(
            payment__isnull=False, payment_status=P.PASSENGER_CONFIRMED).select_related(
                'payment')[:2]:
        name, amount = b.passenger.first_name, rs(b.payment.amount)
        lines.append(f'{name} says you got {amount}.')
        actions.append(_post(f'Yes, I got {amount} from {name}',
                             f'/bookings/requests/{b.id}/confirm-payment/',
                             'Done. The payment is complete.', {'received': True},
                             sure=f'Do you have {amount} from {name}?'))
    return lines, actions[:MOST]


def rate(user, text):
    if HOW.search(text):
        return None
    both = Q(passenger=user) | Q(trip__driver=user)
    for b in (Booking.objects.filter(both, status=S.COMPLETED).select_related(
            'trip__driver', 'passenger', 'payment').prefetch_related('reviews')
            .order_by('-trip__departure_time')[:10]):
        driving = b.trip.driver_id == user.id
        about = Party.PASSENGER if driving else Party.DRIVER
        if any(r.reviewee_role == about for r in b.reviews.all()) or not can_rate(
                b, Party.DRIVER if driving else Party.PASSENGER):
            continue
        name = (b.passenger if driving else b.trip.driver).first_name
        said = _numbers(text, 1, 5)
        url = f'/bookings/{"requests/" if driving else ""}{b.id}/rate/'
        return _with(f'How was the ride {day_time(b.trip.departure_time)} with {name}?', [
            _post(f'{count(n, "star")} for {name}', url, 'Thank you for your rating.',
                  {'score': n}) for n in ([said] if said else (5, 4, 3, 2))], 'rides')
    return None


# ---------------------------------------------------------------------------
# "Tell my driver I am 5 minutes late"
# ---------------------------------------------------------------------------
_DRIVER = r'driver|captain|ڈرائیور|ڈرائور'
_RIDERS = (r'passengers?|everyone|every one|everybody|all of them|sab|sawari\w*|musafir\w*|'
           r'مسافروں|مسافر|سواریوں|سب')
_TELLING = (
    re.compile(rf'(?:tell|message|text|inform|write to|let|ask|(?:send|write) (?:a |this )?'
               rf'(?:message )?to|broadcast to)\s+(?:my |the |all |all my |all the )*'
               rf'({_DRIVER}|{_RIDERS})(?:\s+know)?\b[\s:,]*(?:that\s+)?(.*)', re.I | re.S),
    re.compile(rf'({_DRIVER}|{_RIDERS})(?:\s+logon)?\s*(?:ko|se|کو|سے)\s+(?:ye |yeh |یہ )?'
               r'(?:bata\w*(?: do| dein| dain)?|btao|bta do|bol\w*(?: do)?|keh\w*(?: do)?|kaho|'
               r'(?:message|msg|paigham) (?:karo|kar do|bhejo|bhej do|kardo|do|send karo)|'
               r'بتا\s?دو|بتا\s?دیں|بتاؤ|بتائیں|کہہ\s?دو|کہو|کہیں|بولو|پیغام (?:بھیجو|بھیج دو|بھیجیں|دو))'
               r'[\s:,،]*(?:(?:ke|k|that|کہ)\s+)?(.*)', re.I | re.S),
)


def said_to(text):
    """(DRIVER or PASSENGER, message) or (None, '')."""
    for pattern in _TELLING:
        found = pattern.search(text)
        if found:
            who = Party.DRIVER if re.fullmatch(_DRIVER, found[1], re.I) else Party.PASSENGER
            return who, found[2].strip(' "\'“”.')
    return None, ''


def message(user, text):
    who, words = said_to(text)
    as_driver = who == Party.PASSENGER
    states = (S.ACCEPTED, S.IN_PROGRESS, S.COMPLETED)
    if who is None:  # "send a message": to whoever this user travels with
        as_driver = not _mine(user, S.ACCEPTED, S.IN_PROGRESS).exists()
    open_now = [b for b in (_of_my_passengers(user, *states) if as_driver else _mine(user, *states))
                .select_related('payment', 'trip__route', 'trip__driver', 'passenger')
                .order_by('-trip__departure_time')[:30] if chat_open(b)]
    # The soonest ride that is not over; finished ones only when nothing else is open.
    open_now.sort(key=lambda b: (b.status == S.COMPLETED, b.trip.departure_time))
    if not open_now:
        return {'text': 'You have no open chat. A chat opens when a seat is confirmed, and stays '
                        'open for 24 hours after the ride.', 'screen': 'rides'}
    first = open_now[0]
    group = [b for b in open_now if b.trip_id == first.trip_id] if as_driver else [first]
    names = ', '.join((b.passenger if as_driver else b.trip.driver).first_name for b in group)
    if not words:
        example = ('tell my passengers I leave in 10 minutes' if as_driver
                   else 'tell my driver I am 5 minutes late')
        return {'text': f'I can write to {names} for you. Write it like this: {example}.',
                'screen': 'rides'}
    if len(group) > 1:
        action = _post(f'Send to {len(group)} passengers', '/bookings/requests/broadcast/',
                       'Your message is sent.', {
                           'trip': first.trip_id, 'bookings': [b.id for b in group],
                           'text': words})
    else:
        side = 'requests/' if as_driver else ''
        action = _post(f'Send to {names}', f'/bookings/{side}{first.id}/messages/',
                       'Your message is sent.', {'text': words})
    return _with(f'Shall I send this to {names}?\nMessage: "{words}"', [action], None)


def ride_control(user, text):
    """Start, finish, "I got off"."""
    onboard = _mine(user, S.IN_PROGRESS).first()
    if onboard:
        return _with(f'You are on the way with {onboard.trip.driver.first_name}.', [
            _post('I have arrived', f'/bookings/{onboard.id}/reached/',
                  f'Good. Now please pay {rs(onboard.total_fare)}.',
                  sure=f'{drop_warning(onboard)} Did you get off the car?'.strip())], 'rides')
    trips = Trip.objects.filter(driver=user).select_related('route').order_by('departure_time')
    running = trips.filter(status='IN_PROGRESS').first()
    if running:
        early = next(filter(None, map(drop_warning, running.bookings.filter(
            status=S.IN_PROGRESS))), '')
        return _with(f'You are driving {running.route.name}.', [
            _post('Finish the ride', f'/rides/mine/{running.id}/complete/',
                  'The ride is finished. Your passengers can pay now.',
                  sure=f'{early} Is everyone at the destination?'.strip())], 'rides')
    ahead = trips.filter(status='SCHEDULED').first()
    if ahead is None:
        return {'text': 'You have no ride to start or to finish.', 'screen': 'rides'}
    if timezone.now() < ahead.departure_time - START_WINDOW:
        return {'text': 'You can start this ride '
                        f'{day_time(ahead.departure_time - START_WINDOW)}: {ahead.route.name}.', 'screen': 'rides'}
    if ahead.bookings.filter(status=S.ACCEPTED).exists():
        return {'text': 'Open the ride and type in the pickup code of your passenger. That starts '
                        'the ride.', 'screen': 'rides'}
    return _with(f'{ahead.route.name}, {day_time(ahead.departure_time)}. Nobody has booked.', [
        _post('Start the ride', f'/rides/mine/{ahead.id}/start/', 'Your ride has started.')],
        'rides')


def share_ride(user, text):
    trip = tracking.live_trips_for(user).order_by('departure_time').first()
    if trip is None:
        return {'text': 'From 30 minutes before a ride, you get a link that your family can open in '
                        'any browser. It shows the car on a map and stops working after the ride. '
                        'You find it on the live map too.', 'screen': 'rides'}
    return _with(f'With this link your family can follow {trip.route.name} on a map, until the '
                 'ride ends.', [
                     _post('Make the link', f'/rides/live/{trip.id}/family-link/',
                           'The link is copied. Paste it in WhatsApp for your family: {0}', show='url')], None)


def language(user, text):
    """The app changes its language itself; there is nothing to send."""
    choices = [('ur', 'Switch to Urdu', 'The app is in Urdu now.'),
               ('en', 'Switch to English', 'The app is in English now.')]
    english = re.search(r'english|angrezi|انگریزی|انگلش', text, re.I)
    urdu = re.search(r'urdu|اردو', text, re.I)
    if bool(english) != bool(urdu):
        choices = [choices[bool(english)]]
    return {'text': 'The whole app works in English and in Urdu. You can also change it on the '
                    'login page and in your profile.',
            'actions': [{'label': label, 'method': 'LANGUAGE', 'path': '', 'data': {'to': code},
                         'done': done} for code, label, done in choices], 'screen': None}
