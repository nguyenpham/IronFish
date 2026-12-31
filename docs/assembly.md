# The assembly in IronFish

## Rules
1. **Same tree.** `bench 16 1 13` must give 2,497,913 nodes after every change, as Stockfish 19.
2. **Every assembly function keeps its C++ twin.** `ironasm=no` builds the twins only. This keeps the port testable and
   makes it possible to follow later Stockfish versions, the point where asmFish got stuck.
3. **Measured, not assumed.** A function stays in assembly only if the whole engine gets faster.
4. Files `src/asm/*.S`, GNU assembler, Intel syntax, no other tool needed.

5. Microsoft x64 calling convention on every system (`ms_abi`), and only the vector registers that a function may
   change freely (zmm0-5, zmm16-31): nothing to save.

## Functions
| File | C++ twin | Idea |
|---|---|---|
| `if_accumulator.S` | `apply_combined`, `apply_combined_psq`, refresh | Whole 1,024 x 16-bit accumulator half at a time in 16 registers. The threat weights are stored biased by 128 and byte-interleaved when the net is loaded, so that no sign extension is needed. |
| `if_threats.S` | `FullThreats::append_changed_indices[_both]` | Feature number with `popcnt(bzhi(attacks, to))` and an 18 KB table in place of a 64 KB one. Prefetches the weight row and also the psqt row. |
| `if_network.S` | transform, `fc_0`, activations, `fc_1`, `fc_2` | One routine from accumulator to score, nothing goes back to memory between the layers. |
| `if_quiets.S` | `MovePicker::score<QUIETS>` | The sum of seven history values stays in registers; moves that give check are returned as a list. |
| `if_rays.S` | `Position::update_piece_threats` | One `vpermb` puts the board in ray order around a square; the nearest piece in all eight directions is one subtraction. |

### What we learned
- `if_rays.S`, first version: one call per square, as the C++. It was **slower** than the C++ (about 1 % of the engine),
  probably because the 64-byte load of the board came right after a store of one square and had to wait for it.
  Now one call handles the whole move and loads the board before the move is made on it: faster than the C++.
- Object files: `network.S` and `network.cpp` would both become `network.o`; hence the prefix `if_`.

## Tests
- `sh tests/build.sh dev` / `cpp` / `pgo`: assembly, C++ twins only, release build.
- `python tests/same.py a.exe b.exe positions.epd COUNT DEPTH`: nodes, score and best line must be equal.
- `python tests/speed.py ROUNDS DEPTH CORE engines...`: CPU cycles per node, engines in turn, start-up subtracted.
- `python tests/pair.py STARTS POSITIONS DEPTH CORE engines...`: the most precise one. All engines live on one core and
  take turns, position by position; every start uses a fresh copy of each file. Repeats within about 1-2 %, even on a PC
  in use. **This one decides.**
- `python tests/cores.py ROUNDS MOVETIME POSITIONS HASH RESULTS engines...`: many threads on different cores; needs a quiet PC.
- `python tests/copies.py COPIES STARTS POSITIONS DEPTH CORE engine`: do identical copies differ, and why.
- `python tests/prof/share.py RUNS DEPTH a.exe b.exe`: where the time goes in two builds, by profile samples. The code
  that is equal in both is the yardstick, so it is less disturbed by other programs. **Do not trust its total**: it once showed 12 % saved
  where the true gain was 1.5 %, because the "equal" code does not take equal time in both builds.

## Results (2026-12-31, version 0.1)
Ryzen 9 9950X3D, Windows 11, `tests/pair.py`, a game running on the same PC. Speed relative to the first line; median and
range over 3 starts, 22 positions, depth 13. Same tree in all.

| build | cores with 3D cache (core 12) | other half (core 28) |
|---|---|---|
| Stockfish 19, GCC 16.2, `profile-build` | 1.000 | 1.000 |
| Stockfish 19, Clang, `profile-build` | 1.011 (0.995-1.020) | 0.999 (0.995-1.004) |
| **IronFish 0.1**, GCC, `profile-build` | **1.033** (1.026-1.045) | **1.016** (1.016-1.037) |
| IronFish 0.1, Clang, `profile-build` | 1.030 (1.026-1.054) | 1.012 (0.999-1.030) |

