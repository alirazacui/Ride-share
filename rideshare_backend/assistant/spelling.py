"""
One spelling for every word, before the model reads it.

Roman Urdu has no fixed spelling: kaise, kesy, kese and kaisay are one word. We use the idea of
UrduPhone (Khan et al., "A Clustering Framework for Lexical Normalization of Roman Urdu",
arXiv 2004.00088): letters that sound alike get the same code. Our code is simpler, and keeps
more of the vowels, because our sentences are short.
"""
import re
import unicodedata
from functools import lru_cache

# How people shorten words in chats. canonical = variants
SHORT = """
hai = ha h hy hae
hain = hn hen hyn
kya = kia kiya kea
kaise = ksy kse kesy kesi kaisy kaisi kesay kesey kysy
kyun = q kyu kiu kun kiyu qu kyon
kab = kb kub
kal = kl
kahan = khan kaha kha kahaan khaan kidr
kitna = ktna kitnaa kitny
kaun = kon koun
kisi = kesi
mujhe = mjy mjhe mje muje mujy mujhy mujay mjhy
mera = mra
meri = mri
mere = mry mery mre
maine = mene meny mne mainy mene
main = mein mn
hum = hm
nahi = ni nai nhi nahin nahe nae nh
kar = kr
karo = kro
karna = krna karnaa
karni = krni krne karne karny krny
karun = kron kru krun kroon karoon karu
karein = kren krein karen krain krin
kardo = krdo kerdo krdoo
karwana = krwana krwani karwani
raha = rha rhaa
rahi = rhi
rahe = rhe rhy rahay
gaya = gya gia gea
gayi = gyi gai gae
diya = dia dya
dena = dyna daina
deni = dyni daini
jana = jna jaana janaa
jani = jni jaani
chahiye = chaiye chahye chaye chahiay chahie chaeye chahiya chaheye
paise = pese pesy paisy pesay pyse pesa
number = nmbr nmber numbr nbr
message = msg mesg mssg
please = plz pls plx
phone = fone fon foon
photo = foto pic pics
minute = mint mints mnt min
saath = sth sat
ghar = ghr gher
gaari = gari gadi gaadi garri
bana = bna
banao = bnao bnaao
banana = bnana bnani banani
banate = bnaty bnate banaty
raasta = rasta rsta
bata = bta
batao = btao btaao btado batado
dikhao = dekhao dikhaw dkhao
subah = subha sbah suba subhe
parson = prson prso parso parsoon
kiraya = kraya kiraaya karaya kiryaa krya
zyada = ziada zada ziyada zyda
abhi = abi abhe
tak = tk
liye = lye lie liay leye
sakta = skta
sakte = skte skty sakty
sakti = skti
aap = ap
aaj = aj
aaya = aya
you = u
are = r
your = ur
thanks = thnx thx tnx thanx
tomorrow = tmrw tmrow tomorow tommorow tmr
today = 2day tday
dar = dr
how to = how2 how2to
shukriya = shukria shukrya shukrea
"""

# Hindi letters: some voice keyboards write Urdu this way.
HINDI_WORDS = {
    'राइड': 'ride', 'राइड्स': 'rides', 'सीट': 'seat', 'सीटें': 'seats', 'बुक': 'book',
    'बुकिंग': 'booking', 'ड्राइवर': 'driver', 'ओटीपी': 'otp', 'कोड': 'code', 'ऐप': 'app',
    'एप': 'app', 'कैंसल': 'cancel', 'कैंसिल': 'cancel', 'लोकेशन': 'location', 'पेमेंट': 'payment',
    'प्रोफाइल': 'profile', 'पासवर्ड': 'password', 'रेटिंग': 'rating', 'मैसेज': 'message',
    'नंबर': 'number', 'अकाउंट': 'account', 'गाड़ी': 'gaari', 'गाड़ी': 'gaari', 'बजे': 'baje',
    'क्रिएट': 'create', 'मैं': 'main', 'में': 'mein', 'है': 'hai', 'हैं': 'hain',
    'लाहौर': 'lahore', 'कराची': 'karachi', 'इस्लामाबाद': 'islamabad', 'मुल्तान': 'multan',
    'रावलपिंडी': 'rawalpindi', 'पिंडी': 'pindi', 'फैसलाबाद': 'faisalabad', 'पेशावर': 'peshawar',
    'बहावलपुर': 'bahawalpur', 'सियालकोट': 'sialkot', 'गुजरांवाला': 'gujranwala',
}
HINDI_WORDS = {unicodedata.normalize('NFC', w): e for w, e in HINDI_WORDS.items()}
CONSONANTS = dict(zip(
    'कखगघङचछजझञटठडढणतथदधनपफबभमयरलवशषसह',
    ['k', 'kh', 'g', 'gh', 'n', 'ch', 'ch', 'j', 'jh', 'n', 't', 'th', 'd', 'dh', 'n', 't', 'th',
     'd', 'dh', 'n', 'p', 'f', 'b', 'bh', 'm', 'y', 'r', 'l', 'w', 'sh', 'sh', 's', 'h']))
