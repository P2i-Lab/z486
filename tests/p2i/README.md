# P2i Lab tests

The sources of this branch are the z586's ("the Fast core" in the texts below), and `make` in `tests/` builds
that core: `+define+P2I_CORE_FAST=1`, the fpu64 x87 and the arithmetic unit of the chip. Those of the 486DX2
are at the tag `z486dx2-20270101`, with their own tests: what is said below of both cores holds there.

- `gen_pf_matrix.py`, `pf_matrix.sh`: x87 memory operands and page faults. 48 instruction
  forms (stores, loads, FNSTENV / FNSAVE / FRSTOR images, operands across two pages, FNSTENV
  images whose last word alone lies in the absent page, operands whose last byte alone lies
  there), each in two
  scenarios: the handler maps the page and the instruction restarts, or the handler skips the
  instruction. A 486 instruction that faults has changed nothing.
- `trans_486.py`, `trans_486.sh`: the 280 results of `programs/x87_trans_poly.asm` compared
  with the values that test expects and with the result of a reduction by the 66-bit pi of a
  real 486 (FSIN, FCOS, FSINCOS, FPTAN), rounded to double.

Both run from `tests/` on the x87 build of the protected-mode bench
(`make obj_dir_x87/Vtb_protected_mode`).

- `p2i_code_limit.asm`, `.json`: the code-segment limit on the sequential flow, in real mode
  (an instruction that crosses offset FFFFh, and one that follows an instruction ending
  there). Copy both files into `programs/` and run
  `./test_protected_mode.py p2i_code_limit` on the plain bench.

- `gen_p2i_lea.py`, `lea_ref.sh`, `p2i_lea32.asm`, `p2i_lea16.asm` (and `.json`): LEA with every
  effective-address form, in real mode. `p2i_lea32`: 32-bit addressing (67h), every ModR/M form
  with mod 00, 01 and 10 and every SIB byte in each, into a 32-bit register (717 cases).
  `p2i_lea16`: the 24 forms of 16-bit addressing into 16-bit and 32-bit registers, and a sample of
  32-bit forms into a 16-bit register (309 cases). The registers a form reads get random or edge
  values right before it; each case compares the destination with the model of `gen_p2i_lea.py`
  and the program stops at the first difference (the value and the case number on port E4,
  status F1). A SIB byte with index 100 and a scale other than 1 is left out, as in test386.asm:
  its result is undefined (a real 386 applies the scale to the base, and so does z486; a recent
  CPU ignores the scale; no 486 measurement is known); `gen_p2i_lea.py SEED DIR ub386` puts those
  forms in with the 386's result. `python3 gen_p2i_lea.py 20261208 DIR` writes the four bench
  files and `lea32_x86.S` / `lea16_x86.S`, the same sequences for 64-bit Linux; `lea_ref.sh DIR`
  runs them on a real x86 CPU and compares every form it can run with the model (880 forms on an
  Intel Core i5-13400F, no difference).

- `x87rand.py`, `xr_ref.sh`, `xr_bench.sh`, `xr_cmp.py`: random x87 programs against a real
  x86 CPU. `x87rand.py SEED NOPS DIR` writes one program in two forms that execute the same
  instruction bytes on the same data: `xr_SEED.asm` (16-bit real mode, for the bench; it
  sends its result area and its FNSAVE image to port E4) and `xr_SEED.S` (64-bit GNU as, for
  Linux on a real x86 CPU). Loads, arithmetic and compares with m32/m64/m80 and m16/m32/m64
  integer operands, register forms, stores, FNSTSW/FNSTCW/FLDCW, with no FWAIT between
  them unless one is drawn; operands come from a constant table and from results stored
  earlier (a store followed by a load of the same place is a wanted case). With a fourth
  argument of 2: integer writes of an operand right before the x87 load of it, integer
  reads of a result right after its x87 store, FUCOM*, FCOMPP, FPREM, FPREM1, FSCALE,
  FXTRACT, FBSTP and FBLD as well. All exceptions
  stay masked. `xr_ref.sh DIR` runs every `.S` on the machine it is called on and writes
  `xr_SEED.ref`; `xr_bench.sh RATE DIR SEEDS...` runs the programs on the bench at a pacer
  rate and compares every stored result, the control, status and tag words and the eight
  registers. It finds what instruction-by-instruction checks cannot: the direct queue of
  x87_control_fpu64 that let the next operand replace the one being read made half of the
  programs differ.

- `p2i_bjh.asm`, `.json` (Fast core): Jcc patterns for the bjh rule (a 2-bit counter per Jcc
  linear bits 7:2; a Jcc predicted not taken no longer halts the sequential prefetch nor asks
  for its target line). The rule changes only the prefetch timing: every part takes the same
  path with and without it (`+p2i_bjh_off`), and the "P2I BJH" checks in `z486.sv` stop a broken
  version (`+p2i_bjh_flip` inverts the hint). Port E4: one counter word per part; status 1 when
  every counter is right. Copy both files into `programs/` and run it on the Fast bench
  (`+define+P2I_CORE_FAST=1`).

- `p2i_mfx.asm`, `.json`: #MF before a waiting x87 instruction with CR0.NE=1 while an unmasked
  exception is pending (FLDCW unmasks ZE whose flag is set, or FDIV by zero with ZE unmasked).
  55 cases: every memory group with the FPU idle (1-24), the no-wait forms (25-31), right after
  the FLDCW (32-38), behind a running FDIV and after FNSTSW AX (39-53), nothing pending (54-55).
  On a 486 the waiting instruction faults before it runs and runs once after the handler; the
  no-wait forms do not fault. Port E4, per case: C000h + case, the fault counts (right after the
  instruction, after a following FWAIT), the saved IP of the first fault, TOP at the end; then
  the error count. Status E0: 01 when every word is the 486's. z486 before mfx failed 43 cases;
  `+p2i_mfx_break` fails exactly cases 22, 23, 24, 43 and 52.
