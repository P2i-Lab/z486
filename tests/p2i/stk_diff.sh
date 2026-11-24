#!/bin/bash
# stk_diff.sh REF NEW RATE IRQ NOPS "SPMODES" SEEDS...: the random stack programs of
# stkrand.py on two bench trees (/root/z486sim/REF and /root/z486sim/NEW): the words each
# sends to port E4 must be the same. RATE: pacer rate (0: off). IRQ: N > 0 = random hardware
# interrupts about every N cycles. Only differences and a summary are printed; a few KB are
# kept per run. My long simulation is suspended meanwhile.
export PATH=/root/z486sim/bin:$PATH
SP=/root/z486scratch/z486pace
REF=$1; NEW=$2; R=$3; IRQ=$4; NOPS=$5; MODES=$6; shift 6
bash $SP/p85.sh stop
trap 'bash $SP/p85.sh cont' EXIT
O=/root/z486sim/stk; mkdir -p $O
A="+hang_dbg"; [ "$R" != 0 ] && A="$A +pace_rate=$R"
[ "$IRQ" != 0 ] && A="$A +fuzz_irq_period=$IRQ"
ok=0; bad=0; ni=0
for s in "$@"; do
  for m in $MODES; do
    fc=$(df -BM --output=avail /mnt/c | tail -1 | tr -dc 0-9); [ "$fc" -lt 1500 ] && { echo "STOPPED: C: $fc MB free"; exit 1; }
    n=stk_${s}_$m
    { [ "$IRQ" != 0 ] && echo "%define IRQ 1"; python3 -I $SP/${GEN:-stkrand.py} $s $NOPS $m; } > $O/$n.asm
    for d in $REF $NEW; do
      cd /root/z486sim/$d/tests
      cp $O/$n.asm programs/$n.asm
      sed -e "s/p2i_pace_rules.asm/$n.asm/" -e "s/\"cycles\": [0-9]*/\"cycles\": ${CYC:-400000}/" -e 's/\r$//' p2i/p2i_pace_rules.json > programs/$n.json
      AA="$A"; [ "$d" = "$NEW" ] && AA="$A $XNEW"
      SIM_PLUSARGS="$AA" python3 ./test_protected_mode.py $n -v 2>&1 | sed 's/\x1b\[[0-9;]*m//g' \
        | grep -a -E "HANGDBG|IO WR port=00e4|^PASS|^FAIL|TIMEOUT|INTA cycle 2|Fatal|%Error|rror:" | head -c 300000 > $O/run_$d.txt
      grep -a "IO WR port=00e4" $O/run_$d.txt | sed 's/.*data=0000//' > $O/out_$d.txt
      rm -f programs/$n.asm programs/$n.json programs/$n.bin programs/$n.lst programs/$n.hex
    done
    w1=$(wc -l < $O/out_$REF.txt); w2=$(wc -l < $O/out_$NEW.txt)
    st1=$(grep -a -E "^PASS|^FAIL|TIMEOUT" $O/run_$REF.txt | tail -1 | awk '{print $1}'); st2=$(grep -a -E "^PASS|^FAIL|TIMEOUT" $O/run_$NEW.txt | tail -1 | awk '{print $1}')
    i2=$(grep -a -c "INTA cycle 2" $O/run_$NEW.txt); ni=$((ni + i2))
    if [ "$w1" -gt 0 ] && cmp -s $O/out_$REF.txt $O/out_$NEW.txt && [ "$st1" = PASS ] && [ "$st2" = PASS ]; then ok=$((ok+1)); rm -f $O/$n.asm
    else bad=$((bad+1)); echo "seed $s mode $m rate $R irq $IRQ: $REF $st1 $w1 words, $NEW $st2 $w2 words, first difference at word $(cmp $O/out_$REF.txt $O/out_$NEW.txt 2>/dev/null | awk '{print $NF}')"
      grep -a -m1 -E "HANGDBG|Fatal|rror" $O/run_$NEW.txt | cut -c1-250
      cp $O/out_$REF.txt $O/bad_${n}_ref.txt; cp $O/out_$NEW.txt $O/bad_${n}_new.txt
    fi
  done
done
echo "rate $R irq $IRQ nops $NOPS modes [$MODES]: $ok equal, $bad different, $ni interrupts taken ($NEW)"
