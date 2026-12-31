"""Do byte-identical copies of an exe run at different speeds, and does it belong to the file or to the start?
python tests/copies.py COPIES STARTS POSITIONS DEPTH CORE a.exe [b.exe ...]
Each exe is copied COPIES times; the copies stay for the whole run and every one is started STARTS times. In a start all
copies of one exe live on one core and take turns, position by position (as in pair.py). Prints for each copy its address in memory and
its speed per start, relative to the mean of all copies in that start. A difference that belongs to the file shows in
every start of that copy. The last line splits the spread: between copies, and between starts of one copy.
With PRIVATE=.text (or other sections, with commas) every copy runs twice side by side: as it is, and with these sections
moved to fresh private memory (every page is written with its own bytes, so Windows gives the process its own page)."""
import ctypes, os, re, shutil, statistics as st, struct, subprocess, sys, tempfile
K, S, N, D, core = map(int, sys.argv[1:6]); ex = [os.path.abspath(e) for e in sys.argv[6:]]
k = ctypes.windll.kernel32; ps = ctypes.windll.psapi
k.SetProcessAffinityMask.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
k.QueryProcessCycleTime.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_uint64)]
ps.EnumProcessModules.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_uint32, ctypes.c_void_p]
PRIV = [x for x in os.environ.get('PRIVATE', '').split(',') if x]
def privatise(p, e):
    b = open(e, 'rb').read(4096); u = lambda f, o: struct.unpack_from(f, b, o)[0]; h = u('<I', 60); o = h + 24 + u('<H', h + 20)
    A = ctypes.c_void_p; Z = ctypes.c_size_t; H = int(p._handle); old = ctypes.c_uint32(); n = 0
    k.VirtualProtectEx.argtypes = [A, A, Z, ctypes.c_uint32, A]; k.ReadProcessMemory.argtypes = k.WriteProcessMemory.argtypes = [A, A, A, Z, A]
    for i in range(u('<H', h + 6)):
        if b[o + 40 * i:o + 40 * i + 8].rstrip(b'\0').decode() not in PRIV: continue
        size, va = u('<I', o + 40 * i + 8), base(p) + u('<I', o + 40 * i + 12); buf = ctypes.create_string_buffer(size)
        ok = k.ReadProcessMemory(H, va, buf, size, None) and k.VirtualProtectEx(H, va, size, 0x80, ctypes.byref(old))
        ok = ok and k.WriteProcessMemory(H, va, buf, size, None) and k.VirtualProtectEx(H, va, size, old.value, ctypes.byref(old))
        if not ok: sys.exit(f'private copy failed, error {k.GetLastError()}')
        n += 1
    if n != len(PRIV): sys.exit('section not found')
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fens = re.findall(r'^\s*"([^"]* [wb] [^"]*)"', open(os.path.join(root, 'src', 'benchmark.cpp')).read(), re.M)
fens = [f for f in fens if 'moves' not in f][:N]
def cyc(p):
    c = ctypes.c_uint64(); k.QueryProcessCycleTime(int(p._handle), ctypes.byref(c)); return c.value
def base(p):
    m = (ctypes.c_void_p * 1)(); n = ctypes.c_uint32(); ps.EnumProcessModules(int(p._handle), m, 8, ctypes.byref(n)); return m[0] or 0
def go(p, f):
    a = cyc(p); p.stdin.write(f'position fen {f}\ngo depth {D}\n'); p.stdin.flush()
    for l in p.stdout:
        if l.startswith('bestmove'): return cyc(p) - a
    sys.exit('engine ended')
for e in ex:
    tmp = tempfile.mkdtemp(); fs = []; M = 2 if PRIV else 1; L = K * M; V = [[] for _ in range(L)]; B = [set() for _ in range(L)]
    for c in range(K): fs.append(os.path.join(tmp, f'c{c}.exe')); shutil.copyfile(e, fs[-1])
    # the twin runs through a hard link: same file in memory, but another path, so it does not share the network's memory
    if PRIV:
        for c in range(K): fs.append(os.path.join(tmp, f't{c}.exe')); os.link(fs[c], fs[-1])
    for s in range(S):
        P = []
        for i in range(L):
            c = (i + s) % L   # c >= K: the twin of c - K, with private sections
            p = subprocess.Popen([fs[c]], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, creationflags=0x4000)
            k.SetProcessAffinityMask(int(p._handle), 1 << core); p.stdin.write('isready\n'); p.stdin.flush()
            while 'readyok' not in p.stdout.readline(): pass
            if c >= K: privatise(p, e)
            B[c].add(base(p)); P.append((c, p))
        P = [p for _, p in sorted(P, key=lambda x: x[0])]; T = [[] for _ in P]
        for i, f in enumerate(fens):
            for j in range(L): x = (i + s + j) % L; T[x].append(go(P[x], f))
        for p in P: p.stdin.write('quit\n'); p.stdin.flush(); p.wait()
        for x in range(L):   # median over positions of (mean of all copies / this copy)
            V[x].append(st.median(st.median(T[y][i] for y in range(L)) / T[x][i] for i in range(len(fens))))
    shutil.rmtree(tmp, ignore_errors=True)
    print(f'{os.path.basename(e)}: {K} copies, {S} starts, core {core}')
    for m in range(M):
        W = V[m * K:m * K + K]
        if M > 1: print('  private ' + ','.join(PRIV) if m else '  as it is', f': mean speed {st.mean(st.mean(v) for v in W):.4f}, slowest {min(st.mean(v) for v in W):.3f}')
        for x in range(K): print(f'  copy {x} at {"/".join(f"{b:x}" for b in B[m * K + x])}: median {st.median(W[x]):.3f}  starts ' + ' '.join(f'{v:.3f}' for v in W[x]))
        w = st.mean(st.variance(v) for v in W); b = max(0, st.variance([st.mean(v) for v in W]) - w / S)
        print(f'  spread (standard deviation): between copies {100*b**.5:.1f} %, between starts of one copy {100*w**.5:.1f} %', flush=True)
