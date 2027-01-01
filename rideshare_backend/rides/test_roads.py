"""
Real roads between the places of the test rides (`manage.py add_test_rides`), so their
line on the map follows the streets. Roads come from OSRM, which uses OpenStreetMap data
(© OpenStreetMap contributors), and are kept in test_roads.json.gz: each pair of places is
asked only once. Without internet an unknown pair stays a straight line.
"""
import gzip
import json
import time
from collections import defaultdict
from http.client import HTTPException, HTTPSConnection
from pathlib import Path

from common.geo import project_on_path

FILE = Path(__file__).with_name('test_roads.json.gz')
SERVER = 'router.project-osrm.org'
PLACES_PER_REQUEST = 25
PAUSE = 1.2  # seconds; the free server allows one request per second


def _key(a, b):
    return ' '.join(f'{float(v):.4f}' for v in (*a, *b))


def decode(text):
    """Google's polyline format -> [[lat, lng], ...]."""
    points, lat, lng, i = [], 0, 0, 0
    while i < len(text):
        for axis in range(2):
            shift = value = 0
            while True:
                byte = ord(text[i]) - 63
                i += 1
                value |= (byte & 31) << shift
                shift += 5
                if byte < 32:
                    break
            step = ~(value >> 1) if value & 1 else value >> 1
            if axis:
                lng += step
            else:
                lat += step
        points.append([lat / 1e5, lng / 1e5])
    return points


def simplify(points, km):
    """Leaves out points that are less than `km` beside the line (Douglas-Peucker)."""
    keep, todo = {0, len(points) - 1}, [(0, len(points) - 1)]
    while todo:
        a, b = todo.pop()
        worst, at = km, None
        for i in range(a + 1, b):
            off = project_on_path(*points[i], (points[a], points[b]))[0]
            if off > worst:
                worst, at = off, i
        if at is not None:
            keep.add(at)
            todo += [(a, at), (at, b)]
    return [points[i] for i in sorted(keep)]


class Roads:
    def __init__(self, say=print):
        self.say = say
        self.known = json.loads(gzip.decompress(FILE.read_bytes())) if FILE.exists() else {}

    def line(self, stops):
        """The road through all stops, or [] when a part of it is unknown."""
        line = []
        for a, b in zip(stops, stops[1:]):
            part = self.known.get(_key(a, b))
            if not part:
                return []
            line += part[1:] if line and line[-1] == part[0] else part
        return line

    def learn(self, journeys):
        """Asks for every pair of places in `journeys` (lists of points) that is new."""
        new = {}
        for stops in journeys:
            for a, b in zip(stops, stops[1:]):
                if _key(a, b) not in self.known:
                    new[_key(a, b)] = (tuple(map(float, a)), tuple(map(float, b)))
        if not new:
            return
        self.say(f'Looking up {len(new)} new roads…')
        server = HTTPSConnection(SERVER, timeout=40)  # one connection for all requests
        for chain in self._chains(list(new.values())):
            error = self._try(server, chain, new)
            if error:
                self.say(f'The road service did not answer ({error}). '
                         'Unknown roads stay straight lines.')
                break
            self._save()  # nothing is asked twice, also after a stop
            time.sleep(PAUSE)
        server.close()

    def _try(self, server, chain, wanted):
        """The free server is sometimes slow, so three times. Returns the last error."""
        for wait in (3, 10, 0):
            try:
                return self._ask(server, chain, wanted)
            except (HTTPException, OSError, ValueError, KeyError) as problem:
                error = problem
                server.close()  # the next request opens a new connection
                time.sleep(wait)
        return error

    def _save(self):
        FILE.write_bytes(gzip.compress(
            json.dumps(self.known, separators=(',', ':')).encode(), mtime=0))

    @staticmethod
    def _chains(pairs):
        """Puts pairs behind each other, a-b-c-…, so one request answers many."""
        out = defaultdict(list)
        for a, b in pairs:
            out[a].append(b)
        chain = []
        while out:
            at = chain[-1] if chain and chain[-1] in out else min(
                out, key=lambda p: (p[0] - chain[-1][0]) ** 2 + (p[1] - chain[-1][1]) ** 2
                if chain else 0)
            if not chain or chain[-1] != at:
                chain.append(at)
            chain.append(out[at].pop())
            if not out[at]:
                del out[at]
            if len(chain) >= PLACES_PER_REQUEST:
                yield chain
                chain = []
        if chain:
            yield chain

    def _ask(self, server, chain, wanted):
        places = ';'.join(f'{lng:.5f},{lat:.5f}' for lat, lng in chain)
        server.request('GET', f'/route/v1/driving/{places}?overview=false&steps=true'
                       '&geometries=polyline&continue_straight=false',
                       headers={'User-Agent': 'rideshare-test-rides/1.0',
                                'Accept-Encoding': 'gzip'})
        answer = server.getresponse()
        body = answer.read()
        if answer.status != 200:
            raise ValueError(f'code {answer.status}')
        if answer.getheader('Content-Encoding') == 'gzip':
            body = gzip.decompress(body)
        legs = json.loads(body)['routes'][0]['legs']
        for a, b, leg in zip(chain, chain[1:], legs):
            if _key(a, b) not in wanted:
                continue
            line = []
            for step in leg['steps']:
                for point in decode(step['geometry']):
                    if not line or line[-1] != point:
                        line.append(point)
            # A long road is only seen from far away: fewer points are enough.
            line = simplify(line, .008 if leg['distance'] < 30_000 else .02)
            if len(line) >= 2:
                self.known[_key(a, b)] = line
