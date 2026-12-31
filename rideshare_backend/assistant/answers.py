"""What the assistant says about each topic. Some answers look into the database."""
from django.utils import timezone

from accounts.models import User
from bookings.models import Booking, Payment
from rides.models import FareSettings, Trip

from . import actions, live, slots as details
from .live import day_time as _when, rs as _rs

# Screens the app can open under an answer.
FIND, RIDES, PROFILE, SOS, OFFER = 'find', 'rides', 'profile', 'sos', 'offer'
CREATE = 'create'  # the app asks for the rest and shows the ride before it is posted

# Buttons offered to the user, in the words of the user.
CHIPS = {
    'next_ride': 'When is my next ride?', 'my_payment': 'Do I have to pay anything?',
    'verification': 'Is my account verified?', 'book_ride': 'How do I book a ride?',
    'how_to_pay': 'How do I pay the driver?', 'fare': 'How is the fare calculated?',
    'cancel_booking': 'How do I cancel?', 'offer_ride': 'How do I offer a ride?',
    'earnings': 'How much did I earn?', 'negotiate': 'Can I offer a lower price?',
    'pickup_code': 'What is the pickup code?', 'track': 'Where is my driver?',
    'sos': 'What does SOS do?', 'report': 'How do I report a problem?',
    'lost_item': 'I left something in the car', 'password': 'How do I change my password?',
    'profile': 'How do I edit my profile?', 'rating': 'How do ratings work?',
    'human': 'I want to talk to a person', 'create_ride': 'Create a ride for me',
    'saved_route': 'Tell me about rides on my route',
    'safe_place': 'Tell my family when I arrive',
    'find_rides': 'Which rides are there tomorrow?',
    'route_rides': 'How many rides are on my route?',
    'route_people': 'How many people are travelling now?',
    'my_passengers': 'Who are my passengers?', 'spending': 'How much did I spend?',
    'my_rating': 'What is my rating?', 'my_stats': 'How many rides did I finish?',
    'my_vehicles': 'Is my car approved?', 'news': 'What is new?',
    'ride_control': 'Finish my ride', 'send_message': 'Send a message to my driver',
    'share_ride': 'Share my ride with my family', 'language': 'Change the app to Urdu',
    'help': 'What can you do?', 'app_problem': 'The app is not working well',
    'women': 'Is it safe for women?', 'travel_rules': 'Can I bring luggage?',
    'late': 'The driver is late, what now?', 'change_booking': 'Can I change my booking?',
    'privacy': 'Who can see my phone number?', 'repeat_ride': 'Post the same ride every day',
    'about': 'What is RideShare?',
}
START = ('route_rides', 'find_rides', 'create_ride', 'next_ride', 'route_people', 'help')
# What people often ask after an answer.
NEXT = {
    'route_rides': ('route_people', 'create_ride'), 'route_people': ('route_rides',),
    'find_rides': ('route_rides', 'fare'), 'next_ride': ('send_message', 'share_ride'),
    'earnings': ('my_stats', 'my_passengers'), 'spending': ('my_payment',),
    'my_rating': ('rating',), 'my_stats': ('earnings', 'my_rating'),
    'help': ('route_rides', 'find_rides', 'create_ride', 'my_passengers', 'send_message'),
}


def next_ride(user):
    now = timezone.now()
    booking = (user.bookings.filter(status__in=('REQUESTED', 'ACCEPTED', 'IN_PROGRESS'))
               .filter(trip__status__in=('SCHEDULED', 'IN_PROGRESS'))
               .select_related('trip__driver', 'trip__route').order_by('trip__departure_time')
               .first())
    trip = (Trip.objects.filter(driver=user, status__in=('SCHEDULED', 'IN_PROGRESS'))
            .select_related('route').order_by('departure_time').first())
    lines = []
    if booking:
        state = {'REQUESTED': 'You asked for a seat and wait for the answer',
                 'ACCEPTED': 'Your seat is confirmed',
                 'IN_PROGRESS': 'You are on the way'}[booking.status]
        lines.append(f'{state}: {booking.trip.route.name}, {_when(booking.trip.departure_time)}, '
                     f'with {booking.trip.driver.full_name}. '
                     f'Your pickup is {booking.pickup_name or "on the route"}.')
    if trip:
        late = trip.status == 'SCHEDULED' and trip.departure_time < now
        lines.append(f'You drive {trip.route.name}, {_when(trip.departure_time)}, with '
                     f'{trip.total_seats - trip.available_seats} of {trip.total_seats} seats '
                     'taken.' + (' It is time to start the ride.' if late else ''))
    if not lines:
        return 'You have no upcoming ride. Shall we find one?', FIND
    return '\n\n'.join(lines), RIDES


