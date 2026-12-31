# asmFish, and what assembly can give Stockfish 19

Written 2026-12-31, before IronFish had any assembly. PC: Ryzen 9 9950X3D, Windows 11, GCC 16.2.
The figures of section 3 were measured again in the quiet night that followed, and a match was added.

## 1. Short answer
* asmFish did stop in 2019 for lack of time, and it really was faster: about 1.2x Stockfish 10, even against
  today's compilers.
* The same gain is not available on Stockfish 19. Forecast: 1.03x-1.10x, about 3-11 Elo at 10+0.1.
* Do not update asmFish. Start from Stockfish 19 and replace it function by function, with the same node count after
  every step.

## 2. What happened to asmFish
| date | event | source |
|---|---|---|
| June 2016 | first release, by Mohammed Li (tthsqe12), x86-64 | chessprogramming.org |
| Oct 2018 | the "upcoming repetition" patch of May 2018 has held up the main repository for months | issue #218 |
| 7 Aug 2019 | "asmFish 10", last commit on master; the shipped binary has Stockfish 10's bench | git, measured here |
| 2020 | Stockfish gets NNUE; asmFish never does | |
| Mar 2022 | a maintainer had no time for it for two years, nor did the other two contributors | issue #229 |
| May 2022 | the author: "Let's let it rest in peace" | issue #230 |
| 23 Dec 2026 | lantonov pushes 10 commits to the branch `update-from-stockfish-master`: patches of 2019, x86 and ARM | git |

So "stopped because of the effort" is right in substance: the maintainers give lack of time as the reason, and the
progress reports show single patches taking months. "Did not continue" was right until last week. The new branch is
still the hand-written evaluation of 2019, without NNUE, 2,782 commits behind sf_19 counted from sf_10.

Published gains, none checked by us: 10-16 % (Milos, Nov 2016, AMD), 16 % against GCC 7 (CounterPly), 25-30 % (syzygy,
Nov 2017), "around +20 Elo" (Ipmanchess), +45 Elo (PaulieD, 3000 games at 20"+0.2" on a laptop, Nov 2016). One match
of 100 long games went 15:6 to Stockfish (S. Ham, 2019): too few games to show anything.

## 3. asmFish 10 against Stockfish 10, measured
Both search **the same tree** (3,939,338 nodes at depth 13; 13,604,984 at depth 16), so time per node is a fair
comparison. CPU cycles of the process, start-up cost subtracted, alternating rounds, one engine at a time,
`bench 16 1 16`, night of 2026-12-31 with nobody using the PC:

| build | cycles/node, median | speed, median | range of rounds |
|---|---|---|---|
| Stockfish 10, official `profile-build`, GCC 16.2 | 962 | 1.00 | |
| the same file, second copy | 961 | 1.00 | 0.98-1.02 |
| Clang, native | 940 | 1.03 | 1.02-1.03 |
| **asmFish 10 (bmi2)** | 802 | **1.19** | 1.08-1.21 |
| the same file, second copy | 822 | **1.16** | 1.15-1.21 |

**Match**, 10 s + 0.1 s, 1 thread, 16 MB hash, 10 games at a time, unbalanced opening book UHO_4060_v4, each opening
played with both colours:

| match | games | won / drawn / lost | score | Elo (95 %) |
|---|---|---|---|---|
| **asmFish 10 - Stockfish 10** | 2,000 | 599 / 955 / 446 | 53.8 % | **+26.6 +/- 8.4** |

No illegal moves, crashes or time losses. asmFish really is stronger, and by about as much as people reported at the time.
The opponent was the GCC profile build, not the 3 % faster Clang one. Blocks of 200 games that were interrupted because
the PC was in use were thrown away whole.

* An earlier run on a PC in use gave 1.19-1.20 with higher cycle counts for all engines.
* Other runs gave 1.11-1.22. A separate hand-made PGO build with proof that the profile was used (20 of 20 files) did not
  close the gap, so this is not a badly built Stockfish.
* The binaries were the ones shipped in the asmFish repository.

**Where the gain comes from** (reading the source): position, search state and thread stay in fixed registers through the
whole program, and functions do not follow the Windows calling convention. asmFish's own FAQ gives this as the reason
for not mixing with C++. That the calling convention is the main cause was our reading. Tested later on
IronFish: switching the hot C++ functions to the Linux convention gained nothing ([assembly.md](assembly.md)).

## 4. Why Stockfish 19 offers less
Profile of the official `profile-build` (avx512icl), 6,573 samples:

| part | share of time |
|---|---|
| NNUE (accumulator updates, network) | about 42 % |
| search + qsearch (much is inlined into them) | 24.5 % |
| move picker + sorting | 12.0 % |
| update_piece_threats (feeds NNUE, but scalar board code) | 5.2 % |
| do_move | 5.2 % |
| SEE | 2.6 % |
| the rest, incl. 1.5 % loading the net | about 8.5 % |

1. **42 % is already near assembly**: SIMD intrinsics, AVX-512 VNNI. Little is left there.
2. **PGO already helps Stockfish 19** by about 6 % (measured in the quiet night); it gave Stockfish 10 nothing. Part of what asmFish won by hand
   is taken.
3. Part of the time is waiting for memory (network weights, hash table). Assembly does not shorten that. Not measured.

Forecast, if only the scalar 56 % gets faster; Elo at 75 per doubling of speed (SfMailbox matches: 63-96):

| scalar code faster by | whole engine | Elo at 10+0.1 |
|---|---|---|
| 5 % | 1.03x | +3 |
| 10 % | 1.05x | +6 |
| 20 % (as asmFish) | 1.10x | +11 |

At longer time controls the gain in Elo is smaller. Calculated, not measured.

## 5. Update asmFish or start new?
| | update asmFish | new, from sf_19 |
|---|---|---|
| distance | 2,782 commits; evaluation replaced completely | none |
| NNUE | to be written from nothing | works from day one |
| testing | nothing to compare until all is ported | same node count after every function |
| assembler | fasmg: slow, own macros | GNU as (Intel syntax), already in the toolchain |
| next Stockfish | port every patch by hand | redo only the functions that changed |

**Recommendation: new.** asmFish stays useful as a source of techniques (check its license before copying code).
Its weakness was having to translate every patch; keeping the C++ version of every function beside the assembly one,
switchable at build time, avoids that.

## 6. Measuring
**Speed** (after each step; about 5 minutes on a quiet PC): node count must equal the C++ build's (2,497,913 for
`bench 16 1 13`), then cycles per node, pinned to one core, 8+ rounds, two copies of each file (one .exe file can be 35 %
slow on this PC). Reference: the official `profile-build`, never a plain build.

**Strength**, 10+0.1, one thread, 10 games at once. Basis: 2,000 games took 1 h 56 min and gave +/-7 (SfMailbox).

| error bar | games | time |
|---|---|---|
| +/-7 | 2,000 | 2 h |
| +/-5 | 4,000 | 4 h |
| +/-3.5 | 8,000 | 8 h (one night) |
| +/-2.5 | 16,000 | 15.5 h (two nights) |

A gain of 3-6 Elo needs one or two whole nights to show. So develop by speed, and play one long match at the end.
With an identical tree the gain can only come from speed, which makes the speed figure the more precise of the two.

