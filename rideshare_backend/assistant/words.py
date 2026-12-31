"""
The same idea in English, Roman Urdu and Urdu. The model gets the idea as an extra clue
next to the words, so what it learns in one language helps in the other two.
Each line: idea = word word word (`*` = any ending).
"""
import re

from .spelling import sound

IDEAS = """
route = route routes way path road rout raste rasta raasta raaste rastay رستے رستہ راستے راستہ راستوں روٹ سڑک
people = people persons person travellers travelers crowd* busy rush log logon logo musafir لوگ لوگوں رش
passenger = passenger passengers rider riders sawari* sawariyan مسافر مسافروں سواری سواریاں سواریوں
driver = driver drivers captain ڈرائیور ڈرائیوروں
howmany = many number count kitne kitni kitnay کتنے کتنی
howmuch = much kitna کتنا
how = how kaise kaisay kese tareeqa tariqa explain steps samjhao کیسے طریقہ
why = why kyun kyu kiyun کیوں
who = who whom kaun kon kis kisne kisi کون کس کسی
where = where kahan kidhar کہاں
when = when kab کب
now = now currently moment abhi ابھی waqt وقت
today = today tonight aaj آج
tomorrow = tomorrow kal کل
morning = morning subah صبح
evening = evening shaam sham شام
ride = ride rides trip trips journey safar raid رائڈ رائڈز رائیڈ رائیڈز سفر
car = car cars vehicle vehicles bike van gaari gaariyan gaadi gari گاڑی گاڑیاں گاڑیوں کار موٹر
seat = seat seats seatain سیٹ سیٹیں
money = money paisa paise paisay amount cash پیسے پیسہ رقم نقد
fare = fare price cost kiraya kiraye rate کرایہ کرائے کرایے قیمت
pay = pay paid payment payments adaigi ادا ادائیگی پیمنٹ
spend = spend spent spending expenses kharch kharcha kharche خرچ خرچہ
earn = earn earned earnings income kamaya kamai kamana kamaye کمایا کمائی کمائے آمدنی
cancel = cancel cancelled cancelling mansookh کینسل منسوخ
accept = accept accepted approve approved manzoor qabool منظور قبول منظوری
reject = reject rejected decline mana inkar رد مسترد
request = request requests booking bookings darkhwast درخواست بکنگ
book = book booked reserve بک
create = create make post add publish bana banao banani laga lagao daal بنا بناؤ لگا لگاؤ پوسٹ
find = find search look dhoondo dhoond dhundo ڈھونڈو ڈھونڈ
show = show list see dikhao dikha batao دکھاؤ دکھائیں بتاؤ بتائیں
cheap = cheap cheaper cheapest sasta sasti saste سستا سستی سستے
less = lower less kam کم discount
offer = offer offers counter peshkash پیشکش
message = message msg paigham پیغام پیغامات
tell = tell inform notify bata batao btao bolo kaho keh کہو کہہ بتا بولو
send = send bhejo bhej bhejna بھیجو بھیج
late = late der لیٹ دیر
start = start begin shuru شروع
finish = finish end complete completed over khatam mukammal ختم مکمل
arrive = arrive arrived reached reach pohanch pohanchne pohancha پہنچ پہنچا پہنچنے
off = utar utra اتر
family = family mother father parents brother sister wife ammi abbu ghar walon walay bhai امی ابو والوں فیملی بھائی
home = home ghar گھر
share = share شیئر
link = link لنک
rating = rating ratings rate ریٹنگ ریٹ
star = star stars sitare ستارے ستاروں
review = review reviews ریویو ریویوز
new = new naya nayi naye نیا نئی نئے
news = news updates update notification notifications khabar ittila اطلاع اطلاعات نوٹیفکیشن
code = code otp کوڈ
map = map location live track نقشہ نقشے لوکیشن
danger = danger scared afraid police ambulance accident emergency khatra khatre dar خطرہ خطرے ایمرجنسی
complain = complain complaint complaints report reported shikayat rude badtameezi شکایت بدتمیزی رپورٹ
lost = lost left forgot forgotten bhool reh gum بھول رہ گم
password = password login پاس ورڈ لاگ
profile = profile account پروفائل اکاؤنٹ
number = phone mobile email naam name photo picture tasveer نمبر فون نام تصویر
cnic = cnic license licence documents document verified verify verification شناختی لائسنس تصدیق
language = language urdu english angrezi zaban اردو انگریزی انگلش زبان
save = save saved mehfooz محفوظ
daily = daily usual everyday roz rozana روزانہ روز
alert = alert alerts الرٹ
help = help madad مدد
can = can sakte sakta sakti سکتے سکتا سکتی
you = you your aap tum آپ تم
my = my mine mera mere meri میرا میرے میری
want = want need chahiye چاہیے
human = human person agent support helpline insan bande team admin انسان ٹیم نمائندے ہیلپ ایڈمن
history = history total old past purani ab tak پرانی اعداد
far = far kilometer kilometers km door کلومیٹر دور
place = place places jagah جگہ
card = card jazzcash easypaisa bank کارڈ بینک کیش ایزی جاز
thanks = thanks thank shukria shukriya meherbani شکریہ مہربانی
women = women woman ladies lady girl girls female khawateen aurat* larki* خواتین خاتون لڑکی لڑکیاں لڑکیوں عورت عورتوں
baggage = luggage bag bags baggage suitcase saman saaman سامان بیگ
allowed = allowed allow ijazat rule rules mana اجازت
wait = wait waiting intezar intizar انتظار
change = change edit badal* tabdeel تبدیل بدل بدلنا بدلنی
broken = slow crash crashes hang bug error blank masla مسئلہ سست
see = visible privacy data information maloomat معلومات ڈیٹا
week = week weekly hafte haftay hafta ہفتے ہفتہ
repeat = repeat repeats recurring schedule baar روزمرہ
hello = hello hi hey salam assalam سلام ہیلو
"""


def _table():
    exact, starts = {}, []
    for line in IDEAS.strip().splitlines():
        idea, words = line.split(' = ')
        for word in words.split():
            if word.endswith('*'):
                starts.append((word[:-1], idea))
            else:
                exact.setdefault(word, idea)
    return exact, starts


EXACT, STARTS = _table()


def _by_sound():
    """{sound: idea}, without sounds that could be two ideas."""
    found = {}
    for word, idea in EXACT.items():
        if word.isascii() and len(word) > 3:
            found.setdefault(sound(word), set()).add(idea)
    return {code: ideas.pop() for code, ideas in found.items() if len(code) > 2 and len(ideas) == 1}


SOUNDS = _by_sound()


def idea_of(word):
    return (EXACT.get(word) or next((i for s, i in STARTS if word.startswith(s)), None)
            or (SOUNDS.get(sound(word)) if word.isascii() else None))


def ideas(text):
    """'mere raste par kitne log' -> ['my', 'route', 'howmany', 'people']"""
    words = re.findall(r'[a-z0-9]+|[\u0620-\u06d3]+', text.lower().replace("'", ''))
    return [i for i in map(idea_of, words) if i]