So IronFish is about **2-3 % faster than Stockfish 19**, in every start of this run. By calculation that is 2-3 Elo at
10+0.1. It is at the low end of our forecast (3-10 %).

### Matches (night of 2026-12-31 to 2027-01-01)
10 s + 0.1 s, 1 thread, 16 MB hash, 10 games at a time, book UHO_4060_v4, both colours per opening; both engines
profile builds of the same compiler.

| match | games | won / drawn / lost | Elo (95 %) |
|---|---|---|---|
| IronFish 0.1 - Stockfish 19 | 1,600 | 434 / 752 / 414 | +4.3 +/- 7.9 |
| IronFish 0.1 - asmFish 10 | 100 | 80 / 19 / 1 | +372 +/- 71 |
| Stockfish 19 - asmFish 10 | 100 | 75 / 25 / 0 | +338 +/- 56 |

* No illegal moves, crashes or time losses: the assembly is sound in real games.
* +4.3 agrees with the 2-3 Elo expected from the speed, but zero is well inside the uncertainty. Showing 2-3 Elo needs
  far more games (see [study.md](study.md), section 6).
* The 34 Elo between the two asmFish rows is noise of 100-game matches, not a difference between the engines.
* One block of 200 games was interrupted because the PC was in use; it was thrown away whole.

### Tried, no gain
| idea | result |
|---|---|
| Fetch the weight rows already in `do_move`, before the hash table is read | **5-6 % slower**: many of them are never needed |
| Prefetch 4 lines of each threat row instead of 1 | 0.99-1.00 |
| `-march=znver5`, `-mtune=znver5 -fno-unroll-loops` | 0.99-1.01 |
| Clang instead of GCC | plain build 4.5 % faster than plain GCC, but equal after profiling |
| Linux calling convention for the hot C++ functions on Windows | 0.99-1.00. So the calling convention alone does not explain asmFish's 20 %, as `study.md` supposed |
| Store the threat rows in order of use, to touch fewer memory pages | not built: counting showed only 4,700 -> 4,200 pages for 90 % of the uses |

A second run (5 starts, 26 positions, fresh profile builds) gave the same picture: IronFish faster by 1.8 % (core 12) and
2.7 % (core 28), in all ten starts.

### The search itself: tested before writing it
The search (about a quarter of the time) is the one big part still in C++. Before writing it by hand we tested what
that could bring:

| idea | result |
|---|---|
| Ask for the hash table entry as soon as a move is picked, before the legality and pruning tests | 0.98-0.99, with 16 and 256 MB of hash |
| Blockers, pinners and check squares of both kings in assembly, without any branch (branch `king-info`) | 1.00 / 0.99. Exact, but no gain |
| Longer training run for the profile (`bench 64 1 17`) | 1.01 / 1.01, within the noise |
| Profile build with `-march=znver5` | 1.00 / 1.00 |

**Decision: the search stays in C++.** Code of the search type gained nothing when rewritten, so there is no sign that the
whole of it would. A likely reason, not proven: this CPU predicts the branches of the compiled code well and runs ahead,
while code without branches must wait for each result in turn.

### Choosing the cores (2027-01-01)
Stockfish leaves the choice of cores to Windows. On this CPU (two halves of 8 cores, 96 MB and 32 MB of L3 cache, two logical
CPUs per core) that is expensive. `tests/cores.py`, quiet PC, 256 MB hash, nodes per second, speed against "free" =
Windows chooses; median of 3 rounds:

| threads | cores | IronFish 0.1, 6 s searches | IronFish 0.1, 2.5 s | Stockfish 19, 2.5 s |
|---|---|---|---|---|
| 2 | cache half, one thread per core | 1.23 | 1.12 | 1.21 |
| 4 | cache half, one thread per core | 1.40 | 1.33 | 1.33 |
| 8 | cache half, one thread per core | 1.40 | 1.41 | 1.47 |
| 8 | all 16 cores, one thread per core | 1.17 | | |
| 16 | all 16 cores, one thread per core | 1.17 | 1.22 | 1.20 |

With 0.5 s searches: one thread gains 1-3 % at most; the half with the small cache is as good as the other (within 4 %); 16 threads on
one half of the CPU are no better than free. So the point is **not the big cache, but one thread per physical core** and, up to 8
threads, staying in one half.

