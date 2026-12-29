"""Rules and resumable matches. Scores are calculated by one referee for both sides."""
from collections import Counter
from dataclasses import dataclass
from pathlib import Path
import json
import random

SIZE = 13
CELLS = SIZE**2
CENTER = CELLS//2
RACK = 7
DIRECTIONS = (1,SIZE)
SCORES = {letter: score for score, group in [
    (1,'AEILNORSTU'),(2,'DG'),(3,'BCMP'),(4,'FHVWY'),(5,'K'),(7,'JX'),(9,'QZ')
] for letter in group}
POOL = ''.join(c*n for c,n in zip("ABCDEFGHIJKLMNOPQRSTUVWXYZ",
            (8,2,2,4,11,2,3,2,8,1,1,4,2,6,7,2,1,6,5,6,4,2,2,1,2,1)))


def word_list(filename):
    with Path(__file__).with_name(filename).open(encoding="ascii") as src:
        return frozenset(w for row in src if 2 <= len(w := row.strip().upper()) <= SIZE)


WORDS = word_list("enable1.txt")
COMMON = word_list("popular.txt") & WORDS
START = ('RIVER','OCEAN','PAPER','TRAIL','STONE','MAPLE','GROVE','PILOT','TRAIN','HEART','LIGHT')
NAMES = ('Rowan','Olive')
RANKS = tuple(f"{school} · {level}" for school in ("High School","College") for level in ("Low","Medium","High"))


def bonus(i):
    r,c=divmod(i,SIZE)
    x,y=sorted((abs(r-6),abs(c-6)))
    return {(4,6):'3W',(5,5):'2L',(3,3):'2W',(1,5):'2W',(2,4):'3L',
            (0,6):'3L',(1,2):'2L',(0,4):'2L',(6,6):'2W'}.get((x,y),'')


SPECIAL = tuple(map(bonus,range(CELLS)))