- `p2i_cwunm.asm`, `.json` (characterisation): FLDCW unmasks an exception whose flag is already
  set, then one instruction runs; per case the fault counts right after it and after an FWAIT.
  A 486 gives 0101h for every case but 6 (FNSTSW's AX) and 10 (0000h: nothing pending). The
  status does not depend on these words.
- `p2i_x87_rd2.asm`, `.json` (Fast core): a register arithmetic or compare form that reads as ST(i)
  a register the x87 instruction right before it changed: written by it (FADD ST(1),ST then
  FMUL ST,ST(1)), moved by its pop (FADDP ST(2),ST then FMUL ST,ST(1)), renamed by it (FXCH ST(2)
  then FSUB ST,ST(2)), moved by its push (FLD m32 then FADD ST,ST(2)), and a compare (FADD
  ST(1),ST then FCOM ST(1)). Each pair runs with 0 to 6 NOPs between its two instructions, once
  behind an FDIV that keeps the FPU busy (the second instruction is then taken in the last state
  of the first) and once with the FPU idle: 70 cases. Every value is exact, so every stored value
  is known in advance. Status E0: 01 pass, FF fail (port E4 then: the index of the first wrong
  dword, its value, the expected value). Each `+p2i_rd2_break=N` (fpu_core.v, the second read
  port of ST(i)) fails it. Run it on the Fast bench (`+define+P2I_CORE_FAST=1`).
- `p2i_x87_fptr.asm`, `.json`: the x87 instruction and operand pointers and the last opcode (FIP,
  FCS, FOP, FDP, FDS) in the FNSTENV / FNSAVE images, as a 486 keeps them: real mode (R1-R13),
  16-bit protected mode (P1-P7, with the image an #MF handler takes) and virtual-8086 mode
  (V1-V3), in the 14-byte and 28-byte formats. Memory forms with segment overrides and BP-based
  addresses, register forms (FDP 0, FDS = DS), prefixes (FIP is the first one), stores, the
  control instructions that leave the pointers, FNINIT and FNSAVE that clear them, and FLDENV /
  FRSTOR images stored again: 193 checks. Port E4 at the end: F0F0h, the number of checks, the
  number of failures, then per failure its case, the image offset, the word read and the word
  expected. Status E0: 01 pass, FF fail. z486 before fptr failed 127 checks (FIP read 0, the FDS
  word held FOP, the last pointer word of every image was never written, register forms kept the
  old FDP, direct stores and some direct loads recorded nothing, FNINIT and FNSAVE cleared
  nothing). Passes on both cores, also with `+z486_fast_off`.
- `p2i_smc_fill.asm`, `.json`: code written while its line is on its way from memory. The
  prefetcher has asked for the line of the routine that follows; the program stores into the
  line's last dword, makes 0 to 5 more stores and a PUSH, and jumps there (96 cases, 0 to 15 NOPs
  before the code store, three rounds, each target run twice: from the fill, then from the
  cache). The `.json` runs it with a memory as slow as the board's (`mem_latency=6`,
  `mem_beat_gap=1`, `mem_wr_latency=4`). The instruction cache used to patch a fill from the last
  three stores it had seen: with three more stores behind the code store, the old bytes ran, and
  stayed in the cache. Port E4: the wrong first runs, the wrong second runs, the first wrong case
  (FFFFh: none); status 1 when there is none. z486 before icmerge: 12, 12, 0020h on both cores.
- `memrand.py`, `memrand.sh`: random programs for the caches and the store queue, in 16-bit real
  mode. `memrand.py SEED NOPS MODE [LOOPS]` writes one: loads, stores, read-modify-writes, string
  instructions, PUSH and POP, far pointers, x87 operands, video window and port accesses, calls
  and self-modified code, all in a few cache sets so that lines leave the caches all the time.
  Mode 0 is a mix, 1 misses, 2 bursts of stores, 3 code, 4 x87, 5 code written just ahead of its
  execution, 6 loads that miss with an instruction of any kind just behind them. The program sends
  a hash as it goes, then the registers and every line it used, to port E4.
  `memrand.sh DIR SEEDS MODES` (from `tests/`, x87 bench built) runs each program with the caches
  off, then with them on at four memory latencies: every word must be the same.
  `IRQ=150` adds random interrupts (`+fuzz_irq_period`). `DMA=30` adds DMA writes beside the
  program, as a floppy read makes them, about one every 30 clocks, aimed at the lines the caches
  have just asked for: first writes that keep the bytes (the words must not change), then writes
  that change data and code fillers; after each run every valid line of both caches is compared
  with memory (bench options `+dma_period`, `+dma_mode`, `+dma_hold`, `+dma_rude`,
  `+cache_audit`). z486 before icmerge, dmafill and snoopq: wrong words in 5 of 24 programs of
  modes 3 and 5 without DMA; with `DMA=30`, 6 of 12 programs differ.
- `p2i_walk.asm`, `.json`: page walks and the Accessed and Dirty bits they set in memory. 8 kinds of
  access (a load, a store, a read-modify-write, loads and stores across two pages, REP STOSD, REP
  MOVSD, PUSH) for every state of the bits before; a store behind a load of the same page; INVLPG;
  faults (absent, read-only with CR0.WP) with their error code and CR2; the walk of a code fetch.
  219 checks of the entries in memory. Port E4: the number of checks; after a failure the case, the
  entry found, the entry expected. Each `+p2i_walkq_break=N` (paging_walker.sv, the Fast core's
  shorter walk) fails it or the random programs of `pgrand.py`. Passes on both cores.
- `p2i_walkt.asm`, `.json` (clocks): the time of a page walk, 320 pages on 32 frames. Port 80h, per
  measure: its number, then the clocks of the second pass. Loads with and without a walk, stores
  with and without, loads whose entries' Accessed bit is clear, loads across two pages.
- `p2i_clocks.asm`, `.json`, `clocks_tab.py` (clocks): 51 common instructions and short loops, each timed in
  the third run of its case, with its code and its data in the caches. On the x87 build,
  `./test_protected_mode.py p2i_clocks -v > LOG`; then `python3 clocks_tab.py LOG...` prints the clocks of
  one of them, a column for each LOG. The table of `CHANGES.md` was made so.
- `p2i_fxabs.asm`, `.json` (Fast core, xabs): FXCH right behind an arithmetic instruction. 260
  cases, each run twice from the same FPU state, back to back and with an FWAIT between the two: the
  FNSAVE images must be the same. Each `+p2i_xabs_break=N` (fpu_core.v) fails it.
- `p2i_fstpf.asm`, `.json`: x87 stores to a page that is clean, read-only or absent, or that cross
  into one: 16 forms x 8 pages x 2 control words, against the same store on an ordinary page (the
  memory around, the FNSAVE image, the faults, the error code, CR2, the page entries, the memory
  unchanged at the fault). 11,970 checks. `+p2i_cwfast_break` (data_access.sv, the check words
  answered by the sidecar TLB) fails it. Passes on both cores.
- `p2i_x87sl.asm`, `.json` (Fast core, x87sl): the instruction right behind an x87 one, which issues
  in that one's last word. Parts A to D: behind a register form (19 kinds of successor, the FPU busy
  or idle, 0 to 2 NOPs before), #NM and #MF at each side of the pair, the x87 pointers. Part E:
  behind an m32 load or arithmetic form (20 kinds, flags and register dependences, an operand across
  two dwords, the pointers). Part F: FDIV m32 by zero with the exception unmasked, then the next one.
  Every value is known in advance. Status E0: 01 pass, FF fail (port E4 then: the index of the first
  wrong dword, its value, the expected value). Each `+p2i_x87sl_break=N` fails it.
