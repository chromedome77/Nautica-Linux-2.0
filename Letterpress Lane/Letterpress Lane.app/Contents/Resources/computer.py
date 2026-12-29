"""Local opponent. A sorted dictionary prunes illegal plays before the shared scoring step."""
from functools import lru_cache
from bisect import bisect_left
from collections import Counter
from game import SIZE,CELLS,WORDS,COMMON,Invalid,SCORES,evaluate,step


@lru_cache(maxsize=1)
def vocabulary():
    return sorted(WORDS)


@lru_cache(maxsize=32768)
def prefix_exists(prefix):
    words=vocabulary()
    i=bisect_left(words,prefix)
    return i<len(words) and words[i].startswith(prefix)


def restriction(board,i,d):
    before,after='',''
    j=step(i,-d)
    while j>=0 and board[j]:
        before=board[j]+before
        j=step(j,-d)
    j=step(i,d)
    while j>=0 and board[j]:
        after+=board[j]
        j=step(j,d)
    if before or after:
        return {c for c in SCORES if before+c+after in WORDS}
    return None


def options(board,rack):
    """Extend straight lines along each axis with only letters from the computer rack."""
    stock=Counter(rack)
    seen=set()
    placed={}
    anchors={i for i in range(CELLS) if not board[i] and
             any(board[j] for d in (1,-1,SIZE,-SIZE) if (j:=step(i,d))>=0)}
    for axis in (1,SIZE):
        cross={i:restriction(board,i,SIZE if axis==1 else 1) for i in anchors}
        def extend(i,prefix,connected):
            if connected and prefix in WORDS and (i<0 or not board[i]):
                key=tuple(placed.items())
                if key not in seen:
                    seen.add(key)
                    try:
                        move=evaluate(board,placed,rack)
                    except Invalid:
                        pass
                    else:
                        yield move,dict(placed)
            if i<0:
                return
            nxt=step(i,axis)
            if board[i]:
                if prefix_exists(prefix+board[i]):
                    yield from extend(nxt,prefix+board[i],connected)
                return
            allowed=cross.get(i)
            for letter,n in stock.items():
                if n and (allowed is None or letter in allowed) and prefix_exists(prefix+letter):
                    stock[letter]-=1
                    placed[i]=letter
                    yield from extend(nxt,prefix+letter,connected or i in anchors)
                    del placed[i]
                    stock[letter]+=1

        starts=set()
        for anchor in anchors:
            j=anchor
            available=len(rack)
            while j>=0:
                if not board[j]:
                    available-=1
                if available<0:
                    break
                prior=step(j,-axis)
                if prior<0 or not board[prior]:
                    starts.add(j)
                j=prior
        for start in sorted(starts):
            yield from extend(start,"",False)


def choose(board,rack,rank):
    plays=list(options(board,rack))
    if not plays:
        return {}
    # Wider vocabulary, higher score targets, and increasing use of cross words.
    max_length=(3,4,5,6,8,SIZE)[rank]
    shortlist=[(m,p) for m,p in plays if max(map(len,m.words))<=max_length]
    if not shortlist:
        shortlist=plays
    if rank < 3:
        familiar=[(m,p) for m,p in shortlist if all(w in COMMON for w in m.words)]
        if familiar:
            shortlist=familiar
    shortlist.sort(key=lambda pair:(pair[0].points,len(pair[0].words),len(pair[1]),pair[0].text))
    target=(.27,.59,.81,.93,.985,1)[rank]
    return shortlist[round((len(shortlist)-1)*target)][1]