**Built in** (`NumaConfig::fast_cores` in `src/numa.h`, called from `Engine::resize_threads`): with `NumaPolicy` on
`auto` and 2 or more threads, the threads get one logical CPU of each core, from as few L3 caches as possible, the largest first. It
uses Windows 11's CPU sets as Stockfish does for NUMA nodes. It does nothing with one thread (many engines in a tournament would
crowd on the same cores), with more threads than cores, when the user restricted the process to some CPUs, with
cores of different kinds, with more than 64 logical CPUs, and on other systems.

| threads | new / IronFish 0.1 | new / Stockfish 19, both default | new / Stockfish 19, both on the same cores |
|---|---|---|---|
| 2 | 1.12 (1.10-1.23) | 1.19 (1.17-1.36) | 0.97 (0.95-1.05) |
| 4 | 1.27 (1.25-1.41) | 1.36 (1.27-1.42) | 1.01 (1.00-1.05) |
| 8 | 1.37 (1.34-1.57) | 1.48 (1.45-1.51) | 1.02 (1.02-1.04) |
| 16 | 1.22 (1.17-1.25) | 1.26 (1.21-1.27) | 1.01 (1.00-1.01) |

- The last column is the fair comparison of the engines: the gain by choosing cores is open to Stockfish too, by setting `NumaPolicy`.
- **Two engines thinking at the same time** take the same cores. Together, against version 0.1: 2 x 4 threads 1.35, but 2 x 8 threads
  **0.75**. For such use: `NumaPolicy none`.
- Not measured: beside other heavy programs, other CPUs, and the gain in Elo. Speed with many threads turns into strength only partly.
- One thread: the search is unchanged, 2,497,913 nodes, also after switching from 8 threads back to 1.

### Why identical copies of the program differ in speed (2027-01-01)
`tests/copies.py` starts byte-identical copies again and again, taking turns on one core.

- About **one copy in seven is 1-4 % slow** (9 of 64 were more than 1 % behind), on both halves of the CPU, and stays so in every start (repeats within
  0.2-0.3 %). Stockfish 19 has it too.
- It is not the address in memory: with a fixed load address the slow copies are still there.
- It is **the physical memory that holds the program's code**. When a process gets a fresh private copy of its code pages
  (`PRIVATE=.text`), the twin of a slow file runs at full speed, and the luck changes from start to start instead of from file
  to file. We suppose that unlucky pages push each other out of the L2 cache; that is not proven.
- **Nothing to gain**: fresh pages are unlucky as well now and then; on average 0.1 % (8 runs, 48 copies). Not built in. If a program file
  seems slow, copy it. For measurements: several fresh copies, as `tests/pair.py` does.
- A trap found on the way: two processes of the same file share the network's memory, and the one started second was about 4 % slower in
  short tests. Probably it still has to map the pages while searching.

### More ideas tried (2027-01-01), no gain
One thread, `tests/pair.py`, cores 12 / 28, against the release build; the same tree in all.

| idea | result |
|---|---|
| Smaller code: `-O2` in place of `-O3 -funroll-loops` | **0.93 / 0.92**; the code is only 3 % smaller |
| `-O2 -funroll-loops` | 0.97 / 0.96 |
| `-O3` without loop unrolling | 1.01 / 1.00 |
| `-fipa-pta` | 1.01 / 0.99 |
| Functions on 64 bytes, loops on 32 | 1.01 / 0.99 |
| More inlining | 0.99 / 1.00 |
| The same build made again (shows the noise) | 1.00 / 1.00 |
| Skip in-between accumulators | not built, see below |

**In-between accumulators.** When a position is evaluated and the ones before it were not, Stockfish computes every accumulator on
the way. A copy of the engine with counters (`bench 16 1 13`; at depth 17 the same picture) shows 2.2 million updates, 528,000 of them
in-between ones, and only 36 % of these are ever used again. One step could go over them and also save the rows that one move adds and the next one
removes. That saves about 4 weight rows each time, but costs 8 or more whenever the skipped result is needed after all.
Reuse is 27-48 % at every distance, so distance does not tell which ones to skip. By this count at most 0.5 % of the
whole engine; not worth the code.

### Why not more
The profile is flat. The largest single stalls are reads of the hash table, which wait for memory. Stockfish's NNUE code
is already written with AVX-512 intrinsics, and profiling (PGO) already does for its search part of what assembly would.