- `p2i_x87sp.asm`, `.json` (Fast core, sp24, fildx, fistx, regmv, fcomx), written by
  `gen_p2i_x87sp.py`: the short x87 paths: arithmetic on 24-bit numbers at 24-bit precision (add,
  subtract, multiply, divide; m32, m64 and register forms; the four roundings; a store, FNSTSW or
  FXCH right behind), FILD, FIST, random runs of FLD, FST and FXCH ST(i) on a full or an empty
  stack, the compares, chains as in a 3D transform; and what the short unit must leave alone:
  numbers of more than 24 bits, also right behind an operation that it took, 53-bit and 64-bit
  precision. 40,711 comparisons with values worked out by the generator in exact integers. Port
  E4: the comparisons, the wrong ones, then the first wrong one (its number, the part, 96 bits
  found, 96 bits expected). Passes on both cores; each `+p2i_sp24_break=N`, `+p2i_fistx_break=N`,
  `+p2i_regmv_break=2`, `+p2i_fildx_break` and `+p2i_fcomx_break` fails it (`+p2i_regmv_break=1`
  needs a command in the clock right behind another, which the core never sends).
- `p2i_x87tf.asm`, `.json`: single stepping (TF) through 50 instructions, most of them x87 forms that
  run from overlays, each with its operand in the L1 and not in it: #DB once behind each, with the EIP
  of the next. Port E4: the number of steps; after a failure the form * 16 + the variant, the steps
  found, the expected, the sum of the EIPs found, the expected. `+p2i_rnislot_off` (microsequencer.sv,
  the sequencer as it was) stops for ever on the first form. Passes on both cores.
- `p2i_x87st4.asm`, `.json`: FST, FSTP, FIST and FISTP m32 in 32-bit code, which the Fast core runs from
  the short overlay B34, against the same stores behind 66h (9D3): 19 sequences, 4 stores, 4 control
  words. The memory around the operand, the registers, the FNSAVE image and what the handlers of #DB,
  #NM, #GP and #MF counted must be the same. Port E4: the number of comparisons; after a failure the
  control word * 65536 + the store * 256 + the sequence, the item, the value found, the expected. Each
  `+p2i_st4_break=1` to `5` (x87_unit.sv) fails it. Passes on both cores. (`+p2i_sw3_break`, FNSTSW AX
  taken too early, fails `p2i_x87sp.asm`. So do the broken versions of the x87 queue's second place,
  `+p2i_xq2_break=1`, `=3` and `+p2i_xq2r_break`; `+p2i_xq2_break=2` fails `p2i_x87_queue.asm`.)
- `p2i_fmv.asm`, `.json`: REP MOVS, which the Fast core finishes in a short loop of two clocks a double
  word (fmv in z486.sv), against a model in plain moves in a second window: bytes, words and double words
  at every place in a double word, counts of 0 to 600, overlaps at every distance, the ends of pages and
  of segments, page faults on either side, 16-bit addresses with their wrap, two linear pages of one
  frame, the video memory's window, downwards, code just behind the copy, interrupts and the trap flag.
  After each copy the memory, ECX, ESI, EDI and the direction flag are compared. Port 80h: the clocks of
  four copies of 1 KB. Port E4: one word a part and the mask of the parts that failed.
  `+p2i_fmv_break=1` and `2` (z486.sv) fail it; `3`, `4`, `5`, `8` and, with `+mem_latency=6 +mem_beat_gap=1
  +mem_wr_latency=4`, `6` are stopped by the core's own checks; `7` only takes an interrupt later.
  Passes on both cores.
- `p2i_x87st8.asm`, `.json`: FST, FSTP and FISTP m64 in 32-bit code, which the Fast core runs from the
  short overlay B40, against the same stores behind 66h (A00): 26 sequences, 3 stores, 4 control words,
  compared as in `p2i_x87st4.asm`. Among them operands across two pages, at the end of a page, of a
  segment and of 64 KB, and in pages that the TLB has just lost. Port E4: the number of comparisons and
  a checksum of the stores behind 66h. Each `+p2i_st8_break=1` to `3` (x87_unit.sv) fails it on the Fast
  core. Passes on both cores.
- `p2i_fint.asm`, `.json`: the x87's 16-bit and 64-bit integer operands (FILD m16, FIADD to FIDIVR m16, FILD
  m64), which both cores take on the direct paths of the m32 and m64 loads (fint, x87_unit.sv), against the
  same operation's m32 form on the word sign-extended, or FLD m80 of the same number: 20 sequences, 10 forms,
  3 control words, the values in turn, compared as in `p2i_x87st4.asm`; then FNSTENV's pointers behind each
  kind of form and an operand on the segment's last bytes. Port E4: the number of checks and a checksum of the
  records. `+p2i_fint_break=1` and `2` (x87_unit.sv) fail it. Passes on both cores.
- `p2i_m64y.asm`, `.json`: the x87's m64 operands, which the Fast core reads in two overlapped probes of the
  L1 (m64y, data_access.sv): 32 places with either line, both or none in the L1, operands just written, page
  ends with a page fault in either half, segment limits, sums of products under three control words, the
  instructions around them, the trap flag. Port E4: the number of checks and the parts done.
  `+p2i_m64y_break=1` fails it, `2` and `3` are stopped by a check. Passes on both cores, and with
  `+p2i_m64y_off` and `+p2i_m64y_late` (the second probe in a cycle of its own).
- `p2i_scd.asm`, `.json`: REP SCAS, which the Fast core searches by double words (scd, z486.sv, microcode words
  B58 to B5A), against the same scan made element by element with CMP: ECX, EDI, the six arithmetic flags and,
  for a fault, what was done before it. 11 parts: bytes, words and double words at each place in a double word,
  the end at each element, page ends (the next page in another frame, or absent), the limit of ES, 16-bit
  addresses that wrap, downwards, an ES base that is not aligned, VGA memory, interrupts inside the scan, the
  trap flag, scans across a page. Port E4: one word per part, then the mask of the wrong parts. Port 80h: the
  clocks of three scans of 1 KB. `+p2i_scd_break=1` to `6` and `8` fail it or are stopped by a check; `7` only
  delays an interrupt. Passes on both cores.
- `p2i_sbbs.asm`, `.json`: SBB r,r of one register behind an ALU instruction whose source lies in memory,
  which the Fast core runs without a dead clock (sbbs, hardwired_control.sv, z486.sv, data_unit.sv). 5 parts:
  every such ALU instruction with both carries in, then SBB of a 32-, 16- and 8-bit register; sequences of such
  pairs and of what may follow them, on 24 places of the operand, against the same with NOPs between; the same
  with the operand's page absent and under the trap flag; the texture step of Quake's span loop. Port E4: each
  part's number, then the number of checks, 6, the number of #PF and of traps. `+p2i_sbbs_break=1` to `3` fail
  it or are stopped by a check; `+p2i_nline=4` (prefetch.sv, the old rule for the next line) must give the same
  words, `+p2i_nline_break=1` loses the program. Passes on both cores.
- `p2i_loop.asm`, `.json`: LOOP, JCXZ and JECXZ, which the Fast core runs on one word (loop1, decoder.sv,
  hardwired_control.sv, z486.sv). 6 parts: each opcode with each prefix in 32- and 16-bit code on counts around 0,
  1, 10000h, 80000000h and on random ones; behind every kind of instruction that writes the count and before what
  reads it, against the same with NOPs between; with the operand's page absent; loops at 48 places around a page's
  end; under the trap flag; targets beyond the segment's limit or in an absent page, LOCK. Port E4: each part's
  number, then the number of checks, 7, the number of #PF, traps, #GP and #UD. `+p2i_loop1_break=1`, `2` and `4`
  must fail. Passes on both cores.
