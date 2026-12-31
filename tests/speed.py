"""Speed of UCI engines that search the same tree. Usage: python tests/speed.py ROUNDS DEPTH CORE engine1 engine2 ...

Each measurement is a fresh process pinned to one core (CORE = logical CPU number, -1 = not pinned): 'bench 16 1 DEPTH'
minus 'bench 16 1 1', in CPU cycles per node (Windows QueryProcessCycleTime), so start-up and network loading do not
count. Engines run in turn, the order reversed every other round, Below Normal priority. The speed is the median over
the rounds of (cycles of engine 1 / cycles of this engine) in the same round. Every engine file is copied to a second
file and both are measured in turn: on some PCs one file can run slower than an identical copy (page placement)."""
import ctypes, os, re, shutil, statistics, subprocess, sys, tempfile
from ctypes import wintypes
R, D, CORE = int(sys.argv[1]), sys.argv[2], int(sys.argv[3]); ex = [os.path.abspath(e) for e in sys.argv[4:]]
k = ctypes.WinDLL('kernel32')
def run(e, d):
    p = subprocess.Popen([e], cwd=os.path.dirname(e), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, creationflags=0x4000)
    h = wintypes.HANDLE(int(p._handle))
    if CORE >= 0: k.SetProcessAffinityMask(h, ctypes.c_size_t(1 << CORE))
    out, _ = p.communicate(f'bench 16 1 {d}\nquit\n'); c = ctypes.c_ulonglong(); k.QueryProcessCycleTime(h, ctypes.byref(c))
    return int(re.findall(r'Nodes searched\s*:\s*(\d+)', out)[-1]), c.value
with tempfile.TemporaryDirectory() as t:
    two = {e: [e, shutil.copy(e, os.path.join(t, f'{i}.exe'))] for i, e in enumerate(ex)}
    r = {e: [] for e in ex}; n = {}
    for i in range(R):
        for e in (ex if i % 2 == 0 else ex[::-1]):
            f = two[e][i // 2 % 2]; n1, c1 = run(f, 1); n[e], c = run(f, D); r[e].append((c - c1) / (n[e] - n1))
    for e in ex:
        q = [a / b for a, b in zip(r[ex[0]], r[e])]
        print(f'{os.path.basename(e):22s} nodes {n[e]:9d}  cycles/node median {statistics.median(r[e]):7.1f} best {min(r[e]):7.1f}  speed {statistics.median(q):.3f}  ({min(q):.3f}-{max(q):.3f})  best/best {min(r[ex[0]]) / min(r[e]):.3f}')
