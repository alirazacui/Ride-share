import json
import math
import random
from concurrent.futures import ProcessPoolExecutor
from datetime import datetime, timedelta
from multiprocessing import get_context

from django.core.management.base import BaseCommand
from django.db import connection, connections

from accounts.models import User
from common.geo import haversine_km
from common.ml import dot, ranking_scores, train_ranker
from rides.recommendations import FALLBACK, FEATURES, MODEL_FILE, Taste, features, model
from rides.recommendations import real_choices, ride_facts

ENOUGH = 300  # real bookings with alternatives before we trust them


def simulated_choices(people=500, seed=7):
    """
    Made-up commuters around Lahore, used until the app has enough real bookings.

    They choose by things the model never sees directly: minutes of walking, minutes
    of waiting, rupees, and mood (random). So the model has to learn how its own
    features relate to a choice instead of getting its own formula back.
    """
    rng = random.Random(seed)
    places = [(31.47 + rng.gauss(0, .05), 74.32 + rng.gauss(0, .05)) for _ in range(40)]

    def near(point, km):
        return tuple(c + rng.gauss(0, km / 111) for c in point)

    # Drivers have a style that some riders like, and some of them cancel often.
    cancels = [rng.betavariate(1, 8) for _ in range(60)]
    driven = [rng.randint(0, 30) for _ in range(60)]
    reliable = [(sum(rng.random() > c for _ in range(n)) + 3) / (n + 3)
                for n, c in zip(driven, cancels)]
    groups = []
    for person in range(people):
        home, work = rng.sample(places, 2)
        while haversine_km(*home, *work) < 4:
            home, work = rng.sample(places, 2)
        hour = min(max(rng.gauss(8.5 if rng.random() < .65 else 17, 1.2), 5), 22)
        # Personal: rupees per minute, dislike of walking, love of AC, care for stars.
        minute_price, walk, ac_love, star_care = (
            rng.uniform(1, 5), rng.uniform(1, 3), rng.uniform(0, 40), rng.uniform(5, 50))
        journeys, commute = [], haversine_km(*home, *work) * 1.25
        for _ in range(rng.choice((0, 0, 1, 2, 4, 8))):
            usual = rng.random() < .8
            journeys.append({
                'weight': 0.5 ** (rng.randrange(90) / 30),
                'from': near(home if usual else rng.choice(places), .4),
                'to': near(work if usual else rng.choice(places), .4),
                'hour': min(max(hour + rng.gauss(0, .6), 0), 23.9),
                'weekend': rng.random() < .12, 'per_km': 30 / commute + rng.uniform(3.5, 9),
                'ac': rng.random() < .3 + ac_love / 80})
        liked = {rng.randrange(60)} if journeys else set()
        style = rng.randrange(4)
        similar = {}
        if journeys:  # seen only through other riders, so far from exact
            similar = {d: rng.choice((0, 1 / 3, 2 / 3, 1) if d % 4 == style else (0, 0, 0, 1 / 3))
                       for d in range(60) if d not in liked}

        for _ in range(4):
            # Mostly at home when looking for a ride; the phone's position may be off or away.
            start = home if rng.random() < .8 else rng.choice(places)
            here = near(start, .5) if rng.random() < .7 else None
            taste = Taste(journeys, liked, here, similar)
            now = datetime(2026, 1, 5) + timedelta(days=rng.randrange(28), hours=hour - 2)
            rows, wants = [], []
            for option in range(12):
                if option < 5:  # some rides fit roughly, or go back the other way
                    ends = [near(home, 1.5), near(work, 1.5)]
                    if option == 4:
                        ends.reverse()
                else:
                    ends = rng.sample(places, 2)
                bend = near(tuple((a + b) / 2 for a, b in zip(*ends)), 1)
                km = max(1.25 * haversine_km(*ends[0], *ends[1]), 1)
                leaves = now + timedelta(hours=rng.choice((rng.uniform(.5, 5), rng.uniform(5, 48))))
                rating = rng.choice((None, round(rng.uniform(3, 5), 1), round(rng.uniform(4, 5), 1)))
                driver, has_ac = rng.randrange(60), rng.random() < .55
                fare, seats = 30 + km * rng.uniform(3.5, 9), rng.randint(1, 4)
                booked = rng.randint(0, seats)
                ride = ride_facts(
                    path=[ends[0], bend, ends[1]], km=km, departure=leaves, rating=rating,
                    driver=driver, fare=fare, has_ac=has_ac, booked=booked, seats=seats,
                    hours_left=(leaves - now).total_seconds() / 3600, reliable=reliable[driver])
                rows.append(features(taste, ride))
                minutes_walk = 13 * (haversine_km(*start, *ends[0]) + haversine_km(*work, *ends[1]))
                gap = abs(ride['hour'] - hour) % 24
                wants.append(
                    -min(minutes_walk * walk, 260) * minute_price / 3
                    - min(min(gap, 24 - gap) * 60, 240) * minute_price * .35
                    - (leaves - now).days * 25 - fare * min(1, commute / km)  # pays for their part
                    + ac_love * has_ac + star_care * ((rating or 3.8) - 4)
                    + 45 * (driver in liked) + 25 * (driver % 4 == style)
                    - 120 * cancels[driver]
                    - 40 * math.log(-math.log(rng.random())))  # mood
            groups.append((person, rows, wants.index(max(wants))))
    return groups