- `p2i_ret.asm`, `.json`: near RET, sent to its predicted target while the return address is being read (ret1,
  z486.sv, the Fast core). 7 parts: calls of seven kinds with 19 kinds of instructions before the RET and 25 behind
  the return; the same on a 16-bit stack, with the operand's page absent, under the trap flag; the code at the
  return changed just before the RET; returns to an absent page and beyond the limit. Port E4 as above, 8 at the
  end. `+p2i_ret1_break=1` must fail. Passes on both cores.
- `p2i_dtc.asm`, `.json`: the first instruction at the target of a relative branch, which the Fast core keeps
  decoded (dtc, decoder.sv, DECODED TARGETS). 10 parts: 244 instructions at 20 places, reached by six kinds of
  branches behind 17 kinds of instructions, three times each, against the same reached by an indirect jump (every
  register, the flags, 64 bytes of memory, the x87); with the operand's page absent; under the trap flag; random
  targets over lines that change; the instruction changed just before the branch; the same bytes as 16- and 32-bit
  code, behind a shorter limit, with a breakpoint on the target, in virtual 8086 mode; behind a Jcc whose flags the
  instruction in front makes. Port E4: each part's number, then the number of checks, 11, the number of #PF and of
  traps. `+p2i_dtc_break=1` to `5` must fail. Passes on both cores (about 14 M clocks).
- `p2i_dtcmode.asm`, `.json`: the same bytes run in 16- and 32-bit protected mode, virtual 8086 mode and real mode, which
  follow each other by far JMP, CALL, RET, IRET, INT, MOV CR0 and LMSW; each change goes straight to a relative branch,
  into lines whose targets were kept decoded in the mode before (dtc, dtcmode, decoder.sv). Port E4: the number of runs,
  51h; after a failure the run, EAX, the value expected. On the Fast core each `+p2i_dtcmode_break=1` to `4` and
  `+p2i_dtc_break=3` must fail. Passes on both cores (about 13000 clocks).
- `p2i_tgtpfx.asm`, `.json`: taken branches with prefix bytes behind them that never run, some to a line that comes in the
  very clock of the flush (romln, prefetch.sv and decoder.sv). Port E4: BX, 1C2h, and the sum of the bytes it named, 96h.
  On the Fast core `+p2i_romln_break=4` must fail. Passes on both cores (about 12000 clocks).
- `p2i_gprw.asm`, `.json`: two writes of one register, or of its parts, that follow each other at once (loads,
  deferred shifts, ALU results, POP, LODS): the younger one's bytes win and the older one's others stay (data_unit.sv,
  gprwr, gprport). Each pair, and the instruction that reads the register behind it, run with NOPs between them, then
  as they are: the registers, the flags and the memory must be the same. Operands across double words, lines and
  pages, in the cache or not, in an absent page, under the trap flag. Each `+p2i_gprwr_break=N` fails it. Passes on
  both cores (about 4 M clocks).
- `p2i_opfw.asm`, `.json`: a load's data read by the instruction right behind it, where the load runs on microcode
  words (MOV AL/AX/EAX from a moffs address without a flat data segment, POP near the bottom of a 16-bit stack):
  OPR_R in every place where an operand, a shift count or a byte half is taken (data_unit.sv, oprlast). 297 cases in
  real mode, each against the same with the load far ahead. Each `+p2i_oprlast_break=N` is stopped by a check.
- `p2i_eaterm.asm`, `.json`: the linear address of an instruction's first access in real mode, with segment bases
  whose low 16 bits are not zero: PUSH and POP of a memory operand, moffs addresses, 16- and 32-bit forms with a
  base, an index, both, a scale without an index (address_unit.sv, eaterm). `+p2i_eaterm_break=N` fails it.
- `p2i_bcd.asm`, `.json`: DAA, DAS, AAA and AAS on every value of AL, CF and AF against a model, behind the ADD, SUB,
  ADC or SBB that gives the value, and in sums of eight packed digits. Build the bench with `ALU_IMPL=alt` to run
  them through alu_alt.sv, where `+p2i_alufast_break=1` is stopped by a check.
- `p2i_ucflg.asm`, `.json`: SALC (D6) and INTO (CE), whose first words test the microcode's own flags, right behind some 150
  instructions and 30 kinds of jumps, calls and returns (around 8000h, so that IP and displacement carry and overflow),
  with CF and OF clear and set, three times: the same as when they are spaced out. Port E4: the first cases that differ,
  then a checksum, the cases that differ (0) and the number of cases (1488h). Passes on both cores.
- `p2i_salc.asm`, `.json`: what takes up AL, AX or EAX right behind SALC (53 uses: addresses, operands, shifts, the
  stack...), with CF clear and set and at a jump's target. Port E4: a checksum, the cases that differ (0), their number.
- `p2i_ldint.asm`, `.json`: an interrupt right behind a load that keeps its microcode words (an absolute address in a
  segment that does not start at 0, a POP at the end of a 16-bit stack), at 400 different moments: the sum of all loads
  stays the same and each interrupt is taken once.
- `p2i_arpl.asm`, `.json`: ARPL as the last bytes of a 16-byte line, behind an instruction that may leave a count in the
  microcode's counter (a segment register load, shifts by CL, MUL, IMUL, DIV, REP MOVSB, ENTER, BSF) and in front of the
  next line's first instruction, which comes late from a slow memory (mem_latency 30 and +mem_beat_gap=2 in the `.json`),
  then from the caches; with a register and a memory operand, for the sixteen pairs of privilege levels. Port E4: the
  number of cases. With +p2i_rptidle_break the check "P2I RPTIDLE" (z486.sv) stops it.
- `gen_p2i_pairs.py BITS SEED CASES OUT.asm SEENFILE`: programs like `p2i_lduse` out of more forms (212 for 32 bits, 211
  for 16), each one choosing first the pairs of forms that the programs made before it (listed in SEENFILE) did not have:
  `gen_p2i_pairs.py 32 N 650 p2i_pairs_N.asm seen32.json` for N = 1 to 11 has 40610 of the 44944 pairs follow one
  another, `gen_p2i_pairs.py 16 N 150 p2i_pairs16_N.asm seen16.json` for N = 1 to 42 40520 of the 44521. Each program
  takes the `.json` of `p2i_lduse` or `p2i_lduse16`, with "cycles": 6000000. With a slow memory (+mem_latency=30) one of
  them stood still behind an ARPL (see `p2i_arpl`).
- `p2i_stkfwd.asm`, `.json`: stack operations right behind every kind of write of ESP or SP (a move, a load, a shift, an
  addition, another stack operation), on 16-bit and 32-bit stacks whose base is not a multiple of 64 KB, with pointers
  around 0 and 64 KB: 16-bit and 32-bit protected mode code, then real mode with each kind of stack descriptor left in SS.
  Port E4: one word for each of 23 start values and one for the memory, 24 stacks. Passes on both cores.
