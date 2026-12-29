"""Pawprint's rules and local save format, independent of the window toolkit."""
from datetime import date
from pathlib import Path
import json
import os

PACK = json.loads(Path(__file__).with_name("puzzles.json").read_text())
LEVELS = len(PACK["levels"])
DIFFICULTIES = ("Easy", "Medium", "Hard", "Expert")


def puzzle(key):
    if isinstance(key, int):
        return PACK["levels"][key - 1]
    day = date.fromisoformat(key)
    return PACK["daily"][day.toordinal() % len(PACK["daily"])]


class Game:
    def __init__(self, key, state=None):
        self.key = key
        self.daily = isinstance(key, str)
        colors, columns = puzzle(key)
        self.n = len(columns)
        self.tiles = tuple(map(int, colors))
        self.solution = frozenset(r*self.n + int(c) for r, c in enumerate(columns))
        self.clues = set()
        if not self.daily and key <= 6:
            rows = (1, 4) if key <= 2 else (2,)
            self.clues = {r*self.n + int(columns[r]) for r in rows}
        self.groups = [(i // self.n, i % self.n, t) for i,t in enumerate(self.tiles)]
        self.cats = set(self.clues)
        self.marks = set()
        self.errors = set()
        self.history = []
        self.hints = 0
        self.seconds = 0
        if state:
            self.restore(state)

    def restore(self, data):
        cats, marks, errors = (set(data[k]) for k in ("cats", "marks", "errors"))
        if not self.clues <= cats <= self.solution:
            raise ValueError("invalid cats")
        if not (marks | errors) <= set(range(self.n**2)) or errors & self.solution or len(errors)>3:
            raise ValueError("invalid cells")
        self.cats, self.marks, self.errors = cats, marks - cats, errors
        self.seconds, self.hints = max(0, int(data["seconds"])), max(0, int(data["hints"]))
        for cs, ms in data["undo"]:
            if not self.clues <= set(cs) <= self.solution or not set(ms) <= set(range(self.n**2)):
                raise ValueError("invalid history")
            self.history.append((set(cs), set(ms)))

    def dump(self):
        return dict(cats=sorted(self.cats), marks=sorted(self.marks), errors=sorted(self.errors),
                    hints=self.hints, seconds=self.seconds,
                    undo=[[sorted(c), sorted(m)] for c,m in self.history[-100:]])

    @property
    def won(self):
        return self.cats == self.solution

    @property
    def lost(self):
        return len(self.errors) == 3

    @property
    def over(self):
        return self.won or self.lost

    @property
    def lives(self):
        return 3 - len(self.errors)

    def blocked(self):
        excluded = set()
        for i in self.cats:
            r,c,t = self.groups[i]
            for j, (y,x,tile) in enumerate(self.groups):
                if r == y or c == x or t == tile or (abs(y-r)==1 and abs(x-c)==1):
                    excluded.add(j)
        return excluded - self.cats

    def snapshot(self):
        return self.cats.copy(), self.marks.copy()

    def remember(self, previous):
        if previous != self.snapshot():
            self.history.append(previous)
            self.history = self.history[-100:]

    def undo(self):
        if self.history and not self.over:
            self.cats, self.marks = self.history.pop()
            return True
        return False

    def mark(self, cells, adding):
        if self.over:
            return False
        previous = self.snapshot()
        for i in cells:
            if i in self.cats or i in self.errors or not 0 <= i < self.n**2:
                continue
            if adding:
                self.marks.add(i)
            else:
                self.marks.discard(i)
        self.remember(previous)
        return previous != self.snapshot()

    def place(self, i):
        if self.over or not 0 <= i < self.n**2 or i in self.cats or i in self.errors:
            return None
        if i not in self.solution:
            self.errors.add(i)
            self.marks.discard(i)
            return False
        previous = self.snapshot()
        self.marks.discard(i)
        self.cats.add(i)
        self.remember(previous)
        return True

    def hint(self):
        """Prefer a cat forced by the fewest available cells in a row, column or region."""
        if self.over:
            return None
        candidates = set(range(self.n**2)) - self.cats - self.blocked() - self.errors
        def rank(i):
            return min(sum(self.groups[j][axis] == self.groups[i][axis] for j in candidates)
                       for axis in range(3)), i
        target = min(self.solution - self.cats, key=rank)
        self.hints += 1
        self.place(target)
        return target


class Book:
    """One resumable game per level, plus the current daily game."""
    def __init__(self, path):
        self.path = path
        self.games, self.records, self.level = {}, {}, 1
        self.failed = False
        resume = None
        try:
            data = json.loads(path.read_text())
            level = int(data['level'])
            if not 1 <= level <= LEVELS or not isinstance(data['games'], dict):
                raise ValueError("invalid level")
            records = {k:int(v) for k,v in data['records'].items()}
            self.games, self.records, self.level = data['games'], records, level
            if data.get('active') == date.today().isoformat():
                resume = data['active']
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            pass
        self.choose(resume or self.level)

    def choose(self, key):
        if isinstance(key, str):
            self.games = {k:v for k,v in self.games.items() if k.isdigit() or k == key}
        else:
            self.level = key
        try:
            self.current = Game(key, self.games.get(str(key)))
        except (ValueError, TypeError, KeyError):
            self.current = Game(key)
        return self.current

    def save(self):
        game = self.current
        key = str(game.key)
        self.games[key] = game.dump()
        if game.won:
            self.records[key] = min(game.seconds, self.records.get(key,game.seconds))
        data = dict(level=self.level, active=game.key, records=self.records, games=self.games)
        tmp = self.path.with_suffix(f'.{os.getpid()}.tmp')
        try:
            tmp.write_text(json.dumps(data, separators=(',',':')))
            tmp.replace(self.path)
            self.failed = False
        except OSError:
            self.failed = True