VOWELS = dict(zip('अआइईउऊएऐओऔऋ', ['a', 'aa', 'i', 'ee', 'u', 'oo', 'e', 'ai', 'o', 'au', 'ri']))
SIGNS = dict(zip('ािीुूेैोौृॉ', ['a', 'i', 'i', 'u', 'oo', 'e', 'ai', 'o', 'au', 'ri', 'o']))
NUKTA = {'क': 'q', 'ख': 'kh', 'ग': 'gh', 'ज': 'z', 'ड': 'r', 'ढ': 'rh', 'फ': 'f'}

# The same Urdu letter, typed on an Arabic keyboard.
URDU_LETTERS = str.maketrans({'ي': 'ی', 'ى': 'ی', 'ك': 'ک', 'ه': 'ہ', 'ة': 'ہ', 'أ': 'ا', 'إ': 'ا',
                              **{chr(c): None for c in range(0x064b, 0x0653)}})

CITIES = ('lahore karachi islamabad rawalpindi multan faisalabad vehari bahawalpur sahiwal '
          'sialkot peshawar gujranwala gujrat sargodha quetta hyderabad sukkur murree khanewal '
          'okara').split()

VARIANTS = {}
for _line in SHORT.strip().splitlines():
    _word, _others = _line.split(' = ')
    for _other in _others.split():
        VARIANTS.setdefault(_other, _word)


def _hindi(word):
    word = unicodedata.normalize('NFC', word)
    if word in HINDI_WORDS:
        return HINDI_WORDS[word]
    out, letters = [], list(word)
    for i, letter in enumerate(letters):
        after = letters[i + 1] if i + 1 < len(letters) else ''
        if letter in CONSONANTS or letter in NUKTA:
            out.append(NUKTA[letter] if after == '़' and letter in NUKTA else CONSONANTS[letter])
            rest = letters[i + 1:]
            rest = rest[1:] if rest[:1] == ['़'] else rest
            # Every consonant is followed by a short "a", but not at the end of the word.
            if rest and rest[0] not in SIGNS and rest[0] != '्':
                out.append('a')
        elif letter in VOWELS or letter in SIGNS:
            out.append(VOWELS.get(letter) or SIGNS[letter])
        elif letter in 'ंँ':
            out.append('n')
        elif letter in '०१२३४५६७८९':
            out.append(str('०१२३४५६७८९'.index(letter)))
    return ''.join(out)


def distance_one(a, b):
    """One letter more, less, different, or two letters in the wrong order."""
    if abs(len(a) - len(b)) > 1 or a == b:
        return a == b
    i = 0
    while i < min(len(a), len(b)) and a[i] == b[i]:
        i += 1
    if len(a) == len(b):
        return a[i + 1:] == b[i + 1:] or (a[i:i + 2] == b[i:i + 2][::-1] and a[i + 2:] == b[i + 2:])
    return a[i + 1:] == b[i:] if len(a) > len(b) else a[i:] == b[i + 1:]


@lru_cache(maxsize=4096)
def _plain(word):
    word = VARIANTS.get(word, word)
    if len(word) >= 5 and word not in CITIES:
        return next((c for c in CITIES if distance_one(word, c)), word)
    return word


def tidy(text):
    """'ride कैसे krni ha' -> 'ride kaise karni hai'. Keeps places, times and numbers."""
    text = re.sub(r'[\u0900-\u0963\u0966-\u097f]+', lambda m: _hindi(m[0]), text)
    text = text.translate(URDU_LETTERS)
    return re.sub(r"(?<![\w'])[A-Za-z0-9]*[A-Za-z][A-Za-z0-9]*(?![\w'])",
                  lambda m: m[0] if (new := _plain(m[0].lower())) == m[0].lower() else new, text)


@lru_cache(maxsize=8192)
def sound(word):
    """The same code for words that sound alike: 'gaadiyan' and 'gadian', 'kahan' and 'kahaan'."""
    word = re.sub(r'(.)\1+', r'\1', word)
    for letters, code in (('sh', 'S'), ('ch', 'C'), ('ck', 'k'), ('ph', 'f')):
        word = word.replace(letters, code)
    word = re.sub(r'([kgtdbjrz])h', r'\1', word)
    word = re.sub(r'c(?=[eiy])', 's', word).translate(str.maketrans('cqxw', 'kkzv'))
    parts = re.findall(r'[aeiouy]+|[^aeiouy]', word)
    code = ''
    for i, part in enumerate(parts):
        if part[0] not in 'aeiouy':
            code += part
        elif 'o' in part or 'u' in part:
            code += 'u'
        elif 'i' in part or 'e' in part or 'y' in part:
            code += 'ia' if i == len(parts) - 1 and part[-1] == 'a' else 'i'
        elif i in (0, len(parts) - 1):
            code += 'a'  # inside a word a short "a" is often left out: krna, karna
    # The nasal n at the end is often not written: nahi, nahin.
    return code[:-1] if len(code) > 3 and code[-1] == 'n' and code[-2] in 'aiu' else code


def closest(word, vocabulary):
    """The word that was meant: 'creat' -> 'create'. `vocabulary`: {word: how common}."""
    if word in vocabulary or len(word) < 4 or not word.isascii() or not word.isalpha():
        return word
    near = [w for w in vocabulary
            if len(w) >= 4 and w[0] == word[0] and w.isascii() and distance_one(word, w)]
    return max(near, key=lambda w: (vocabulary[w], w)) if near else word
