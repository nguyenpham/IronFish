"""Which cores for how many threads? python tests/cores.py ROUNDS MOVETIME_MS POSITIONS HASH RESULTS.jsonl a.exe [b.exe ...]
For a CPU with two halves of 8 cores, logical CPUs 0-15 (3D cache) and 16-31, two logical CPUs per core. Nodes per second at a fixed time
per position, with an empty hash table for each. Needs a quiet PC. The engine inherits the core mask, so it sees it from its first instruction.
Every round runs every engine with every choice of cores, in turned order; results are added to RESULTS, so runs can be
split. RESULTS alone (python tests/cores.py RESULTS.jsonl) prints the table: median over the rounds."""
import ctypes, json, os, re, statistics as st, subprocess, sys
V1, V2, F1, F2 = 0x5555, 0xffff, 0x55550000, 0xffff0000; ALL = 0xffffffff
C = [(t, n, m) for t in (1, 2, 4, 8) for n, m in (('free', ALL), ('cache half', V1), ('other half', F1), ('all, 1 per core', V1 | F1))] + \
    [(16, 'free', ALL), (16, 'cache half', V2), (16, 'other half', F2), (16, 'all, 1 per core', V1 | F1)]
if os.environ.get('ONLY'):   # e.g. ONLY="2 free;2 cache half;8 free"
    C = [c for c in C if f'{c[0]} {c[1]}' in os.environ['ONLY'].split(';')]
def table(f):
    R = [json.loads(l) for l in open(f)]; ex = list(dict.fromkeys(r['e'] for r in R))
    print('threads  cores            ' + ''.join(f'{e:>24s}' for e in ex) + f'   {ex[0]}/{ex[-1]}')
    for t, n, _ in C:
        v = {e: {r['r']: r['nps'] for r in R if (r['e'], r['t'], r['c']) == (e, t, n)} for e in ex}
        if not v[ex[0]]: continue
        base = {e: {r['r']: r['nps'] for r in R if (r['e'], r['t'], r['c']) == (e, t, 'free')} for e in ex}
        s = f'{t:7d}  {n:16s}'
        for e in ex:
            q = [v[e][r] / base[e][r] for r in v[e] if r in base[e]]
            s += f'{st.median(v[e].values()) / 1e6:9.2f} M {st.median(q):5.3f} of free'
        q = [v[ex[0]][r] / v[ex[-1]][r] for r in v[ex[0]] if r in v[ex[-1]]]
        print(s + f'   {st.median(q):.3f} ({min(q):.3f}-{max(q):.3f}, {len(q)} rounds)')
if len(sys.argv) == 2: table(sys.argv[1]); sys.exit()
S, MT, N, H = map(int, sys.argv[1:5]); out = sys.argv[5]; ex = [os.path.abspath(e) for e in sys.argv[6:]]
k = ctypes.windll.kernel32; k.SetProcessAffinityMask.argtypes = [ctypes.c_void_p, ctypes.c_uint64]; k.GetCurrentProcess.restype = ctypes.c_void_p
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fens = re.findall(r'^\s*"([^"]* [wb] [^"]*)"', open(os.path.join(root, 'src', 'benchmark.cpp')).read(), re.M)
fens = [f for f in fens if 'moves' not in f][2:2 + N]
start = 1 + max([json.loads(l)['r'] for l in open(out)] if os.path.exists(out) else [-1])
jobs = [(e, c) for c in C for e in ex]
for r in range(start, start + S):
    J = jobs[r * 7 % len(jobs):] + jobs[:r * 7 % len(jobs)]; J = J if r % 2 == 0 else J[::-1]
    for e, (t, n, m) in J:
        if not k.SetProcessAffinityMask(k.GetCurrentProcess(), m): sys.exit('mask refused')
        p = subprocess.Popen([e], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, creationflags=0x20)
        def ask(s, w):
            p.stdin.write(s + '\n'); p.stdin.flush(); last = ''
            for l in p.stdout:
                if l.startswith(w): return last
                if ' nodes ' in l: last = l
            sys.exit('engine ended')
        ask(f'setoption name Threads value {t}\nsetoption name Hash value {H}\nisready', 'readyok'); nodes = ms = 0
        for f in fens:
            ask('ucinewgame\nisready', 'readyok'); l = ask(f'position fen {f}\ngo movetime {MT}', 'bestmove')
            nodes += int(re.search(r' nodes (\d+)', l)[1]); ms += int(re.search(r' time (\d+)', l)[1])
        p.stdin.write('quit\n'); p.stdin.flush(); p.wait()
        with open(out, 'a') as o: o.write(json.dumps(dict(r=r, e=os.path.basename(e)[:-4], t=t, c=n, nps=nodes * 1000 / ms)) + '\n')
k.SetProcessAffinityMask(k.GetCurrentProcess(), ALL); table(out)
