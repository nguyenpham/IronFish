"""Speed of builds that search the same tree, for a PC that is not quiet: python tests/pair.py STARTS POSITIONS DEPTH CORE a.exe b.exe...
All engines live at the same time on one core and take turns, position by position (about 50 ms each), so that slow changes
of the clock or of other programs' load hit all alike. The time is the process's CPU cycles during the search only: loading
does not count. Every start uses a fresh copy of every exe file: a copy can be 3-4 % slower than an identical one for as long as it is in
the file cache (we think: which physical pages it got), so one file per build proves nothing. The order rotates.
Result: speed against the first engine = median over starts of (sum of the cycles, each position's ratio trimmed), with the range."""
import ctypes, os, re, shutil, statistics as st, subprocess, sys, tempfile
S, N, D, core = map(int, sys.argv[1:5]); ex = [os.path.abspath(e) for e in sys.argv[5:]]
k = ctypes.windll.kernel32; k.SetProcessAffinityMask.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
k.QueryProcessCycleTime.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint64)]
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fens = re.findall(r'^\s*"([^"]* [wb] [^"]*)"', open(os.path.join(root, 'src', 'benchmark.cpp')).read(), re.M)
fens = [f for f in fens if 'moves' not in f][:N]
def cyc(p):
    c = ctypes.c_uint64(); k.QueryProcessCycleTime(int(p._handle), ctypes.byref(c)); return c.value
def go(p, f):
    a = cyc(p); p.stdin.write(f'position fen {f}\ngo depth {D}\n'); p.stdin.flush(); n = 0
    for l in p.stdout:
        m = re.search(r' nodes (\d+)', l); n = int(m[1]) if m else n
        if l.startswith('bestmove'): return cyc(p) - a, n
    sys.exit('engine ended')
R = [[] for _ in ex]; C = [[] for _ in ex]
for s in range(S):
    P = []; tmp = tempfile.mkdtemp()
    for x, e in enumerate(ex):
        c = os.path.join(tmp, f"e{x}.exe"); shutil.copyfile(e, c)
        p = subprocess.Popen([c], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, creationflags=0x4000); k.SetProcessAffinityMask(int(p._handle), 1 << core)
        p.stdin.write(f'setoption name Hash value {os.environ.get("HASH", 16)}\nisready\n'); p.stdin.flush()
        while 'readyok' not in p.stdout.readline(): pass
        P.append(p)
    T = [[] for _ in ex]; nodes = 0
    for i, f in enumerate(fens):
        o = [(i + s + j) % len(ex) for j in range(len(ex))]; ns = set()
        for j in o: c, n = go(P[j], f); T[j].append(c); ns.add(n)
        if len(ns) != 1: sys.exit(f'different trees: {f} {ns}')
        nodes += n
    for p in P: p.stdin.write('quit\n'); p.stdin.flush(); p.wait()
    shutil.rmtree(tmp, ignore_errors=True)
    for j in range(len(ex)):
        r = sorted((T[0][i] / T[j][i], T[0][i]) for i in range(len(fens))); r = r[len(r) // 8: len(r) - len(r) // 8]
        R[j].append(sum(w for _, w in r) / sum(w / q for q, w in r)); C[j].append(sum(T[j]) / nodes)
print(f'core {core}, {S} starts, {len(fens)} positions, depth {D}, {nodes} nodes each')
for j, e in enumerate(ex): print(f'  {os.path.basename(e):22s} speed {st.median(R[j]):.3f} ({min(R[j]):.3f}-{max(R[j]):.3f})  cycles/node {st.median(C[j]):.0f}')
