"""
Two small models trained from scratch, without any ML library:

* `train_ranker` learns which one of several rides a person chooses.
* `TextClassifier` learns which question a sentence asks.

Both are softmax regression trained with stochastic gradient descent.
"""
import math
import random
import re
from collections import Counter


def softmax(scores):
    top = max(scores)
    powers = [math.exp(s - top) for s in scores]
    total = sum(powers)
    return [p / total for p in powers]


def dot(weights, x):
    return sum(w * v for w, v in zip(weights, x))


# ---------------------------------------------------------------------------
# Ranking: conditional logit, P(choose i) = softmax(w . x_i) over the choices
# ---------------------------------------------------------------------------
def train_ranker(groups, epochs=20, rate=0.1, decay=1e-4, seed=1):
    """`groups`: [(feature rows, index of the chosen row)]. Returns the weights."""
    rng = random.Random(seed)
    weights = [0.0] * len(groups[0][0][0])
    order = list(range(len(groups)))
    for epoch in range(epochs):
        rng.shuffle(order)
        step = rate / (1 + epoch * 0.3)
        for g in order:
            rows, chosen = groups[g]
            chances = softmax([dot(weights, x) for x in rows])
            for k in range(len(weights)):
                expected = sum(p * x[k] for p, x in zip(chances, rows))
                weights[k] += step * (rows[chosen][k] - expected - decay * weights[k])
    return weights


def ranking_scores(groups, score, top=3):
    """How often the chosen ride is in the first `top`, and the mean of 1/position."""
    hits = reciprocal = 0.0
    for rows, chosen in groups:
        values = [score(x) for x in rows]
        # Ties count as half, so a baseline cannot win by the order of the list.
        above = sum(v > values[chosen] for v in values)
        ties = sum(v == values[chosen] for v in values) - 1
        position = 1 + above + ties / 2
        hits += position <= top
        reciprocal += 1 / position
    return {f'hit@{top}': round(hits / len(groups), 3), 'mrr': round(reciprocal / len(groups), 3)}


# ---------------------------------------------------------------------------
# Text: TF-IDF of words, word pairs and letter groups, then softmax regression
# ---------------------------------------------------------------------------
def text_features(text):
    """
    Letter groups keep working with typos and the many spellings of Roman Urdu.
    Urdu letters are words of their own.
    """
    words = re.findall(r'[a-z0-9]+|[\u0620-\u06d3]+', text.lower().replace("'", ''))
    features = [f'w:{w}' for w in words]
    features += [f'p:{a} {b}' for a, b in zip(words, words[1:])]
    for word in words:
        padded = f'<{word}>'
        features += [f'c:{padded[i:i + n]}' for n in (3, 4) for i in range(len(padded) - n + 1)]
    return features


class TextClassifier:
    """`features`: turns a sentence into clues; the same function for training and use."""

    def __init__(self, labels, idf, weights, features=text_features):
        self.labels, self.idf, self.weights, self.features = labels, idf, weights, features

    @staticmethod
    def _vector(text, idf, features):
        counts = Counter(f for f in features(text) if f in idf)
        vector = {f: (1 + math.log(n)) * idf[f] for f, n in counts.items()}
        length = math.sqrt(sum(v * v for v in vector.values())) or 1
        return {f: v / length for f, v in vector.items()}

    @classmethod
    def train(cls, examples, epochs=30, rate=2.0, seed=1, features=text_features):
        """`examples`: [(sentence, label)]."""
        labels = sorted({label for _, label in examples})
        seen = Counter(f for text, _ in examples for f in set(features(text)))
        idf = {f: math.log((1 + len(examples)) / (1 + n)) + 1 for f, n in seen.items()}
        data = [(cls._vector(text, idf, features), labels.index(label)) for text, label in examples]
        weights = {f: [0.0] * len(labels) for f in idf}
        rng = random.Random(seed)
        for epoch in range(epochs):
            rng.shuffle(data)
            step = rate / (1 + epoch * 0.05)
            for vector, truth in data:
                chances = cls._chances(vector, weights, len(labels))
                # Only the topics it was wrong about: the rest hardly changes.
                changes = [(k, step * ((k == truth) - p)) for k, p in enumerate(chances)
                           if k == truth or p > 0.005]
                for f, v in vector.items():
                    row = weights[f]
                    for k, change in changes:
                        row[k] += change * v
        return cls(labels, idf, weights, features)

    @staticmethod
    def _chances(vector, weights, size):
        scores = [0.0] * size
        for f, v in vector.items():
            for k, w in enumerate(weights[f]):
                scores[k] += w * v
        return softmax(scores)

    def predict(self, text):
        """[(label, chance)], best first. Empty when it knows none of the words."""
        vector = self._vector(text, self.idf, self.features)
        if not vector:
            return []
        chances = self._chances(vector, self.weights, len(self.labels))
        return sorted(zip(self.labels, chances), key=lambda pair: -pair[1])

    def to_json(self):
        return {'labels': self.labels,
                'idf': {f: round(v, 3) for f, v in self.idf.items()},
                'weights': {f: [round(w, 3) for w in row] for f, row in self.weights.items()}}

    @classmethod
    def from_json(cls, data, features=text_features):
        return cls(data['labels'], data['idf'], data['weights'], features)