def my_payment(user):
    waiting = list(Booking.objects.filter(passenger=user, payment__isnull=False).exclude(
        payment_status__in=('COMPLETED', 'UNPAID')).select_related(
            'trip__driver', 'payment').order_by('id'))
    if not waiting:
        return 'You have nothing to pay. All your rides are settled.', RIDES
    lines = []
    for b in waiting[:5]:
        state = {'PENDING': 'please pay and tap "I have paid"',
                 'PASSENGER_CONFIRMED': 'you paid, and the driver still has to confirm it',
                 'NOT_RECEIVED': 'the driver says the money did not arrive, so please check it',
                 'IN_REVIEW': 'our team is looking at it'}.get(b.payment_status, 'open')
        lines.append(f'{_rs(b.payment.amount)} to {b.trip.driver.full_name}: {state}.')
    return '\n'.join(lines), RIDES


def earnings(user):
    done = Payment.objects.filter(booking__trip__driver=user, booking__payment_status='COMPLETED')
    if not done.exists():
        return ('You have no earnings yet. They appear after a passenger pays and you confirm '
                'it.'), PROFILE
    month = timezone.localdate().replace(day=1)
    total = sum(done.values_list('amount', flat=True))
    this = sum(done.filter(created_at__date__gte=month).values_list('amount', flat=True))
    return (f'You earned {_rs(total)} in total, {_rs(this)} of it for rides this month. '
            'Your profile shows the details under "My earnings".'), PROFILE


def verification(user):
    text = {
        'VERIFIED': 'Your profile is verified, so you can book rides.',
        'PENDING': 'Our team is checking your CNIC. You can look at rides, and book as soon as '
                   'it is approved.',
        'REJECTED': f'Your profile was not accepted: {user.rejection_reason or "see your profile"}. '
                    'Please correct it and send it again.',
    }.get(user.status, 'Your profile is not complete yet. Add your phone number and pictures of '
                       'your CNIC, and our team will check it.')
    license_text = {
        'VERIFIED': 'Your driving license is verified too.',
        'PENDING': 'Your driving license is being checked.',
        'REJECTED': 'Your driving license was not accepted: '
                    f'{user.driver_rejection_reason or "see your profile"}.',
    }.get(user.driver_status, '')
    return f'{text} {license_text}'.strip(), PROFILE


def fare(user):
    s = FareSettings.load()
    return (f'Each seat starts at {_rs(s.base_fare)}. Then we add the fuel for the distance, at '
            f'{_rs(s.fuel_price_per_litre)} a litre plus {s.wear_and_tear_percent}% for wear, '
            'shared by all seats of the vehicle. You pay only for your part of the route. The '
            'driver can change the suggested price a little.'), None


def create_ride(user):
    if user.status != User.Status.VERIFIED or user.driver_status != User.DriverStatus.VERIFIED:
        return ('I can do that as soon as our team has checked your CNIC and your driving license. '
                'Shall we add what is missing?'), OFFER
    return ('I will help you with that. I ask for what is missing, and you check everything before '
            'the ride is posted.'), CREATE


def report(user):
    text = ('Open the booking in My Rides, tap the menu in the top corner and choose "Report a '
            'problem". You can add a picture. Our team checks the chat, the payment and the ride. '
            'In the same menu you can block the person.')
    last = user.disputes_made.first()
    if last is None:
        return text, RIDES
    state = {'OPEN': 'it is with our team', 'WAITING': 'we wait for an answer'}.get(
        last.status, 'it was accepted' if last.decision == 'UPHELD' else 'it was not accepted')
    return f'Your last report, "{last.get_category_display()}": {state}.\n{text}', 'reports'


def _say(text, screen=None):
    return lambda user: (text, screen)


