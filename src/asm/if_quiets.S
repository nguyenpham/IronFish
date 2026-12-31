/*  IronFish - x86-64 assembly for Stockfish 19. GNU GPL v3, see LICENSE.
    Written by Claude (Anthropic) under the supervision of Nguyen Pham.

    Scores of the quiet moves (C++ twin: MovePicker::score<QUIETS>).

    ExtMove** ironfish_score_quiets(const QuietArgs*)     Microsoft x64 calling convention (ms_abi)
      +0 moves, +8 end, +16 ExtMove* out, +24 board, +32 main history of the side to move,
      +40 pawn history, +48 continuation histories 0,1,2,3,5 (all [piece][to], i16),
      +88 room for pointers to the moves that give check (returned: its end),
      +96 u64 threatByLesser[8], +160 i32 -20 * value[8], +192 u64 check squares[8]
    The sum stays in a register (the compiler keeps it in memory, a chain of store forwards).
    The caller adds what is rare: the bonus for safe checks and the low-ply history.
*/
    .intel_syntax noprefix
    .text
    .set THREATS, 0
    .set VALUES, 64
    .set CHECKS, 96
    .set LIST, 160
    .set MOVES_END, 168

    .globl ironfish_score_quiets
    .p2align 6
ironfish_score_quiets:
    push  rbx
    push  rbp
    push  rsi
    push  rdi
    push  r12
    push  r13
    push  r14
    push  r15
    sub   rsp, 184
    vmovdqu64 zmm0, [rcx + 96]
    vmovdqu   ymm1, [rcx + 160]
    vmovdqu64 zmm2, [rcx + 192]
    vmovdqu64 [rsp + THREATS], zmm0
    vmovdqu   [rsp + VALUES], ymm1
    vmovdqu64 [rsp + CHECKS], zmm2
    vzeroupper
    mov   rax, [rcx + 88]
    mov   rdx, [rcx + 8]
    mov   [rsp + LIST], rax
    mov   [rsp + MOVES_END], rdx
    mov   rsi, [rcx]
    mov   rdi, [rcx + 16]
    mov   r9,  [rcx + 24]
    mov   r10, [rcx + 32]
    mov   r11, [rcx + 40]
    mov   rbp, [rcx + 48]
    mov   r12, [rcx + 56]
    mov   r13, [rcx + 64]
    mov   r14, [rcx + 72]
    mov   r15, [rcx + 80]
    cmp   rsi, rdx
    jae   9f

    .p2align 5
1:  movzx eax, word ptr [rsi]
    mov   [rdi], eax
    mov   ecx, eax
    shr   ecx, 6
    and   eax, 63                       /* to */
    and   ecx, 63                       /* from */
    movzx ebx, byte ptr [r9 + rcx]      /* piece */
    mov   r8d, ebx
    and   r8d, 7                        /* piece type */
    shl   ebx, 6
    mov   rdx, [rsp + 8 * r8 + THREATS]
    add   ebx, eax                      /* [piece][to] */
    bt    rdx, rcx
    sbb   ecx, ecx
    bt    rdx, rax
    adc   ecx, 0                        /* (to attacked) - (from attacked) */
    imul  ecx, [rsp + 4 * r8 + VALUES]
    mov   r8, [rsp + 8 * r8 + CHECKS]
    movzx edx, word ptr [rsi]
    bt    r8, rax
    jc    5f
2:  movsx edx, word ptr [r10 + 2 * rdx]
    movsx eax, word ptr [r11 + 2 * rbx]
    movsx r8d, word ptr [rbp + 2 * rbx]
    add   edx, eax
    movsx eax, word ptr [r12 + 2 * rbx]
    lea   ecx, [rcx + 2 * rdx]
    movsx edx, word ptr [r13 + 2 * rbx]
    add   r8d, eax
    movsx eax, word ptr [r14 + 2 * rbx]
    add   ecx, r8d
    movsx r8d, word ptr [r15 + 2 * rbx]
    add   edx, eax
    add   ecx, r8d
    add   rsi, 2
    add   ecx, edx
    mov   [rdi + 4], ecx
    add   rdi, 8
    cmp   rsi, [rsp + MOVES_END]
    jb    1b

9:  mov   rax, [rsp + LIST]
    add   rsp, 184
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rdi
    pop   rsi
    pop   rbp
    pop   rbx
    ret

5:  mov   rax, [rsp + LIST]
    mov   [rax], rdi
    add   rax, 8
    mov   [rsp + LIST], rax
    jmp   2b
#ifdef __ELF__
    .section .note.GNU-stack,"",@progbits
#endif
