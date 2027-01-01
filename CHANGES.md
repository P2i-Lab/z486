# What P2i Lab changed in the z486 processor

This page covers the branch `p2i`: 248 commits, not counting those of these texts, from November 22, 2026, to January 1, 2027, on top of nand2mario's z486 as it was in release `20261025` (commit `62ae68e`, the branch `1.x`). The changes to the rest of the PC are in the [CHANGES.md of our z486_MiSTer](https://github.com/P2i-Lab/z486_MiSTer/blob/p2i/CHANGES.md), and what we measured on a MiSTer is in its [RESULTS.md](https://github.com/P2i-Lab/z486_MiSTer/blob/p2i/RESULTS.md).

Two cores come from these sources:

- **the 486 core** (`P2I_CORE_486`), now z486dx2, behaves like a real 486DX2-66 or 486DX-33, slowness included. It is compiled from the tag [`z486dx2-20270101`](https://github.com/P2i-Lab/z486/tree/z486dx2-20270101), one commit before the end;
- **the Fast core** (`P2I_CORE_FAST`), which was z486fast and is now **z586**, goes as fast as it can, and is Pentium-compatible since January 2027. It is compiled from the branch `p2i` (tag [`z586-20270102`](https://github.com/P2i-Lab/z486/tree/z586-20270102)), which no longer builds the 486 core.

How to read this page:

- A change is in both cores, unless the text names one.
- A "clock" is a clock of the processor. The figures were measured in simulation, on small test programs, with code and data in the cache.
- "A 486" gives the count of Intel's manual. For the tables of section 3 it is also given in clocks of our core: at 85 MHz, 1.275 of them last as long as one clock of a 486 at 66 MHz.
- Most changes have a switch that turns them off in simulation (`+p2i_NAME_off`), and broken versions (`+p2i_NAME_break`) that the tests must catch.

Contents: [1. The maths unit](#1-a-complete-maths-unit) · [2. The pace of a 486](#2-the-pace-of-a-real-486-486-core) · [3. Shorter routines](#3-routines-shorter-than-the-80386s) · [4. Memory](#4-memory-accesses) · [5. The Fast core](#5-the-fast-core) · [6. Faults corrected](#6-faults-found-and-corrected) · [7. The clock](#7-a-faster-clock) · [8. Tests and tools](#8-tests-and-tools) · [9. Known limits](#9-known-limits) · [10. Every commit](#10-every-commit)

## 1. A complete maths unit

Release `20261025` had an experimental x87, with a 53-bit significand, enough for Quake. Ours is in [`x87/fpu64`](x87/fpu64) and is compiled with `X87_FPU64`.

- **Every instruction of the 486's x87, with 64-bit significands** and all the error cases: [`b158a24`](https://github.com/P2i-Lab/z486/commit/b158a248f88b9950acba3e3cbd508f945042c676). Checked with Berkeley TestFloat (2,544,427 cases at level 1, four rounding modes, three precisions) and against a real x87.
- **A page fault in the middle of an x87 instruction** no longer hangs the processor. `FST`, `FSTP`, `FISTP` of 64 bits, `FSTP` of 80 bits, `FBSTP`, `FNSTENV` and `FNSAVE` into a page that was not present stopped it for good, and `FISTP` of 16 bits lost a value: [`5a1f9c6`](https://github.com/P2i-Lab/z486/commit/5a1f9c6d39194116d0b93f719eb2ff68069d4204).
- **The instruction and operand pointers** are kept as a 486 keeps them: [`67ef662`](https://github.com/P2i-Lab/z486/commit/67ef662e4192638d2304c2446dd1982ec425724a).
- **A pending error stops the next x87 instruction** when CR0.NE is 1, as on a 486: [`902e5b4`](https://github.com/P2i-Lab/z486/commit/902e5b4cceb4a221077888021bc2ace603829851).
- **No more freeze** when an interrupt cuts an x87 instruction that was waiting ([`22cdbb4`](https://github.com/P2i-Lab/z486/commit/22cdbb4c03363a79f4320b1cb9de8b8077046c37)) or when the speed setting changes in the middle of one ([`6536f2f`](https://github.com/P2i-Lab/z486/commit/6536f2f27fdf84f5eaac7b42db0658755f476cfd)).
- **#NM right behind `LMSW` or `MOV CR0`**: [`7df9afa`](https://github.com/P2i-Lab/z486/commit/7df9afaa3a3887f99078730661b2910c4c87fab1).

x87 instructions used to go through the 80386's routines, which talk to a separate 387 through I/O cycles. They now have direct paths ([`f4d242e`](https://github.com/P2i-Lab/z486/commit/f4d242e8c1305b1d98f542d14bdeacf0c13f4b05), [`12254df`](https://github.com/P2i-Lab/z486/commit/12254dfb91a59edda0e69c30c435bd56fea45b85), [`3b6639a`](https://github.com/P2i-Lab/z486/commit/3b6639a4d8f59924976298f858c75cb1565cd112), [`c64edbd`](https://github.com/P2i-Lab/z486/commit/c64edbd33f66e0d6014c322d52352c54835a0735), [`041b7fa`](https://github.com/P2i-Lab/z486/commit/041b7fa46f26b95efdcb4b29857fd5a8339a32d0), [`a3fe756`](https://github.com/P2i-Lab/z486/commit/a3fe75615f58d462e770396b3b6247863969065e), [`df49a69`](https://github.com/P2i-Lab/z486/commit/df49a694b3610ca4e0ddf6a1d3383e4e9b824b71), [`237d77d`](https://github.com/P2i-Lab/z486/commit/237d77dcefca6480b1c6fb3eb8a7ec99147fe54e), [`ac05382`](https://github.com/P2i-Lab/z486/commit/ac053828acda95328d11ccd35db7b462cf890260), [`f2fc6cf`](https://github.com/P2i-Lab/z486/commit/f2fc6cfc0f77109293767ac3fe930080623aa2b5)). What each one costs the processor, in clocks:

| Instruction | Before | Now |
| --- | ---: | ---: |
| `FIADD` m32 | 18 | 4 |
| `FILD` m32 | 19 | 4.6 |
| `FADD` m64 | 24 | 10.5 |
| `FLD` m64 | 24 | 11 |
| `FST` m64 | 50 | 9 (a 486: 8 of its clocks) |
| `FLDCW` | 8 | 4 (a 486: 4) |

They keep to these paths when a program leaves an x87 exception unmasked, as the C run-time libraries and WinPlay3 do: [`9b741b0`](https://github.com/P2i-Lab/z486/commit/9b741b0e748b225f675585bb40dc101eae5a701f), [`f8bbc48`](https://github.com/P2i-Lab/z486/commit/f8bbc483ca26f57a2110f7676b046428b74760ca), [`83b12bd`](https://github.com/P2i-Lab/z486/commit/83b12bd2e4e8528f48d0a38053565b4a42657a57). Before that, WinPlay3's decoding loops ran about 2.3 times slower than under a control word that masks everything. `FLDCW` took about 28 clocks there and now takes 5.

## 2. The pace of a real 486 (486 core)

- **Instruction times:** every instruction, every turn of a `REP` string instruction and every interrupt lasts at least its clock count in the Intel486 manual (tables 10.1 and 10.2, and the interrupt table), for a 486DX-33 or a 486DX2-66: [`pace486.sv`](pace486.sv), [`89ec8ee`](https://github.com/P2i-Lab/z486/commit/89ec8ee5c46fef77e02daab2ed0b0d61ebb9c24d). This only slows instructions down. After one that the core runs slower than a 486, the next ones may catch up, by 128 clocks at most: [`495d699`](https://github.com/P2i-Lab/z486/commit/495d699d313131ce6bedf93fe3b5571c5bb3fdfb).
- **The small print of the manual:** one clock more when an address uses a register that was just written ([`b836d93`](https://github.com/P2i-Lab/z486/commit/b836d93e49978bcb75ee553af008510ee0b4a09e)), three clocks for an operand that is not aligned ([`2b4acfd`](https://github.com/P2i-Lab/z486/commit/2b4acfd015e286bc4d4d1ea82bc63bba9abe1e63)), the longer returns to an outer privilege level ([`b624cba`](https://github.com/P2i-Lab/z486/commit/b624cbada09a8682e97a1647bf163a7696d800a9)).
- **x87 times:** a calculation lasts as long as on a 486, while the processor goes on beside it as a 486 does: [`5bebde9`](https://github.com/P2i-Lab/z486/commit/5bebde957b851ede31974870fcfd4f4fd60100c1), [`062ad89`](https://github.com/P2i-Lab/z486/commit/062ad89c79b72d81a5cb5c99054f6114dfbbd510), [`df6bfa3`](https://github.com/P2i-Lab/z486/commit/df6bfa37b6e843b0d6089b1675110d98285dc3f7), [`6f506a0`](https://github.com/P2i-Lab/z486/commit/6f506a0b5e82a8899668272ce9b19dd01911a464).
- **The motherboard:** the 486's own 8 KB cache, its four write buffers, the line fills and the video memory of a typical PC of 1993-94: [`bus486.sv`](bus486.sv), [`1820f70`](https://github.com/P2i-Lab/z486/commit/1820f70bfeef0f8a66b6c3e031554e1fe7c463a5). Without it, TOPBENCH gave 317 at the 486DX2-66 setting and 178 at the 486DX-33 setting. Real ones score 170 to 218, and 130. On our MiSTer the core scored 181 and 130 (z486dx2e, December 10).

In simulation, at the 486DX2-66 setting, none of the 175 instruction forms that we measured with z486dx2k (December 18) was faster than on a real 486. The instructions changed since then are held back by the same table.

## 3. Routines shorter than the 80386's

z486 `20261025` ran many instructions with the 80386's own microcode. Where that was slower than a 486, the routine is now shorter. In clocks of the core:

| Instruction | Before | Now | A 486DX2-66 | Commits |
| --- | ---: | ---: | ---: | --- |
| near `CALL`, 16-bit code | 6.1 | 4.1 | 3.8 | [`5719f9e`](https://github.com/P2i-Lab/z486/commit/5719f9eb4cb413297feff6588484c2d22d10bf80), [`ccfd901`](https://github.com/P2i-Lab/z486/commit/ccfd901542ae4805f6542b375295ffd22be59578), [`092a22c`](https://github.com/P2i-Lab/z486/commit/092a22c3bc2b055f24bcc790d3b2a3c041163a76) |
| near `RET`, 16-bit code | 8.7 | 4 | 6.4 | [`5719f9e`](https://github.com/P2i-Lab/z486/commit/5719f9eb4cb413297feff6588484c2d22d10bf80), [`fb07703`](https://github.com/P2i-Lab/z486/commit/fb0770366716cb70f5ca7205fb6edcf11c3c22d7) |
| `POP` r, 16-bit code | 2 | 1 | 1.3 | [`5719f9e`](https://github.com/P2i-Lab/z486/commit/5719f9eb4cb413297feff6588484c2d22d10bf80), [`fb07703`](https://github.com/P2i-Lab/z486/commit/fb0770366716cb70f5ca7205fb6edcf11c3c22d7) |
| `PUSHA` | 24 | 12 | 14.0 | [`8cd188b`](https://github.com/P2i-Lab/z486/commit/8cd188b0f5f6abd5c1116b80d520fd14fbe6823b) |
| `POPA` | 24 | 17 | 11.5 | [`8cd188b`](https://github.com/P2i-Lab/z486/commit/8cd188b0f5f6abd5c1116b80d520fd14fbe6823b), [`46cd950`](https://github.com/P2i-Lab/z486/commit/46cd9508c29e6607947fb733dc99a6af91091ea3) |
| `CLI`, `STI` | 8 | 5 | 6.4 | [`cb28324`](https://github.com/P2i-Lab/z486/commit/cb2832487d21db9f4d89d319a02d482021cd7bb2) |
| `PUSHF`, real mode | 7 | 4 | 5.1 | [`e10d44f`](https://github.com/P2i-Lab/z486/commit/e10d44f54ff893262ac604ade210a017424138b7), [`407bd8f`](https://github.com/P2i-Lab/z486/commit/407bd8f9d24edee0262d3827db7cf1d06a7487ec) |
| `IRET`, real mode | 25 | 16 | 19.1 | [`46cd950`](https://github.com/P2i-Lab/z486/commit/46cd9508c29e6607947fb733dc99a6af91091ea3), [`74f0dd9`](https://github.com/P2i-Lab/z486/commit/74f0dd9267bf1a1ae9b994f2023bf783dfc90241), [`fda9b80`](https://github.com/P2i-Lab/z486/commit/fda9b8058855ea1924fcd014b58c059159937fb8) |
| `INT` n, real mode | 37 | 34 | 38.3 | [`3778082`](https://github.com/P2i-Lab/z486/commit/37780820d5b34d4ee813911f4a846b5e8b2947b6) |
| `LDS`, `LES`, real mode | 7 | 6 | 7.7 | [`8717f41`](https://github.com/P2i-Lab/z486/commit/8717f41612f008719ca7d6b66a91f0b1707f0896) |
| `CALL` [m] | 10 | 7 to 8 | 6.4 | [`e10d44f`](https://github.com/P2i-Lab/z486/commit/e10d44f54ff893262ac604ade210a017424138b7), [`987cb31`](https://github.com/P2i-Lab/z486/commit/987cb3102cddb22d0369b53a8b88c5392ddadd8e) |
| `REP SCAS`, each element | 8 | 6 | 6.4 | [`93d9175`](https://github.com/P2i-Lab/z486/commit/93d917503469c3042071731a936351b78a66c902) |
| `MOV` DS,r, protected mode | 19 | 10 | 11.5 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`fda9b80`](https://github.com/P2i-Lab/z486/commit/fda9b8058855ea1924fcd014b58c059159937fb8), [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b) |
| `LES`, protected mode | 23 | 14 | 15.3 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`fda9b80`](https://github.com/P2i-Lab/z486/commit/fda9b8058855ea1924fcd014b58c059159937fb8), [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b) |
| far `CALL`, same level | 34 | 22 to 24 | 25.5 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`5d10e5e`](https://github.com/P2i-Lab/z486/commit/5d10e5e53ddf4b469a88f7bdd4751efc3ba35fa0), [`edb4913`](https://github.com/P2i-Lab/z486/commit/edb49130ea5fd4d3becd8014563c1fcfd604114f) |
| far `RET`, same level | 32 | 19 | 21.7 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`5d10e5e`](https://github.com/P2i-Lab/z486/commit/5d10e5e53ddf4b469a88f7bdd4751efc3ba35fa0), [`edb4913`](https://github.com/P2i-Lab/z486/commit/edb49130ea5fd4d3becd8014563c1fcfd604114f) |
| `IRET`, same level | 38 | 27 | 25.5 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`5d10e5e`](https://github.com/P2i-Lab/z486/commit/5d10e5e53ddf4b469a88f7bdd4751efc3ba35fa0), [`edb4913`](https://github.com/P2i-Lab/z486/commit/edb49130ea5fd4d3becd8014563c1fcfd604114f) |
| `INT` n, same level | 58 | 49 to 50 | 56.1 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`3778082`](https://github.com/P2i-Lab/z486/commit/37780820d5b34d4ee813911f4a846b5e8b2947b6), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| `INT` n, ring 3 to ring 0 | 92 | 85 | 90.5 | [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`3778082`](https://github.com/P2i-Lab/z486/commit/37780820d5b34d4ee813911f4a846b5e8b2947b6), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |

- **Returns to an outer level** no longer empty the data segments one by one when nothing has to be emptied: far `RET` takes 34 clocks instead of 64, `IRET` 42 instead of 72 to 78 (a 486DX2-66, in the same clocks: 45 and 46): [`093eeb4`](https://github.com/P2i-Lab/z486/commit/093eeb46e674d4f95170416cfb0e43727b4ea8b4).
- **`IRET` to virtual-8086 mode** takes 39 clocks instead of 59 (a 486DX2-66: 46): [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3).
- **Interrupts, faults and `INT`** to an inner level take 4 to 39 clocks less. An `INT` 21h that a DOS window hands over to Windows takes 102 instead of 141: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).
- Loading a segment descriptor no longer writes its Accessed bit when it is already set, as on a 486: [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f), [`0383e67`](https://github.com/P2i-Lab/z486/commit/0383e67991912ccbdb71baefa07039cd592dcb81).
- In virtual-8086 mode, an `INT` n that the monitor must handle takes 22 to 24 clocks less ([`35055f2`](https://github.com/P2i-Lab/z486/commit/35055f2817adfad2a56c1947845f66d8233c4897)), and the return to that mode 6 less ([`19ca1a0`](https://github.com/P2i-Lab/z486/commit/19ca1a0b52a6793311a2620830396004c0f4566a)).
- `MOVS` and `CMPS` no longer lose a clock at each read when the source and the destination are in two pages: [`af3df76`](https://github.com/P2i-Lab/z486/commit/af3df76ed169be172babdfa0e6c780a3e08634aa).
- An instruction may start in the last clock of the one before it in more cases: [`e08dfa3`](https://github.com/P2i-Lab/z486/commit/e08dfa3a8aaaccdd50318d27edc56eff0cc2d477), [`3ac44ec`](https://github.com/P2i-Lab/z486/commit/3ac44ec6fc61e2f03ed78ba61b1effeaf4cf024f), [`0c3849c`](https://github.com/P2i-Lab/z486/commit/0c3849c222eab1e4bad58a9ac76d94d5b2f011b3).

## 4. Memory accesses

- **Stores:** the queue between the data cache and the memory holds eight, instead of four: [`6df09f1`](https://github.com/P2i-Lab/z486/commit/6df09f1cf75b9cb489a2912520d3dae210ff9b28).
- **A load right behind a store** no longer waits: eight copies of a byte take 20 clocks instead of 27, as on a 486: [`906b28f`](https://github.com/P2i-Lab/z486/commit/906b28f037145204ff37d2b449606c4354374d21), [`b2fa588`](https://github.com/P2i-Lab/z486/commit/b2fa5886c75db01aee64562e374727c51af4377e), [`d218944`](https://github.com/P2i-Lab/z486/commit/d2189443656ee7c40918a4880e8f2796c4ae249b).
- **Operands that lie across two double words** stay on the fast paths: loads ([`43e38f0`](https://github.com/P2i-Lab/z486/commit/43e38f001cb9d0f481ce7fdbf13f49cf90e2e064)), stores ([`a27ebfa`](https://github.com/P2i-Lab/z486/commit/a27ebfa6fd2083ac7eb0510962af52b4da319832)), read-modify-write instructions ([`4c634e9`](https://github.com/P2i-Lab/z486/commit/4c634e9ac291051ef930bac7f09015d3c97faae7)) and the others ([`6c112a2`](https://github.com/P2i-Lab/z486/commit/6c112a2d284e155cf74323eeaf679a131bebfa4b)). `MOV` r32,[m] one byte off takes 6 clocks instead of 10.5, and `INC` [m] 21 clocks less.
- **Loops:** the target line of a loop's branch is kept even when the first request for it had to wait: 3 clocks for the branch instead of 5: [`16b1e1b`](https://github.com/P2i-Lab/z486/commit/16b1e1bc3f6c44a5f760eb5a0989ba9466f9510b).
- **The caches keep nothing from outside the installed memory** any more, so a program that looks for memory no longer finds some where there is none: [`0a2926d`](https://github.com/P2i-Lab/z486/commit/0a2926d05691c0394d3418d90e7dda3cd1507459).

## 5. The Fast core

None of this is in the 486 core.

### Memory and caches

- 16 KB of instruction cache and 16 KB of data cache, twice the 486 core's: [`1215156`](https://github.com/P2i-Lab/z486_MiSTer/commit/1215156443ad3be43de55501cdd2ad2a87d35ffb).
- **Video memory:** writes are posted, up to four at a time. The processor spends one clock on each instead of 3 or 4: [`3125d7a`](https://github.com/P2i-Lab/z486/commit/3125d7a57a505dafc0438bebc3fa038ec9044e75).
- **A line that is missing from a cache** is asked for in the clock that finds it missing, its first word is used as soon as it comes, and page walks are shorter: [`d677a10`](https://github.com/P2i-Lab/z486/commit/d677a10da77f9dcdd857047bc980654e89c70810).
- **`REP MOVS`** moves a double word every two clocks: 64 double words in 148 clocks instead of 268 (a 486: 204), and 1 KB copied by bytes in 555 instead of 4,121: [`5fd412d`](https://github.com/P2i-Lab/z486/commit/5fd412da4b68de3d06658569a1db8d6f0bc8eae9).
- **`REP SCAS`** searches by double words: 1 KB of bytes in 591 clocks instead of 6,171: [`2d0e125`](https://github.com/P2i-Lab/z486/commit/2d0e125203b741c6993fa6036064ac737eb1af05).
- **A line that is being filled** gives the wanted double word first, and a store waits inside the data cache meanwhile. The data cache replaces its lines as a 486 does: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).
- **Loads, `PUSH` and `POP`** follow one another without a gap in more cases: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).
- **`REP MOVSD` to the video memory** uses the short loop too: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).

### Branches

- Small counters remember which way the conditional jumps went, so the processor fetches the code that is likely to run next: [`e11a02a`](https://github.com/P2i-Lab/z486/commit/e11a02a094436d7a01779bff782038781a5f37d7), [`c890b08`](https://github.com/P2i-Lab/z486/commit/c890b088b437d4cebec86820ce2466001f8b267a). Only the fetching is guessed: nothing runs before the jump is decided.
- 256 lines of code are kept for the branches that come back to them ([`9909244`](https://github.com/P2i-Lab/z486/commit/9909244ebd7b799efd91bbdf880fde3f24625a32), then [`bdf57bb`](https://github.com/P2i-Lab/z486/commit/bdf57bb0c5428cfd8e5c2567868531de4e7a2edf)), and so are 256 first instructions, already decoded ([`7cc2db7`](https://github.com/P2i-Lab/z486/commit/7cc2db7b04a3a30ba99955af529b163576b60b88)). A taken branch to such a target costs 2 clocks. It used to cost 3 to 6, and about 3 more when the first instruction lay across two lines.
- `LOOP` and `JCXZ` run as a conditional jump does (they took 8.6 clocks on average while Windows 3.1 started), and a near `RET` starts fetching at the address it is expected to return to: [`a1b4f23`](https://github.com/P2i-Lab/z486/commit/a1b4f239cc054b78d7eb0a1ea892659fc8a1779c).
- Long conditional jumps are decoded in one clock ([`d677a10`](https://github.com/P2i-Lab/z486/commit/d677a10da77f9dcdd857047bc980654e89c70810)), and the next line of code is asked for earlier ([`8c1e4e1`](https://github.com/P2i-Lab/z486/commit/8c1e4e1891ebaefdb1c5bb0d2b487651d8822b40)).
- A conditional jump right behind a shift or a rotate no longer goes through the microcode, and the decoded first instruction of a target may lie across two lines: [`2b08318`](https://github.com/P2i-Lab/z486/commit/2b083189a22e517f821a9946967026ff4496cfed).

### Whole numbers

| Instruction | Before | Now |
| --- | ---: | ---: |
| `IMUL` r,r | 8 | 3 |
| `IMUL` r,r,imm | 9 | 3 |
| `IMUL` r,[m] | 10 | 5 |
| `MUL` r32 | 13 | 4 |
| shift or rotate by a constant | 2 | 1 |
| `CMP` or `TEST` with memory | 3 | 2 |

- Multiplications [`6db84f0`](https://github.com/P2i-Lab/z486/commit/6db84f0b69335dfe10bbba389d11df0d5696e6b8), shifts [`e04dcf5`](https://github.com/P2i-Lab/z486/commit/e04dcf5f09bae44511bc3bc617e18a98d2377542), `CMP` and `TEST` [`9f2afa8`](https://github.com/P2i-Lab/z486/commit/9f2afa8c38f6a27530899f0e6597e896f06b3e9d).
- `ADC` and `SBB` right behind an instruction that sets the carry: [`34c662e`](https://github.com/P2i-Lab/z486/commit/34c662ebd381b8b8936bf2310e63252ccc2478a7), [`8c1e4e1`](https://github.com/P2i-Lab/z486/commit/8c1e4e1891ebaefdb1c5bb0d2b487651d8822b40).
- An independent instruction no longer waits for the memory read of the one before it: [`af478c6`](https://github.com/P2i-Lab/z486/commit/af478c60bb502fca4f6afaf8f33ca30cfb89b1db), [`359c1f6`](https://github.com/P2i-Lab/z486/commit/359c1f61c901aab4999fba94facfbe3e939d8c02), [`b09d5c9`](https://github.com/P2i-Lab/z486/commit/b09d5c9d5b49de08ad3d671dcd9fa727cd807a5d).

### Decimal numbers

Beside the faster clock, the biggest gain since December 18: an x87 instruction with a 32-bit operand in memory goes through the integer loads' pipeline. The instructions behind it go on while its operand is read. With the two changes about jumps above and a faster `FXCH`, Quake takes 5.0 % fewer clocks: [`2b08318`](https://github.com/P2i-Lab/z486/commit/2b083189a22e517f821a9946967026ff4496cfed).

| Instruction | Before | Now | What is counted |
| --- | ---: | ---: | --- |
| add, subtract, multiply, as 3D games do (24-bit precision) | 4 to 6 | 2 | x87 busy |
| divide, 24-bit precision | 16 | 6 | x87 busy |
| compare | 4 | 2 | x87 busy |
| `FILD` m16, m32 | 5 | 1 | x87 busy |
| `FIST`, `FISTP` m16, m32 | 7 | 3 | x87 busy |
| `FLD` ST(i) | 3 | 1 | x87 busy |
| `FST`, `FSTP`, `FIST`, `FISTP` m32 | 7 | 4 | processor |
| `FST`, `FSTP`, `FISTP` m64 | 15 | 5.4 | processor |
| `FMUL` m64 | 6 | 4 | processor |
| `FNSTSW` AX | 5 | 3 | processor |

- The short paths for 3D code: [`daa5de7`](https://github.com/P2i-Lab/z486/commit/daa5de7914e9b1ccf42ac8cbb7f9e4a73bff4efa). Short stores: [`ea873b6`](https://github.com/P2i-Lab/z486/commit/ea873b6a803f4e2345521d26bb9c1a40aa49874b), [`237d77d`](https://github.com/P2i-Lab/z486/commit/237d77dcefca6480b1c6fb3eb8a7ec99147fe54e). 64-bit operands: [`0abbd8a`](https://github.com/P2i-Lab/z486/commit/0abbd8ab7c27544fe103a49ffeec1bbb7a7ff768), [`10fc30e`](https://github.com/P2i-Lab/z486/commit/10fc30e36cee89530aab2e49b2a182ccc8e68035). Loads: [`21b873e`](https://github.com/P2i-Lab/z486/commit/21b873ef90fe6cf15c871f020c78bf4472d2c45b).
- A second place in the x87's queue, so that short operations follow one another without a gap: [`fcade3b`](https://github.com/P2i-Lab/z486/commit/fcade3bf4da97b7de1edf5524fa580e924dac2d4).
- `FXCH` only renames registers, and runs beside the calculation before it: [`70e3591`](https://github.com/P2i-Lab/z486/commit/70e3591371e612307b6108fe38bbae60d57c3f3e), [`d677a10`](https://github.com/P2i-Lab/z486/commit/d677a10da77f9dcdd857047bc980654e89c70810).
- An x87 instruction that works on registers goes to the x87 in the clock of its issue: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).
- The multiplier, the divider, the rounding and the write-back each lost clocks: [`b2e03fc`](https://github.com/P2i-Lab/z486/commit/b2e03fcd4544d6849b69cd0ab92e9ee7ea9eac80), [`f0a0a71`](https://github.com/P2i-Lab/z486/commit/f0a0a7155793762238b42207327346d230f31a86), [`0d73623`](https://github.com/P2i-Lab/z486/commit/0d736231aab43bfc2c6a50939eeb0f815e8b25a8), [`f58ea10`](https://github.com/P2i-Lab/z486/commit/f58ea106b9ddd09549af9486568586de94900b7a), [`48c288a`](https://github.com/P2i-Lab/z486/commit/48c288a317cc9e5007fb311c7f49905c1b25dbfe), [`3582b37`](https://github.com/P2i-Lab/z486/commit/3582b37ae8e371b9526c68a7dd3a7ff76475ef1c), [`9f80ed8`](https://github.com/P2i-Lab/z486/commit/9f80ed8ff27d0fd2e15e65b801f4e17032dec761), [`63ac2e8`](https://github.com/P2i-Lab/z486/commit/63ac2e8ce60e79718a8423c1385aee3d92f8af40), [`d7111db`](https://github.com/P2i-Lab/z486/commit/d7111dba14d7e1ee75df45320d4dc06e0e2fd4d6), [`c9150f4`](https://github.com/P2i-Lab/z486/commit/c9150f4e85ab3832f7dd7cb532eb197258adcac4), [`6ea255a`](https://github.com/P2i-Lab/z486/commit/6ea255a4af09c67dcc8af57691d60cb0ff13adc7), [`f07ab00`](https://github.com/P2i-Lab/z486/commit/f07ab0067f9ebe27c5b641978407e5bde005d1c5), [`b21ec22`](https://github.com/P2i-Lab/z486/commit/b21ec227ad85353281720bad6978a1ecb46f0ae2), [`a51bc66`](https://github.com/P2i-Lab/z486/commit/a51bc661a878c529e7b02e12b5f043bbac393d5a), [`9a70892`](https://github.com/P2i-Lab/z486/commit/9a708925e9735d302666dda3eba3fac24186d71c), [`a92a8f1`](https://github.com/P2i-Lab/z486/commit/a92a8f1278fdd887bc317c97e4433a4cadacff9e), [`c3cb9a6`](https://github.com/P2i-Lab/z486/commit/c3cb9a6a2a116d00c9774c8d0010ad7cfa08ca43), [`19ea9dc`](https://github.com/P2i-Lab/z486/commit/19ea9dc1d016b36b5999c898b4d62d1abf9f20c9), [`ba369b0`](https://github.com/P2i-Lab/z486/commit/ba369b0096f3137193b08d23c28d8f377e4b3b85), [`c5fac3b`](https://github.com/P2i-Lab/z486/commit/c5fac3bc3bc4c0d94866ad0776e68e2e4bc5158a).
- Under the control word that WinPlay3 sets, an instruction no longer waits behind one that cannot raise an error: [`e5a56ca`](https://github.com/P2i-Lab/z486/commit/e5a56caf26ba37edc169ab652f65c2c983d2ec45), [`6fa65b2`](https://github.com/P2i-Lab/z486/commit/6fa65b2be21adf5e1c7633ece50b5eaf4cdcb771), [`58121a3`](https://github.com/P2i-Lab/z486/commit/58121a35b4557c3f948d3324c3ef5a8af211c5e4).

### The z586 (January 2027)

All of this is in one commit: [`15ce17d`](https://github.com/P2i-Lab/z486/commit/15ce17d4f1c0da80d7a1c30940eefb5dca775641).

**For programs, it is a Pentium.** `CPUID` answers "GenuineIntel", family 5, model 2, and announces only what is there: the maths unit, `RDTSC`, `RDMSR` and `WRMSR`, and `CMPXCHG8B`. CR4 exists, with its bit TSD. Inside, it is still an accelerated 486 that issues one instruction at a time: there is no second pipe, and no MMX.

**Fewer clocks for common code.** Measured with [`p2i_clocks.asm`](tests/p2i/p2i_clocks.asm), with code and data in the caches:

| In clocks | z486fast29 | z586 |
| --- | ---: | ---: |
| The end of a loop: `DEC` and `JNZ` | 3 | 2 |
| `LEA` and `LOOP` | 3 | 2 |
| `ADD` [m],r or `INC` [m], then an instruction that leaves the memory alone | 5 | 2 |
| `ADD` [m],r or `INC` [m], each of several in a row | 3 | 3 |
| `LODSD`, `LODSB` | 6 | 3 |
| `PUSH` [m] | 5 | 3 |
| `IMUL` r,[m] | 5 | 4 |
| `SHL` r,1 | 2 | 1 |
| `RCL` r,1, `CLC`, `STC`, `CMC` | 3 | 1 |
| `DIV` r32, with the `MOV` and the `XOR` in front of it | 41 | 26 |
| `IDIV` r32, with the `MOV` and the `CDQ` in front of it | 47 | 31 |
| `REP STOSD`, for each double word | 4 | 2 |
| `FLD` and `FSTP` of 80 bits, the two together | 40 | 17 |
| A loop that adds up an array: `ADD` r,[m], `ADD` r,4, `DEC`, `JNZ` | 5 | 4 |
| A loop that writes into its own code, as DOOM's drawing loops do | 15 | 9 |

- **Jumps:** a taken jump to one of the 256 targets that are kept costs one clock instead of two.
- **Calculations in memory:** the addition is made in the clock after the read, beside the next instruction.
- **Code that changes itself:** a store to a line of the instruction cache is written into that line, which no longer has to come back from memory.
- **The video memory:** writes go out one a clock, and a copy to it asks for its source's next line ahead.
- **The prefixes 66h and 0Fh:** a small table remembers where they stand. When enough code waits in the queue, they cost no clock.
- **The 32-bit stacks** of Windows 95 use the short ways of the 16-bit ones.

One case got slower: several `MOVZX` r32,r8 in a row, 2.3 clocks each instead of 2.1.

## 6. Faults found and corrected

Some were in z486 `20261025`, others came with our own changes.

**Up to December 18:**

| What went wrong | Commits |
| --- | --- |
| The processor stopped for good after `ARPL`, an instruction that Windows uses, when the next one came late from memory | [`98aaa76`](https://github.com/P2i-Lab/z486/commit/98aaa76a72f2fbdfd149ad00a54d65c5ad04558d) |
| A program that rewrites its own code could run the old version, in several rare cases | [`be26e78`](https://github.com/P2i-Lab/z486/commit/be26e781afc9674686c0ce0ee0fbcb4c76e69e59), [`fe1012c`](https://github.com/P2i-Lab/z486/commit/fe1012ca69667cd5aa45a2b1002dddbcfc4ca379), [`d10f22b`](https://github.com/P2i-Lab/z486/commit/d10f22bcd1935cde298dbb7342f306b74ed9d46d), [`6834495`](https://github.com/P2i-Lab/z486/commit/683449564a0e2f13095350c4f40efaccd1bd5014), [`2d9d297`](https://github.com/P2i-Lab/z486/commit/2d9d29776043cc5a6ef1feff7616ffd1fbbd10bd) |
| A store, or a DMA write, was lost when it came beside the filling of a cache line | [`239db90`](https://github.com/P2i-Lab/z486/commit/239db902364082bb771db2da5d465c4ad23c81ae) |
| After `INVLPG`, a change of privilege or of the A20 line, a jump could still run code fetched before it | [`4d60319`](https://github.com/P2i-Lab/z486/commit/4d60319007f3fd0cab5ea5fd0f0833af07fd5cfc) |
| A load past the end of its segment read the memory there instead of raising #GP or #SS | [`0fd1fbb`](https://github.com/P2i-Lab/z486/commit/0fd1fbbfcd2599422f1ac6c8d97ce4e92e2a4160), [`07533fe`](https://github.com/P2i-Lab/z486/commit/07533fe920cda49a9568bde8f6ad9f163cb7ccd5) |
| An instruction that crossed the end of the code segment ran instead of raising #GP | [`46b6def`](https://github.com/P2i-Lab/z486/commit/46b6defa5028e47ca68e42c00ee638754da4686d) |
| A selector beyond the end of the GDT, the LDT or the IDT loaded whatever followed the table | [`b727b3d`](https://github.com/P2i-Lab/z486/commit/b727b3dfb93676f9149aed99928d487a4b436856) |
| `SALC` and `INTO` could read the flags of an internal addition instead of the program's | [`cd711e5`](https://github.com/P2i-Lab/z486/commit/cd711e53ab03130b0103b4aad973086dc43862e3) |
| `LOCK` in front of `REP` or of a relative branch did not raise a clean #UD | [`cb3594e`](https://github.com/P2i-Lab/z486/commit/cb3594ed940cb1f100d598ea6f58055de90197d1), [`a8e5d6b`](https://github.com/P2i-Lab/z486/commit/a8e5d6b604a777813524c28505caf11535320328) |
| `REPNE STOS` lost its count on a page fault | [`cb3594e`](https://github.com/P2i-Lab/z486/commit/cb3594ed940cb1f100d598ea6f58055de90197d1) |
| `UMOV` r,r/m copied the wrong way round | [`b63672d`](https://github.com/P2i-Lab/z486/commit/b63672dc71e8cd109e78be2c49cc0fb976e54f24) |
| `IRETD` in real mode did not load the AC flag | [`fe49e7d`](https://github.com/P2i-Lab/z486/commit/fe49e7d3558cde54d7e614750d2240a01ffc3260) |
| Single-stepping over an x87 load stopped the processor | [`47e232b`](https://github.com/P2i-Lab/z486/commit/47e232bebed318c0fcbd8110cd29515e50ad73f3) |
| Windows 95 no longer started on our own versions of November 24 to 30 | [`6ebdb8b`](https://github.com/P2i-Lab/z486/commit/6ebdb8b690ddaabd13d25343dba6abef3380403d) |

**Since December 18, next to a real Intel processor.** The same programs run on our processor and on a real one (an Intel Core i5, through Linux's KVM), and the results are compared: cases written by hand, then random programs. Where the 386, the 486 and later processors are known to differ, Intel's manuals and the recordings of a real 386 decide. Together with a close reading of the sources, this showed more than 110 faults, counting those that we had made ourselves. Nearly all are rare: they need a program in error, a system that moves its pages about, or an unusual order of instructions. The messages of the commits name every one of them. In groups:

| What went wrong | Commits |
| --- | --- |
| A value read from memory was lost when the very next instruction broke one of its segment's limits (the known fault of z486dx2k and z486fast23) | [`881a7ad`](https://github.com/P2i-Lab/z486/commit/881a7ade3123fc9f6d0716e2b1a3c54a17491fcf), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| A store to a page that was not present was lost when the page of the next instruction was not present either | [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| Programs that enter and leave protected mode without a far jump, as some DOS programs do, could crash soon after | [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| The processor stopped for good: at a fault right behind `FSIN` and the like (Fast core), at the end of the code segment in real mode, with bit 12 of DR7, or behind an `FNSAVE`, `FRSTOR`, `FNSTENV` or `FLDENV` whose image went past the end of a 64 KB segment | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| A page fault in the middle of `REP MOVS`, or right behind an instruction that loads the stack pointer, gave back wrong registers | [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| A fault during the delivery of another fault was not told as Intel's manual says | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| Far jumps, calls, returns and `IRET` whose target is refused: the wrong fault, or registers already changed | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`093eeb4`](https://github.com/P2i-Lab/z486/commit/093eeb46e674d4f95170416cfb0e43727b4ea8b4), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| Task switches: errors in the TSS itself, the LDT, CR3, the flags and the privilege level of the new task | [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| Virtual-8086 mode: the frames of faults on the way in and out, a task switch into that mode | [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| In one rare case a program could run code from a page of the system | [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3) |
| `LOOP` to a refused address lost its count | [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) |
| An instruction of more than 15 bytes ran, or stopped the processor, instead of raising #GP (nand2mario found it first; the test program [`ed93673`](https://github.com/P2i-Lab/z486/commit/ed93673c8103e95cf2df717dfa91be90cd65680e) is theirs) | [`fdf2470`](https://github.com/P2i-Lab/z486/commit/fdf24706259995279656130cb06219bfe6da17c3) |
| Breakpoints, single steps and NMIs: their order, DR6, traps lost or told twice | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| A program that looks for memory found some where none is installed | [`0a2926d`](https://github.com/P2i-Lab/z486/commit/0a2926d05691c0394d3418d90e7dda3cd1507459) |
| A jump 128 MB or more above a routine ran that routine | [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) |
| The A20 line: pages, the video memory, and code pages refused by an address that the line had not yet corrected | [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| After `MOV CR3` or `INVLPG`, a page looked up just before could still count | [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| Loads and stores at the end of a segment, across two pages or to a read-only page: the wrong fault or none at all, half of a store already written, the flags already changed, an address cut to 16 bits | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| An instruction beyond the end of the code segment had already changed a register, the flags, a segment's base or the x87's pointers | [`2b08318`](https://github.com/P2i-Lab/z486/commit/2b083189a22e517f821a9946967026ff4496cfed), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| `LTR`, `LLDT` and interrupts from an outer level, when the descriptor tables lie in write-protected pages | [`093eeb4`](https://github.com/P2i-Lab/z486/commit/093eeb46e674d4f95170416cfb0e43727b4ea8b4) |
| Interrupts: one that waited behind `POPF` came late or never, one at the first instruction of a fault's handler pushed the error code again, a refused interrupt gate had already cleared IF | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) |
| The I/O permission map: a double word did not look at its four bits, and the map's address did not wrap at 64 KB | [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) |
| A change of a page table's entry by `ADD`, `OR` and the like was lost when the processor was reading that entry for the next code | [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) |
| Video memory and devices: a first read that gave all ones with paging off, an operand read three times by one instruction, code in the video memory that ran from the caches | [`0a2926d`](https://github.com/P2i-Lab/z486/commit/0a2926d05691c0394d3418d90e7dda3cd1507459), [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| x87: `FLDCW`, `FLDENV` and `FRSTOR` did not wait at a pending error, `FYL2X` and `FYL2XP1` of zero and of the smallest numbers, `FLD` of a denormal number, the image that `FSAVE` writes | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |
| Flags: the overflow flag of shifts, the reserved bits of CR0 | [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) |

**January 1, 2027:**

| What went wrong | Commits |
| --- | --- |
| The second of two `SHLD` or `SHRD` by a constant in a row, on ESI, EDI or EBP, could work with the register's old value when its code came straight from memory. This fault was ours, and is in z486fast29 and z486dx2q | [`61947bf`](https://github.com/P2i-Lab/z486/commit/61947bfce984d32478073ddd167ddb507d4486e1) |
| A word of some small memories of the chip could be used in the clock after it was written, a path that the compiler does not time. We know of no failure | [`61947bf`](https://github.com/P2i-Lab/z486/commit/61947bfce984d32478073ddd167ddb507d4486e1) |

## 7. A faster clock

The Fast core went from 85 to 90, 95, 100 and then 110 MHz by shortening the circuits that limited it, without one more clock for any instruction (but for two rare cases, in [`2b08318`](https://github.com/P2i-Lab/z486/commit/2b083189a22e517f821a9946967026ff4496cfed) and [`881a7ad`](https://github.com/P2i-Lab/z486/commit/881a7ade3123fc9f6d0716e2b1a3c54a17491fcf)). About 180 were reworked up to 100 MHz: some sixty in commits of their own (most are marked "timing" in the list below), then in series: [`63f2efa`](https://github.com/P2i-Lab/z486/commit/63f2efa03cbedb784be984362a370120870e9dec) and [`38aa39a`](https://github.com/P2i-Lab/z486/commit/38aa39aad98eeeaedb8feb47bb14bc00125a679f) (four), [`db4e6e1`](https://github.com/P2i-Lab/z486/commit/db4e6e124be774f20485884d980251a39aad00b1) (thirty-one), [`89df85a`](https://github.com/P2i-Lab/z486/commit/89df85a3f372d61cc57a2e289f913d552f7a8bb3) (eleven), [`3fd8d6d`](https://github.com/P2i-Lab/z486/commit/3fd8d6d4747a56d785eb50ecf7bb2383477182e4) (sixty-seven) and [`c44f8e8`](https://github.com/P2i-Lab/z486/commit/c44f8e87706646a8f91529d0b3d557c7a57a507e) (ten).

More followed, first to keep 100 MHz beside the new accelerations, then to reach 110 MHz: [`881a7ad`](https://github.com/P2i-Lab/z486/commit/881a7ade3123fc9f6d0716e2b1a3c54a17491fcf) (fifty), [`d0600fd`](https://github.com/P2i-Lab/z486/commit/d0600fd0c2fcf475c5125d5429184f1bd296a400) (twenty-eight), [`0a2926d`](https://github.com/P2i-Lab/z486/commit/0a2926d05691c0394d3418d90e7dda3cd1507459) (twelve), [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94), [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) and [`4b6c843`](https://github.com/P2i-Lab/z486/commit/4b6c843230c4fcaca848fbed0dec7ab283f26833) (twelve). Nearly every one is compared, in simulation and at every clock, with the circuit that it replaces.

One read per register and per descriptor instead of several freed 1,681 of the chip's 41,910 logic modules: [`74f5a2d`](https://github.com/P2i-Lab/z486/commit/74f5a2da9bfa70bdab16184284cca8dde6d939b2).

The faster clock also needed room. The same work in fewer logic blocks, [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) and [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94), took the Fast core from 97 % of the chip (z486fast23) to 85 % (z486fast28). The z586 takes 86 %, with the MiSTer's whole HDMI scaler back beside it.

**The z586 runs at 105 MHz, not at 110.** We tried both with one trial core that can run at either: on our MiSTer, it made mistakes at 110 MHz within 14 seconds, and none at 105.

## 8. Tests and tools

In [`tests/p2i`](tests/p2i) (its [README](tests/p2i/README.md) explains each one):

- **442 test programs**, from `LEA` with every addressing form to copies of every size with faults, interrupts and the trap flag. With those of z486 and some that are not in the repository, we run 830 on each core.
- **A real Intel processor as the judge:** [`tests/p2i/realcpu`](tests/p2i/realcpu) runs a test program on the processor of a Linux PC, from the same starting state, and compares what it writes with ours: [`384b393`](https://github.com/P2i-Lab/z486/commit/384b393084a5ce2d24408a763209157cdf0ecef2). 233 of our programs must give back results found that way (or, where that processor differs from a 486, those that the manuals of Intel ask for). Those of the last corrections, [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0), are not in the repository yet.
- **For the cores of January 2027,** we ran a list of 691 programs on each, 97 programs on the z586's new short ways, and 63 that hold 20,619 pairs of instructions, with interrupts on top. The last two groups have a real Intel processor as the judge.
- **On the MiSTer itself:** a [test floppy](https://p2i-lab.com/486/#test) runs small random programs again and again, and compares them with what a real Intel processor gave. The z586 ran for half an hour without a mistake, and the z486dx2 for 3 minutes.
- **`make` in `tests/`** builds the z586's processor. [`p2i_clocks.asm`](tests/p2i/p2i_clocks.asm) measures the clocks of common instructions.
- **Pairs of instructions:** `gen_p2i_pairs.py` writes programs in which most pairs of 212 instruction forms follow one another. We run 53 of them, with fast and slow memories. One of them found the `ARPL` fault above.
- **`x87rand.py`:** random x87 programs, whose results are compared with those of a real x86 processor. The last 600 gave the same answers on both cores.
- **More random programs**, each compared with a slower or simpler way of running it: caches and self-modifying code (`memrand.py`), page walks (`pgrand.py`), page faults (`pfrand.py`), branches (`jcrand.py`), and others, with interrupts or DMA writes on top.
- **Page faults:** 48 forms of x87 instructions, with a handler that restarts the instruction or skips it.
- **The bench** can also reset the processor in the middle of a program, let a program move the A20 line, raise the x87's interrupt as the PC does and change the speed setting: [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94).
- **Six corrections to the runner of the SingleStepTests** (public recordings of a real 386, one instruction at a time): [`a3b0bad`](https://github.com/P2i-Lab/z486/commit/a3b0bad08d8e0481ca9e2667a5d1807cf450069e).
- **Statistics of where each clock goes**, for a whole Windows or Quake session: [`7fffc12`](https://github.com/P2i-Lab/z486/commit/7fffc1298c7d1545280e922d43d60d87efdd265d), [`9b76a4c`](https://github.com/P2i-Lab/z486/commit/9b76a4c3ecf5ebcd375c90592a487c373d20f5a9), [`9e6c42f`](https://github.com/P2i-Lab/z486/commit/9e6c42f59189524736ae90d045595a1a375ebbe1).

## 9. Known limits

As far as we know, only programs in error or unusual systems meet the first three.

- **The x87's error interrupt (IRQ 13):** when the PC restarts with Ctrl-Alt-Del or after a triple fault while an x87 error is waiting, the request stays, and a program that later makes an unmasked x87 error freezes instead of being told. A reset from the MiSTer's menu clears it. And the BIOS's own handler of this interrupt gives the register AL back changed.
- **An interrupt vector beyond the end of the IDT**, when the page there is not present, gives a page fault instead of #GP.
- **The alignment check (exception 17)** of a 486 is missing: a program can set its two switches (AM in CR0 and AC in the flags), but a misaligned access at level 3 never raises the exception.
- **On the 486 core, a few instructions still take more clocks than on a 486DX2-66,** among them `LSL` (30 instead of 13), `LFS` and `LGS` in protected mode (21 instead of 15.3), `POPA` (17 instead of 11.5), `CALL` [m] (7 to 8 instead of 6.4) and `IRET` to the same level (27 instead of 25.5).
- **The 486 core** does not count the time that a 486 spends on a page walk (a miss in its address-translation cache).
- **Pentium instructions:** the 486 core has none. The z586 has those of section 5, and no others: no MMX, no pages of 4 MB, none of the Pentium's additions to virtual-8086 mode and to debugging. `CPUID` says so.

## 10. Every commit

**November 22**

- [`5a1f9c6`](https://github.com/P2i-Lab/z486/commit/5a1f9c6d39194116d0b93f719eb2ff68069d4204) x87: the operand probes of the 386 microcode (bus codes 08 and 0C)
- [`b158a24`](https://github.com/P2i-Lab/z486/commit/b158a248f88b9950acba3e3cbd508f945042c676) x87: fpu64, the P2i Lab x87 (64-bit significand) behind the x87_control interface
- [`d2280df`](https://github.com/P2i-Lab/z486/commit/d2280dff2f07e590a78cfb71406649b8298980e2) tests/p2i: x87 page-fault matrix, 486 reference for the transcendental cases
- [`46b6def`](https://github.com/P2i-Lab/z486/commit/46b6defa5028e47ca68e42c00ee638754da4686d) The code-segment limit on the sequential flow of instructions
- [`065f3e2`](https://github.com/P2i-Lab/z486/commit/065f3e22e85a267bda05f18075ef4ea97933f4f1) fpu64: co-simulation hooks for the whole-system harness; WSL helper scripts
- [`9456a08`](https://github.com/P2i-Lab/z486/commit/9456a08f246ab3cf7359efb6430b2b46764fc0f8) tests/p2i: x87 boot check for the whole-system simulator
- [`89ec8ee`](https://github.com/P2i-Lab/z486/commit/89ec8ee5c46fef77e02daab2ed0b0d61ebb9c24d) pace486: Intel486 instruction durations; x87 durations and stopped stores (fpu64)

**November 23**

- [`5bebde9`](https://github.com/P2i-Lab/z486/commit/5bebde957b851ede31974870fcfd4f4fd60100c1) pace486: no credit while the CPU waits for the x87; x87 instruction bench
- [`f4d242e`](https://github.com/P2i-Lab/z486/commit/f4d242e8c1305b1d98f542d14bdeacf0c13f4b05) x87 fast paths, step 1: integer m32 loads, m32 stores in 16-bit code, limit and pointers
- [`12254df`](https://github.com/P2i-Lab/z486/commit/12254dfb91a59edda0e69c30c435bd56fea45b85) x87 fast paths, step 2: direct m64 load (fpu64)
- [`3b6639a`](https://github.com/P2i-Lab/z486/commit/3b6639a4d8f59924976298f858c75cb1565cd112) x87 fast paths, step 3: direct m64 store (fpu64)
- [`c64edbd`](https://github.com/P2i-Lab/z486/commit/c64edbd33f66e0d6014c322d52352c54835a0735) x87 fast paths, step 4: FNSTSW AX reads the status word directly (fpu64)
- [`062ad89`](https://github.com/P2i-Lab/z486/commit/062ad89c79b72d81a5cb5c99054f6114dfbbd510) x87 timing: FWAIT and ESC wait for a direct command; their clocks come after the wait
- [`df6bfa3`](https://github.com/P2i-Lab/z486/commit/df6bfa37b6e843b0d6089b1675110d98285dc3f7) x87 timing: time beyond the 486 duration is a delay that the CPU catches up
- [`7fffc12`](https://github.com/P2i-Lab/z486/commit/7fffc1298c7d1545280e922d43d60d87efdd265d) pace486 statistics: what-if model of the catch-up credit (simulation only)
- [`041b7fa`](https://github.com/P2i-Lab/z486/commit/041b7fa46f26b95efdcb4b29857fd5a8339a32d0) x87 fast paths, step 5: the direct stores start ahead of the destination check (fpu64)
- [`a3fe756`](https://github.com/P2i-Lab/z486/commit/a3fe75615f58d462e770396b3b6247863969065e) x87 fast paths, step 6: FNSTCW m16, FNSTSW m16 and FLDCW m16 direct (fpu64)
- [`df49a69`](https://github.com/P2i-Lab/z486/commit/df49a694b3610ca4e0ddf6a1d3383e4e9b824b71) x87 fast paths, step 7: FSTP m80 and FLD m80 direct; the direct queue keeps its operand (fpu64)
- [`c687cff`](https://github.com/P2i-Lab/z486/commit/c687cff02b39cc10cd8220f928c02d2f9433ec48) tests/p2i: operands that reach the end of a real-mode segment (report, not a judgement)
- [`495d699`](https://github.com/P2i-Lab/z486/commit/495d699d313131ce6bedf93fe3b5571c5bb3fdfb) pace486: catch-up credit of 128 clocks (Windows 3.11 was 5 to 10 % slow at the 486DX-33 rate)
- [`45216db`](https://github.com/P2i-Lab/z486/commit/45216dbb9ce8baf539fd26ee7f01a51a9f7a48fa) tests/p2i: random x87 programs against a real x86 CPU (x87rand)
- [`1537159`](https://github.com/P2i-Lab/z486/commit/15371593e8b2fdc40287519a3d830f1368f7642b) tests/p2i/x87rand: mode 2 (integer writes and reads around the x87 accesses, more instructions)
- [`22cdbb4`](https://github.com/P2i-Lab/z486/commit/22cdbb4c03363a79f4320b1cb9de8b8077046c37) fpu64: an abandoned x87 command no longer reaches the FPU

**November 24**

- [`5719f9e`](https://github.com/P2i-Lab/z486/commit/5719f9eb4cb413297feff6588484c2d22d10bf80) 16-bit code: early CALL redirect, direct POP and near RET, loads wait behind a write
- [`fb07703`](https://github.com/P2i-Lab/z486/commit/fb0770366716cb70f5ca7205fb6edcf11c3c22d7) 16-bit stack fast paths: exact limit of a page-granular stack, POP behind a PUSH, tests
- [`228dba4`](https://github.com/P2i-Lab/z486/commit/228dba408b517013ff240f43f7a60efc2b17d317) 16-bit CALL: the early redirect is withdrawn (MS-DOS hung at "Starting MS-DOS...")
- [`afaf201`](https://github.com/P2i-Lab/z486/commit/afaf2014cfac5df873b390df9ca6c00fd2c3d02f) Descriptor load: no Accessed write when the bit is already set, as a 486
- [`ccfd901`](https://github.com/P2i-Lab/z486/commit/ccfd901542ae4805f6542b375295ffd22be59578) 16-bit CALL: the early redirect again, the target kept at issue formed from issue_start
- [`8cd188b`](https://github.com/P2i-Lab/z486/commit/8cd188b0f5f6abd5c1116b80d520fd14fbe6823b) PUSHA and POPA without their microcode loops
- [`46cd950`](https://github.com/P2i-Lab/z486/commit/46cd9508c29e6607947fb733dc99a6af91091ea3) Real-mode far transfers: the tail without its five idle words; POPA takes ESP from IND
- [`0383e67`](https://github.com/P2i-Lab/z486/commit/0383e67991912ccbdb71baefa07039cd592dcb81) Descriptor load shortcut: the cache is filled through SEG_CMD_DESC, not a port of its own
- [`cb28324`](https://github.com/P2i-Lab/z486/commit/cb2832487d21db9f4d89d319a02d482021cd7bb2) CLI and STI: no prefetch restart before the flag operation
- [`74f0dd9`](https://github.com/P2i-Lab/z486/commit/74f0dd9267bf1a1ae9b994f2023bf783dfc90241) Real-mode IRET: the EFLAGS mask as one ALU constant
- [`b836d93`](https://github.com/P2i-Lab/z486/commit/b836d93e49978bcb75ee553af008510ee0b4a09e) pace486: assumption 4 of the 486 clock counts (address register written just before)
- [`092a22c`](https://github.com/P2i-Lab/z486/commit/092a22c3bc2b055f24bcc790d3b2a3c041163a76) 16-bit CALL rel: a bounded branch uStep, as the 32-bit one
- [`e08dfa3`](https://github.com/P2i-Lab/z486/commit/e08dfa3a8aaaccdd50318d27edc56eff0cc2d477) A microcode instruction takes the dead slot of a register-only predecessor (B1m, stage 1)
- [`3ac44ec`](https://github.com/P2i-Lab/z486/commit/3ac44ec6fc61e2f03ed78ba61b1effeaf4cf024f) B1m, stage 2: a microcode instruction behind a direct load, a POP, a store or a push

**November 25**

- [`e10d44f`](https://github.com/P2i-Lab/z486/commit/e10d44f54ff893262ac604ade210a017424138b7) PUSHF, CALL r/m (memory) and real-mode POP ES / DS: one word shorter each
- [`2b4acfd`](https://github.com/P2i-Lab/z486/commit/2b4acfd015e286bc4d4d1ea82bc63bba9abe1e63) pace486: assumption 2 of the 486 clock counts (misaligned accesses)
- [`6df09f1`](https://github.com/P2i-Lab/z486/commit/6df09f1cf75b9cb489a2912520d3dae210ff9b28) l1_cache: store queue of 8 entries; bench memory with slow writes
- [`6536f2f`](https://github.com/P2i-Lab/z486/commit/6536f2f27fdf84f5eaac7b42db0658755f476cfd) fpu64: no freeze when "CPU Timing" goes back to Fast during an x87 instruction

**November 26**

- [`fda9b80`](https://github.com/P2i-Lab/z486/commit/fda9b8058855ea1924fcd014b58c059159937fb8) microcode: shorter real-mode IRET, POP SS in real mode, protected-mode segment loads
- [`eb0b87a`](https://github.com/P2i-Lab/z486/commit/eb0b87acd543d45527b7f839a57b807fc809b890) l1_cache: store-queue forwarding without the rotation and the slot chain (timing only)
- [`19ca1a0`](https://github.com/P2i-Lab/z486/commit/19ca1a0b52a6793311a2620830396004c0f4566a) microcode: IRET to V86 mode without the segment loop
- [`3778082`](https://github.com/P2i-Lab/z486/commit/37780820d5b34d4ee813911f4a846b5e8b2947b6) INT n: shorter entry in real and V86 mode; INT n / INT 3 / INTO skip the inert 89F
- [`b624cba`](https://github.com/P2i-Lab/z486/commit/b624cbada09a8682e97a1647bf163a7696d800a9) pace486: returns to an outer privilege level charged as on a 486
- [`24a8716`](https://github.com/P2i-Lab/z486/commit/24a8716820c1f83e96c911fd144b180654c27be5) address_unit: the +-4 test of IND_DELTA registered with ind_delta (timing)
- [`1836a87`](https://github.com/P2i-Lab/z486/commit/1836a87dd9d729da3522ab1f6db7b8420a204112) segmentation_unit: registers written with the instruction issue at the last level (timing)
- [`8331dca`](https://github.com/P2i-Lab/z486/commit/8331dcadc3726ccc8aa5a2f95827c644f4291638) l1_cache: store-queue forwarding with a registered own-byte mask per slot (timing)
- [`c2370f7`](https://github.com/P2i-Lab/z486/commit/c2370f7af08b315fcb1a1b04b109b7cec2cc1069) shifter: the captured-source decode registered with the microcode word (timing)
- [`94dced5`](https://github.com/P2i-Lab/z486/commit/94dced5572a9fdf1c6c2785664cc9273c3d50cb9) segmentation_unit: LAR / LLIM / LBAS readback selected by the issue at the last level (timing)
- [`7707389`](https://github.com/P2i-Lab/z486/commit/7707389ce15ec458fbd1dd771bed3baca7ceacf8) z486: 16-bit stack room check against a threshold registered with the SS descriptor (timing)
- [`24fd1fa`](https://github.com/P2i-Lab/z486/commit/24fd1fa9d7053eaf137129c46131528c3a9f3d9c) address_unit: one shared IND adder at the last level of exec_ind_r (timing)
- [`a2bfa41`](https://github.com/P2i-Lab/z486/commit/a2bfa41e29de1bb8a775e6fca59085ce25e34882) l1_cache: request accept without the store-queue factor, the idle branch on cpu_valid (timing)
- [`cff53d3`](https://github.com/P2i-Lab/z486/commit/cff53d3cbe989c61cf80320369a4ba565e450276) z486: dead-slot port select after the decodes of the next microword (timing)
- [`755baff`](https://github.com/P2i-Lab/z486/commit/755baff097939e029833471b5b29ce58d46aabe4) decoder: group ROM read on two ports, the flush select behind the ROM (timing)

**November 27**

- [`b1f8cf1`](https://github.com/P2i-Lab/z486/commit/b1f8cf1fe3f1d160417268f8e2fd6ebf22fd2b48) z486_platform: Z486_KEEP_NODE, a keep attribute for combinational nodes (timing)
- [`584be98`](https://github.com/P2i-Lab/z486/commit/584be98ea0215996df95f5ff8d34a4939c43474f) protection: descriptor forward without the dead PTOVRR accessed-bit term (timing)
- [`29fd64f`](https://github.com/P2i-Lab/z486/commit/29fd64fd835cb39c694e211a40885f1636d6a25d) event_control: seq_advance without its i_issue term, always overridden by pb_slot (timing)
- [`0cb4d1e`](https://github.com/P2i-Lab/z486/commit/0cb4d1e61d37d3bf4c2a9fced6afc82e42e747d7) z486: code-limit check as one compare of issue_start against limit + 1 - length (timing)
- [`23799ce`](https://github.com/P2i-Lab/z486/commit/23799cec514f9a34a8c130bbdbf5ac74f203ad04) decoder: no literal-fit test in the D1 JMP/CALL term of decq_has_jmp_call (timing)
- [`33fb517`](https://github.com/P2i-Lab/z486/commit/33fb51798509506f3c5f1dc3ac701b94561bbb96) prefetch: D1 window select with i_issue last, no 4-bit advance compare (timing)
- [`db90068`](https://github.com/P2i-Lab/z486/commit/db900681cdde706ef3cb8017881094b4378ce46d) address_unit: segment base and the two EA terms in one carry chain (timing)
- [`fc3dcc8`](https://github.com/P2i-Lab/z486/commit/fc3dcc8513cc517b15b27ef9883a5c9648dbfc18) address_unit: issue-time LAR / LLIM / LBAS readback at exec_ind_r's last level (timing)
- [`3bed8b3`](https://github.com/P2i-Lab/z486/commit/3bed8b39f70181303b1c78a81a60bf7c79f0a37d) data_access: load write-back token and EX hit without the segment-fault cone (timing)
- [`18d25c3`](https://github.com/P2i-Lab/z486/commit/18d25c35e45814eef2298992a2f2cc63a3189fbc) z486: two preserved copies of op_size_du, for the shifter and the ALU-source read (timing)
- [`7c293d6`](https://github.com/P2i-Lab/z486/commit/7c293d63872955a85d573c22cbf7a98c26f96430) data_unit: sigma's next state as one final 4:1 select, hold on a clock enable (timing)
- [`dfd5d51`](https://github.com/P2i-Lab/z486/commit/dfd5d513ffb1db1abbe06c6c6ba84c0505c60626) shifter: GPR reads at the last level of high_word / low_word, swap folded in (timing)
- [`78248ef`](https://github.com/P2i-Lab/z486/commit/78248ef55e0e52d29b61e9a54627c5f541ee5fb6) shifter: flags_cf next value as one AND-OR of the barrel taps (timing)
- [`fa76a28`](https://github.com/P2i-Lab/z486/commit/fa76a28de7994c269d04b958282384809c95141f) paging_unit: OPR_R read placed per data source, x87 and 486SX sink selects last (timing)
- [`92049c9`](https://github.com/P2i-Lab/z486/commit/92049c904f5286ac755dd8f3e0e53809612a482d) prefetch: D1 byte availability k1q_avail from the pointers, no serial carry chains (timing)
- [`89cd4c4`](https://github.com/P2i-Lab/z486/commit/89cd4c4bdf5ef0751f1add83bcb53ecab0379a51) z486: SP room compare at the candidate's last LUT, SS and DS flat flags as registers (timing)
- [`be26e78`](https://github.com/P2i-Lab/z486/commit/be26e781afc9674686c0ce0ee0fbcb4c76e69e59) prefetch: drop the victim copy of a branch-target line written in the cycle it moves (SMC fix)
- [`35055f2`](https://github.com/P2i-Lab/z486/commit/35055f2817adfad2a56c1947845f66d8233c4897) microcode: a private #GP(vector\*8+2) prologue for a software INT n whose gate check fails (realism)
- [`af3df76`](https://github.com/P2i-Lab/z486/commit/af3df76ed169be172babdfa0e6c780a3e08634aa) data_access: MOVS and CMPS reads let a scratch-only next word run in their resolve cycle (realism)
- [`407bd8f`](https://github.com/P2i-Lab/z486/commit/407bd8f9d24edee0262d3827db7cf1d06a7487ec) microcode: PUSHF / PUSHFD in real and V86 mode in four words instead of six (realism)

**November 28**

- [`8717f41`](https://github.com/P2i-Lab/z486/commit/8717f41612f008719ca7d6b66a91f0b1707f0896) microcode: LDS / LES in real and V86 mode in six words instead of seven (realism)
- [`93d9175`](https://github.com/P2i-Lab/z486/commit/93d917503469c3042071731a936351b78a66c902) microcode: REP SCAS in six words per element instead of eight (realism)
- [`fc9dc61`](https://github.com/P2i-Lab/z486/commit/fc9dc61323b0a93fe6fe520cec8e7a3525013374) prefetch: no sequential fetch between a CALL / JMP r/m and its flush (realism)
- [`53e86ed`](https://github.com/P2i-Lab/z486/commit/53e86ed145acde5a1f16463b2b6e6d707b8f75a9) segmentation: SS room threshold and flat flags from each command's own source (timing)
- [`807116e`](https://github.com/P2i-Lab/z486/commit/807116e96693406d573d50f50c9c414c7f4c425a) prefetch: branch-target line compares without a carry chain after the displacement (timing)
- [`987cb31`](https://github.com/P2i-Lab/z486/commit/987cb3102cddb22d0369b53a8b88c5392ddadd8e) microcode: CALL / JMP [m] restart the prefetch straight from the pointer (realism)
- [`fe49e7d`](https://github.com/P2i-Lab/z486/commit/fe49e7d3558cde54d7e614750d2240a01ffc3260) data unit: a real-mode / V86 IRETD loads AC from its flags image (realism)
- [`d4af171`](https://github.com/P2i-Lab/z486/commit/d4af171b7f4293f59664753120efdbdce00959aa) shifter: data size copies, the SHIFT1 setup and the SHIFT2 OF as AND-ORs (timing)
- [`b63672d`](https://github.com/P2i-Lab/z486/commit/b63672dc71e8cd109e78be2c49cc0fb976e54f24) decoder: UMOV r, r/m (0F 12 / 13) runs in the MOV direction, and its source read is predicted (realism)
- [`e956151`](https://github.com/P2i-Lab/z486/commit/e956151bda02c5becb0013f8d2cd1ea05aac2436) Revert "shifter: data size copies, the SHIFT1 setup and the SHIFT2 OF as AND-ORs (timing)"
- [`0fd1fbb`](https://github.com/P2i-Lab/z486/commit/0fd1fbbfcd2599422f1ac6c8d97ce4e92e2a4160) data access: a direct load past its segment's limit raises #GP / #SS, as the microcode path (realism)
- [`44f6b81`](https://github.com/P2i-Lab/z486/commit/44f6b8100114ecbce65f936233ef2bb2888c1514) tests/p2i: the real CPU's rules at the end of a 64 KB segment (far pointers, stack pops)
- [`cb3594e`](https://github.com/P2i-Lab/z486/commit/cb3594ed940cb1f100d598ea6f58055de90197d1) decoder, data unit: LOCK before REP raises #UD; REPNE STOS keeps its count on a fault (realism)
- [`a3b0bad`](https://github.com/P2i-Lab/z486/commit/a3b0bad08d8e0481ca9e2667a5d1807cf450069e) tests: the real-mode single-step runner judges what is the CPU's (six fixes)
- [`420befd`](https://github.com/P2i-Lab/z486/commit/420befdccc1174b7bd085fc44a3537704893c78b) data unit: the shifter's GPR reads from the per-register views, one LUT shorter (timing)

**November 29**

- [`c525e97`](https://github.com/P2i-Lab/z486/commit/c525e97bd9aa657d58ce471d2404c8e8e3939aba) shifter: the memory operand OPR_R joins at the pre-select level, two LUTs earlier (timing)
- [`68d4137`](https://github.com/P2i-Lab/z486/commit/68d41371bbb39cfeb43ba86cf64c022b2360e169) decoder, prefetch: group ROM port A split by the source of the preread opcode byte (timing)
- [`9fec49e`](https://github.com/P2i-Lab/z486/commit/9fec49eb1d1f32b3bfeb7048578687f14996e6f9) decoder: the entry ROM's opcode byte from the byte-0 sources, the fill pick last (timing)
- [`9e35c91`](https://github.com/P2i-Lab/z486/commit/9e35c916f9cf8facd7ff1337d4972317462998de) prefetch, decoder: D1 preread position by cases of the advance, the decisions last (timing)
- [`d0d10f2`](https://github.com/P2i-Lab/z486/commit/d0d10f24f8a063670ad744213e0921785082afaa) prefetch: a private kept copy of the preread position for the ROM-byte selects (timing)
- [`0bc4b38`](https://github.com/P2i-Lab/z486/commit/0bc4b381e4365c29b222aef4dba3f8acc8486500) data unit, shifter: SIGMA takes the barrel before the shifter's overflow select (timing)
- [`0aec3c0`](https://github.com/P2i-Lab/z486/commit/0aec3c0bf3cc77524c9a8971466d3036f8994331) data unit: the deferred-load forwarding mask as a register of its own (timing)
- [`8304405`](https://github.com/P2i-Lab/z486/commit/830440559141a3317ef3fb481a2fcbd3df2fd083) shifter: the SHIFT2 flag value registered before the overflow select (timing)
- [`7a55daf`](https://github.com/P2i-Lab/z486/commit/7a55daf98ed783645b7688b983a38b99653c1efd) shifter, data unit: the barrel input as one AND-OR of the forwarded GPR views (timing)
- [`43fa1df`](https://github.com/P2i-Lab/z486/commit/43fa1dfea1a5cdcfa126c76621cfcb0013e40dbf) shifter: SHIFT2 CF and OF formed after their flops from registered barrel taps (timing)
- [`2e1eed3`](https://github.com/P2i-Lab/z486/commit/2e1eed381ff6e5c1ea9a1fcdcb228c400e8f6daa) paging unit, data access: preserved copies of OPR_R and of the load forwarding mask (timing)
- [`e30a64b`](https://github.com/P2i-Lab/z486/commit/e30a64b6a006c0cc818fbf62596195f118aee972) ucode_rom: the x87 F8 predecode as a kept node, the late register enable after it (timing)
- [`1823c3a`](https://github.com/P2i-Lab/z486/commit/1823c3aeae492369be53917806053de8f5e292eb) paging unit: the 486SX read sink of the OPR_R write-back formed locally (timing)
- [`f049b40`](https://github.com/P2i-Lab/z486/commit/f049b4031efc712f3a7c2bdb2466333f1b7affd5) segmentation: the limit check's size fault as three equality compares (timing)
- [`07533fe`](https://github.com/P2i-Lab/z486/commit/07533fe920cda49a9568bde8f6ad9f163cb7ccd5) data access: the limit check of a direct load that waited in the replay slot (realism)
- [`0ebc976`](https://github.com/P2i-Lab/z486/commit/0ebc9761c8579b15082f50f6c2cf75ad09834f76) Revert "paging unit, data access: preserved copies of OPR_R and of the load forwarding mask" (timing)

**November 30**

- [`1820f70`](https://github.com/P2i-Lab/z486/commit/1820f70bfeef0f8a66b6c3e031554e1fe7c463a5) pacer: bus486, the bus of a 486 board (write buffers, line fills, video memory)
- [`0e1c3b8`](https://github.com/P2i-Lab/z486/commit/0e1c3b870a1430a49093f46810b64199e8f43610) pace486 (simulation): +pace_x87_native, the x87 without 486 durations while the pacer counts
- [`b2e03fc`](https://github.com/P2i-Lab/z486/commit/b2e03fcd4544d6849b69cd0ab92e9ee7ea9eac80) fpu64 arith: faster multiplier, SETUP straight to MUL / DIV / SQRT
- [`f0a0a71`](https://github.com/P2i-Lab/z486/commit/f0a0a7155793762238b42207327346d230f31a86) fpu64 core: write-back in the done cycle, fpu_arith started from the operand state
- [`0d73623`](https://github.com/P2i-Lab/z486/commit/0d736231aab43bfc2c6a50939eeb0f815e8b25a8) fpu64 core: FST / FSTP m32 and m64 of an exact value without fpu_arith
- [`f58ea10`](https://github.com/P2i-Lab/z486/commit/f58ea106b9ddd09549af9486568586de94900b7a) fpu64 core: dispatch at the command, register-RAM forwarding
- [`6ebdb8b`](https://github.com/P2i-Lab/z486/commit/6ebdb8b690ddaabd13d25343dba6abef3380403d) B1m stage 2b off: Windows 95 boots again

**December 1**

- [`48c288a`](https://github.com/P2i-Lab/z486/commit/48c288a317cc9e5007fb311c7f49905c1b25dbfe) x87 R13: at Fast, register forms wait for the bridge instead of falling back
- [`6f506a0`](https://github.com/P2i-Lab/z486/commit/6f506a0b5e82a8899668272ce9b19dd01911a464) x87 R14: the 486 timeline of x87 code, exact at the 486 rates; R13 hold at all rates

**December 3**

- [`3582b37`](https://github.com/P2i-Lab/z486/commit/3582b37ae8e371b9526c68a7dd3a7ff76475ef1c) x87 R12: the direct loads hand their operand to fpu_core with the command
- [`47832f7`](https://github.com/P2i-Lab/z486/commit/47832f78e7d4496a6c2f7c2afc46f9372bf936b4) x87 R14 timing: the pacer's pending-command signal without the same-cycle drop
- [`5f8a83a`](https://github.com/P2i-Lab/z486/commit/5f8a83acd142690249d5da0e7dac590a517a785e) pace486 timing: block and release_ready worked out on each candidate of the next debt
- [`70e3591`](https://github.com/P2i-Lab/z486/commit/70e3591371e612307b6108fe38bbae60d57c3f3e) x87 R10: FXCH by register renaming at Fast
- [`66d140d`](https://github.com/P2i-Lab/z486/commit/66d140d4eb9274be2419d62b3ba642d192f0beea) pace486 check: no block / release compare in observe mode
- [`9b76a4c`](https://github.com/P2i-Lab/z486/commit/9b76a4c3ecf5ebcd375c90592a487c373d20f5a9) sim: cause counters per instruction form (+pace_why) and a front-end trace
- [`16b1e1b`](https://github.com/P2i-Lab/z486/commit/16b1e1bc3f6c44a5f760eb5a0989ba9466f9510b) prefetch fe8: a branch's waiting target request becomes its flush fetch, buffered for the next pass
- [`0c3849c`](https://github.com/P2i-Lab/z486/commit/0c3849c222eab1e4bad58a9ac76d94d5b2f011b3) B1a: the reader of a direct ALU load issues at the load's retire word

**December 4**

- [`906b28f`](https://github.com/P2i-Lab/z486/commit/906b28f037145204ff37d2b449606c4354374d21) spre: a direct store yields the L1 read port to the next load's probe
- [`b2fa588`](https://github.com/P2i-Lab/z486/commit/b2fa5886c75db01aee64562e374727c51af4377e) spre2: the next direct load probes in the store's first S_SPRE cycle
- [`d218944`](https://github.com/P2i-Lab/z486/commit/d2189443656ee7c40918a4880e8f2796c4ae249b) spre3: a second replay place for the load issued beside a miss in S_SPRE
- [`63ac2e8`](https://github.com/P2i-Lab/z486/commit/63ac2e8ce60e79718a8423c1385aee3d92f8af40) x87/fpu64: fpu_arith done from S_RND2 for a rounded result in range (R5)
- [`d7111db`](https://github.com/P2i-Lab/z486/commit/d7111dba14d7e1ee75df45320d4dc06e0e2fd4d6) x87/fpu64: fpu_arith starts in the operand state itself (R14-lite)
- [`c9150f4`](https://github.com/P2i-Lab/z486/commit/c9150f4e85ab3832f7dd7cb532eb197258adcac4) x87/fpu64: three state folds in fpu_arith: add, compare, FIST (R16)
- [`6ea255a`](https://github.com/P2i-Lab/z486/commit/6ea255a4af09c67dcc8af57691d60cb0ff13adc7) x87/fpu64: shifts in one or two cycles, packs from S_NORM (R17)
- [`f07ab00`](https://github.com/P2i-Lab/z486/commit/f07ab0067f9ebe27c5b641978407e5bde005d1c5) x87/fpu64: S_MUL_END adds the last multiplier chunk itself (R18)
- [`b21ec22`](https://github.com/P2i-Lab/z486/commit/b21ec227ad85353281720bad6978a1ecb46f0ae2) x87/fpu64: the next command taken in the last state (R19)
- [`a51bc66`](https://github.com/P2i-Lab/z486/commit/a51bc661a878c529e7b02e12b5f043bbac393d5a) x87/fpu64: the rounded result in S_RND2's own cycle (R20)
- [`7df9afa`](https://github.com/P2i-Lab/z486/commit/7df9afaa3a3887f99078730661b2910c4c87fab1) z486: no direct x87 path in the cycle of a CR0 write (#NM right behind LMSW)
- [`9a70892`](https://github.com/P2i-Lab/z486/commit/9a708925e9735d302666dda3eba3fac24186d71c) x87/fpu64: loads written back at the end of their conversion, exact stores straight out (R21)
- [`4fc6cf1`](https://github.com/P2i-Lab/z486/commit/4fc6cf12d0d36aa98ccdce4fbf708075882f3e11) x87/fpu64: shorter paths and fewer multiplexers, same cycles (M1-M4)
- [`b9656a9`](https://github.com/P2i-Lab/z486/commit/b9656a9985131fe7aabd80578f4e93e49cd7f260) x87/fpu64: register file, opb and obuf written through one multiplexer each (M5, M6)
- [`378b6f5`](https://github.com/P2i-Lab/z486/commit/378b6f5d5d20eb970ef088aba373ea35e381bbc0) prefetch: bytes 2-7 of the preread window by source too (M7, timing)
- [`9e6c42f`](https://github.com/P2i-Lab/z486/commit/9e6c42f59189524736ae90d045595a1a375ebbe1) sim: the cycles of each instruction address by cause (+pace_eip)
- [`9f2afa8`](https://github.com/P2i-Lab/z486/commit/9f2afa8c38f6a27530899f0e6597e896f06b3e9d) Fast core: CMP / TEST with a memory operand as direct ALU loads (cmpd)
- [`af478c6`](https://github.com/P2i-Lab/z486/commit/af478c60bb502fca4f6afaf8f33ca30cfb89b1db) Fast core: no D2 hold for register forms behind a load (regform)
- [`34c662e`](https://github.com/P2i-Lab/z486/commit/34c662ebd381b8b8936bf2310e63252ccc2478a7) Fast core: ADC / SBB right behind a flag writer (flagfwd)
- [`3125d7a`](https://github.com/P2i-Lab/z486/commit/3125d7a57a505dafc0438bebc3fa038ec9044e75) Fast core: posted VGA memory writes (vgapost)
- [`359c1f6`](https://github.com/P2i-Lab/z486/commit/359c1f61c901aab4999fba94facfbe3e939d8c02) Fast core: an ALU load's dead slot for an independent successor (aluslot)
- [`e11a02a`](https://github.com/P2i-Lab/z486/commit/e11a02a094436d7a01779bff782038781a5f37d7) Fast core: a backward Jcc halts the sequential prefetch (bjcc)
- [`b09d5c9`](https://github.com/P2i-Lab/z486/commit/b09d5c9d5b49de08ad3d671dcd9fa727cd807a5d) Fast core: a flag writer in an ALU load's dead slot (aluslot2)
- [`5d46215`](https://github.com/P2i-Lab/z486/commit/5d462156e90de4c8f8076dbccc8f314a6ba35165) tests/p2i: p2i_aluslot2 with the accumulator forms

**December 5**

- [`9f80ed8`](https://github.com/P2i-Lab/z486/commit/9f80ed8ff27d0fd2e15e65b801f4e17032dec761) x87/fpu64: division and square root stop at the precision control (R11)
- [`6db84f0`](https://github.com/P2i-Lab/z486/commit/6db84f0b69335dfe10bbba389d11df0d5696e6b8) Fast core: IMUL / MUL in one DSP start (fmul)
- [`e04dcf5`](https://github.com/P2i-Lab/z486/commit/e04dcf5f09bae44511bc3bc617e18a98d2377542) Fast core: register shifts by an immediate or by 1 in one word (sh1c)
- [`fe1012c`](https://github.com/P2i-Lab/z486/commit/fe1012ca69667cd5aa45a2b1002dddbcfc4ca379) prefetch: a fast RMW store ends the buffered branch-target line (rmwkill)
- [`d10f22b`](https://github.com/P2i-Lab/z486/commit/d10f22bcd1935cde298dbb7342f306b74ed9d46d) prefetch: compare a store with the buffered lines on the in-page line and the next one (speckill)
- [`e1ad3df`](https://github.com/P2i-Lab/z486/commit/e1ad3dff075a75ed69c6fabeebdcb4e138b961bf) z486.sv: rmwkill's port connection beside rmw_fast_phys_r
- [`9909244`](https://github.com/P2i-Lab/z486/commit/9909244ebd7b799efd91bbdf880fde3f24625a32) Fast core: a branch into the prefetch queue takes its target line from the queue (qcap)
- [`6834495`](https://github.com/P2i-Lab/z486/commit/683449564a0e2f13095350c4f40efaccd1bd5014) cache: an I-cache line fill waits for a queued store to its line (fline)
- [`b14d2ba`](https://github.com/P2i-Lab/z486/commit/b14d2baab143941686d91b49bd9e98d63961dc71) z486: the 486 core's FPU rate is never 0 (t486)

**December 6**

- [`43e38f0`](https://github.com/P2i-Lab/z486/commit/43e38f001cb9d0f481ce7fdbf13f49cf90e2e064) data_access: a direct load across a dword reads both dwords from the L1 (xload)
- [`2d9d297`](https://github.com/P2i-Lab/z486/commit/2d9d29776043cc5a6ef1feff7616ffd1fbbd10bd) l1_icache: a store's tag clear wins over a fill at another set (snoopway)
- [`a27ebfa`](https://github.com/P2i-Lab/z486/commit/a27ebfa6fd2083ac7eb0510962af52b4da319832) data_access: a direct store across a dword writes both dwords from the store port (xstore)
- [`4c634e9`](https://github.com/P2i-Lab/z486/commit/4c634e9ac291051ef930bac7f09015d3c97faae7) data_access: an RMW across a dword reads and writes both dwords on the fast path (xrmw)
- [`6260a5c`](https://github.com/P2i-Lab/z486/commit/6260a5c3743aeec96329a3fe767ba54c12719b96) tests: the protected-mode bench runs the final blocks
- [`6c112a2`](https://github.com/P2i-Lab/z486/commit/6c112a2d284e155cf74323eeaf679a131bebfa4b) data_access: a microcode read across a dword reads both dwords from the L1 (xucrd)
- [`71f6a9d`](https://github.com/P2i-Lab/z486/commit/71f6a9db4053a3a5bebc3d712bd277c26944b733) data_access: +p2i_xucrd_wait=N holds xucrd's phase B for N clocks (simulation)
- [`ef26abf`](https://github.com/P2i-Lab/z486/commit/ef26abfa7b90653e8448b6ce8b9b20377de1d32a) mul_div: the fmul coverage line no longer starts with "P2I"
- [`1eb9455`](https://github.com/P2i-Lab/z486/commit/1eb945501a6e00f92ff412691dc12de8d5842b3c) data_access, z486: the D2 issue address enters the probe and preread addresses last (probemux)
- [`a0bf268`](https://github.com/P2i-Lab/z486/commit/a0bf26803f65ea8d33cc570f08352f075892acd3) l1_cache: a copy of the request address for the I-cache store patch (patchcopy)
- [`f4d2584`](https://github.com/P2i-Lab/z486/commit/f4d25844d9d75a63d933de246eae8e34a44e5eb1) fpu_core: FPREM / FPREM1 duration terms without the multiplier (premtab)
- [`1fef31b`](https://github.com/P2i-Lab/z486/commit/1fef31b9aed5b33178610efb70a8cdac4c49de26) cache: the L1's resolve compares run on both addresses, the TLB match selects last (tlbsel)
- [`d2863bd`](https://github.com/P2i-Lab/z486/commit/d2863bd7beb517730c7b2274cccb7bfc6ad7e5a3) data_access: the sidecar compares read the TLB's preread page register (sidemerge)
- [`1a6039f`](https://github.com/P2i-Lab/z486/commit/1a6039f60949f4aa24173065767607f0ee8f5a70) prefetch: the D1 hold window from k1q and the fill bytes (M8)
- [`171be2c`](https://github.com/P2i-Lab/z486/commit/171be2c947d78dd9c2ec617b07b1ce15c9b0f242) ucode_rom, shifter: the shifter's operand terms registered with the microword (shclass)
- [`1214d13`](https://github.com/P2i-Lab/z486/commit/1214d13141d21401fc5876b55d27ceece06c2b25) paging_unit: the cache request address as a Shannon expansion on mem_req (reqoff)
- [`493868a`](https://github.com/P2i-Lab/z486/commit/493868ae9871173f7432fe7cdbea638ee8426743) data_access: a copy of the fast read's address for the L1 resolve address (rdcopy)
- [`b6f8064`](https://github.com/P2i-Lab/z486/commit/b6f8064843b69849cc571f10804144bcab08db8b) l1_cache: a copy of the request address for the store-queue forwarding compares (sqfcopy)
- [`528f795`](https://github.com/P2i-Lab/z486/commit/528f79501494d2e1b4c0951d84403534ba3388fa) l1_icache: the request registers load in every idle clock (icap)
- [`8a9e533`](https://github.com/P2i-Lab/z486/commit/8a9e5338db94dfc17cc88a20edb8153eec778c8e) z486, prefetch: the flush target's next line from its own adders (fl16)
- [`76135fb`](https://github.com/P2i-Lab/z486/commit/76135fbee9a74bcaca896cbec5770e9f5719e884) prefetch: the D1 cursor's next position with the K1QEQ select (k1cur)

**December 7**

- [`aac828f`](https://github.com/P2i-Lab/z486/commit/aac828f4d7e3a0cd72646c1a55cc8e292c0d1cf2) data_access, l1_cache: the probed flags' sharing arm with its address compare registered (pshare)
- [`8543bec`](https://github.com/P2i-Lab/z486/commit/8543bec2106bacb677c1377f14c8011144a5ba84) data_access, l1_cache: the L1's address B is the TLB's preread address in every mode (resolvq)

**December 8**

- [`1d4d081`](https://github.com/P2i-Lab/z486/commit/1d4d081286a7dace76e4f2886e2ff601d3332d8f) tests/p2i: LEA with every effective-address form, against a real x86 CPU

**December 9**

- [`c890b08`](https://github.com/P2i-Lab/z486/commit/c890b088b437d4cebec86820ce2466001f8b267a) x87, decoder, prefetch: five Fast-core speedups for x87 code and branches (cwla, cwq, x87ds, bjh, fast3)
- [`902e5b4`](https://github.com/P2i-Lab/z486/commit/902e5b4cceb4a221077888021bc2ace603829851) event_control, x87: a waiting ESC form stops on a pending unmasked exception when NE=1 (mfx)

**December 10**

- [`a92a8f1`](https://github.com/P2i-Lab/z486/commit/a92a8f1278fdd887bc317c97e4433a4cadacff9e) decoder, microsequencer, z486: x87 register forms in one microcode word at the Fast setting (x87rf1)
- [`c3cb9a6`](https://github.com/P2i-Lab/z486/commit/c3cb9a6a2a116d00c9774c8d0010ad7cfa08ca43) fpu_arith: a rounded result in range finishes one cycle sooner at the Fast setting (R25 rnd1m)
- [`19ea9dc`](https://github.com/P2i-Lab/z486/commit/19ea9dc1d016b36b5999c898b4d62d1abf9f20c9) fpu_core: a second read port for ST(i) at the Fast setting (R26 rd2)
- [`67ef662`](https://github.com/P2i-Lab/z486/commit/67ef662e4192638d2304c2446dd1982ec425724a) x87: the FPU pointers as a 486 keeps them; exact FNSTENV / FNSAVE / FLDENV / FRSTOR probes (fptr)
- [`9b741b0`](https://github.com/P2i-Lab/z486/commit/9b741b0e748b225f675585bb40dc101eae5a701f) x87: the direct paths under a control word that leaves an exception unmasked (umx)
- [`f8bbc48`](https://github.com/P2i-Lab/z486/commit/f8bbc483ca26f57a2110f7676b046428b74760ca) x87: the direct stores under a control word that leaves an exception unmasked (umx2)
- [`5c92397`](https://github.com/P2i-Lab/z486/commit/5c92397bb9b8f714fd40aa5754ee0646c0d0650c) x87: spec_stop's flag terms from a register (umx2 timing)

**December 11**

- [`e5a56ca`](https://github.com/P2i-Lab/z486/commit/e5a56caf26ba37edc169ab652f65c2c983d2ec45) x87: no wait behind an instruction that can raise no exception, under an unmasked control word (umx3-umx5, Fast)

**December 12**

- [`83b12bd`](https://github.com/P2i-Lab/z486/commit/83b12bd2e4e8528f48d0a38053565b4a42657a57) x87: FISTP m64 on the direct store path, a crossing check into an absent page, FLD behind a safe instruction (fist64, cwx, umx6)
- [`0abbd8a`](https://github.com/P2i-Lab/z486/commit/0abbd8ab7c27544fe103a49ffeec1bbb7a7ff768) x87: an m64 load reads its two double words at once (m64x, Fast)
- [`ba369b0`](https://github.com/P2i-Lab/z486/commit/ba369b0096f3137193b08d23c28d8f377e4b3b85) x87: the Fast multiplier takes the operand with more low zero chunks as its multiplier, the first chunk's products in S_SETUP (R27, R28)
- [`6fa65b2`](https://github.com/P2i-Lab/z486/commit/6fa65b2be21adf5e1c7633ece50b5eaf4cdcb771) x87: a load waiting for the FPU behind a safe instruction goes on as soon as it may (umx8)
- [`c5fac3b`](https://github.com/P2i-Lab/z486/commit/c5fac3bc3bc4c0d94866ad0776e68e2e4bc5158a) x87: FST / FSTP m32 of an inexact normal value rounded in S_RD0W (R29, Fast)
- [`eb5cd05`](https://github.com/P2i-Lab/z486/commit/eb5cd054ce65ad5e9131e2078500519c0d3b5776) paging: a crossing check goes through PG_CROSS_PREP2 only into the next page, paging on (cwx2)

**December 14**

- [`58121a3`](https://github.com/P2i-Lab/z486/commit/58121a35b4557c3f948d3324c3ef5a8af211c5e4) x87: fewer waits under WinPlay3's control word, stores and WAIT sooner (umx9-umx15, wait1, Fast)
- [`21b873e`](https://github.com/P2i-Lab/z486/commit/21b873ef90fe6cf15c871f020c78bf4472d2c45b) x87: an m32 load reads its operand at its issue (xrd1, Fast)

**December 15**

- [`b727b3d`](https://github.com/P2i-Lab/z486/commit/b727b3dfb93676f9149aed99928d487a4b436856) protection: descriptor-table limits, double faults of microcode faults
- [`5d10e5e`](https://github.com/P2i-Lab/z486/commit/5d10e5e53ddf4b469a88f7bdd4751efc3ba35fa0) microcode: far JMP, CALL, RETF and IRET load CS three clocks sooner
- [`93f7d29`](https://github.com/P2i-Lab/z486/commit/93f7d29adc77a6b1279688929ccce2bd4911593f) x87: umx12's operand test from each source's class (kit timing)
- [`239db90`](https://github.com/P2i-Lab/z486/commit/239db902364082bb771db2da5d465c4ad23c81ae) caches: no store and no DMA write lost beside a line fill

**December 16**

- [`a8e5d6b`](https://github.com/P2i-Lab/z486/commit/a8e5d6b604a777813524c28505caf11535320328) decoder: LOCK before a relative branch is a clean #UD
- [`d677a10`](https://github.com/P2i-Lab/z486/commit/d677a10da77f9dcdd857047bc980654e89c70810) Fast core: sooner memory requests, shorter page walks, x87 and branches
- [`63f2efa`](https://github.com/P2i-Lab/z486/commit/63f2efa03cbedb784be984362a370120870e9dec) Fast core: two long paths cut (ksel, shsel), no cycle changed
- [`74f5a2d`](https://github.com/P2i-Lab/z486/commit/74f5a2da9bfa70bdab16184284cca8dde6d939b2) both cores: one read per register and per descriptor, 1,681 ALMs less
- [`daa5de7`](https://github.com/P2i-Lab/z486/commit/daa5de7914e9b1ccf42ac8cbb7f9e4a73bff4efa) Fast core: the x87's short paths for 3D code, 8 % fewer clocks in Quake
- [`38aa39a`](https://github.com/P2i-Lab/z486/commit/38aa39aad98eeeaedb8feb47bb14bc00125a679f) both cores: two paths cut for the clock (opsz, ramsel), no cycle changed
- [`47e232b`](https://github.com/P2i-Lab/z486/commit/47e232bebed318c0fcbd8110cd29515e50ad73f3) both cores: an x87 load run with TF set no longer stops the sequencer (rnislot)
- [`4d60319`](https://github.com/P2i-Lab/z486/commit/4d60319007f3fd0cab5ea5fd0f0833af07fd5cfc) both cores: INVLPG, a privilege change and A20 end the kept branch targets (spkill)
- [`ea873b6`](https://github.com/P2i-Lab/z486/commit/ea873b6a803f4e2345521d26bb9c1a40aa49874b) Fast core: x87 m32 stores in 4 clocks, FNSTSW AX in 3 (st4, sw3)
- [`bdf57bb`](https://github.com/P2i-Lab/z486/commit/bdf57bb0c5428cfd8e5c2567868531de4e7a2edf) Fast core: the lines of the last branch targets kept in two RAMs (tline)
- [`fcade3b`](https://github.com/P2i-Lab/z486/commit/fcade3bf4da97b7de1edf5524fa580e924dac2d4) Fast core: a second place in the x87's queue, register forms in a row
- [`237d77d`](https://github.com/P2i-Lab/z486/commit/237d77dcefca6480b1c6fb3eb8a7ec99147fe54e) x87 m64 stores in fewer words, in four on the Fast core (st8)
- [`5fd412d`](https://github.com/P2i-Lab/z486/commit/5fd412da4b68de3d06658569a1db8d6f0bc8eae9) Fast core: REP MOVS in two clocks a double word (fmv)
- [`ac05382`](https://github.com/P2i-Lab/z486/commit/ac053828acda95328d11ccd35db7b462cf890260) x87: 16-bit and 64-bit integer operands on the direct paths (fint)
- [`10fc30e`](https://github.com/P2i-Lab/z486/commit/10fc30e36cee89530aab2e49b2a182ccc8e68035) Fast core: the two halves of an x87 m64 operand read one behind the other (m64y)
- [`2d0e125`](https://github.com/P2i-Lab/z486/commit/2d0e125203b741c6993fa6036064ac737eb1af05) Fast core: REP SCAS by double words (scd)

**December 17**

- [`8c1e4e1`](https://github.com/P2i-Lab/z486/commit/8c1e4e1891ebaefdb1c5bb0d2b487651d8822b40) Fast core: the next line asked for earlier, SBB r,r beside an ALU load
- [`a1b4f23`](https://github.com/P2i-Lab/z486/commit/a1b4f239cc054b78d7eb0a1ea892659fc8a1779c) Fast core: LOOP and JCXZ on one word, near RET sent on early
- [`7cc2db7`](https://github.com/P2i-Lab/z486/commit/7cc2db7b04a3a30ba99955af529b163576b60b88) Fast core: the first instruction at a branch target is kept decoded
- [`db4e6e1`](https://github.com/P2i-Lab/z486/commit/db4e6e124be774f20485884d980251a39aad00b1) Both cores: shorter circuits, same clocks (timing only)

**December 18**

- [`89df85a`](https://github.com/P2i-Lab/z486/commit/89df85a3f372d61cc57a2e289f913d552f7a8bb3) Both cores: eleven more shortened circuits, same clocks (timing only)
- [`f2fc6cf`](https://github.com/P2i-Lab/z486/commit/f2fc6cfc0f77109293767ac3fe930080623aa2b5) Both cores: FLDCW in four clocks
- [`3fd8d6d`](https://github.com/P2i-Lab/z486/commit/3fd8d6d4747a56d785eb50ecf7bb2383477182e4) Both cores: sixty-seven more shortened circuits, same clocks (timing only)
- [`cd711e5`](https://github.com/P2i-Lab/z486/commit/cd711e53ab03130b0103b4aad973086dc43862e3) Both cores: SALC and INTO test the program's flags, not an addition's
- [`5fcf174`](https://github.com/P2i-Lab/z486/commit/5fcf1741f9488dbb98d3e7ebcfd10682832e27a2) Both cores: bits 12:10 of the bus request's three sources
- [`98aaa76`](https://github.com/P2i-Lab/z486/commit/98aaa76a72f2fbdfd149ad00a54d65c5ad04558d) Both cores: the "repeat" word left behind ARPL no longer holds the microcode
- [`980a5d8`](https://github.com/P2i-Lab/z486/commit/980a5d8a16e56b3974d063962e2e370d3fd4c277) Both cores: two wires declared for the 486 core too
- [`c44f8e8`](https://github.com/P2i-Lab/z486/commit/c44f8e87706646a8f91529d0b3d557c7a57a507e) Both cores: ten more shortened circuits, same clocks (timing only)

**December 20**

- [`2b08318`](https://github.com/P2i-Lab/z486/commit/2b083189a22e517f821a9946967026ff4496cfed) Fast core: x87 loads beside the integer unit, FXCH, shifts before jumps
- [`881a7ad`](https://github.com/P2i-Lab/z486/commit/881a7ade3123fc9f6d0716e2b1a3c54a17491fcf) Both cores: a load's result kept behind a fault; fifty circuits for 100 MHz

**December 22**

- [`ed93673`](https://github.com/P2i-Lab/z486/commit/ed93673c8103e95cf2df717dfa91be90cd65680e) tests: add >15-byte instruction #GP(0) regression test (#21) (by nand2mario)
- [`fdf2470`](https://github.com/P2i-Lab/z486/commit/fdf24706259995279656130cb06219bfe6da17c3) Both cores: an instruction of more than 15 bytes raises #GP(0)
- [`d0600fd`](https://github.com/P2i-Lab/z486/commit/d0600fd0c2fcf475c5125d5429184f1bd296a400) Both cores: shorter circuits for 100 MHz, and programs that check them

**December 23**

- [`30f9663`](https://github.com/P2i-Lab/z486/commit/30f96636257f24bb84892f0c7e1caff8d352b48b) Segment loads in line, and 39 old defects found against a real processor
- [`edb4913`](https://github.com/P2i-Lab/z486/commit/edb49130ea5fd4d3becd8014563c1fcfd604114f) Far JMP, CALL, RETF and IRET to the same level in line
- [`093eeb4`](https://github.com/P2i-Lab/z486/commit/093eeb46e674d4f95170416cfb0e43727b4ea8b4) Returns to an outer level in line, and four old defects of the same paths
- [`639971c`](https://github.com/P2i-Lab/z486/commit/639971ca88adc17d9189926b0c5a1c251d91edb3) IRETD to virtual-8086 mode in 39 clocks, and old defects around that mode
- [`384b393`](https://github.com/P2i-Lab/z486/commit/384b393084a5ce2d24408a763209157cdf0ecef2) Tests: programs compared with a real Intel processor, and the tools for it
- [`0a2926d`](https://github.com/P2i-Lab/z486/commit/0a2926d05691c0394d3418d90e7dda3cd1507459) Nothing outside the installed memory is cached; twelve paths shortened
- [`305a98a`](https://github.com/P2i-Lab/z486/commit/305a98ae5257fed70026e9d6677a5903a3d46930) What a critic and four more readers found, and 2,200 logic blocks less

**December 24**

- [`387b218`](https://github.com/P2i-Lab/z486/commit/387b218a603efee3c0604fbc4fdeab922b8a7e94) Old defects around faults, page tables and modes; eight changes for Quake

**December 25**

- [`42217a1`](https://github.com/P2i-Lab/z486/commit/42217a1ecc2c830ac6ce9a270943195f349558b0) Fast core at 110 MHz: slow paths shortened, rare defects corrected

**December 27**

- [`4b6c843`](https://github.com/P2i-Lab/z486/commit/4b6c843230c4fcaca848fbed0dec7ab283f26833) Twelve more shortened paths (timing only), three checks repaired

**January 1, 2027**

- [`61947bf`](https://github.com/P2i-Lab/z486/commit/61947bfce984d32478073ddd167ddb507d4486e1) SHLD/SHRD by an immediate twice in a row; small memories right after a write
- [`15ce17d`](https://github.com/P2i-Lab/z486/commit/15ce17d4f1c0da80d7a1c30940eefb5dca775641) The Fast core becomes the z586: the Pentium's instructions, fewer clocks
