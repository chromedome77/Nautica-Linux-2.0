"""Validate the shipped boards with an independent row-wise solver and test game rules."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
from datetime import date, timedelta
import sys

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Tools"))
from make_levels import solutions
from puzzles import Game, Book, PACK, LEVELS


class Puzzles(TestCase):
    def test_connected_regions_and_unique_solutions(self):
        boards = PACK["daily"] + PACK["levels"]
        self.assertEqual(len({grid for grid,_ in boards}), 366+64)
        for grid, answer in boards:
            n = len(answer)
            with self.subTest(board=grid):
                self.assertEqual(len(grid), n*n)
                self.assertEqual(solutions(grid,n), [tuple(map(int,answer))])
                for color in range(n):
                    cells = {divmod(i,n) for i,tile in enumerate(grid) if tile == str(color)}
                    stack = [cells.pop()]
                    while stack:
                        y,x = stack.pop()
                        for cell in ((y-1,x),(y+1,x),(y,x-1),(y,x+1)):
                            if cell in cells:
                                stack.append(cell)
                                cells.remove(cell)
                    self.assertFalse(cells)

    def test_hints_marks_and_never_cross_out_a_cat(self):
        for key in range(1,LEVELS+1):
            game = Game(key)
            while not game.won:
                self.assertFalse(game.solution & game.blocked())
                count = len(game.cats)
                self.assertIn(game.hint(),game.solution)
                self.assertEqual(count+1,len(game.cats))
            self.assertIsNone(game.hint())
            self.assertFalse(game.mark({0},True))
            self.assertFalse(game.undo())

    def test_marks_as_a_group(self):
        game = Game(1)
        game.mark(set(range(36)),True)
        self.assertEqual(len(game.marks),34)
        game.place(0)
        self.assertNotIn(0,game.marks)
        game.undo()
        self.assertIn(0,game.marks)
        game.undo()
        self.assertFalse(game.marks)
        self.assertEqual(game.cats,game.clues)

    def test_wrong_guess_counts_once(self):
        game = Game(1)
        game.place(1)
        game.place(1)
        self.assertEqual(game.lives,2)
        game.place(2)
        game.place(3)
        self.assertTrue(game.lost)
        self.assertIsNone(game.hint())
        self.assertIsNone(game.place(0))
        self.assertEqual(Game(1,game.dump()).errors,game.errors)

    def test_daily_is_repeatable(self):
        day = date(2026,1,1)
        games = [Game((day+timedelta(days=n)).isoformat()) for n in range(366)]
        self.assertEqual(len({game.tiles for game in games}),366)
        self.assertEqual(games[0].tiles, Game(day.isoformat()).tiles)

    def test_progress_by_level(self):
        with TemporaryDirectory() as directory:
            path = Path(directory)/"games.json"
            path.write_text("{")
            book = Book(path)
            book.current.place(0)
            book.current.seconds = 30
            book.save()
            book.choose(2)
            book.current.seconds = 52
            while not book.current.won:
                book.current.hint()
            book.save()
            saved = Book(path)
            self.assertTrue(saved.current.won)
            self.assertEqual(saved.records["2"],52)
            first = saved.choose(1)
            self.assertEqual(first.seconds,30)
            self.assertTrue(first.undo())
            self.assertEqual(len(first.cats),2)
