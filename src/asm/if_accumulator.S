/*  IronFish - x86-64 assembly for Stockfish 19. GNU GPL v3, see LICENSE.
    Written by Claude (Anthropic) under the supervision of Nguyen Pham.

    ironfish_update_accumulator: one perspective of the NNUE accumulator.

        to = from + psq rows added - psq rows removed + threat rows added - threat rows removed

    The C++ twin (apply_combined) widens each 8-bit threat row to 16 bits: per 64 weights 2 loads with
    vpmovsxbw (a shuffle each) and 2 vpaddw. Here the bytes are stored differently (see
    interleave_threat_weights in nnue_feature_transformer.h):
      - biased by +128, so they are unsigned;
      - byte 2i belongs to word i of the even accumulator register, byte 2i+1 to word i of the odd one.
    A 64-byte line read as 32 words is then  w = even + 256 * odd.  With
        W = sum of w,  H = sum of (w >> 8)      (all modulo 2^16)
    the wanted sums are  odd = H  and  even = W - 256 * H,  exact modulo 2^16. The bias adds 128 per row
    to both; the start values take it off: H starts at -128 n and W at -128 n - 256 * 128 n (the second part
    because H is subtracted 256 times from W), n = rows added - rows removed. Per 64 weights: 1 load, 1 shift, 2 adds.

    The 1024 columns are done in two tiles of 512 (8 lines of a row, 16 accumulator registers).
    Microsoft x64 calling convention on every system (ms_abi); only volatile registers are used for
    vectors: zmm0-5 and zmm16-31.

    rcx = args:  +0  const i16* from        +8  i16* to
                 +16 const u8* threat rows  +24 const i32* threat psqt rows
                 +32 const u16* added       +40 i64 number added
                 +48 const u16* removed     +56 i64 number removed
                 +64 const i32* from psqt   +72 i32* to psqt
                 +80 const i16* psq rows to remove [2] (0 = none)   +96 the same, to add [2]
                 (their psqt parts are already in "from psqt")
*/
    .intel_syntax noprefix
    .text

    .macro row op, base
    .irp k, 0, 1, 2, 3
    vmovdqa64 zmm\k, [\base + 64 * \k]
    .endr
    \op zmm16, zmm16, zmm0
    vpsrlw zmm0, zmm0, 8
    \op zmm17, zmm17, zmm1
    vpsrlw zmm1, zmm1, 8
    \op zmm18, zmm18, zmm2
    vpsrlw zmm2, zmm2, 8
    \op zmm19, zmm19, zmm3
    vpsrlw zmm3, zmm3, 8
    \op zmm24, zmm24, zmm0
    vmovdqa64 zmm0, [\base + 256]
    \op zmm25, zmm25, zmm1
    vmovdqa64 zmm1, [\base + 320]
    \op zmm26, zmm26, zmm2
    vmovdqa64 zmm2, [\base + 384]
    \op zmm27, zmm27, zmm3
    vmovdqa64 zmm3, [\base + 448]
    \op zmm20, zmm20, zmm0
    vpsrlw zmm0, zmm0, 8
    \op zmm21, zmm21, zmm1
    vpsrlw zmm1, zmm1, 8
    \op zmm22, zmm22, zmm2
    vpsrlw zmm2, zmm2, 8
    \op zmm23, zmm23, zmm3
    vpsrlw zmm3, zmm3, 8
    \op zmm28, zmm28, zmm0
    \op zmm29, zmm29, zmm1
    \op zmm30, zmm30, zmm2
    \op zmm31, zmm31, zmm3
    .endm

    /* even registers zmm16-23 at +0, +128 ..., odd registers zmm24-31 at +64, +192 ... */
    .macro acc_op op, base
    \op zmm16, zmm16, [\base]
    \op zmm24, zmm24, [\base + 64]
    \op zmm17, zmm17, [\base + 128]
    \op zmm25, zmm25, [\base + 192]
    \op zmm18, zmm18, [\base + 256]
    \op zmm26, zmm26, [\base + 320]
    \op zmm19, zmm19, [\base + 384]
    \op zmm27, zmm27, [\base + 448]
    \op zmm20, zmm20, [\base + 512]
    \op zmm28, zmm28, [\base + 576]
    \op zmm21, zmm21, [\base + 640]
    \op zmm29, zmm29, [\base + 704]
    \op zmm22, zmm22, [\base + 768]
    \op zmm30, zmm30, [\base + 832]
    \op zmm23, zmm23, [\base + 896]
    \op zmm31, zmm31, [\base + 960]
    .endm

    /* start values: W from the caller's home space at [rsp + 8], H = zmm4 */
    .macro start
    vpbroadcastw zmm16, word ptr [rsp + 8]
    .irp r, 17, 18, 19, 20, 21, 22, 23
    vmovdqa64 zmm\r, zmm16
    .endr
    .irp r, 24, 25, 26, 27, 28, 29, 30, 31
    vmovdqa64 zmm\r, zmm4
    .endr
    .endm

    /* rows of one list; tile = byte offset in the row; the first tile also sums the psqt rows */
    .macro rows op, opd, list, count, tile
    mov   r10, [rcx + \list]
    mov   r11, [rcx + \count]
    test  r11, r11
    jle   2f
    lea   r10, [r10 + 2 * r11]
    neg   r11
    .p2align 5
