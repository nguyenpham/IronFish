/*  IronFish - x86-64 assembly for Stockfish 19. GNU GPL v3, see LICENSE.
    Written by Claude (Anthropic) under the supervision of Nguyen Pham.

    Feature numbers of the changed threats (C++ twins: FullThreats::append_changed_indices[_both]).

    A DirtyThreat is 32 bits: from square (bits 0-7), attacked square (8-15), attacked piece (16-19),
    attacker (20-23), added (31). Mirroring the board for a perspective is one xor with a constant. Then
        index = lut1[attacker][attacked][from < to] + offset[attacker][from]
              + number of squares below "to" that the attacker attacks from "from"
    Stockfish looks the last term up in a 64 KB table; here it is popcnt(bzhi(attacks, to)), with
    attacks and offset side by side in one 16-byte entry (16 KB in all). lut1 follows the entries.
    Both rows a feature will need are prefetched here: the 1 KB weight row (first lines of both halves)
    and its 32-byte psqt row, which the C++ does not prefetch.

    void ironfish_threat_indices_both(const u32* first, const u32* last, ThreatArgs*)
    void ironfish_threat_indices     (the same, first perspective only)
    r8 = args: +0 table, +8 weight rows, +16 psqt rows, +24 u32 xor mask [2],
               +32 u16* ends of the lists: removed, added (first), removed, added (second); updated
    Microsoft x64 calling convention (ms_abi).
*/
    .intel_syntax noprefix
    .text
    .set  DIMENSIONS, 59808
    .set  LUT1, 16384

    /* one perspective; \rem and \add are the ends of its lists */
    .macro feature mask, rem, add
    mov   eax, [rsi]
    mov   ebp, eax
    xor   eax, [r8 + \mask]
    sar   ebp, 31                       /* -1 = added */
    pext  ecx, eax, r9d                 /* attacker * 64 + from */
    movzx edx, ah                       /* to */
    movzx ebx, al                       /* from */
    shr   eax, 16
    shl   ecx, 4
    movzx eax, al                       /* attacker * 16 + attacked */
    cmp   ebx, edx
    adc   eax, eax                      /* * 2 + (from < to) */
    bzhi  rdx, [rdi + rcx], rdx
    popcnt rdx, rdx
    mov   eax, [rdi + 4 * rax + LUT1]
    add   edx, [rdi + rcx + 8]
    add   eax, edx
    mov   ecx, eax
    mov   edx, eax
    shl   rcx, 10
    shl   edx, 5
    prefetcht0 [r10 + rcx]
    prefetcht0 [r11 + rdx]
    mov   [\rem], ax
    mov   [\add], ax
    cmp   eax, DIMENSIONS               /* excluded pairs are >= DIMENSIONS */
    sbb   ebx, ebx
    and   ebx, 2
    and   ebp, ebx
    sub   ebx, ebp
    add   \add, rbp
    add   \rem, rbx
    .endm

    .macro function name, both
    .globl \name
    .p2align 6
\name:
    cmp   rcx, rdx
    jae   9f
    push  rbx
    push  rbp
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15
    sub   rsp, 8
    mov   rsi, rcx
    mov   [rsp], rdx
    mov   rdi, [r8]
    mov   r10, [r8 + 8]
    mov   r11, [r8 + 16]
    mov   r9d, 0x00f0003f
    mov   r12, [r8 + 32]
    mov   r13, [r8 + 40]
    .if \both
    mov   r14, [r8 + 48]
    mov   r15, [r8 + 56]
    .endif
    .p2align 5
1:  feature 24, r12, r13
    .if \both
    feature 28, r14, r15
    .endif
    add   rsi, 4
    cmp   rsi, [rsp]
    jb    1b
    mov   [r8 + 32], r12
    mov   [r8 + 40], r13
    .if \both
    mov   [r8 + 48], r14
    mov   [r8 + 56], r15
    .endif
    add   rsp, 8
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rbp
    pop   rbx
9:  ret
    .endm

    function ironfish_threat_indices_both, 1
    function ironfish_threat_indices, 0
#ifdef __ELF__
    .section .note.GNU-stack,"",@progbits
#endif
