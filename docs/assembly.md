# The assembly in IronFish

## Rules
1. **Same tree.** `bench 16 1 13` must give 2,497,913 nodes after every change, as Stockfish 19.
2. **Every assembly function keeps its C++ twin.** `ironasm=no` builds the twins only. This keeps the port testable and
   makes it possible to follow later Stockfish versions, the point where asmFish got stuck.
3. **Measured, not assumed.** A function stays in assembly only if the whole engine gets faster.
4. Files `src/asm/*.S`, GNU assembler, Intel syntax, no other tool needed.

## Functions
None yet.
