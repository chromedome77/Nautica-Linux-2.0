"""Reproduce the offline puzzle pack. The game never has to generate a puzzle at launch."""
from pathlib import Path
import json
from functools import lru_cache
import random


def solutions(tiles, n, limit=2):
    """Search row by row, stopping at the second solution."""
    answers = []
    def visit(row, cols, colors, chosen):
        if row == n:
            answers.append(tuple(chosen))
            return
        for col in range(n):
            if cols & (1 << col) or (row and abs(col - chosen[-1]) <= 1):
                continue
            color = 1 << int(tiles[n * row + col])
            if colors & color:
                continue
            visit(row + 1, cols | 1 << col, colors | color, chosen + [col])
            if len(answers) >= limit:
                return
    visit(0, 0, 0, [])
    return answers


@lru_cache(None)
def conflicts(n):
    masks = []
    for i in range(n*n):
        r,c = divmod(i,n)
        masks.append(sum(1 << j for j in range(n*n) if j//n == r or j%n == c or
                         (abs(j//n-r) == 1 and abs(j%n-c) == 1)))
    return masks


def unique(grid, n):
    """Enumerate by smallest remaining color group, respecting adjacency via bit masks."""
    blocked = conflicts(n)
    groups = [0]*n
    for i, k in enumerate(grid):
        groups[int(k)] |= 1 << i
    groups.sort(key=int.bit_count)
    def count(step, forbidden):
        if step == n:
            return 1
        spots = groups[step] & ~forbidden
        found = 0
        while spots and found < 2:
            spot = spots & -spots
            spots ^= spot
            found += count(step+1, forbidden | blocked[spot.bit_length()-1])
        return found
    return count(0,0) == 1


def grow(rng, n):
    # Seed connected regions with a legal arrangement, then grow them along their edges.
    columns = list(range(n))
    while True:
        rng.shuffle(columns)
        if all(abs(a-b) > 1 for a, b in zip(columns, columns[1:])):
            break
    seeds = [r*n+c for r, c in enumerate(columns)]
    rng.shuffle(seeds)
    grid = [-1]*(n*n)
    edges = []
    def claim(i, k):
        grid[i] = k
        r, c = divmod(i, n)
        for rr, cc in ((r-1,c),(r+1,c),(r,c-1),(r,c+1)):
            j = rr*n+cc
            if 0 <= rr < n and 0 <= cc < n and grid[j] < 0:
                edges.append((j,k))
    for k, i in enumerate(seeds):
        claim(i, k)
    while edges:
        p = rng.randrange(len(edges))
        i, k = edges[p]
        edges[p] = edges[-1]
        edges.pop()
        if grid[i] < 0:
            claim(i,k)
    return ''.join(map(str,grid)), tuple(columns)


def pack(n, total, rng):
    puzzles = []
    seen = set()
    while len(puzzles) < total:
        grid, columns = grow(rng, n)
        sizes = sorted(grid.count(str(i)) for i in range(n))
        if sizes[-1] > n*2+3+(5 if n>6 else 0) or sizes[1 if n<=6 else 2] == 1 or (n == 6 and sizes[0] == 1):
            continue
        if grid in seen or not unique(grid,n):
            continue
        seen.add(grid)
        puzzles.append((sizes[:3],grid,''.join(map(str,columns))))
    # Small regions are a good starting clue on the first few levels of a size.
    return [[board,answer] for _,board,answer in sorted(puzzles)]


def main():
    rng = random.Random(17421)
    levels, daily = [], []
    for n in (6,7,8,9):
        group = pack(n, 16 + (183 if n in (7,8) else 0), rng)
        if n in (7,8):
            selection = sorted(rng.sample(range(len(group)), 16))
            levels.extend(group[i] for i in selection)
            others = [p for i,p in enumerate(group) if i not in selection]
            rng.shuffle(others)
            daily.extend(others)
        else:
            levels.extend(group)
        print(n, len(group), flush=True)
    levels.insert(0, levels.pop(14))
    daily = [board for pair in zip(daily[:183],daily[183:]) for board in pair]
    root = Path(__file__).resolve().parents[1] / 'Pawprint.app/Contents/Resources'
    (root/'puzzles.json').write_text(json.dumps({'levels':levels, 'daily':daily},indent=1)+'\n')


if __name__ == '__main__':
    main()
