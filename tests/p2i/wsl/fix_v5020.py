#!/usr/bin/env python3
"""fix_v5020.py SRC_DIR: source retouches of the z486_MiSTer tree (WSL copy only) for
Verilator 5.020."""
import re
import sys

src = sys.argv[1]

# an initializer on an unpacked-array net: a variable instead (soc/sound/saa1099.sv)
p = src + "/soc/sound/saa1099.sv"
t = open(p).read()
t2 = re.sub(r"(?m)^wire(\s+\[[0-9:]+\])?\s+(phases|env|levels)\[", lambda m: "logic%s %s[" % (m.group(1) or "", m.group(2)), t)
if t2 != t:
    open(p, "w", newline="\n").write(t2)
print("saa1099.sv:", len(re.findall(r"(?m)^logic.*(phases|env|levels)\[", t2)), "declarations as variables")