class Command(BaseCommand):
    help = ('Trains the "Rides for you" model and saves it with its test results. '
            'Uses real bookings when there are enough, else simulated commuters.')

    def add_arguments(self, parser):
        parser.add_argument('--data', choices=('auto', 'real', 'simulated'), default='auto')
        parser.add_argument('--choices', type=int, default=3000,
                            help='Newest real bookings to learn from')
        parser.add_argument('--workers', type=int, default=1)
        parser.add_argument('--dry-run', action='store_true', help='Show results, save nothing')

    def prepare(self, count, workers):
        if workers == 1:
            return real_choices(count)
        connections.close_all()  # every process opens its own
        with ProcessPoolExecutor(workers, mp_context=get_context('fork')) as pool:
            jobs = [pool.submit(real_choices, count, i, workers) for i in range(workers)]
            return [choice for job in jobs for choice in job.result()]

    def handle(self, *args, **options):
        choices, source = [], options['data']
        if source != 'simulated':
            choices = self.prepare(options['choices'], options['workers'])
            self.stdout.write(f'Real bookings that can be used: {len(choices)}')
            if source == 'auto':
                source = 'real' if len(choices) >= ENOUGH else 'simulated'
        if source == 'simulated':
            choices = simulated_choices()
        people = sorted({person for person, _, _ in choices})
        if len(people) < 10:
            self.stderr.write('Not enough people to train and test.')
            return

        # People in the test were never seen in training.
        random.Random(3).shuffle(people)
        held_out = set(people[:len(people) // 5])
        train = [(rows, i) for person, rows, i in choices if person not in held_out]
        test = [(rows, i) for person, rows, i in choices if person in held_out]
        weights = train_ranker(train)
        # What could not be learned (UNKNOWN_LATER) keeps its old weight.
        for i, name in enumerate(FEATURES):
            if not any(rows[0][i] != row[i] for rows, _ in train for row in rows):
                weights[i] = model()['weights'][name]

        soon, stars = FEATURES.index('soon'), FEATURES.index('driver_rating')
        if source == 'real' and 'simulation' in str(connection.settings_dict['NAME']):
            source = f'{User.objects.count()} simulated people'  # never call these real
        results = {
            'trained model': ranking_scores(test, lambda x: dot(weights, x)),
            'hand-written rules': ranking_scores(test, lambda x: dot(list(FALLBACK.values()), x)),
            'best driver first': ranking_scores(test, lambda x: x[stars]),
        }
        if any(rows[0][soon] != row[soon] for rows, _ in test for row in rows):
            results['soonest first'] = ranking_scores(test, lambda x: x[soon])
        self.stdout.write(f'\nData: {source}. Trained on {len(train)} choices, tested on '
                          f'{len(test)} choices of {len(held_out)} other people.\n')
        for name, result in results.items():
            self.stdout.write(f'  {name:20} chosen ride in top 3: {result["hit@3"]:.1%}   '
                              f'MRR {result["mrr"]:.3f}')
        self.stdout.write('\nWeights:')
        for name, weight in zip(FEATURES, weights):
            self.stdout.write(f'  {name:14} {weight:+.2f}')
        if options['dry_run']:
            return
        MODEL_FILE.parent.mkdir(exist_ok=True)
        MODEL_FILE.write_text(json.dumps({
            'trained_on': source, 'train_choices': len(train), 'test_choices': len(test),
            'test_results': results,
            'weights': {n: round(w, 4) for n, w in zip(FEATURES, weights)}}, indent=2) + '\n')
        model.cache_clear()
        self.stdout.write(self.style.SUCCESS(f'\nSaved to {MODEL_FILE.name}. Restart the server '
                                             'to use it.'))