ANSWERS = {
    'greeting': lambda user: (f'Salam {user.first_name}! Ask me about your rides, payments or '
                              'your account. English, Urdu or Roman Urdu, all are fine.', None),
    'thanks': _say('You are welcome. Have a safe trip!'),
    'next_ride': next_ride, 'my_payment': my_payment, 'earnings': earnings,
    'verification': verification, 'fare': fare,
    'how_to_pay': _say(
        'You pay the driver directly, after the ride. Choose Cash or Bank/Wallet, then tap "I have '
        'paid". If the driver added a bank, JazzCash or Easypaisa account, you see the number and '
        'the QR code there. Cards are not possible.', RIDES),
    'book_ride': _say(
        'On Explore, enter where you start and where you go. Open a ride, choose your points on '
        'its route and your seats, and send the request. The driver has 30 minutes to answer.',
        FIND),
    'cancel_booking': _say(
        'Open the booking in My Rides and tap "Cancel booking". If you offered the ride, open it '
        'and choose "Cancel ride". It costs nothing, but please do it early: a cancellation '
        'at the last minute pauses your account for some time.', RIDES),
    'offer_ride': _say(
        'You need a checked driving license and a checked vehicle. Then tap Offer, mark 2 or more '
        'points on the map, and choose the time, the seats and the price. Vehicles are in your '
        'profile under "My vehicles".', OFFER),
    'create_ride': create_ride,
    'saved_route': _say(
        'Save the way you go often, like home to university. When a driver posts a ride along it at '
        'your time, you get a notification at once. "Rides for you" learns from it too.',
        'saved_routes'),
    'safe_place': _say(
        'Save places like your home. When a ride brings you there, your emergency contact gets an '
        'email that you arrived. This works while you share your location on the live map.',
        'safe_places'),
    'negotiate': _say(
        'Yes, if the ride says "Negotiable". Send your price with the request. The driver can '
        'accept it or make a counter-offer, and you can answer again. There are 6 offers in '
        'total.', FIND),
    'pickup_code': _say(
        'The code shows that the right people met. The passenger opens the booking and taps "Get '
        'pickup code", from 30 minutes before the ride. The driver types it in, and the ride '
        'starts. A code works for a few minutes; if it stops working, get a new one.', RIDES),
    'track': _say(
        'Open your booking and tap the live map. It opens 30 minutes before the ride and shows '
        'the car, the distance and the minutes left. If the car does not move, the driver may '
        'have no internet; call or message them. You can switch your own sharing off there.',
        RIDES),
    'sos': _say(
        'If you are in danger, press SOS now, or call the police on 15 or Rescue on 1122.\n\nSOS '
        'sends your location to your emergency contact and to our team, who will call you. Add '
        'the contact in your profile under "Emergency contact".', SOS),
    'report': report,
    'lost_item': _say(
        'Message or call the other person first: the chat stays open for 24 hours after the ride. '
        'If that does not help, open the booking and choose "Report a problem", then "Something '
        'left behind".', RIDES),
    'password': _say(
        'Forgot it? Tap "Forgot password?" on the login page and we email you a code. Look in the '
        'spam folder too. To change it, open "Change password" in your profile; this also signs '
        'out your other phones.', PROFILE),
    'profile': _say(
        'Tap the pencil in your profile to change your phone number or address. Your bank account '
        'is under "Payment details". Name, CNIC and email are checked by our team, so ask us to '
        'change them or to delete your account.', PROFILE),
    'rating': _say(
        'After the ride and the payment, both of you can give 1 to 5 stars and a comment, once. '
        'The other person sees the stars and the comment, but not your name.', RIDES),
    'human': _say(
        'Of course. Write to our team below, and we answer you here in the app.', 'team'),
    'help': _say(
        'I can look things up: rides to any place, rides and people on your route, your next ride, '
        'payments, earnings, spending, your rating and your passengers.\n'
        'I can do things for you: create a ride, cancel, accept or reject passengers, write to '
        'your driver or passengers, show the pickup code, confirm a payment, give stars, start '
        'and finish a ride, share your ride with your family, and change the language.\n'
        'You always see it first and tap the button yourself.'),
    'app_problem': _say(
        'Please check three things on your phone: the internet is on, location (GPS) is on, and '
        'RideShare is allowed to use your location and send notifications. Then close the app and '
        'open it again. If it still does not work, write to our team and tell us what you see.',
        'team'),
    'women': _say(
        'Yes. Choose "Women Only" on Explore to see rides only for women. Only women can offer '
        'them, and no seats for men can be booked there. Every driver has a checked CNIC and '
        'license. You can also share your ride with your family, and SOS is always in the app.',
        FIND),
    'travel_rules': _say(
        'The driver decides about luggage, pets, smoking, music and stops, because it is their '
        'car. Read the note of the ride first. Write your wish when you send the request, for '
        'example "I have two bags". A child who needs a seat needs a booked seat too.', FIND),
    'late': _say(
        'Call or message the other person first: both are in the booking in My Rides. The live '
        'map shows where the car is. If the driver does not come, you can cancel after the '
        'departure time without a pause. If a ride is never started, it is closed. You '
        'can report it in the booking with "Report a problem".', RIDES),
    'change_booking': _say(
        'A booking or a posted ride cannot be edited. Cancel it and make a new one with the right '
        'place, time or seats. Do this early: cancelling a confirmed ride less than 2 hours '
        'before departure pauses your account for some time. For a small change, message the '
        'other person.', RIDES),
    'privacy': _say(
        'Your phone number is shown only to the driver or passenger of a confirmed booking. Your '
        'CNIC is seen only by our team. Your live location is seen by the people of your ride and '
        'our team, and by your family if you send them the link. Our team can read a chat when '
        'it checks a report.', PROFILE),
    'repeat_ride': _say(
        'Tap Offer and create the ride once. At the time, choose the other days on which you '
        'drive too, up to 14 more. Each day is its own ride, so you can cancel one day or all of '
        'them.', OFFER),
    'about': _say(
        'RideShare is a carpooling app for Pakistan, made as a final year project. Drivers share '
        'empty seats on a way they drive anyway, and passengers share the cost. It is not a taxi '
        'service. The app is free: the fare goes directly to the driver, and we take no '
        'commission.'),
    'off_topic': _say(
        'I only know about RideShare: rides, payments, your account and safety.'),
}
UNKNOWN = 'I am not sure I understood. Did you mean one of these? You can also write to our team.'

