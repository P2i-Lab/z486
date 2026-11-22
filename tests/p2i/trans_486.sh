#!/bin/bash
# The 200 cases of programs/x87_trans_poly.asm without its comparisons: every result against
# the values the test expects and against a reduction by the 486's 66-bit pi (trans_486.py).
# Run from tests/, after `make obj_dir_x87/Vtb_protected_mode`.
cd "$(dirname "$0")/.."
python3 p2i/trans_486.py gen programs/x87_trans_poly.asm programs/p2i_trans_all.asm
sed 's/x87_trans_poly.asm/p2i_trans_all.asm/' programs/x87_trans_poly.json > programs/p2i_trans_all.json
export Z486_ENABLE_X87=1 Z486_TESTBENCH=${Z486_TESTBENCH:-$PWD/obj_dir_x87/Vtb_protected_mode}
python3 ./test_protected_mode.py p2i_trans_all -v > p2i_trans_all.log 2>&1
python3 p2i/trans_486.py cmp programs/x87_trans_poly.asm p2i_trans_all.log
rm -f programs/p2i_trans_all.* p2i_trans_all.log
# the same program with the 486 results as expected values: a pass / fail test for the fpu64 x87
python3 p2i/trans_486.py g486 programs/x87_trans_poly.asm programs/p2i_trans_486.asm
sed 's/x87_trans_poly.asm/p2i_trans_486.asm/' programs/x87_trans_poly.json > programs/p2i_trans_486.json
python3 ./test_protected_mode.py p2i_trans_486 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -E "^(PASS|FAIL)"
rm -f programs/p2i_trans_486.*
