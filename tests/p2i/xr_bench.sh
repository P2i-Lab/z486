#!/bin/bash
# xr_bench.sh RATE XRDIR SEEDS...: run the random x87 programs of x87rand.py on the x87 bench
# of this tree and compare each with the reference of a real x86 CPU.
#   RATE    pacer rate (0: pacer off; 51401: 486DX-33; 102802: 486DX2-66)
#   XRDIR   the directory x87rand.py wrote to (xr_N.asm, xr_N.map), with the references made
#           by xr_ref.sh in XRDIR/ref (xr_N.ref)
# Run from tests/, after `make X87_IMPL=fpu64 obj_dir_x87/Vtb_protected_mode`.
# Prints the programs that differ, then a summary line.
R=$1; X=$2; shift 2
cd "$(dirname "$0")/.."
export Z486_ENABLE_X87=1 Z486_TESTBENCH=${Z486_TESTBENCH:-$PWD/obj_dir_x87/Vtb_protected_mode}
A=""; [ "$R" != 0 ] && A="+pace_rate=$R"
T=$(mktemp -d)
ok=0; bad=0
for s in "$@"; do
  tr -d '\r' < "$X/xr_$s.asm" > programs/xr_$s.asm
  sed -e "s/p2i_pace_rules.asm/xr_$s.asm/" -e 's/"cycles": [0-9]*/"cycles": 3000000/' -e 's/\r$//' p2i/p2i_pace_rules.json > programs/xr_$s.json
  SIM_PLUSARGS="$A" python3 ./test_protected_mode.py xr_$s -v 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > $T/log.txt
  grep -a "IO WR port=00e4" $T/log.txt | sed 's/.*data=0000//' > $T/out.txt
  st=$(grep -a -E "^PASS|^FAIL|TIMEOUT" $T/log.txt | tail -1 | awk '{print $1, $NF}')
  res=$(python3 p2i/xr_cmp.py "$X/xr_$s.map" "$X/ref/xr_$s.ref" $T/out.txt)
  case "$res" in equal*) ok=$((ok+1)) ;; *) bad=$((bad+1)); echo "seed $s rate $R [$st]: $res" ;; esac
  rm -f programs/xr_$s.asm programs/xr_$s.json programs/xr_$s.bin programs/xr_$s.lst
done
rm -rf $T
echo "rate $R: $ok equal, $bad different"
