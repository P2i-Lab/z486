#!/bin/bash
# lea_ref.sh DIR (on a Linux with a real x86 CPU and gcc): assemble and run lea32_x86.S and lea16_x86.S that
# gen_p2i_lea.py wrote into DIR, and compare the destination of every case with the model (lea32.model,
# lea16.model); the lines marked "cpu" are the forms the CPU ran itself. Prints one line per program.
cd "$1" || exit 1
T=$(mktemp -d)
for p in lea32 lea16; do
  if ! gcc -nostdlib -static -o $T/$p ${p}_x86.S 2> $T/$p.err; then echo "$p: assembly FAILED: $(head -3 $T/$p.err | tr '\n' ' ')"; continue; fi
  $T/$p > $T/$p.bin; rc=$?
  od -An -v -tx4 -w4 $T/$p.bin | tr -d ' ' > $T/$p.cpu
  paste -d' ' $T/$p.cpu $p.model > $T/$p.both
  n=$(wc -l < $p.model); m=$(wc -l < $T/$p.cpu)
  ran=$(grep -c " cpu$" $T/$p.both)
  bad=$(awk '$3 == "cpu" && $1 != $2' $T/$p.both | wc -l)
  echo "$p: exit $rc, $m of $n results, $ran forms run by the CPU, $bad differ from the model"
  awk '$3 == "cpu" && $1 != $2 {print "  case " NR ": cpu " $1 " model " $2}' $T/$p.both | head -5
done
echo "CPU: $(grep -m1 'model name' /proc/cpuinfo | sed 's/.*: //')"
rm -rf $T
