"""Two builds must search the same tree: python tests/same.py a.exe b.exe positions.epd COUNT DEPTH [SEED]
Compares nodes, score and best line of every position (hash kept between positions, so an early difference spreads)."""
import os, random, re, subprocess, sys
a, b, book, n, depth = sys.argv[1:4] + [int(sys.argv[4]), int(sys.argv[5])]
a, b = os.path.abspath(a), os.path.abspath(b)
random.seed(int(sys.argv[6]) if len(sys.argv) > 6 else 1)
fens = []; lines = [l for l in open(book) if l.strip() and l[0] != '#']
for l in random.sample(lines, min(n, len(lines))):
    f = l.split(';')[0].split(' bm ')[0].split(); fens.append(' '.join(f[:4] + (f[4:6] if len(f) >= 6 and f[4].isdigit() else ['0', '1'])))
def run(e):
    """Stockfish ends the program at a position that it does not accept: then note its message and start again"""
    def start():
        p = subprocess.Popen([e], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
        p.stdin.write('setoption name Hash value 16\n'); return p
    p = start(); r = []
    for f in fens:
        p.stdin.write(f'position fen {f}\ngo depth {depth}\n'); p.stdin.flush(); last = text = ''
        for l in p.stdout:
            text = l.strip() or text
            if l.startswith('bestmove'): r.append(last + '|' + text); break
            if ' pv ' in l: last = re.sub(r' (nps|time|hashfull) \d+', '', text)
        else: r.append(f'EXIT {p.wait()} {text}'); p = start()
    p.stdin.write('quit\n'); p.stdin.flush(); p.wait(); return r
from concurrent.futures import ThreadPoolExecutor
with ThreadPoolExecutor(2) as t: x, y = t.map(run, [a, b])
bad = [i for i in range(len(fens)) if x[i] != y[i]]
nodes = sum(int(re.search(r' nodes (\d+)', l)[1]) for l in x if ' nodes ' in l)
print(f'{len(fens)} positions, depth {depth}, {nodes} nodes: ' + ('SAME' if not bad else f'{len(bad)} DIFFERENT, first: {fens[bad[0]]}\n  {x[bad[0]]}\n  {y[bad[0]]}'))
ends = [(f, l) for f, l in zip(fens, x) if l.startswith('EXIT')]
if ends: print(f'{len(ends)} not accepted, e.g. {ends[0][0]}: {ends[0][1]}')
sys.exit(bool(bad))
