"""Compare two builds that search the same tree, by profile samples. Usage: python tests/prof/share.py RUNS DEPTH a.exe b.exe
Runs out/sampler.exe on both in turn and prints the samples per group of functions, scaled so that 'everything else'
(search, move ordering, board, hash: code that is the same in both) is equal. Steadier than timing on a busy PC."""
import bisect, collections, os, re, subprocess, sys, tempfile
R, D, ex = int(sys.argv[1]), sys.argv[2], [os.path.abspath(e) for e in sys.argv[3:5]]
root = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
G = [('accumulator', r'apply_combined|ironfish_update_accumulator|update_accumulator|asm_update|append_|AccumulatorStack|write_indices'),
     ('network', r'Network|propagate|transform|ironfish_network'), ('load', r'leb_128|permute|hash_bytes|read_|interleave|content_hash|streambuf|memcpy')]
if len(sys.argv) > 5: G = [(g, g) for g in sys.argv[5:]] + G
def syms(e):
    s = []; b = 0x140000000
    for l in subprocess.run(['nm', '-C', '--defined-only', e], capture_output=True, text=True).stdout.splitlines():
        p = l.split(' ', 2)
        if len(p) == 3 and p[1] in 'tTwW': s.append((int(p[0], 16), re.sub(r'\(.*', '', p[2].replace('(anonymous namespace)', 'anon'))))
        if len(p) == 3 and p[2] == '__image_base__': b = int(p[0], 16)
    s.sort(); return s, [a for a, _ in s], b
S = {e: syms(e) for e in ex}; C = {e: collections.Counter() for e in ex}; F = {e: collections.Counter() for e in ex}
with tempfile.TemporaryDirectory() as t:
    for i in range(R):
        for e in (ex if i % 2 == 0 else ex[::-1]):
            f = os.path.join(t, 's.txt'); subprocess.run([os.path.join(root, 'out', 'sampler.exe'), f, e, 'bench', '16', '1', D], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            s, ad, b = S[e]
            for l in open(f).read().split()[1:]:
                try: va = b + int(l, 16)
                except ValueError: continue
                j = bisect.bisect_right(ad, va) - 1
                if j < 0 or va - ad[j] >= 1 << 20: continue
                n = s[j][1]; F[e][n[-64:]] += 1
                C[e][next((g for g, r in G if re.search(r, n)), 'everything else')] += 1
r = C[ex[0]]['everything else'] / C[ex[1]]['everything else']
a, b = C[ex[0]], C[ex[1]]; tot = sum(v for k, v in a.items() if k != 'load')
print(f"{'group':18s} {os.path.basename(ex[0]):>12s} {os.path.basename(ex[1]):>12s}   % of the engine saved")
for g in [g for g, _ in G if g != 'load'] + ['everything else']: print(f'{g:18s} {a[g]:12d} {b[g] * r:12.0f}   {100 * (a[g] - b[g] * r) / tot:+.1f}')
if os.environ.get('TOP'):
    for e in ex: print(os.path.basename(e), *[f'\n  {v:5d} {k}' for k, v in F[e].most_common(int(os.environ['TOP']))])
