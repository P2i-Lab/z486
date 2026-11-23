# P2i Lab tests (local branch)

- `gen_pf_matrix.py`, `pf_matrix.sh`: x87 memory operands and page faults. 32 instruction
  forms (stores, loads, FNSAVE / FRSTOR images, operands across two pages), each in two
  scenarios: the handler maps the page and the instruction restarts, or the handler skips the
  instruction. A 486 instruction that faults has changed nothing.
- `trans_486.py`, `trans_486.sh`: the 280 results of `programs/x87_trans_poly.asm` compared
  with the values that test expects and with the result of a reduction by the 66-bit pi of a
  real 486 (FSIN, FCOS, FSINCOS, FPTAN), rounded to double.

Both run from `tests/` on the x87 build of the protected-mode bench
(`make obj_dir_x87/Vtb_protected_mode`, with `X87_IMPL=fpu64` for the fpu64 x87).

- `p2i_code_limit.asm`, `.json`: the code-segment limit on the sequential flow, in real mode
  (an instruction that crosses offset FFFFh, and one that follows an instruction ending
  there). Copy both files into `programs/` and run
  `./test_protected_mode.py p2i_code_limit` on the plain bench.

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
