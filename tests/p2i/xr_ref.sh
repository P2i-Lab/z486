#!/bin/bash
# xr_ref.sh DIR (on a Linux with a real x86 CPU and gcc): assemble and run every xr_*.S of DIR;
# each program's output (result area + FNSAVE image) goes to xr_N.ref. A few milliseconds each.
cd "$1" || exit 1
n=0; bad=0
for f in xr_*.S; do
  b=${f%.S}
  cp $f /tmp/$b.s
  if gcc -nostdlib -static -o /tmp/$b /tmp/$b.s 2>/tmp/$b.err && /tmp/$b > $b.ref; then n=$((n+1)); else bad=$((bad+1)); echo "FAILED $b: $(head -2 /tmp/$b.err | tr '\n' ' ')"; fi
  rm -f /tmp/$b /tmp/$b.s /tmp/$b.err
done
echo "$n programs run on $(grep -m1 'model name' /proc/cpuinfo | sed 's/.*: //'), $bad failed"
