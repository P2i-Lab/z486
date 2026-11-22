#!/usr/bin/env python3
"""edit_mk.py MAKEFILE ref|fpu64: the z486_MiSTer harness Makefile for Verilator 5.020 (packages
first) and, for fpu64, our x87 (fpu_core behind the adapter) instead of z486's."""
import sys

p, variant = sys.argv[1], sys.argv[2]
lines = open(p).read().split("\n")
PKGS = ["$(DZ)/z486_pkg.sv", "$(DZ)/x87/x87_pkg.sv", "$(DZ)/x87/x87_ucode_pkg.sv", "$(D)/soc/sound/opl3/opl3_pkg.sv"]
OLD_X87 = ["$(DZ)/x87/x87_ucode_rom.sv", "$(DZ)/x87/x87_sequencer.sv", "$(DZ)/x87/x87_executor.sv",
           "$(DZ)/x87/x87_transfer_fifo.sv", "$(DZ)/x87/x87_stack_mem.sv", "$(DZ)/x87/x87_command_rom.sv"]
NEW_X87 = ("$(DZ)/x87/fpu64/fpu_arith.v $(DZ)/x87/fpu64/fpu_decode.v $(DZ)/x87/fpu64/fpu_core.v "
           "$(DZ)/x87/fpu64/x87_control_fpu64.sv")
out = []
in_sources = False
done_first = False
for line in lines:
    if line.startswith("SOURCES = $(EXTRA_SOURCES)"):
        in_sources = True
        if not done_first and PKGS[0] not in line:
            line = "SOURCES = $(EXTRA_SOURCES) " + " ".join(PKGS) + " \\"
        done_first = True
        out.append(line)
        continue
    if in_sources:
        cont = line.rstrip().endswith("\\")
        words = line.replace("\\", " ").split()
        words = [w for w in words if w not in PKGS]
        if variant != "ref":
            words = [w for w in words if w not in OLD_X87]
            words = [NEW_X87 if w == "$(DZ)/x87/x87_control.sv" else w for w in words]
        if words:
            out.append("\t\t  " + " ".join(words) + (" \\" if cont else ""))
        elif not cont:
            # the list ended on a line that is now empty: close it
            out[-1] = out[-1].rstrip().rstrip("\\").rstrip()
        if not cont:
            in_sources = False
        continue
    if variant != "ref" and line.startswith("VERILATOR_INCLUDE =") and "fpu64" not in line:
        line += " -I../src/z486/x87/fpu64"
    out.append(line)
open(p, "w", newline="\n").write("\n".join(out))
print("Makefile edited for", variant)
