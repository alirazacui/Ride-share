"""
The details of a question: "sasti AC rides Multan se Lahore kal subah" names two places,
a time and two wishes. Rules, like ride_request: places and times have to be exact.
"""
import re
from datetime import datetime, time, timedelta

from django.utils import timezone

from . import ride_request as rr

NOW = r'right now|just now|now|currently|at the moment|abhi|is waqt|ابھی|اس وقت'
WEEK = r'this week|next 7 days|coming days|is hafte|is haftay|اس ہفتے'
PARTS = ((rr.MORNING, 4, 12, 'in the morning'), (rr.NOON, 11, 16, 'around noon'),
         (rr.EVENING, 15, 21, 'in the evening'), (rr.NIGHT, 19, 24, 'at night'))
CHEAP = r'cheap\w*|lowest|least expensive|sast[iaey]\w*|kam kiray\w*|kam paison|سست\w+|کم کرای\w+'
AC = r'a\.?c\.?|air ?condition\w*|اے سی'
WOMEN = r'wom[ae]n(?:s| only)?|ladies|female|girls|khawateen|aurat\w*|larkiy\w+|خواتین|لڑکیوں|عورت\w*'

# People write cities in Urdu, drivers mostly in English.
CITIES = {
    'لاہور': 'Lahore', 'کراچی': 'Karachi', 'اسلام آباد': 'Islamabad', 'راولپنڈی': 'Rawalpindi',
    'پنڈی': 'Rawalpindi', 'ملتان': 'Multan', 'فیصل آباد': 'Faisalabad', 'وہاڑی': 'Vehari',
    'بہاولپور': 'Bahawalpur', 'ساہیوال': 'Sahiwal', 'سیالکوٹ': 'Sialkot', 'پشاور': 'Peshawar',
    'گوجرانوالہ': 'Gujranwala', 'گجرات': 'Gujrat', 'سرگودھا': 'Sargodha', 'کوئٹہ': 'Quetta',
    'حیدرآباد': 'Hyderabad', 'حیدر آباد': 'Hyderabad', 'سکھر': 'Sukkur', 'مری': 'Murree',
    'خانیوال': 'Khanewal', 'اوکاڑہ': 'Okara', 'جوہر ٹاؤن': 'Johar Town', 'لبرٹی': 'Liberty',
    'ماڈل ٹاؤن': 'Model Town', 'گلبرگ': 'Gulberg', 'ٹھوکر': 'Thokar', 'کلمہ چوک': 'Kalma Chowk',
    'ڈی ایچ اے': 'DHA', 'ایئرپورٹ': 'Airport', 'یونیورسٹی': 'University', 'گھر': 'home',
    'دفتر': 'office', 'اسکول': 'school', 'کالج': 'college',
}
WORDS = {'ghar': 'home', 'daftar': 'office', 'pindi': 'Rawalpindi', 'uni': 'University',
         'isb': 'Islamabad', 'lhr': 'Lahore', 'khi': 'Karachi', 'fsd': 'Faisalabad'}

# Places everyone has their own of.
HERE = ('home', 'office', 'school', 'college', 'university')

# Words of the question itself, never part of a place.
ASKING = (r'(?<!\w)(?:hey|hi|hello|buddy|bhai|yaar|yar|dear|sir|look|listen|suno|dekho|dekhen|dekhein|'
          r'check|see|tell|show|find|search|dhoondo|dhoond|dhundo|batao|bata|bataen|btao|dikhao|'
          r'dikha|how many|how much|kitn[iea]|kitnay|what|which|kaun ?s[iae]|koi|any|some|is there|'
          r'are there|there|is|are|people|passengers?|available|mil|milegi|sakti|sakta|sakte|free|'
          r'empty|khali|seats?|rides?|raid|cars?|gaar[iy]\w*|trips?|get|book|need|cost|price|fare|'
          r'kiraya|kiraye|route|travel|travelling|trav[ae]ling|jane|jaane|jati|jaati|jaa|rahe|'
          r'about|or|only|sirf|ones?|please|today|in|of|do i|does|will|leaving|leave|all|also|'
          r'same|then|phir|bhi|next|coming|who|log|logon|us|it|this|that|these|to go|to travel)'
          r'(?!\w)'
          r'|(?<!\w)(?:بھائی|یار|دیکھو|بتاؤ|بتائیں|دکھاؤ|دکھائیں|ڈھونڈو|ڈھونڈ|کتنی|کتنے|کتنا|کون|سی|سے ?سستی|'
          r'کوئی|کیا|ہیں|رائڈ|رائڈز|رائیڈ|رائیڈز|سفر|سیٹ|سیٹیں|خالی|کرایہ|گاڑی|گاڑیاں|لوگ|جانے|رہے|'
          r'رہی|مل|سکتی|گی|والے|صرف|اور|بھی|پھر|آج)(?!\w)')
