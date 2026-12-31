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
- `python tests/prof/share.py RUNS DEPTH a.exe b.exe`: where the time goes in two builds, by profile samples. The code
  that is equal in both is the yardstick, so it is less disturbed by other programs. Indicative only: speed.py decides.
