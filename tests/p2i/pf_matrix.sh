#!/bin/bash
# x87 memory operands and page faults (gen_pf_matrix.py): one line per form with the result
# of the two scenarios. Run from tests/, after `make obj_dir_x87/Vtb_protected_mode`
# (add X87_IMPL=fpu64 for the fpu64 x87).
cd "$(dirname "$0")/.."
NAMES=$(python3 p2i/gen_pf_matrix.py programs)
export Z486_ENABLE_X87=1 Z486_TESTBENCH=${Z486_TESTBENCH:-$PWD/obj_dir_x87/Vtb_protected_mode}
run() {
  out=$(python3 ./test_protected_mode.py $1 -v 2>&1 | sed 's/\x1b\[[0-9;]*m//g')
  res=$(echo "$out" | grep -E "^(PASS|FAIL)" | tail -1 | awk '{print $NF}')
  st=$(echo "$out" | grep "Test status" | tail -1 | awk '{print $NF}')
  [ "$res" = "PASS" ] && echo -n "ok" || echo -n "${res}${st:+ $st}"
}
pass=0; n=0
for t in $NAMES; do
  case $t in p2i_pf_restart_*) ;; *) continue ;; esac
  f=${t#p2i_pf_restart_}
  r=$(run p2i_pf_restart_$f); a=$(run p2i_pf_abandon_$f)
  printf "%-12s restart: %-14s abandon: %s\n" "$f" "$r" "$a"
  n=$((n+2)); [ "$r" = ok ] && pass=$((pass+1)); [ "$a" = ok ] && pass=$((pass+1))
done
rm -f programs/p2i_pf_*
echo "$pass / $n"
