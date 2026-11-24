#!/bin/bash
# e4_diff.sh TEST "RATES" REF NEW: a tests/p2i program on two bench
# trees; the words it sends to port E4 must be the same. Prints the differences, or the
# number of words and how many results are faults.
export PATH=/root/z486sim/bin:$PATH

SRC=$(cd "$(dirname "$0")" && pwd)
T=$1; RATES=$2; REF=$3; NEW=$4
O=/root/z486sim/stk; mkdir -p $O
for r in $RATES; do
  A=""; [ "$r" != 0 ] && A="+pace_rate=$r"
  for d in $REF $NEW; do
    cd /root/z486sim/$d/tests
    for f in $T.asm $T.json; do sed 's/\r$//' "$SRC/$f" > programs/$f; done
    SIM_PLUSARGS="$A" python3 ./test_protected_mode.py $T -v 2>&1 | sed 's/\x1b\[[0-9;]*m//g' | grep -a -E "IO WR port=00e4|^PASS|^FAIL|TIMEOUT|Fatal" | head -c 400000 > $O/e4run_$d.txt
    grep -a "IO WR port=00e4" $O/e4run_$d.txt | sed 's/.*data=0000//' > $O/e4_${T}_$d.txt
    echo "$d rate $r: $(grep -a -E "^PASS|^FAIL|TIMEOUT|Fatal" $O/e4run_$d.txt | tail -1 | cut -c1-60), $(wc -l < $O/e4_${T}_$d.txt) words"
    rm -f programs/$T.asm programs/$T.json programs/$T.bin programs/$T.hex programs/$T.lst
  done
  paste $O/e4_${T}_$REF.txt $O/e4_${T}_$NEW.txt | awk '$1 != $2 { n++; if (n <= 12) printf "  word %d (test %d, field %d): %s / %s\n", NR-1, int((NR-1)/4), (NR-1)%4, $1, $2 } END { print "  rate '$r': " (n+0) " words differ" }'
done
awk 'NR % 4 == 1 { if ($1 == "0000") ok++; else f[$1]++ } END { printf "  %s: %d results without fault", "'$REF'", ok; for (k in f) printf ", %d with vector %s", f[k], k; print "" }' $O/e4_${T}_$REF.txt
