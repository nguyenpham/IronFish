/*  IronFish - x86-64 assembly for Stockfish 19. GNU GPL v3, see LICENSE.
    Written by Claude (Anthropic) under the supervision of Nguyen Pham.

    int ironfish_network(const i16* accStm, const i16* accOpp, const void* fc0, const void* fc1, const void* fc2)

    The whole NNUE network after the accumulators (C++ twins: FeatureTransformer::transform_perspective and
    NetworkArchitecture::propagate). Returns fwdOut + skip, before the last scaling.
      1. each side: 1024 words -> 512 bytes, clip(a, 0, 255) * clip(b, 0, 255) / 512, and the list of the 4-byte
         chunks that are not zero;
      2. fc_0: sparse 1024 -> 32. Four chunks per turn into eight sums, so that the latency of vpdpbusd does not
         limit the loop (the C++ has three chunks / six sums). The list is padded with chunk 256, which is
         always zero, so there is no tail loop and one hard-to-predict branch less;
      3. squared and clipped activations of both hidden layers, packed with one pack + one permute;
      4. fc_1: 64 -> 32 and fc_2: 128 -> 1.
    Layer structs: biases first, weights at the next 64-byte boundary.
    Microsoft x64 calling convention (ms_abi) on every system; vectors: only zmm0-5 and zmm16-31.
*/
    .intel_syntax noprefix

#ifdef __ELF__
    .section .rodata
#else
    .section .rdata, "dr"
#endif
    .p2align 6
chunk_ids:
    .short 0, 1, 2, 3, 16, 17, 18, 19, 4, 5, 6, 7, 20, 21, 22, 23
    .short 8, 9, 10, 11, 24, 25, 26, 27, 12, 13, 14, 15, 28, 29, 30, 31
qword_order:
    .quad 0, 2, 4, 6, 1, 3, 5, 7

    .text
    .set  INPUT, 0              /* 1024 bytes + one zero chunk */
    .set  CONCAT, 1088          /* 64 bytes: input of fc_1 */
    .set  LIST, 1152            /* u16 [256 + 32] */
    .set  FRAME, 1792

    /* zmm\out = packed products of words [\a + off], [\a + off + 64] with [\a + 1024 + off] ... */
    .macro product out, a, off
    vpminsw   zmm0, zmm31, [\a + \off]
    vpminsw   zmm1, zmm31, [\a + \off + 64]
    vpminsw   zmm2, zmm31, [\a + \off + 1024]
    vpminsw   zmm3, zmm31, [\a + \off + 1088]
    vpmaxsw   zmm0, zmm0, zmm30
    vpmaxsw   zmm1, zmm1, zmm30
    vpsllw    zmm0, zmm0, 7
    vpsllw    zmm1, zmm1, 7
    vpmulhw   zmm0, zmm0, zmm2
    vpmulhw   zmm1, zmm1, zmm3
    vpackuswb \out, zmm0, zmm1
    .endm

    /* two output vectors and their non-zero chunks */
    .macro pair a, off, o
    product   zmm4, \a, \off
    product   zmm5, \a, "\off + 128"
    vmovdqa64 [rsp + INPUT + \o], zmm4
    vmovdqa64 [rsp + INPUT + \o + 64], zmm5
    vpackssdw zmm4, zmm4, zmm5
    vptestmw  k1, zmm4, zmm4
    vpcompressw zmm5{k1}{z}, zmm29
    vpaddw    zmm29, zmm29, zmm28
    kmovd     eax, k1
    vmovdqu64 [r10], zmm5
    popcnt    eax, eax
    lea       r10, [r10 + 2 * rax]
    .endm

    /* \out = concat(squared(x), clipped(x)) of the 32 sums \lo, \hi; \w = weight scale bits */
    .macro activations out, lo, hi, w
    vpackssdw zmm0, \lo, \hi
    vpmulhw   zmm1, zmm0, zmm0
    vpmaxsw   zmm0, zmm0, zmm30
    vpsrlw    zmm1, zmm1, 2 * \w + 7 - 16
    vpsrlw    zmm0, zmm0, \w
    vpacksswb zmm1, zmm1, zmm0
    vpermq    \out, zmm29, zmm1
    .endm

    .globl ironfish_network
    .p2align 6
ironfish_network:
    push  rbp
    mov   rbp, rsp
    mov   r11, [rbp + 48]                       /* fc2 */
    sub   rsp, FRAME
    and   rsp, -64

    mov   eax, 255
    vpbroadcastw zmm31, eax
    vpxord xmm30, xmm30, xmm30
    vmovdqa64 zmm29, [rip + chunk_ids]
    mov   eax, 32
    vpbroadcastw zmm28, eax
    lea   r10, [rsp + LIST]
    vmovd [rsp + INPUT + 1024], xmm30

    pair  rcx, 0, 0
    pair  rcx, 256, 128
    pair  rcx, 512, 256
    pair  rcx, 768, 384
    pair  rdx, 0, 512
    pair  rdx, 256, 640
    pair  rdx, 512, 768
    pair  rdx, 768, 896

    /* pad the list with the zero chunk (index 256) */
    mov   rax, 0x0100010001000100
    mov   [r10], rax

    vmovdqa64 zmm16, [r8]
    vmovdqa64 zmm17, [r8 + 64]
    .irp r, 18, 19, 20, 21, 22, 23
    vpxord xmm\r, xmm\r, xmm\r
    .endr
    sub   r8, -128                              /* fc_0 weights: 128 bytes per chunk */
    lea   rcx, [rsp + LIST]
    cmp   rcx, r10
    jae   2f
    .p2align 5
