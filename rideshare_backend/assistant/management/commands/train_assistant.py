import json
import random
from multiprocessing import Pool
from collections import Counter, defaultdict

from django.core.management.base import BaseCommand

from assistant.brain import EXAMS, MODEL_FILE, SURE, classifier, examples, train
from assistant.models import Question


def _test(part):
    """[(right topic, guess, chance)] for sentences the model was not trained on."""
    known, held_out = part
    model = train(known)
    return [(topic, *(model.predict(text) or [('', 0)])[0]) for text, topic in held_out]


class Command(BaseCommand):
    help = 'Trains the assistant on data/questions.txt and shows how well it understands.'

    def add_arguments(self, parser):
        parser.add_argument('--folds', type=int, default=5)

    def handle(self, *args, folds, **options):
        data = examples()
        exams = {text.lower() for file in EXAMS.values() for text, _ in examples(file)}
        topics = {topic for _, topic in data}
        known = {text.lower() for text, _ in data}
        # Real questions that an admin put in the right group (panel, Support).
        taught = [(text, topic) for text, topic in Question.objects.exclude(
                      right_topic__in=('', Question.IGNORE)).values_list('text', 'right_topic')
                  if topic in topics and text.lower() not in known | exams]
        data += dict.fromkeys(taught)
        self.stdout.write(f'{len(data) - len(known)} questions from the admin panel.')
        by_topic = defaultdict(list)
        for text, topic in data:
            by_topic[topic].append((text, topic))
        rng = random.Random(5)
        parts = [[] for _ in range(folds)]
        for rows in by_topic.values():
            rng.shuffle(rows)
            for i, row in enumerate(rows):
                parts[i % folds].append(row)

        # Every sentence is tested once by a model that has never seen it.
        right = sure = sure_right = 0
        mistakes = Counter()
        jobs = [([r for j, p in enumerate(parts) if j != i for r in p], held_out)
                for i, held_out in enumerate(parts)]
        with Pool(4) as pool:  # the final model and the tests at the same time
            final = pool.apply_async(train, (data,))
            answers = pool.map(_test, jobs)
            model = final.get()
        for part in answers:
            for topic, guess, chance in part:
                right += guess == topic
                if chance >= SURE:
                    sure += 1
                    sure_right += guess == topic
                if guess != topic:
                    mistakes[f'{topic} -> {guess}'] += 1
        results = {
            'sentences': len(data), 'topics': len(by_topic),
            'accuracy': round(right / len(data), 3),
            'answered': round(sure / len(data), 3),
            'right_when_answered': round(sure_right / max(sure, 1), 3),
        }
        self.stdout.write(
            f'{len(data)} sentences, {len(by_topic)} topics, tested on sentences it never saw:\n'
            f'  first guess is right:             {results["accuracy"]:.1%}\n'
            f'  sure enough to answer:            {results["answered"]:.1%}\n'
            f'  right when it answers:            {results["right_when_answered"]:.1%}\n'
            f'Most common mistakes: {mistakes.most_common(8)}')
        # Written separately and never trained on, so nothing in it looks familiar by accident.
        for name, file in EXAMS.items():
            exam = [(text, topic, *(model.predict(text) or [('', 0)])[0])
                    for text, topic in examples(file)]
            passed = sum(topic == guess for _, topic, guess, _ in exam)
            answered = [topic == guess for _, topic, guess, chance in exam if chance >= SURE]
            results[name] = (f'{passed}/{len(exam)} right, answers {len(answered)}, '
                             f'{answered.count(False)} of them wrong')
            self.stdout.write(f'{name}: {results[name]}')
            for text, topic, guess, chance in exam:
                if topic != guess:
                    self.stdout.write(f'  {text!r}: {topic}, it said {guess} ({chance:.0%})')
        MODEL_FILE.write_text(json.dumps({'test_results': results, **model.to_json()},
                                         separators=(',', ':')))
        classifier.cache_clear()
        self.stdout.write(self.style.SUCCESS(
            f'Saved ({MODEL_FILE.stat().st_size // 1024} KB). Restart the server to use it.'))
