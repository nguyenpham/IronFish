/*  IronFish - x86-64 assembly for Stockfish 19. GNU GPL v3, see LICENSE.
    Written by Claude (Anthropic) under the supervision of Nguyen Pham.

    Threats that appear or disappear with a piece (C++ twin: Position::update_piece_threats).

    One vpermb puts the 64 squares in "ray order" around the square s: byte 8*r + d is the square at
    distance d (1-7) in direction r (N, NE, E, SE, S, SW, W, NW); byte 8*r is one of the knight squares.
    Then "nearest piece in every direction" is one subtraction, and every question ("which of them attack
    s", "which does this piece attack") is one vptestmb. The opposite direction is a rotation by 32 bits.

    u32* ironfish_piece_threats(board, u32 piece | add << 31, Square s, u32* out)
         all threats of the piece on s, and the slider threats that it opens or closes
    u32* ironfish_move_threats(board, old piece, from, out, to, new piece | 1 << 31)      no capture
    u32* ironfish_capture_threats(board, old piece, from, out, to, new piece | 1 << 31, captured)
         a whole move; board = before the move (const Piece*, 64 bytes)
    The last two also take  const CheckArgs*  (7th argument is "captured", 8th this one) and write the blockers,
    pinners and check squares of the position after the move (C++ twin: Position::set_check_info).
    All return the end of the list. Up to 16 entries are written past it. ms_abi.

    The board is loaded once, before the move is made on it: a 64-byte load just after a store of one
    square has to wait until that store has left the store buffer.
    In a move without capture the line through both squares is neither opened nor closed.
    Tables: struct AsmRays in position.cpp.
*/
    .intel_syntax noprefix
    .text
    .set PERM, 0
    .set FLAGS, 4096                    /* piece -> bit: P 1, p 2, N 4, B 8, R 16, Q 32, K 64 */
    .set SLIDERS, 4160                  /* sliders that attack s from this place */
    .set INCOMING, 4224                 /* [type on s]: all attackers that count */
    .set OUTGOING, 4736                 /* [piece]: places that it attacks */
    .set INVERSE, 5376                  /* [s][square]: its place in the ray order of s, 0 = on no line */
    .set TARGETS, 4864                  /* [type]: 64 x the pieces that count as attacked */

    .macro setup
    lea   r11, [rip + ironfish_rays]
    mov   r10d, r8d
    shl   r10d, 6
    vmovdqa64 zmm16, [r11 + r10 + PERM]         /* squares in ray order, 0x80 = off the board */
    vpmovb2m  k1, zmm16
    knotq     k1, k1
    vpermb    zmm17{k1}{z}, zmm16, zmm26        /* pieces in ray order */
    vmovdqa64 zmm18, [r11 + FLAGS]
    vptestmb  k2, zmm17, zmm17
    vpshufb   zmm18, zmm18, zmm17               /* their flags */
    kmovq     rax, k2
    movabs    r10, 0x8181818181818181
    movabs    rcx, 0x0303030303030303
    or        r10, rax
    mov       rbx, r10
    sub       r10, rcx
    xor       r10, rbx
    and       rax, r10                          /* knight squares and the nearest pieces */
    kmovq     k7, rax
    .endm

    /* threats from and to the piece edx on r8d */
    .macro direct
    mov       esi, edx
    mov       edi, edx
    movzx     ecx, dl
    and       edi, 0x80000000
    and       esi, 15
    mov       r10, [r11 + 8 * rcx + OUTGOING]
    mov       ebx, esi
    shl       esi, 20
    shl       ebx, 16
    and       ecx, 7
    or        esi, edi
    or        ebx, edi
    mov       edi, r8d
    or        esi, r8d                          /* attacker: this piece */
    shl       edi, 8
    shl       ecx, 6
    or        ebx, edi                          /* attacked: this piece */
    and       r10, rax
    kmovq     k3, r10
    vptestmb  k3{k3}, zmm18, [r11 + rcx + TARGETS]
    vptestmb  k4{k7}, zmm18, [r11 + rcx + INCOMING]
    vpcompressb zmm20{k3}{z}, zmm16
    vpcompressb zmm21{k3}{z}, zmm17
    vpcompressb zmm22{k4}{z}, zmm16
    vpcompressb zmm23{k4}{z}, zmm17
    kmovq     rdi, k3
    kmovq     r10, k4
    popcnt    rdi, rdi
    popcnt    r10, r10
    vpmovzxbd ymm20, xmm20
    vpmovzxbd ymm21, xmm21
    vpmovzxbd zmm22, xmm22
    vpmovzxbd zmm23, xmm23
    vpslld    ymm20, ymm20, 8
    vpslld    ymm21, ymm21, 16
    vpslld    zmm23, zmm23, 20
    vpbroadcastd ymm24, esi
    vpbroadcastd zmm25, ebx
    vpternlogd ymm20, ymm21, ymm24, 254
    vpternlogd zmm22, zmm23, zmm25, 254
    vmovdqu64 [r9], ymm20
    lea       r9, [r9 + 4 * rdi]
    vmovdqu64 [r9], zmm22
    lea       r9, [r9 + 4 * r10]
    .endm

    /* bytes that are not 0 -> 0xff (a byte is at most 0x80); r10 = 0x7f7f.., r15 = 0x8080.. */
    .macro full reg, tmp
    add   \reg, r10
    and   \reg, r15
    mov   \tmp, \reg
    add   \reg, \reg
    shr   \tmp, 7
    sub   \reg, \tmp
    .endm

    /* sliders whose line through s is opened or closed; \line = 1: not on the line through \other */
    .macro discovered line, other
    vptestmb  k3{k7}, zmm18, [r11 + SLIDERS]
    kortestq  k3, k3
    jz    99f
    .if \line
    vpbroadcastb zmm19, \other
    vpcmpeqb  k5, zmm16, zmm19
    .endif
    vpslld    zmm20, zmm18, 2                   /* queen flag to bit 7 of its byte */
    vpmovb2m  k4, zmm20
    mov       ecx, 0x3f3f3f3f
    vpbroadcastd zmm21, ecx
    vptestmb  k6{k7}, zmm18, zmm21
    movabs    rbp, 0xfefefefefefefefe
    kmovq     rsi, k3                           /* sliders */
    kmovq     rdi, k6
    kmovq     r12, k4                           /* queens */
    and       rdi, rbp
    .if \line
    kmovq     r13, k5
    and       r13, rbp
    .endif
    mov       rcx, rdi
    and       rcx, r12                          /* attacked queens */
    and       r12, rsi                          /* attacking queens */
    rorx      rdi, rdi, 32                      /* attacked pieces, by the direction of the slider */
    rorx      rcx, rcx, 32
    movabs    r10, 0x7f7f7f7f7f7f7f7f
    movabs    r15, 0x8080808080808080
    mov       rax, rsi
    mov       rbp, rdi
    full  rax, r14
    full  rbp,  r14
    full  rcx, r14
    full  r12, r14
    and       rax, rbp
    andn      rcx, r12, rcx                     /* a queen counts only for a queen */
    .if \line
    full  r13, r14
    rorx      rbp, r13, 32
    or        rcx, r13
    or        rcx, rbp
    .endif
    andn      rax, rcx, rax
    jz    99f
    and       rsi, rax
    and       rdi, rax
    kmovq     k3, rsi
    kmovq     k4, rdi
    vshufi64x2 zmm24, zmm16, zmm16, 0x4e
    vshufi64x2 zmm25, zmm17, zmm17, 0x4e
    vpcompressb zmm20{k3}{z}, zmm16
    vpcompressb zmm21{k3}{z}, zmm17
    vpcompressb zmm22{k4}{z}, zmm24
    vpcompressb zmm23{k4}{z}, zmm25
    popcnt    rsi, rsi
    not       edx
    and       edx, 0x80000000                   /* added when the piece goes away */
    vpbroadcastd ymm24, edx
    vpmovzxbd ymm20, xmm20
    vpmovzxbd ymm21, xmm21
    vpmovzxbd ymm22, xmm22
    vpmovzxbd ymm23, xmm23
    vpslld    ymm21, ymm21, 20
    vpslld    ymm22, ymm22, 8
    vpslld    ymm23, ymm23, 16
    vpternlogd ymm20, ymm21, ymm22, 254
    vpternlogd ymm20, ymm23, ymm24, 254
    vmovdqu64 [r9], ymm20
    lea       r9, [r9 + 4 * rsi]