# Answered from the database: (user, details of the question) -> {'text', 'screen', ...}
LIVE = {
    'find_rides': live.find_rides, 'route_rides': live.route_rides,
    'route_people': live.route_people, 'spending': live.spending, 'my_rating': live.my_rating,
    'my_vehicles': live.my_vehicles, 'my_stats': live.my_stats, 'news': live.news,
}
# Buttons that do something: (user, text) -> the same, or None when there is nothing to do.
DOING = {
    'cancel_booking': actions.cancel, 'my_passengers': actions.passengers,
    'pickup_code': actions.pickup_code, 'negotiate': actions.negotiate, 'rating': actions.rate,
    'ride_control': actions.ride_control, 'send_message': actions.message,
    'share_ride': actions.share_ride, 'language': actions.language,
}
TOPICS = {*ANSWERS, *LIVE, *DOING}


def _with_payments(user, text, screen):
    lines, buttons = actions.money(user, text)
    return {'text': '\n'.join([text, *lines]), 'screen': screen, 'actions': buttons}


def answer(user, topic, text='', found=None, maybe=()):
    """{'text', 'screen', 'suggestions', 'rides', 'actions'}. `found`: slots.read(text)."""
    reply = None
    if topic in LIVE:
        reply = LIVE[topic](user, found or details.read(text))
    elif topic in DOING:
        reply = DOING[topic](user, text)
    if reply is None:
        words, screen = ANSWERS[topic](user) if topic else (UNKNOWN, 'team')
        reply = (_with_payments(user, words, screen) if topic in ('my_payment', 'earnings')
                 else {'text': words, 'screen': screen})
    more = [t for t in maybe if t in CHIPS] or NEXT.get(topic, ())
    if topic in ('greeting', 'off_topic', '') and not more:
        more = START
    return {'rides': [], 'actions': [], **reply, 'suggestions': [CHIPS[t] for t in more]}