1:  movzx eax, word ptr [r10 + 2 * r11]
    .if (\tile) == 0
    mov   rdx, rax
    shl   rdx, 5
    \opd  ymm5, ymm5, [r9 + rdx]
    .endif
    shl   rax, 10
    add   rax, r8
    row   \op, "rax + \tile"
    inc   r11
    jnz   1b
2:
    .endm

    .macro tile n
    start
    rows  vpsubw, vpsubd, 48, 56, "(512 * \n)"
    rows  vpaddw, vpaddd, 32, 40, "(512 * \n)"
    /* even = W - 256 H */
    vpsllw zmm0, zmm24, 8
    vpsllw zmm1, zmm25, 8
    vpsllw zmm2, zmm26, 8
    vpsllw zmm3, zmm27, 8
    vpsubw zmm16, zmm16, zmm0
    vpsubw zmm17, zmm17, zmm1
    vpsubw zmm18, zmm18, zmm2
    vpsubw zmm19, zmm19, zmm3
    vpsllw zmm0, zmm28, 8
    vpsllw zmm1, zmm29, 8
    vpsllw zmm2, zmm30, 8
    vpsllw zmm3, zmm31, 8
    vpsubw zmm20, zmm20, zmm0
    vpsubw zmm21, zmm21, zmm1
    vpsubw zmm22, zmm22, zmm2
    vpsubw zmm23, zmm23, zmm3
    mov   rax, [rcx]
    acc_op vpaddw, "rax + 1024 * \n"
    .irp slot, 80, 88
    mov   rax, [rcx + \slot]
    test  rax, rax
    jz    3f
    acc_op vpsubw, "rax + 1024 * \n"
3:
    .endr
    .irp slot, 96, 104
    mov   rax, [rcx + \slot]
    test  rax, rax
    jz    3f
    acc_op vpaddw, "rax + 1024 * \n"
3:
    .endr
    mov   rax, [rcx + 8]
    .set  o, 1024 * \n
    .irp  r, 16, 24, 17, 25, 18, 26, 19, 27, 20, 28, 21, 29, 22, 30, 23, 31
    vmovdqa64 [rax + o], zmm\r
    .set  o, o + 64
    .endr
    .endm

    .globl ironfish_update_accumulator
    .p2align 6
ironfish_update_accumulator:
    mov   r8,  [rcx + 16]
    mov   r9,  [rcx + 24]
    mov   rax, [rcx + 64]
    vmovdqa ymm5, [rax]
    mov   eax, [rcx + 56]
    sub   eax, [rcx + 40]
    shl   eax, 7
    vpbroadcastw zmm4, eax
    imul  eax, eax, 257
    mov   [rsp + 8], eax
    tile  0
    mov   rax, [rcx + 72]
    vmovdqa [rax], ymm5
    tile  1
    vzeroupper
    ret
#ifdef __ELF__
    .section .note.GNU-stack,"",@progbits
#endif