99:
    .endm

    .macro enter
    push  rbx
    push  rsi
    push  rdi
    push  rbp
    push  r12
    push  r13
    push  r14
    push  r15
    vmovdqu64 zmm26, [rcx]
    .endm
    .set ARG5, 104
    .macro leave_
    mov   rax, r9
    pop   r15
    pop   r14
    pop   r13
    pop   r12
    pop   rbp
    pop   rdi
    pop   rsi
    pop   rbx
    ret
    .endm

    /* the piece has left r8; go to the other square */
    .macro second_square
    kxnorq    k1, k1, k1
    mov       eax, 1
    shlx      rax, rax, r8
    kmovq     k2, rax
    kandnq    k1, k2, k1
    vmovdqu8  zmm26{k1}{z}, zmm26
    vpbroadcastb zmm27, r8d
    mov       r8d, [rsp + ARG5]
    .endm

    /* bytes with any bit set -> 0xff */
    .macro full_any out, in, tmp
    mov   \out, \in
    and   \out, r15
    add   \out, r15
    or    \out, \in
    and   \out, r13
    mov   \tmp, \out
    add   \out, \out
    shr   \tmp, 7
    sub   \out, \tmp
    .endm

    /* ray-order bits -> board bits, to memory */
    .macro to_board bits, mem
    kmovq     k5, \bits
    vpmovm2b  zmm20, k5
    vpermb    zmm20, zmm22, zmm20
    vpmovb2m  k5, zmm20
    kmovq     \mem, k5
    .endm

    /* The king of one colour on r8d; r10 = its colour. "Snipers" are enemy sliders on their own lines. On each line:
       if exactly one other piece stands before a sniper, it is a blocker, and if it has the king's colour the sniper
       is a pinner. own = 1: also the squares from which a bishop, rook or queen would give check to this king */
    .macro king own
    mov       eax, r8d
    shl       eax, 6
    vmovdqa64 zmm16, [r11 + rax + PERM]
    vmovdqa64 zmm22, [r11 + rax + INVERSE]
    vpmovb2m  k1, zmm16
    knotq     k1, k1
    vpermb    zmm17{k1}{z}, zmm16, zmm26
    vmovdqa64 zmm18, [r11 + FLAGS]
    vptestmb  k2, zmm17, zmm17
    vpshufb   zmm18, zmm18, zmm17
    vptestmb  k4, zmm17, zmm28
    vptestmb  k3, zmm18, [r11 + SLIDERS]
    mov       rdx, r10
    neg       rdx
    kmovq     rbx, k4
    kmovq     rax, k2
    kmovq     rcx, k3
    xor       rdx, rbx                          /* pieces of the other colour (also set: empty squares) */
    and       rax, r12                          /* all pieces on the lines */
    and       rcx, rdx                          /* snipers */
    andn      rbx, rcx, rax                     /* the others */
    mov       rsi, rbx
    or        rsi, r13
    mov       rdi, rsi
    sub       rdi, r14
    xor       rdi, rsi                          /* up to the first of the others */
    mov       rsi, rdi
    and       rsi, rbx                          /* the first */
    xor       rbx, rsi
    or        rbx, r13
    mov       rbp, rbx
    sub       rbp, r14
    xor       rbp, rbx                          /* up to the second */
    andn      rbp, rdi, rbp
    and       rbp, rcx                          /* snipers between the first and the second */
    full_any  rdi, rbp, rbx
    and       rdi, rsi                          /* blockers */
    andn      rsi, rdx, rdi                     /* those of the king's colour */
    full_any  rbx, rsi, rcx
    and       rbx, rbp                          /* pinners */
    mov       rcx, [rsp + ARG5 + 24]
    mov       rcx, [rcx]
    to_board  rdi, "[rcx + 8 * r10]"
    xor       r10d, 1
    to_board  rbx, "[rcx + 8 * r10 + 16]"
    .if \own
    or        rax, r13
    mov       rdx, rax
    sub       rdx, r14
    xor       rdx, rax
    kmovq     rax, k1
    and       rdx, r12
    and       rdx, rax
    movabs    rax, 0x00ff00ff00ff00ff
    andn      rbx, rax, rdx
    and       rax, rdx
    to_board  rbx, "[rcx + 56]"
    to_board  rax, "[rcx + 64]"
    to_board  rdx, "[rcx + 72]"
    .endif
    .endm

    .macro checks
    mov       r8d, [rsp + ARG5]
    mov       edx, [rsp + ARG5 + 8]
    mov       eax, 1
    shlx      rax, rax, r8
    kmovq     k1, rax
    vpbroadcastb zmm26{k1}, edx                 /* the board after the move */
    mov       eax, 0x08080808
    vpbroadcastd zmm28, eax
    movabs    r12, 0xfefefefefefefefe
    movabs    r13, 0x8080808080808080
    movabs    r14, 0x0101010101010101
    movabs    r15, 0x7f7f7f7f7f7f7f7f
    mov       rcx, [rsp + ARG5 + 24]
    mov       r10d, [rcx + 8]
    mov       r8d, [rcx + 12]
    king 1
    mov       rcx, [rsp + ARG5 + 24]
    mov       r8d, [rcx + 16]
    king 0
    .endm

    .globl ironfish_piece_threats
    .p2align 6
ironfish_piece_threats:
    enter
    setup
    direct
    discovered 0
    leave_

    .globl ironfish_move_threats
    .p2align 6
ironfish_move_threats:
    enter
    setup
    direct
    discovered 1, "byte ptr [rsp + ARG5]"
    second_square
    mov   edx, [rsp + ARG5 + 8]
    setup
    direct
    discovered 1, xmm27
    checks
    leave_

    .globl ironfish_capture_threats
    .p2align 6
ironfish_capture_threats:
    enter
    setup
    direct
    discovered 0
    second_square
    setup
    mov   edx, [rsp + ARG5 + 16]
    direct
    mov   edx, [rsp + ARG5 + 8]
    direct
    checks
    leave_
#ifdef __ELF__
    .section .note.GNU-stack,"",@progbits
#endif
