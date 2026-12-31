"""
Reads "kal subah 8 baje Johar Town se Liberty, 3 seats" into the parts of a ride:
where from, where to, when, how many seats. English, Roman Urdu and Urdu.
Rules, not a model: a wrong time would be worse than asking once more.
"""
import re
from datetime import datetime, time, timedelta

from django.utils import timezone

NUMBERS = {
    'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, 'six': 6, 'seven': 7, 'eight': 8,
    'nine': 9, 'ten': 10, 'eleven': 11, 'twelve': 12,
    'ek': 1, 'do': 2, 'teen': 3, 'char': 4, 'chaar': 4, 'panch': 5, 'paanch': 5, 'chay': 6,
    'che': 6, 'saat': 7, 'sat': 7, 'aath': 8, 'ath': 8, 'nau': 9, 'das': 10, 'gyarah': 11,
    'barah': 12, 'bara': 12,
    'ایک': 1, 'دو': 2, 'تین': 3, 'چار': 4, 'پانچ': 5, 'چھ': 6, 'چھے': 6, 'سات': 7, 'آٹھ': 8,
    'نو': 9, 'دس': 10, 'گیارہ': 11, 'بارہ': 12,
}
NUMBER = r'(\d{1,2}|' + '|'.join(sorted(NUMBERS, key=len, reverse=True)) + ')'
DAYS = [r'monday|peer|somwar|پیر', r'tuesday|mangal|منگل', r'wednesday|budh|بدھ',
        r'thursday|jumerat|جمعرات', r'friday|juma|جمعہ', r'saturday|hafta|ہفتہ',
        r'sunday|itwar|اتوار']
MORNING = r'in the morning|morning|subah|savere|صبح|سویرے'
NOON = r'at noon|noon|dopahar|dopehar|دوپہر'
EVENING = r'in the afternoon|in the evening|afternoon|evening|shaam|sham|شام'
NIGHT = r'at night|night|raat|رات'
SEATS = r'seats?|seaton|seatain|passengers?|log|سیٹوں|سیٹیں|سیٹ|لوگ'
OCLOCK = r"o'?clock|bajay|baje|bje|بجے"
# Words around the places that are not part of them.
FILLER = (r'\b(please|plz|can you|could you|i want to|i want|i am|im|create|make|post|add|schedule|'
          r'set up|publish|generate|put|new|a|an|my|me|for me|for|ride|rides|trip|with|and|on|at|by|'
          r'driving|going|leaving|go|drive|offer|have|the|mere|liye|meri|mera|mujhe|main|ek|aik|'
          r'bana|banao|bna|banani|do|dain|den|dein|karo|kar|karni|kardo|laga|lagao|daal|daalo|ki|ka|'
          r'ke|hai|hain|hoon|hun|ho|ja|jana|jani|jaana|jaani|raha|rahi|sath|saath|aur|wali|wala|'
          r'app|now|abhi|tak|ko|chahiye|tomorrow|today|kal|aaj)\b'
          r'|(?<!\S)(براہ|مہربانی|میرے|لیے|میری|میرا|مجھے|میں|ایک|رائڈ|سفر|بنا|بناؤ|بنانی|دو|دیں|دے|'
          r'کر|کرو|کریں|پوسٹ|لگا|لگاؤ|کی|کا|کے|ہے|ہوں|جا|جانا|جانی|رہا|رہی|ساتھ|اور|والی|والا|تک|کو|'
          r'نئی|چاہیے)(?!\S)')


def _number(word):
    return int(word) if word.isdigit() else NUMBERS[word]


def _bounded(pattern):
    return rf'(?<!\w)(?:{pattern})(?!\w)'


class _Text:
    """The sentence; everything understood is cut out, so places are what is left."""

    def __init__(self, text):
        digits = str.maketrans('۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩', '01234567890123456789')
        self.left = ' ' + re.sub(r'[\s,،۔!?؟]+', ' ', text.translate(digits)) + ' '

    def take(self, pattern):
        found = re.search(_bounded(pattern), self.left, re.I)
        if found:
            self.left = f'{self.left[:found.start()]} | {self.left[found.end():]}'
        return found


def _seats(text):
    found = text.take(rf'{NUMBER}\s+(?:free |empty |khali )?(?:{SEATS})')
    return _number(found[1].lower()) if found else None