def step(i,delta):
    j=i+delta
    if 0<=j<CELLS and (abs(delta)==SIZE or j//SIZE==i//SIZE):
        return j
    return -1


def chain(board,i,d):
    while (j:=step(i,-d)) >=0 and board[j]:
        i=j
    cells=[]
    while i>=0 and board[i]:
        cells.append(i)
        i=step(i,d)
    return tuple(cells)


@dataclass(frozen=True)
class Move:
    text: str
    points: int
    words: tuple


class Invalid(ValueError):
    pass


def evaluate(board, placed, rack):
    if not placed:
        raise Invalid("Place a tile before playing.")
    if any(i<0 or i>=CELLS or board[i] for i in placed):
        raise Invalid("That space is already taken.")
    if Counter(placed.values()) - Counter(rack):
        raise Invalid("Use only the letters on your rack.")
    rows = {i//SIZE for i in placed}
    cols = {i%SIZE for i in placed}
    if len(rows)>1 and len(cols)>1:
        raise Invalid("Use one row or one column.")
    if any(board):
        if not any(j>=0 and board[j] for i in placed for d in (1,-1,SIZE,-SIZE) if (j:=step(i,d))>=0):
            raise Invalid("Connect to a letter on the board.")
    elif CENTER not in placed:
        raise Invalid("Cover the center square.")
    merged = list(board)
    for i,ch in placed.items():
        merged[i] = ch
    main = 1 if len(rows)==1 else SIZE
    run = chain(merged,min(placed),main)
    if not set(placed).issubset(run):
        raise Invalid("Fill the gaps between your tiles.")
    lines=[run]+[chain(merged,i,SIZE if main==1 else 1) for i in sorted(placed)]
    words=[]
    score=0
    for cells in lines:
        if len(cells)<2:
            continue
        text=''.join(merged[i] for i in cells)
        if text not in WORDS:
            raise Invalid(f"“{text}” isn’t in the word list.")
        words.append(text)
        subtotal,multiplier=0,1
        for i in cells:
            b=SPECIAL[i] if i in placed else ''
            subtotal+=SCORES[merged[i]]*(int(b[0]) if b.endswith('L') else 1)
            if b.endswith('W'):
                multiplier*=int(b[0])
        score+=subtotal*multiplier
    if not words:
        raise Invalid("Make a word of at least two letters.")
    return Move(words[0],score+(35 if len(placed)==RACK else 0),tuple(words))


class Match:
    def __init__(self,rank=1,first=False):
        self.rank=rank
        self.board=['']*CELLS
        self.bag=list(POOL)
        random.shuffle(self.bag)
        self.racks=[[],[]]
        self.scores=[0,0]
        self.history=[]
        self.turn=0
        self.over=False
        self.skips=0
        self.pending={}   # cell to rack index, so repeated letters always retain their identity
        self.last=[]
        self.last_side=-1
        self.opening='RIVER' if first else random.choice(START)
        for i,c in enumerate(self.opening,CENTER-2):
            self.board[i]=c
            self.bag.remove(c)
        if first:
            for c in 'TALPONS':
                self.bag.remove(c)
                self.racks[0].append(c)
        self.refill(0)
        self.refill(1)

    @property
    def rival(self):
        return NAMES[self.rank//3]

    @property
    def draft(self):
        return {i:self.racks[0][slot] for i,slot in self.pending.items()}

    def refill(self,side):
        while len(self.racks[side])<RACK and self.bag:
            self.racks[side].append(self.bag.pop())

    def play(self,placed):
        if self.over:
            raise Invalid("This match is over.")
        side=self.turn
        move=evaluate(self.board,placed,self.racks[side])
        for i,c in placed.items():
            self.board[i]=c
            self.racks[side].remove(c)
        self.last=sorted(placed)
        self.last_side=side
        self.scores[side]+=move.points
        self.refill(side)
        self.next_turn(move.text,move.points)
        return move

    def skip(self,slots=()):
        side=self.turn
        if self.over:
            raise Invalid("This match is over.")
        if len(slots)>len(self.bag):
            raise Invalid("Choose fewer tiles to exchange.")
        if slots:
            rack=self.racks[side]
            outgoing=[rack.pop(j) for j in sorted(set(slots),reverse=True)]
            self.refill(side)
            self.bag.extend(outgoing)
            random.shuffle(self.bag)
        self.next_turn(f"Swapped {len(slots)}" if slots else "Passed",0)

    def next_turn(self,text,points):
        self.history.append([self.turn,text,points,self.rival if self.turn else 'You'])
        self.pending.clear()
        self.skips=0 if points else self.skips+1
        if not self.racks[self.turn] or self.skips>=4:
            self.over=True
            left=[sum(SCORES[c] for c in rack) for rack in self.racks]
            for side in (0,1):
                self.scores[side]-=left[side]
                if not self.racks[side]:
                    self.scores[side]+=left[1-side]
            return
        self.turn=1-self.turn

    def save(self,path):
        tmp=path.with_suffix('.tmp')
        tmp.write_text(json.dumps(vars(self)))
        tmp.replace(path)

    @classmethod
    def load(cls,path):
        try:
            raw=json.loads(path.read_text())
            game=cls.__new__(cls)
            game.__dict__.update(raw)
            game.pending={int(i):j for i,j in game.pending.items()}
            if not (len(game.board)==CELLS and game.rank in range(6) and game.turn in (0,1)
                    and len(game.racks)==len(game.scores)==2 and len(set(game.pending.values()))==len(game.pending)
                    and all(0<=i<CELLS and not game.board[i] and 0<=j<len(game.racks[0]) for i,j in game.pending.items())
                    and all(len(r)<=7 for r in game.racks)
                    and Counter(''.join(game.board+game.racks[0]+game.racks[1]+game.bag))==Counter(POOL)
                    and game.opening in START and game.skips>=0 and game.last_side in (-1,0,1)
                    and isinstance(game.last,list) and isinstance(game.over,bool) and isinstance(game.history,list)):
                raise ValueError("Invalid saved board")
            return game
        except (OSError,ValueError,AttributeError,TypeError,IndexError,KeyError):
            return cls(first=True)