1:  movzx eax, word ptr [rcx]
    vpbroadcastd zmm0, [rsp + 4 * rax]
    shl   eax, 7
    movzx edx, word ptr [rcx + 2]
    vpdpbusd zmm16, zmm0, [r8 + rax]
    vpdpbusd zmm17, zmm0, [r8 + rax + 64]
    vpbroadcastd zmm1, [rsp + 4 * rdx]
    shl   edx, 7
    movzx eax, word ptr [rcx + 4]
    vpdpbusd zmm18, zmm1, [r8 + rdx]
    vpdpbusd zmm19, zmm1, [r8 + rdx + 64]
    vpbroadcastd zmm2, [rsp + 4 * rax]
    shl   eax, 7
    movzx edx, word ptr [rcx + 6]
    vpdpbusd zmm20, zmm2, [r8 + rax]
    vpdpbusd zmm21, zmm2, [r8 + rax + 64]
    vpbroadcastd zmm3, [rsp + 4 * rdx]
    shl   edx, 7
    add   rcx, 8
    vpdpbusd zmm22, zmm3, [r8 + rdx]
    vpdpbusd zmm23, zmm3, [r8 + rdx + 64]
    cmp   rcx, r10
    jb    1b
2:
    vpaddd zmm16, zmm16, zmm18
    vpaddd zmm17, zmm17, zmm19
    vpaddd zmm20, zmm20, zmm22
    vpaddd zmm21, zmm21, zmm23
    vpaddd zmm16, zmm16, zmm20
    vpaddd zmm17, zmm17, zmm21                  /* fc_0 output */

    vmovdqa64 zmm29, [rip + qword_order]
    activations zmm28, zmm16, zmm17, 7
    vmovdqa64 [rsp + CONCAT], zmm28

    /* skip = out[30] - out[31] */
    vextracti32x4 xmm4, zmm17, 3
    vpextrd ecx, xmm4, 2
    vpextrd eax, xmm4, 3
    sub   ecx, eax

    /* fc_1 */
    vmovdqa64 zmm16, [r9]
    vmovdqa64 zmm17, [r9 + 64]
    .irp r, 18, 19, 20, 21, 22, 23
    vpxord xmm\r, xmm\r, xmm\r
    .endr
    .irp  c, 0, 4, 8, 12
    vpbroadcastd zmm0, [rsp + CONCAT + 4 * \c]
    vpbroadcastd zmm1, [rsp + CONCAT + 4 * \c + 4]
    vpbroadcastd zmm2, [rsp + CONCAT + 4 * \c + 8]
    vpbroadcastd zmm3, [rsp + CONCAT + 4 * \c + 12]
    vpdpbusd zmm16, zmm0, [r9 + 128 + 128 * \c]
    vpdpbusd zmm17, zmm0, [r9 + 128 + 128 * \c + 64]
    vpdpbusd zmm18, zmm1, [r9 + 128 + 128 * \c + 128]
    vpdpbusd zmm19, zmm1, [r9 + 128 + 128 * \c + 192]
    vpdpbusd zmm20, zmm2, [r9 + 128 + 128 * \c + 256]
    vpdpbusd zmm21, zmm2, [r9 + 128 + 128 * \c + 320]
    vpdpbusd zmm22, zmm3, [r9 + 128 + 128 * \c + 384]
    vpdpbusd zmm23, zmm3, [r9 + 128 + 128 * \c + 448]
    .endr
    vpaddd zmm16, zmm16, zmm18
    vpaddd zmm17, zmm17, zmm19
    vpaddd zmm20, zmm20, zmm22
    vpaddd zmm21, zmm21, zmm23
    vpaddd zmm16, zmm16, zmm20
    vpaddd zmm17, zmm17, zmm21
    activations zmm27, zmm16, zmm17, 6

    /* fc_2 */
    vpxord  xmm16, xmm16, xmm16
    vpxord  xmm17, xmm17, xmm17
    vpdpbusd zmm16, zmm28, [r11 + 64]
    vpdpbusd zmm17, zmm27, [r11 + 128]
    vpaddd  zmm0, zmm16, zmm17
    vextracti64x4 ymm1, zmm0, 1
    vpaddd  ymm0, ymm0, ymm1
    vextracti128 xmm1, ymm0, 1
    vpaddd  xmm0, xmm0, xmm1
    vpshufd xmm1, xmm0, 0x4e
    vpaddd  xmm0, xmm0, xmm1
    vpshufd xmm1, xmm0, 0xb1
    vpaddd  xmm0, xmm0, xmm1
    vmovd   eax, xmm0
    add     eax, [r11]
    add     eax, ecx
    vzeroupper
    leave
    ret
#ifdef __ELF__
    .section .note.GNU-stack,"",@progbits
#endif
