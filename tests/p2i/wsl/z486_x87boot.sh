#!/bin/bash
# z486_x87boot.sh [VARIANT] [END]: the boot-sector x87 check in the whole-system simulator
V=${1:-fpu64}; END=${2:-500000000}
S="$(cd "$(dirname "$0")" && pwd)"   # boot.bin: nasm -f bin -o boot.bin p2i_x87_boot.asm
W=/root/z486sim/x87boot; mkdir -p $W
cp "$S/boot.bin" $W/boot.bin
ls -l $W/boot.bin | awk '{print $5, "bytes"}'
rm -f $W/x87boot.img
cp $W/boot.bin $W/x87boot.img
truncate -s 33554432 $W/x87boot.img
D=/root/z486sim/mister-$V/verilator
cd $D
rm -rf $W/shots-$V; mkdir -p $W/shots-$V
echo "== run ($(date +%H:%M:%S))"
SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy nice -n 10 timeout ${TMO:-2400} ./obj_dir/Vz486_mister_sim --headless --disk $W/x87boot.img --no-audio-clock --end $END \
   --stop-on-text "END" --screenshot-dir $W/shots-$V --screenshot-interval 100000000 > $W/sys-$V.log 2>&1
echo "exit $? ($(date +%H:%M:%S))"
grep -a -E "screen row|stop-on-text|POST|FRAME" $W/sys-$V.log | tail -30 | cut -c1-200