# "How do I send a request to the driver" is not a journey.
NOT_PLACES = re.compile(
    r'^(?:the )?(?:make|create|post|offer|book|cancel|change|share|use|pay|find|drivers?|passengers?|someone|anyone|him|her|them|you|me|friend|app|ride|route|'
    r'raste|raasta|rasta|راستے|راستہ|ڈرائیور|مسافر|زیادہ|کم|سب)\b', re.I)


def _has(pattern, text):
    return re.search(rf'(?<!\w)(?:{pattern})(?!\w)', text, re.I) is not None


def _drop(pattern, text):
    return re.sub(rf'(?<!\w)(?:{pattern})(?!\w)', ' ', text, flags=re.I)


def _window(text, wish, now):
    """(start, end, how to say it), or None when no time is named."""
    today = now.date()
    day = datetime.fromisoformat(wish['day']).date() if wish['day'] else None

    def at(date, hour):
        return timezone.make_aware(datetime.combine(date, time())) + timedelta(hours=hour)

    def name(date):
        days = (date - today).days
        return {0: 'today', 1: 'tomorrow'}.get(days, f'on {date:%A, %d %B}'.replace(' 0', ' '))

    if wish['departure']:
        moment = datetime.fromisoformat(wish['departure'])
        clock = f'{moment:%I:%M %p}'.lstrip('0')
        return (moment - timedelta(hours=1), moment + timedelta(hours=1),
                f'{name(moment.date())} around {clock}')
    for words, start, end, part in PARTS:
        if _has(words, text):
            date = day or (today if now.hour < end - 1 else today + timedelta(days=1))
            return at(date, start), at(date, end), f'{name(date)} {part}'
    if day:
        return at(day, 0), at(day, 24), name(day)
    if _has(NOW, text):
        return now, now + timedelta(hours=1), 'in the next hour'
    if _has(WEEK, text):
        return now, now + timedelta(days=7), 'in the next 7 days'
    return None


def _place(text):
    if not text or NOT_PLACES.match(text) or not re.search(r'[^\W\d_]{2}', text):
        return None
    text = CITIES.get(text, WORDS.get(text.lower(), text))
    text = re.sub(r'\s+(?:city|shehar|شہر)$', '', text, flags=re.I)[:60]
    return text.title() if text.islower() and text not in HERE else text


def read(text, now=None):
    """{'from', 'to', 'window', 'cheap', 'ac', 'women', 'seats'}; missing ones are None."""
    now = now or timezone.localtime()
    wish = rr.read(text, now)
    rest = text
    for pattern in (CHEAP, AC, WOMEN, WEEK, NOW, r'most|sab se|سب سے'):
        rest = _drop(pattern, rest)
    # Asking words go first, so "to Lahore how many rides" leaves only "to Lahore".
    rest = re.sub(ASKING, ' | ', rest, flags=re.I)
    places = rr.read(rest, now)
    start, end = _place(places['from']), _place(places['to'])
    if not start and not end:
        # "Lahore ki rides", "لاہور کی رائیڈز": a city alone is where they go.
        names = {**CITIES, **{c.lower(): c for c in CITIES.values()}}
        end = next((names[n] for n in sorted(names, key=len, reverse=True)
                    if names[n].lower() not in HERE
                    and _has(re.escape(n), rest.lower())), None)
    return {'from': start, 'to': end, 'window': _window(text, wish, now),
            'cheap': _has(CHEAP, text) or None, 'ac': _has(AC, text) or None,
            'women': _has(WOMEN, text) or None, 'seats': wish['seats']}


# A sentence with one of these and a place is a whole question, not the rest of the last one.
RIDE = re.compile(r'\b(?:rides?|seats?|cars?|gaa?r[iy]|gaa?riy?an|lifts?)\b|رائیڈ|سیٹ|گاڑی|لفٹ', re.I)


def is_only_details(text, now=None):
    """"And tomorrow?", "with AC", "from Multan to Lahore": continues the last question."""
    found = read(text, now)
    if not any(found.values()):
        return False
    rest = rr._Text(text)
    rr._seats(rest)
    rr._when(rest, now or timezone.localtime())
    left = rest.left
    for pattern in (CHEAP, AC, WOMEN, WEEK, NOW, rr.MORNING, rr.NOON, rr.EVENING, rr.NIGHT,
                    r'and|what about|how about|only|aur|or|phir|then|from|to|se|ones?|with|wali|'
                    r'instead|please|sirf|ok|okay|سے|اور|پھر|صرف|والی'):
        left = _drop(pattern, left)
    left = re.sub(rr.FILLER, ' ', left, flags=re.I)
    for place in (found['from'], found['to']):
        if place:
            left = re.sub(re.escape(place), ' ', left, flags=re.I)
            for urdu, english in {**CITIES, **WORDS}.items():
                if english == place:
                    left = re.sub(re.escape(urdu), ' ', left, flags=re.I)
    return not re.search(r'[^\W\d_]{2}', left)
