#!/bin/bash
# memrand.sh DIR SEEDS MODES [NOPS]: random memory programs (memrand.py) on the x87 bench (run it
# from tests/, obj_dir_x87 built). Each one runs with the caches off, then with them on at four
# memory latencies; the words sent to port E4 must be the same. Environment: GEN, the generator
# (memrand.py; pgrand.py, paging; xsrand.py, x87 instructions and their successors; jcrand.py,
# branches; pfrand.py, page faults); PLUS, more plusargs for every run but the first; IRQ=N,
# random interrupts (+fuzz_irq_period=N); DMA=N, DMA writes
# beside the program, one about every N clocks (not with IRQ), first ones that keep the bytes, then
# (runs "d") ones that change them, with every cached line compared with memory at the end.
# Prints the programs that differ; DIR keeps their files.
D=${1:?DIR}; SEEDS=${2:?SEEDS}; MODES=${3:?MODES}; NOPS=${4:-150}; IRQ=${IRQ:-0}; DMA=${DMA:-0}
here=$(cd "$(dirname "$0")" && pwd); mkdir -p "$D"; D=$(cd "$D" && pwd); n=0; bad=0
L1=""; L6="+mem_latency=6 +mem_beat_gap=1 +mem_wr_latency=4"
L12="+mem_latency=12 +mem_beat_gap=1 +mem_wr_latency=8"
L30="+mem_latency=30 +mem_beat_gap=2 +mem_wr_latency=2"
for s in $SEEDS; do
    if [ "$DMA" != 0 ]; then
        w="+cache_audit +dma_period=$DMA +dma_seed=$s"
        T=("off +z486_cache_off" "1 $L1 $w" "6 $L6 $w" "12 $L12 $w" "d6 $L6 $w +dma_mode=2"
           "d12 $L12 $w +dma_mode=2" "d6r $L6 $w +dma_mode=2 +dma_rude")
    else
        T=("off +z486_cache_off" "1 $L1" "6 $L6" "12 $L12" "30 $L30")
    fi
    for m in $MODES; do
        b=$D/mr_${s}_$m; x=; r=; n=$((n + 1))
        [ "$IRQ" != 0 ] && x="+fuzz_irq_period=$IRQ"
        { [ "$IRQ" != 0 ] && echo "%define IRQ 1"; python3 "$here/${GEN:-memrand.py}" $s $NOPS $m 3; } > $b.asm
        nasm -f bin -o $b.bin $b.asm 2> $b.err || { echo "seed $s mode $m: $(grep -m1 error $b.err)"; continue; }
        python3 - $b.bin $b.hex <<'PY'
import sys
d = open(sys.argv[1], 'rb').read()
open(sys.argv[2], 'w').write('00\n' * 0x10000 + ''.join('%02X\n' % v for v in d))
PY
        for t in "${T[@]}"; do
            set -- $t; g=$1; shift; [ $g = off ] || set -- "$@" $PLUS
            ./obj_dir_x87/Vtb_protected_mode "$@" $x +mem=$b.hex +cycles=${CYC:-2000000} +eip=0 \
                +cr0=16 +cr3=0 +code_phys_base=65536 +start_protected=0 +init_cs=4096 +init_ds=0 \
                +init_ss=0 +init_es=0 +init_fs=0 +init_gs=0 +d_init=0 +trace_io 2>&1 \
                | grep -a -E "TEST DATA|TEST PASSED|TEST FAILED|TIMEOUT|MISMATCH|P2I [A-Z]|atal|\[TB\]" > $b-$g.log
            grep -a "TEST DATA" $b-$g.log | sed 's/.*: //' > $b-$g.out
            grep -a -q "TEST PASSED" $b-$g.log || r="$r $g:end"
            grep -a -q -E "MISMATCH|P2I [A-Z]|atal" $b-$g.log && r="$r $g:check"
            case $g in d*) ;; *) cmp -s $b-off.out $b-$g.out || r="$r $g:words";; esac
        done
        if [ -n "$r" ]; then bad=$((bad + 1)); echo "seed $s mode $m: DIFFERENT:$r"
        else rm -f $b.* $b-*; fi
    done
done
echo "$n programs, $bad with a difference"
