from collections import Counter
from pathlib import Path
import random
from tempfile import TemporaryDirectory
from unittest import TestCase
from game import Match, Invalid, WORDS, COMMON, SCORES, POOL, START, SIZE, CELLS, CENTER, evaluate, step
from computer import choose, options


class Rules(TestCase):
    def setUp(self):
        self.g=Match(first=True)

    def test_dictionary_and_bag(self):
        self.assertEqual((len(WORDS),len(COMMON)),(160232,25121))
        self.assertTrue(set(START) <= WORDS)
        self.assertTrue(COMMON <= WORDS)
        self.assertFalse({'CLXII','WWW','URL'} & WORDS)
        self.assertTrue({'RIVER','RAT','QUIZ','ZYMURGY'} <= WORDS)
        self.assertEqual(set(POOL),set(SCORES))
        self.assertEqual(len(self.g.bag),76)

    def test_edges_and_center(self):
        self.assertEqual(step(SIZE-1,1),-1)
        self.assertEqual(step(SIZE,-1),-1)
        self.assertEqual(step(0,-SIZE),-1)
        with self.assertRaisesRegex(Invalid,"center"):
            evaluate(['']*CELLS,{0:'O',1:'N'},'ON')
        self.assertEqual(evaluate(['']*CELLS,{CENTER:'O',CENTER+1:'N'},'ON').points,2)

    def test_reject_invalid_turns(self):
        g=self.g
        cases=[({},'Place a tile'),({0:'T'},'Connect'),({82:'T'},'taken'),({95:'T',121:'S'},'gaps'),
               ({95:'T',109:'L'},'one row'),({95:'Z'},'rack'),({95:'T',108:'T'},'rack'),({95:'L',108:'S'},'word list')]
        for move,msg in cases:
            with self.subTest(move=move),self.assertRaisesRegex(Invalid,msg):
                g.play(move)
            self.assertEqual(g.scores,[0,0])
            self.assertFalse(g.history)

    def test_crosswords_and_one_use_bonuses(self):
        g=self.g
        p={72:'P',73:'A',74:'N',75:'T',76:'S'}
        result=evaluate(g.board,p,g.racks[0])
        self.assertEqual(result.words,('PANTS','PE','AR'))
        self.assertEqual(result.points,23)
        g.play({95:'A',108:'T'})
        self.assertEqual(g.scores[0],4)
        self.assertEqual(evaluate(g.board,{121:'S'},'S').points,4)
        self.assertEqual(g.turn,1)
        self.assertEqual(len(g.bag),74)

    def test_invalid_crossword_prevents_legal_main_word(self):
        with self.assertRaisesRegex(Invalid,'word list'):
            evaluate(self.g.board,{71:'A',72:'T'},'AT')

    def test_all_seven(self):
        placed=dict(zip([21,34,47,60,73,99,112],"PLASTON"))
        m=evaluate(self.g.board,placed,self.g.racks[0])
        self.assertEqual((m.text,m.points),('PLASTRON',49))

    def test_resume_and_corrupt_input(self):
        g=self.g
        with TemporaryDirectory() as folder:
            path=Path(folder)/'match.json'
            for _ in range(2):
                g.pending={95:1}
                g.save(path)
                self.assertEqual(vars(Match.load(path)),vars(g))
                g.play({95:'A',108:'T'})
                g.save(path)
                self.assertEqual(vars(Match.load(path)),vars(g))
                self.assertFalse(path.with_suffix('.tmp').exists())
                g=Match(first=True,rank=5)
            path.write_text('{')
            self.assertEqual(Match.load(path).opening,'RIVER')

    def test_trade_and_four_scoreless_turns(self):
        g=self.g
        original=Counter(g.bag+g.racks[0])
        g.skip([1,4])
        self.assertEqual(Counter(g.bag+g.racks[0]),original)
        self.assertEqual(len(g.bag),76)
        for _ in range(3):
            g.skip()
        self.assertTrue(g.over)
        self.assertEqual(g.scores,[-sum(SCORES[c] for c in rack) for rack in g.racks])
        with self.assertRaises(Invalid):
            g.skip()

    def test_going_out(self):
        g=self.g
        g.bag.clear()
        g.racks=[list('AT'),list('X')]
        with self.assertRaises(Invalid):
            g.skip([0])
        g.play({95:'A',108:'T'})
        self.assertTrue(g.over)
        self.assertEqual(g.scores,[11,-7])

    def test_six_opponents(self):
        g=self.g
        rack=g.racks[0]
        moves=[evaluate(g.board,choose(g.board,rack,i),rack) for i in range(6)]
        points=[m.points for m in moves]
        self.assertEqual(points,sorted(set(points)))
        self.assertTrue(all(w in COMMON for m in moves[:3] for w in m.words))
        self.assertEqual(points[-1],max(m.points for m,p in options(g.board,rack)))
        self.assertEqual(choose(g.board,[],2),{})

    def test_complete_game_at_every_level(self):
        rng=random.getstate()
        self.addCleanup(random.setstate,rng)
        for rank in range(6):
            random.seed(33+rank)
            g=Match(rank=rank)
            while not g.over and len(g.history)<120:
                rack=g.racks[g.turn]
                p=choose(g.board,rack,rank if g.turn else 2)
                if p:
                    g.play(p)
                else:
                    g.skip(range(min(3,len(g.bag),len(rack))))
                self.assertEqual(Counter(''.join(g.board+g.bag+g.racks[0]+g.racks[1])),Counter(POOL))
            self.assertTrue(g.over)
            self.assertGreater(len(g.history),4)