def _day(text, today):
    if text.take(r'day after tomorrow|parson|parso|پرسوں'):
        return today + timedelta(days=2)
    if text.take(r'tomorrow|tomorow|tmrw|kal|کل'):
        return today + timedelta(days=1)
    if text.take(r'today|tonight|aaj|آج'):
        return today
    for number, names in enumerate(DAYS):
        if text.take(rf'(?:on |next |this )?(?:{names})'):
            return today + timedelta(days=(number - today.weekday()) % 7 or 7)
    return None


def _clock(text):
    """(hour, minute, sure about am/pm) or None."""
    part = next((name for name, words in (
        ('am', MORNING), ('noon', NOON), ('pm', EVENING), ('night', NIGHT)) if text.take(words)),
        None)
    half = r'(?:sarhe|sadhe|saarhe|ساڑھے)'
    found = (text.take(rf'(?:at )?(\d{{1,2}})[:.](\d{{2}})\s*(a\.?m\.?|p\.?m\.?)?(?:\s*(?:{OCLOCK}))?')
             or text.take(r'(?:at )?(\d{1,2})()\s*(a\.?m\.?|p\.?m\.?)'))
    if found:
        hour, minute, mark = int(found[1]), int(found[2] or 0), (found[3] or '').lower()[:1]
    else:
        found = (text.take(rf'({half}\s+)?{NUMBER}\s*(?:{OCLOCK})')
                 or (part or None) and text.take(rf'({half}\s+)?{NUMBER}')
                 or text.take(r'at ()(\d{1,2})'))
        if not found:
            return (12, 0, True) if part == 'noon' else None
        hour, minute, mark = _number(found[2].lower()), 30 if found[1] else 0, ''
    if hour > 23 or minute > 59:
        return None
    if hour > 12 or hour == 0:
        return hour, minute, True
    if mark or part:
        late = mark == 'p' or not mark and (
            part == 'pm' or part == 'noon' and hour < 11 or part == 'night' and 6 <= hour < 12)
        midnight = hour == 12 and (mark == 'a' or not mark and part == 'night')
        return (0 if midnight else hour % 12 + 12 if late or hour == 12 else hour), minute, True
    return hour, minute, False


def _when(text, now):
    day, clock = _day(text, now.date()), _clock(text)
    if clock is None:
        return None, day
    hour, minute, sure = clock
    base = day or now.date()
    choices = [hour % 24] if sure else [hour % 12, hour % 12 + 12]
    # Without am/pm, people mean the time they are awake.
    if not sure:
        choices.sort(key=lambda h: not 6 <= h < 22)
    options = [timezone.make_aware(datetime.combine(base, time(h, minute))) for h in choices]
    later = [o for o in options if o > now]
    if later:
        return later[0], day
    if day is None:
        return options[0] + timedelta(days=1), day
    return None, day


def _clean(place):
    place = place.split('|')
    parts = [re.sub(r'\s+', ' ', re.sub(FILLER, ' ', p, flags=re.I)).strip(' .-') for p in place]
    parts = [p for p in parts if len(p) > 1]
    return parts


def _places(text):
    left = text.left
    found = re.search(r'\bfrom\s+(.+?)\s+(?:to|se)\s+(.+)', left, re.I)
    if found:
        start, end = _clean(found[1]), _clean(found[2])
        return start[0] if start else None, end[0] if end else None
    found = re.search(r'\bto\s+(.+?)\s+from\s+(.+)', left, re.I)
    if found:
        start, end = _clean(found[2]), _clean(found[1])
        return start[0] if start else None, end[0] if end else None
    found = re.search(r'(.+?)\s(?:se|سے|to)\s(.+)', left, re.I)
    if found:
        start, end = _clean(found[1]), _clean(found[2])
        return start[-1] if start else None, end[0] if end else None
    found = re.search(r'\bfrom\s+(.+)', left, re.I)
    if found:
        start = _clean(found[1])
        return start[0] if start else None, None
    return None, None


def read(text, now=None):
    now = now or timezone.localtime()
    text = _Text(text)
    seats = _seats(text)
    when, day = _when(text, now)
    start, end = _places(text)
    return {'from': start, 'to': end, 'seats': seats if seats and seats < 60 else None,
            'departure': when.isoformat() if when else None,
            'day': day.isoformat() if day else None}