- `p2i_x87cls.asm`, `.json`: the classes of x87 operands: 28 forms (m32, m64 and register operands) with 16 values in ST(0)
  and 16 operands (zeros, denormals, infinities, NaNs, unnormals, the largest and the smallest numbers), the status word,
  then FTST. Port E4: one checksum a form. Passes on both cores.
- `p2i_divedge.asm`, `.json` (`gen_p2i_divedge.py`): DIV and IDIV around the edge of their overflow: 3360 pairs of
  operands of the three sizes, each with the divisor in a register and in memory, against results computed beforehand (a
  #DE where the quotient does not fit). Port E4: a checksum and a count for each size and kind. Passes on both cores.
- `p2i_sibnx.asm`, `.json` (`gen_p2i_sibnx.py`): a SIB byte without index whose scale is not 0 (undefined by Intel): the
  base is scaled, as on a real 386EX (captures of SingleStepTests); without a base the displacement is taken as it is. 144
  LEA, 72 loads.
- `p2i_hiphys.asm`, `.json`: eight pages mapped to physical addresses whose bits 31-27 differ: a load's hit, its fill and
  the store queue's bytes must look at the whole address.
- `p2i_lduse.asm`, `p2i_lduse16.asm`, `.json` (made by `gen_p2i_lduse.py`): sequences of ten instructions, each taking up
  the register that the one before wrote: 133 forms (loads, operations, shifts, bytes in AH..BH, XADD, AAM, string
  instructions...). Every sequence runs spaced out, back to back and with a NOP behind every other instruction; registers,
  flags, stack and memory must agree. Port E4: a checksum and the number of sequences.
- `p2i_tgtuse.asm`, `p2i_tgtuse16.asm`, `.json` (the same generator, `tgt`): every form at the target of a jump (kept
  decoded by the Fast core), at any place of its line, followed by one that takes up its register.
- `p2i_len15.asm`, `.json`: an instruction of more than 15 bytes raises #GP(0) at its first byte with nothing of it executed, one of
  15 bytes runs: a store, BTS, FADD m32, PUSH m, JMP, CALL, REP MOVSB, INC behind size prefixes, 0F 0B; then written code with 0 to 45
  prefix bytes at the sixteen alignments, and a loop. `+p2i_len15_off` and `+p2i_len15_break=1` to `3` must fail. nand2mario's program
  for the same rule is `programs/len15_gp_limit`.
- `p2i_lim64k.asm`, `.json`: segment limits around 64 KB (and 0, 1, 3, 7FFFh), expand-up and expand-down, against 42
  instructions with 32-bit and 16-bit addresses at the limit and at FFFCh-FFFFh: the fault or the data expected is worked
  out by the program itself (a quadword with a 16-bit address at FFFCh reaches 10003h, as on a real Intel processor; until
  December 2026 its second half was taken at 0).
- `p2i_ldcw.asm`, `.json`: FLDCW (x87_unit.sv, cw4) against a longer way to the same control word (FWAIT, FNSTENV, the
  word written into the image, FLDENV): 24 sequences with 4 pairs of words, every exception masked or not: rounding and
  precision of what follows, divisions in flight, one behind the other, an exception that the word unmasks, stores before
  and behind it, #NM, #MF, #GP and #PF in their order, operands across double words, lines and pages; then single steps.
  Each `+p2i_cw4_break=N` is stopped by a check. Passes on both cores.
- `p2i_outx.asm`, `.json`: the bytes of OUT and OUTS at every offset inside a double word of ports, alone and behind
  REP, and across two double words (paging_unit.sv, dcache_io_wdata). Port E4: 60 double words as that port receives
  them, then 1; the list that the manual's rules give is at the program's end. `+p2i_xraw_break=2` is stopped by a
  check. Passes on both cores.
- `p2i_tline.asm`, `.json`: the branch targets that the prefetch keeps from one branch to another, 60
  cases. A target runs until its lines are kept, something changes, and the next branch goes there at
  once, then again: stores into its first instruction (byte, word, doubleword, read-modify-write,
  string, PUSH, x87, through another linear address, waiting for a page walk), its page given another
  frame or taken away (INVLPG, MOV CR3, paging off and on), a target across two pages, a jump at CPL 3
  into a supervisor line fetched at CPL 0. Port E4: the number of cases; after a failure the case, the
  pass, EAX, the value expected. `+p2i_spkill_break=1` (z486.sv) fails it on both cores, `=2` on the 486
  core (the Fast core's kept lines hold their level), and each `+p2i_tline_break=1` to `6` (prefetch.sv)
  on the Fast core. Passes on both cores, on the Fast core with `+p2i_tline_off` and `+p2i_tline_late` too.
- `pgrand.py`, `xsrand.py`: two more random generators for `memrand.sh` (`GEN=pgrand.py`). `pgrand.py`:
  paging on, pages chosen to miss the TLBs, entries whose Accessed and Dirty bits are cleared, pages
  moved with INVLPG or a CR3 reload; the words include every page entry used; its mode 5 is string
  copies, up and down, overlapping, across the end of a page. `xsrand.py`: x87
  instructions of every kind, each with an integer or x87 instruction right behind it, pages made
  absent or read-only just before, CR0.TS set, exceptions unmasked; the handlers log each fault
  (#PF, #NM, #MF: the saved EIP, the address, the error code, the status word), mend and return, so
  that an instruction run twice or skipped shows.
- `p2i_njcc.asm`, `.json`: near conditional jumps (0F 80-8F), which the Fast core decodes in one
  clock (njcc, decoder.sv). The 16 conditions on the 32 settings of the flags they read, and right
  behind a CMP against SETcc; not taken, taken forward and backward at 32 alignments, rel32 and
  rel16; behind one to nine prefixes; LOCK before any relative branch (#UD, the saved EIP, the
  handler's own code); an absent page from the second to the sixth byte on; the second opcode byte
  rewritten between two runs; 16-bit code. 966 checks. Each `+p2i_njcc_break=N` fails it, and so
  does `+p2i_lockbr_off`: z486 before lockbr ran the bytes at the branch's target as the #UD
  handler's first instructions. Passes on both cores.
- `jcrand.py` (for `memrand.sh`, `GEN=jcrand.py`): random programs of branches: blocks of a few
  instructions of any length, each ended by a Jcc (near, short, with prefixes), a JMP, a CALL, an
  indirect jump or a counted loop. Modes: 0 a mix, 1 branches only, 2 LOCK before some of them, 3
  the body in a 16-bit segment, 4 the body's own pages made absent now and then.
- `p2i_wsc.asm`, `.json`: REP MOVS with paging on, where the Fast core posts each store without
  asking the paging unit (wsc, data_access.sv). 14 parts: copies across pages up and down, byte, word
  and dword, ECX 0 to 2, frames that do not follow each other, page faults in the middle (absent,
  read-only) with the registers of the faulting element, the limit of ES, two pages on one frame,
  16-bit addresses that wrap, a copy over the code just run, RAM into VGA memory, interrupts inside
  the copy, paging off. Port E4: one word per part, then the mask of the wrong parts. Port 80h: the
  clocks of parts 1, 2 and 12. `+p2i_wsc_break` is stopped by a check. Passes on both cores.
- `pfrand.py` (for `memrand.sh`, `GEN=pfrand.py`): random programs under demand paging, as Windows and
  the DOS extenders run theirs: pages absent, read-only or for the supervisor, a ring-0 page fault
  handler that sends CR2, the error code, the saved EIP and the page entry to port E4, mends the entry
  and returns; the faulting instruction runs again. Modes: 0 CPL 3, any mix, 1 CPL 3, string and stack
  instructions, 2 and 3 the same two in virtual 8086 mode, 4 CPL 0 with CR0.WP set.
- `p2i_shj.asm`, `.json` (shj, hardwired_control.sv): a Jcc right behind a shift or a rotate. Every shift (seven
  operations, three sizes, by 1, by an immediate, by CL, SHLD and SHRD, memory operands) with the sixteen conditions: the
  way the jump goes against SETcc behind the same shift; the register and the carry used at once on both ways. Port E4: a
  hash for each pass, then the number of jumps. The same words with `+p2i_shj_off`; `+p2i_shj_break=1` fails it.
- `p2i_dtx.asm`, `.json` (dtx, decoder.sv): a branch's target that goes on in the next line, when that line changes: its
  last byte is written before every pass, with the target, the branch and the store at many places of their lines.
  `+p2i_dtx_break=1` to `3` fail it.
- `p2i_x87_dl.asm`, `p2i_x87_dl16.asm`, `.json` (dl: an x87 instruction with an m32 operand goes through the integer loads'
  pipeline): every such instruction in front of every kind of instruction, its operand in the cache, across double words,
  lines and pages, past its segment's limit, absent, not cached; behind a divide and a full queue; denormals, infinities,
  NaNs, the x87 stack full and empty; single steps. The x87's whole state after each turn goes to port E4: the words must be
  those of the core with `+p2i_dl_off`. `+p2i_dl_break=1` to `6` fail them.
- `p2i_x87_dlirq.asm`, `.json`: an interrupt at each clock of a run of such instructions (330 delays), the handler using the
  x87 itself. The result of each round must be the one without an interrupt (the words depend on the clocks).
- `p2i_x87_xabs0.asm`, `.json` (xabs0): an FXCH right behind an arithmetic instruction, done while that one reads its
  operands: 55 forms, the x87's whole state after each. `+p2i_xabs0_break=1` to `3` fail it.
- `p2i_ldwbf.asm`, `p2i_ldflt.asm`, `p2i_oldflt.asm`, `.json`: an instruction that faults at once on its segment's limit right
  behind one that loads or changes a register, the flags, the memory, the stack or the x87: what the older one has done
  stays done when the handler runs. Before oldc, a direct load's register and flags were lost on both cores.
- `p2i_lddpf.asm`, `p2i_ldipf.asm`, `.json`: the same in front of an instruction that takes a page fault on its operand, and
  in front of an absent code page. Passed before oldc too.
- `p2i_x87_cslim.asm`, `.json`: x87 instructions whose bytes go past the code segment's limit (real mode): #GP before anything
  of them is done. Before xlim a register form's command still went to the x87, on both cores.
- `p2i_ldbyt.asm`, `.json`: byte and word loads in their less common places: into AH..BH, MOVSX and MOVZX from every byte,
  a load past its limit in front of a store across two double words, I/O writes beside memory writes.
- `p2i_isel.asm`, `.json` (`mkisel.py`): a POP or a near RET whose stack pointer is close to an end of its 64 KB segment,
  behind instructions that keep the data cache or the load pipeline busy: 271 cases. `p2i_sslim.asm`, `.json`: a 16-bit
  stack whose limit changes (MOV SS, POP SS, LSS) with a stack instruction right behind.
- `p2i_lpsh.asm`, `.json` (`mklpsh.py`): a shift at the target of a LOOP that has a stack instruction behind it, and shifts
  of a register that a load across two pages has just brought. `p2i_moffsh.asm`, `.json`: shifts of the register that MOV
  from a fixed address loads in real mode.
- `p2i_x87_spz.asm`, `.json` (fcvx, fpu_arith.v): a zero in memory against numbers of every size, with the three
  precisions.
- `tb_thr.sv`, `thr.sh OLD_CPU_THROTTLE.sv` (thr, cpu_throttle.sv): the speed limiter beside an older one, 4,000,000 clocks
  with a change of speed now and then: both must let the same instructions go. `+p2i_thr_break` stops it.

Copy the files into `programs/` and run `./test_protected_mode.py NAME` on the x87 bench.

## Programs compared with a real processor (December 2026)

`realcpu/` runs a program of this bench on the processor of the computer it is started on, through Linux's KVM, from exactly the
state in which the bench starts it (memory, registers, segment registers, tables). The words it writes on port E4 are then
compared with ours. The reference used here is an Intel Core i5-13400F.

- `realcpu/kvmcfg.py PROGRAMS_DIR OUT_DIR NAME...` makes `NAME.cfg` and `NAME.img` from a program's `.json` and `.bin`;
  `realcpu/run_real.sh DIR` runs them all (`kvmrun.c`) and leaves `NAME.w` (the words) and `NAME.end` (how it ended).
- `realcpu/handprog.py NAME BODY OUT_DIR` puts a few cases (`BEGIN`, `TRY instruction`, `OUTR register`, `DESC`, `GATE`) into the
  skeleton of `p2i_segold`: protected mode, level 0, flat data, a page table at 1000h, every fault noted and stepped over.
- `realcpu/gen_sysrand.py SEED DIR [NOPS] verb` writes a random program on segments, gates, levels, virtual-8086 mode, pages, stacks
  and strings; `realcpu/cmp_words.py OURS REAL PROGRAM.asm` compares its two runs operation by operation and counts apart what a
  386 or a 486 is known to do in another way than a later processor (its head lists these classes).

A later processor is not a 486. Where they differ, the 486's manuals, the captures of a real 80386EX (SingleStepTests) and, for the
x87, Linux's emulator (arch/x86/math-emu, compared by its author with real 80486s) decide. The head of each program says whether the
words it demands are the real processor's or ours, and why the others differ. The test bench checks them: `e4_words=N` and
`e4_sum=HEX` in a program's `sim_plusargs` are the number and the sum of the words of port E4 (`tb_protected_mode.sv`).

The words are the same on both cores, whatever the pace, but for the programs whose words count clocks or tell at which instruction an
event sent by the bench is taken: `p2i_nmihold`'s number and sum hold for the Fast core at full speed (on the 486 core each of its 54
cases must show one NMI, none behind a MOV SS or a POP SS), and some words of `p2i_smc_perf`, `p2i_strflt_rm`, `p2i_x87_dlirq` and
`p2i_x87_quake` are numbers of clocks or follow from them (their programs demand no sum).
With `+pace_rate=102802` (a DX2-66's pace) a program takes 1.3 to 2.6 times the clocks; the limits in the `.json` leave room for it.

Each of these programs fails on a core without the correction it is named after (the switch in brackets, simulation only):

- Faults around segment loads and far transfers: `p2i_segold` (`+p2i_gatefl_break`, `+p2i_selrd_break`, `+p2i_irfptr_break`), `p2i_old2`
  (`+p2i_callext_break`, `+p2i_sdehar_break`, `+p2i_retcpl_break`), `p2i_selw`, `p2i_selw2` (`+p2i_selw_off`), `p2i_xferlim` to
  `p2i_xferlim3` (`+p2i_xferlim_off`), `p2i_cgpg`, `p2i_retord` (`+p2i_retord_off`), `p2i_retseg` (`+p2i_segok_break`), `p2i_descwp`
  (`+p2i_ldtwr_off`, `+p2i_accw_off`).
- Virtual-8086 mode and pages of the system: `p2i_v86in`, `p2i_v86out` (`+p2i_v86a_break=1|2`, `+p2i_vmcs_off`, `+p2i_privdf_off`), `p2i_fsup`
  (`+p2i_pfcpl_off`).
- Faults inside faults: `p2i_dblmat`, `p2i_dblde` (`+p2i_dblde_off`), `p2i_pfpf`, `p2i_evframe`, `p2i_rmsh`.
- Data accesses: `p2i_xpw` (`+p2i_xpw_break`), `p2i_wrflg` (`+p2i_wrflg_off`), `p2i_ldlim`, `p2i_ldlim2`, `p2i_ldlimvm` (`+p2i_ldlim_off`), `p2i_pfgp`
  (`+p2i_pfgp_off`), `p2i_stkrm`, `p2i_stkrm2` (`+p2i_rmss_off`), `p2i_ip16`, `p2i_ip16b`, `p2i_rmidt` (`+p2i_rmidt_off`), `p2i_cr0`
  (`+p2i_cr0_off`), `p2i_shof` (`+p2i_shof_off`).
- Interrupts, single step and breakpoints: `p2i_popfint` (`+p2i_popfint_break`), `p2i_evorder`, `p2i_evtf`, `p2i_evtf1`, `p2i_evtflim`, `p2i_evbp`,
  `p2i_nmihold`, `p2i_sshold`, `p2i_rfstr`, `p2i_rfstep`, `p2i_hlttf`, `p2i_drfix`, `p2i_dbacc` to `p2i_dbacc3`, `p2i_dbstr`, `p2i_dbpf`
  (`+p2i_evfix_off=MASK`), `p2i_rmwbp` (`+p2i_armrmw_off`), `p2i_dbmis`, `p2i_dbmis2` (`+p2i_dbmis_off`).
- Transfers beyond the code segment's limit: `p2i_fartail`, `p2i_fartail2`, `p2i_xlevt`, `p2i_xlevt2` (`+p2i_xlevt_off`), `p2i_loopcx` (`+p2i_loopcx_off`),
  `p2i_loopnj`, `p2i_loopnjr`, `p2i_loopnjv` (four microcode words: no switch), `p2i_firstlim` (`+p2i_firstlim_off`).
- Task switches and inner stacks: `p2i_tssflt` (`+p2i_tssflt_off`), `p2i_tsslim` (`+p2i_tsslim_off`), `p2i_tsksv` (LTR alone puts it right, no
  switch), `p2i_tsksv2` (`+p2i_tsksv_off`, `+p2i_tsksv_break`), `p2i_tsksv3` (`+p2i_tsksv_break`), `p2i_tskcr3`, `p2i_tsk16`, `p2i_tskdsc`, `p2i_tskflg`, `p2i_tskv86`, `p2i_tskgate`, `p2i_tskgat2`
  (`+p2i_tssflg_off`), `p2i_tskpage`, `p2i_tsknul`, `p2i_tsknul2`, `p2i_tskmovs` (two microcode words, 792 and 7E6: no switch).
- The I/O permission map: `p2i_iobits`, `p2i_iobits2`, `p2i_iobits3`, `p2i_iowrap`, `p2i_iotss16`.
- The debug exception: `p2i_dbtrap` (`+p2i_dbtf_off`, `+p2i_crmod_off`), `p2i_iretrf` (`+p2i_iretrf_off`, `+p2i_dbrf_off`),
  `p2i_dbgtask` (`+p2i_dbtf_off`, `+p2i_dbrf_off`), `p2i_dbhz` (`+p2i_dbghit_break=1|2`,
  `+p2i_hzmask_break=1|2`).
- An interrupt gate that is refused: `p2i_ifpend` (`+p2i_ifpend_off`).
- The end of the memory (the bench as a machine of 16 to 128 MB: `+mem_open`, `+ram_size=0..3`, in the programs' `.json`): `p2i_ramin`, `p2i_ramin2`
  (`+p2i_ramin_off`, `+p2i_ramin_break=1|2`), `p2i_ralias` (`+p2i_ramin_break=3`), `p2i_icfar` (`+p2i_icfar_off`), `p2i_rsiz0` to `p2i_rsiz3`.
- Read-modify-writes that miss: `p2i_rmwfb` to `p2i_rmwfb3` (`+p2i_rmwfb_break=1|2`; `+p2i_rmwfb_off` reads the operand three times, which only the bus shows).
- Changes for speed or space that must not show: `p2i_lits`, `p2i_lits2` (`+p2i_lits_break=1|2|3`), `p2i_arpl2`, `p2i_tgtsum`.
- x87: `p2i_xwrap` to `p2i_xwrap5`, `p2i_xlimits` (`+p2i_xwrap_off`), `p2i_x87ops`, `p2i_x87opm`, `p2i_x87db6` (`+p2i_escud_off`), `p2i_x87env`,
  `p2i_img16` (`+p2i_x87img_off`), `p2i_x87fylz`, `p2i_x87dnl` (`+p2i_fldde_off`), `p2i_x87wait`.
- `p2i_segld`, `p2i_segld1`, `p2i_segld2` (`gen_p2i_segld.py`): the instruction right behind a load of a segment register, 635 pairs;
  `p2i_ldsles_rm_dr`, `p2i_ldsles_v86_dr` (`gen_p2i_dr.py`): LDS and LES of real and virtual-8086 mode with a debug register armed.
- Faults behind other instructions (the versions of 24 December 2026): `p2i_espst`, `p2i_espst2`, `p2i_espst3`, `p2i_late1` to `p2i_late4` (`+p2i_espst_off`), `p2i_clwait` to
  `p2i_clwait3` (`+p2i_clwait_off`), `p2i_slotlim`, `p2i_slotlim2` (`+p2i_slotlim_off`; the Fast core only), `p2i_gp0` (`+p2i_gp0_off`).
- An instruction at the end of its page, the next page absent: `p2i_lastin`, `p2i_lastin2`, `p2i_larpf`, `p2i_repnp`, `p2i_reppf` (`+p2i_repflt_off`), `p2i_dpfirst` to
  `p2i_dpfirst4` (`+p2i_dpfirst_off`), `p2i_split1`, `p2i_split2`, `p2i_stkp1` to `p2i_stkp4` (level 3, stacks beside the edge of a page; no switch: right before, too).
- Random code whose pages keep vanishing (`realcpu/` made the words): `p2i_rptflt1` to `p2i_rptflt3` (`+p2i_rptflt_off`: the processor stands still), `p2i_rpg2` to
  `p2i_rpg21` (32-bit and 16-bit code of level 3, virtual-8086 code, the same under a monitor and with task switches; the first of the 21 is left out: it reads its
  own code, which two versions of NASM encode differently; several of them fail with `+p2i_dpfirst_off`,
  `+p2i_repflt_off`, `+p2i_clwait_off` or `+p2i_vmtsk_off`; `p2i_rpg5` is code of level 0 that loads CR0, CR3, the tables and the debug registers itself).
- Faults inside faults: `p2i_dfpf`, `p2i_dfcls`, `p2i_dblmat` (its words are new) (`+p2i_dfcls_off`, `+p2i_dovst_break`), `p2i_vmback` (`+p2i_vmback_off`), `p2i_tskcpl`, `p2i_tskcpl2` (`+p2i_tskcpl_off`).
- Modes and tasks: `p2i_csrpl` (`+p2i_csrpl_off`: into protected mode and back without a far jump), `p2i_csrpl2` to `p2i_csrpl5` (`+p2i_cssis_off`, `+p2i_cssis_break`, `+p2i_cskeep_break`: a return
  refused, or one that succeeds onto an absent page or with an interrupt waiting, from that window), `p2i_vmtsk` (`+p2i_vmtsk_off`: a task switch into virtual-8086 mode).
- The ways between the modes, walked one by one (each case of the first seven is one instruction or one way): `p2i_modes1` to `p2i_modes8` (real and protected mode: MOV CR0, LMSW and SMSW from and to every register and
  memory form and refused values of CR0, instructions right behind MOV CR0 and LMSW, single step, breakpoints, waiting interrupts, tables, selectors, random sequences), `p2i_vcpi`, `p2i_dpmi`, `p2i_v86gate`, `p2i_v86tasks`, `p2i_iomap`, `p2i_cgparm`, `p2i_v86seg` (virtual-8086 mode as
  memory managers and Windows use it). `p2i_modes3` to `p2i_modes5` have no entry for the bench's random interrupts (`+fuzz_irq_period`).
- The A20 gate, moved by the program (`+a20_port`): `p2i_a20a` (as DOS programs do), `p2i_a20b` (the page tables under the gate), `p2i_a20c` (code by every alias), `p2i_a20d`, `p2i_a20e` (random accesses in real and
  virtual-8086 mode).
- Page tables: `p2i_cr3walk` (`+p2i_cr3walk_off`, `+p2i_cr3walk_break=1`: a page walk of the prefetch that began before a load of CR3), `p2i_pfagain` (`+p2i_pfagain_off`, `+p2i_pfagain_break=1..3`: a page
  that the prefetch was refused before CR3, CR0 or an INVLPG changed the tables), `p2i_pgoff` (`+p2i_cr3walk_break=3`: the same in the clock in which paging goes off), `p2i_rmwwalk1`, `p2i_rmwwalk2`
  (`+p2i_rmwwalk_off`, `+p2i_rmwwalk_break`: ADD, OR and the like to a table's entry that the walk of a code page is reading), `p2i_cr3front` (39 kinds of access right in front of MOV CR3
  or INVLPG: each belongs to the old tables; no switch: right before, too).
- The end of the code segment in real mode: `p2i_ptleft` to `p2i_ptleft4` (`+p2i_ptleft_off`: the processor stands still), `p2i_sbrlim` to `p2i_sbrlim4` (`+p2i_sbrlim_off`, `+p2i_firstlim_off`).
- Events: `p2i_dr7ice`, `p2i_dr7ice2` (`+p2i_dr7ice_off`: the processor stands still), `p2i_nmitrap` to `p2i_nmitrap3` (`+p2i_nmihold_off`), `p2i_dbgrep1`, `p2i_dbgrep2` (`+p2i_dbglast_break=1|2`).
- Changes for speed that must not show: `p2i_pushm`, `p2i_spopen`, `p2i_spopen2` (`+p2i_spopen_off`, `+p2i_spopen_break=1..4`), `p2i_xord` (`+p2i_xord_off`), `p2i_sthold`, `p2i_sthold2`, `p2i_smcq`,
  `p2i_memrnd1`, `p2i_memrnd2` (`+p2i_sthold_break=1..5`, `+p2i_plru_break=1..3`), `p2i_shall`, `p2i_shpair` (`+p2i_shplain_break=1..6`), `p2i_ldsh0` to `p2i_ldsh2` (`+p2i_oprsh_break`),
  `p2i_eafwd` (`+p2i_easel_break=1..4`, `+p2i_eafwd_break=1..3`), `p2i_stkone` (`+p2i_stkone_break`), `p2i_ivsrc` (`+p2i_ivsrc_break=1..5`), `p2i_hvfold` (`+p2i_hvfold_break=1..4`), `p2i_lockpfx`
  (`+p2i_entflat_break=1..3`), `p2i_dtcmode`, `p2i_tgtpfx`.
- The picture copy (`REP MOVSD` onto the video memory and elsewhere): `p2i_fmvid` (with `+mem_vga_beside` and memory pauses), `p2i_fmvpg` to `p2i_fmvpg3` (`+p2i_fmvpg_break=1`, `+p2i_fmvid_break=1..5`; the second and the third
  with `+mem_wrap_writes`, the third also with `+p2i_wscnp_off`).
- x87: `p2i_nowait` (`+p2i_nowait_off`, `+p2i_nowait_break`: FLDCW, FLDENV and FRSTOR with an error pending and CR0.NE = 0), `p2i_ferr1` to `p2i_ferr3` (a DOS program's x87 errors by interrupt 13; also with `+ferr_irq13`), `p2i_x87_stale64` (`+p2i_stale64_break`: the Fast core stands still), `p2i_x87rg1` to `p2i_x87rg3` (`+p2i_rgiss_off`, `+p2i_rgiss_break=1..3`).

The machine around the processor, which the bench can move as well: `+cpu_speed=N` is the menu's CPU Speed (0 full, 1 to 7: 15, 30, 56, 6, 5, 4, 3 MHz), `+cpu_speed_fuzz=P` changes it every P clocks,
`+z486_fast_toggle=N` and `+z486_cache_toggle=N` switch the fast paths and the caches off and on again, `+reset_at=N` resets the processor in the middle of a program and starts the program again (the words behind the
mark 5E5E5E5E must be those of a first start), `+a20_off` starts with the A20 gate closed and `+a20_port` lets the program move it (`+a20_wait=N`, `+a20_lead=N`), `+ferr_irq13` joins the coprocessor's error line
to interrupt 13 as an AT does (`+ferr_lat=N`, `+ferr_ilat=N`), `+mem_4m` gives 4 MB of memory. No program may give other words with them, but for those that count clocks.
