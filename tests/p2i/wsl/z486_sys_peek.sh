#!/bin/bash
# progress of the whole-system run: log tail, screenshots; copies the last screenshot to the scratchpad
V=${1:-fpu64}
date +%H:%M:%S
wc -l /root/z486sim/sys-$V.log | awk '{print $1, "log lines"}'
grep -a -v "^\s*$" /root/z486sim/sys-$V.log | tail -${2:-30} | cut -c1-160
ls -la /root/z486sim/shots-$V 2>/dev/null | tail -4 | awk '{print $5, $9}'
last=$(ls /root/z486sim/shots-$V/*.png 2>/dev/null | tail -1)
[ -n "$last" ] && cp "$last" /root/z486scratch/z486-screen-$V.png && echo "copied $last"
