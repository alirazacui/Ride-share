"""
Understands questions with our own trained text model (common/ml.py). Nothing is
sent to another company. Train with `manage.py train_assistant`.
"""
import json
import re
from collections import Counter
from functools import lru_cache
from pathlib import Path

from common.ml import TextClassifier, text_features

from .spelling import closest, sound, tidy
from .words import EXACT, ideas

DATA_FILE = Path(__file__).parent / 'data' / 'questions.txt'
EXAMS = {'exam': Path(__file__).parent / 'data' / 'exam.txt',
         'messy exam': Path(__file__).parent / 'data' / 'exam_messy.txt'}
MODEL_FILE = Path(__file__).parent / 'data' / 'assistant_model.json'

SURE = 0.5     # answer it
MAYBE = 0.15    # offer it as "did you mean"

# Someone in danger may write anything, so these words never depend on the model.
DANGER = re.compile(r'\b(danger|khatr[ae]|help me|bachao|kidnap\w*|threat\w*|dhamki|weapon|gun|knife|'
                    r'harass\w*|accident|not safe|unsafe|emergency)\b'
                    r'|خطرہ|خطرے|بچاؤ|دھمکی|اغوا|پستول|چاقو|حادثہ|ایمرجنسی', re.I)


def examples(file=DATA_FILE):
    """[(sentence, topic)]"""
    result, topic = [], None
    for line in file.read_text().splitlines():
        line = line.strip()
        if line.startswith('['):
            topic = line.strip('[]')
        elif line and not line.startswith('#'):
            result.append((line, topic))
    return result


@lru_cache(maxsize=1)
def vocabulary():
    """{word: how common}: a word that is almost one of these is a typing mistake."""
    seen = Counter(w for text, _ in examples() for w in re.findall('[a-z]{4,}', tidy(text).lower()))
    return {**{w: 1 for w in EXACT}, **{w: n for w, n in seen.items() if n > 2}}


@lru_cache(maxsize=8192)
def _meant(word):
    return word if word in EXACT else closest(word, vocabulary())


def clean(text):
    """The sentence in our spelling."""
    return re.sub('[a-z]+', lambda m: _meant(m[0]), tidy(text).lower())


def features(text):
    """Words, sounds, letter groups, and the ideas behind the words, alone and in pairs."""
    text = clean(text)
    found = ideas(text)
    pairs = {'+'.join(sorted((a, b))) for a in found for b in found if a != b}
    sounds = [f's:{sound(w)}' for w in re.findall('[a-z]{2,}', text)]
    return text_features(text) + sounds + [f'i:{i}' for i in found] + [f'q:{p}' for p in sorted(pairs)]


def train(rows):
    return TextClassifier.train(rows, epochs=15, features=features)


@lru_cache(maxsize=1)
def classifier():
    return TextClassifier.from_json(json.loads(MODEL_FILE.read_text()), features)


@lru_cache(maxsize=1)
def known_words():
    return {w for text, _ in examples() for w in _words(clean(text))}


def _words(text):
    return re.findall(r"[a-z]{3,}|[\u0620-\u06d3]{2,}", text.lower())


def understand(text):
    """(topic or '', confidence, other possible topics)."""
    guesses = classifier().predict(text)
    text = clean(text)
    if DANGER.search(text) and 'contact' not in text.lower() and 'رابطہ' not in text:
        return 'sos', 1.0, []
    if not guesses:
        return '', 0.0, []
    topic, confidence = guesses[0]
    # Letters that only look like something we know are a guess, not an answer.
    familiar = any(w in known_words() for w in _words(text))
    if confidence >= SURE and (familiar or not _words(text)):
        return topic, confidence, []
    return '', confidence, [t for t, p in guesses[:3] if p >= MAYBE]
