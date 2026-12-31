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

### Why not more
The profile is flat. The largest single stalls are reads of the hash table, which wait for memory. Stockfish's NNUE code
is already written with AVX-512 intrinsics, and profiling (PGO) already does for its search part of what assembly would.
