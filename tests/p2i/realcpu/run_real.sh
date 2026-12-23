#!/bin/bash
# run_real.sh DIR [SECONDS]: every NAME.cfg / NAME.img of DIR (made by kvmcfg.py) on this computer's processor: its words in NAME.w, its end in NAME.end
# (needs /dev/kvm and a C compiler; an Intel or AMD x86 processor)
H=$(cd "$(dirname "$0")" && pwd); D=$1; T=${2:-5}; B=$(mktemp -d); trap 'rm -rf "$B"' EXIT
gcc -O2 -Wall -o "$B/kvmrun" "$H/kvmrun.c" || exit 1
for i in "$D"/*.img; do n=${i%.img}; "$B/kvmrun" "$n.cfg" "$i" "$T" > "$B/out" 2>&1; tail -n 1 "$B/out" > "$n.end"; grep -E '^[0-9a-f]{8}$' "$B/out" > "$n.w"; printf '%-26s %6d words, %s\n' "$(basename "$n")" "$(wc -l < "$n.w")" "$(cut -c1-120 "$n.end")"; done
