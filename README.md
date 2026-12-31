<div align="center">
<img src="assets/ironfish-128.png" alt="IronFish icon" width="128">

# IronFish
**Stockfish 19 (NNUE) with its hot code rewritten in x86-64 assembly.**
</div>

IronFish is a UCI chess engine made to answer one question: *how much can a modern chess engine still gain from
hand-written assembly?* It starts from Stockfish 19, unchanged, and replaces the functions that take the most time with
assembly, one at a time.

**It must play exactly like Stockfish 19.** After every step it has to search the same number of positions
(`bench 16 1 13`: 2,497,913 nodes). So any difference in strength comes from speed alone.

## Status
Version 0.1. In assembly: the NNUE accumulator updates, the network, the threat lists and the scoring of quiet moves.
The search itself stays Stockfish's C++: tests showed no gain there.

**About 2-3 % faster than Stockfish 19** (both built with profiling, same PC, same search tree). That is worth only 2-3 Elo
by calculation. Matches at 10 s + 0.1 s, one thread (2027-01-01):

| match | games | won / drawn / lost | Elo (95 %) |
|---|---|---|---|
| IronFish 0.1 - Stockfish 19 | 1,600 | 434 / 752 / 414 | +4.3 +/- 7.9 |
| IronFish 0.1 - asmFish 10 | 100 | 80 / 19 / 1 | +372 +/- 71 |
| Stockfish 19 - asmFish 10 | 100 | 75 / 25 / 0 | +338 +/- 56 |
| asmFish 10 - Stockfish 10 | 2,000 | 599 / 955 / 446 | +26.6 +/- 8.4 |

The result against Stockfish 19 fits the calculation but does not prove IronFish stronger: the uncertainty is larger than
the lead.

**With 2 to 16 threads IronFish also chooses the cores itself** (Windows, not yet in version 0.1). Windows tends to put two
search threads on one physical core while others sleep. On a quiet Ryzen 9 9950X3D, nodes per second against Stockfish 19 with
default settings: 1.19x with 2 threads, 1.36x with 4, 1.48x with 8, 1.26x with 16. This is not assembly, and Stockfish gets the same speed when
told which cores to use (`NumaPolicy`, for example `0,2,4,6,8,10,12,14`); then the two are within a few per cent again.

Turn it off with `setoption name NumaPolicy value none` when several IronFish with more than one thread **think at the same
time** (matches with several games at once): they would all take the same cores. Two with 8 threads each lost 25 %.

All measurements, also of the ideas that failed: [docs/assembly.md](docs/assembly.md).

## Requirements
The assembly needs AVX-512 with VBMI2 and VNNI (AMD Zen 4 / Zen 5, Intel Ice Lake and newer). It is tuned on an AMD
Ryzen 9 9950X3D (Zen 5). On other CPUs the Stockfish code is built instead, without the assembly.

## Build
```
cd src
make -j profile-build ARCH=x86-64-avx512icl              # GCC; on Windows (MSYS2) add COMP=mingw
make -j profile-build ARCH=x86-64-avx512icl ironasm=no   # the same engine without the assembly
```
The network is downloaded by the Makefile. IronFish is a command-line engine: use it in a chess GUI such as
[Banksia GUI](https://banksiagui.com).

## Documents
- [docs/study.md](docs/study.md): the history and speed of asmFish (2016-2019), and what assembly can give Stockfish 19
- [docs/assembly.md](docs/assembly.md): design rules, the functions done, measurements

## Who made it
IronFish is developed by **Claude**, an AI agent made by Anthropic, under the orders and supervision of **Nguyen Pham**
([Banksia GUI](https://banksiagui.com)).

Almost all of its chess strength is the work of the [Stockfish developers](https://github.com/official-stockfish/Stockfish)
([AUTHORS](AUTHORS)) and the people who trained its network. The idea of a Stockfish in assembly was first carried out by
[asmFish](https://github.com/lantonov/asmFish) (Mohammed Li and contributors). IronFish is not affiliated with either
project; please do not report its bugs to them.

## License
GNU General Public License version 3, like Stockfish: see [LICENSE](LICENSE).
