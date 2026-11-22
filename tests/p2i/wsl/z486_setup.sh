#!/bin/bash
# copy of the z486 CPU repository into WSL (no spaces in the path, faster), then its bench build
set -e
SRC="/root/src/z486"
D=/root/z486sim
DST=${DST:-src}          # src: the upstream x87; src-fpu64 with MAKEARGS=X87_IMPL=fpu64
df -h /root | tail -1
mkdir -p $D
# keep the bench builds (obj_dir*) of earlier runs
rsync -a --delete --exclude .git --exclude 'tests/obj_dir*' "$SRC/" $D/$DST/
# the Windows checkout has CRLF line ends (git autocrlf): back to LF in this copy
find $D/$DST -type f \( -name '*.py' -o -name '*.sh' -o -name '*.sv' -o -name '*.svh' -o -name '*.hex' \
     -o -name '*.mif' -o -name '*.mem' -o -name '*.json' -o -name '*.asm' -o -name '*.cpp' -o -name '*.h' \
     -o -name '*.md' -o -name 'Makefile' \) -exec sed -i 's/\r$//' {} +
echo "CRLF left in .py files: $(grep -lr $'\r' --include='*.py' $D/$DST | wc -l)"
cd $D/$DST/tests
# Verilator 5.020 (WSL) needs the packages before the testbench that uses them: in this copy
# only, the RTL sources (packages first) come before the testbench sources
sed -i -E 's/\$\((TB[A-Z0-9_]*SRCS)\) \$\(RTL_SRCS\)/$(RTL_SRCS) $(\1)/g' Makefile
# no FST traces for test386 (zlib is not installed in WSL)
sed -i 's/$(VFLAGS_FST) --top-module tb_test386/$(VFLAGS_NOTRACE) --top-module tb_test386/' Makefile
# Verilator 5.020 rejects the snapshot preload of the x87 state (blocking hierarchical
# assignments to variables the RTL writes with <=): not used by the regression programs
sed -i -E 's#^( *)(dut\.x87\.gen_x87\.control\.(control_word|status_flags|top|tag_word) = )#\1// \2#' tb_protected_mode.sv
echo "rules reordered: $(grep -c 'RTL_SRCS) $(TB' Makefile), x87 preload lines disabled: $(grep -c '// dut.x87.gen_x87.control' tb_protected_mode.sv)"
echo "== build ($(date +%H:%M:%S))"
nice -n 10 make ${MAKEARGS:-} ${TARGET:-build} > $D/build-$DST.log 2>&1 || { grep -m 12 -A6 "%Error" $D/build-$DST.log; tail -5 $D/build-$DST.log; exit 1; }
echo "built ($(date +%H:%M:%S))"; ls -la obj_dir*/V* 2>/dev/null | grep -v "\.\(h\|cpp\|d\|mk\|o\|a\|dat\|gch\)$"
