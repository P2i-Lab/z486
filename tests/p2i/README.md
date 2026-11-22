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
