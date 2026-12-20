#!/bin/bash
# thr.sh OLD_CPU_THROTTLE.sv [PLUSARGS]: cpu_throttle.sv beside an older one (tb_thr.sv); run it from tests/p2i. Needs Verilator.
set -e
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
sed 's/^module cpu_throttle #(/module cpu_throttle_old #(/' "${1:?OLD_CPU_THROTTLE.sv}" > "$d/old.sv"; shift
verilator --binary --assert --timing -Wno-fatal --top tb_thr --Mdir "$d/obj" tb_thr.sv "$d/old.sv" ../../cpu_throttle.sv > "$d/log" 2>&1 || { tail -5 "$d/log"; exit 1; }
"$d/obj/Vtb_thr" "$@"
