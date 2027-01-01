#!/usr/bin/env python3
"""clocks_tab.py LOG...: the table of p2i_clocks.asm, a column for each log.

LOG is what `./test_protected_mode.py p2i_clocks -v` prints on a bench. Each line: the case, its clocks in each log."""
import os
import re
import sys

here = os.path.dirname(os.path.abspath(__file__))
names = {}
for line in open(os.path.join(here, 'p2i_clocks.asm'), encoding='ascii'):
    m = re.match(r'\s+BEGIN (\d+)\s*; (\d+): (.*)', line)
    if m:
        names[int(m[1])] = (int(m[2]), m[3].strip())
logs = []
for name in sys.argv[1:]:
    with open(name, errors='replace') as f:
        v = [int(x, 16) for x in re.findall(r'port=0080 data=([0-9a-f]+)', f.read())]
    logs.append(dict(zip(v[0::2], v[1::2])))
for case, (n, what) in sorted(names.items()):
    cols = ['%8.1f' % ((d[case] - d[0]) / n) if n and case in d else '%8s' % '-' for d in logs]
    if n:
        print('%3d  %-62s%s' % (case, what, ''.join(cols)))
