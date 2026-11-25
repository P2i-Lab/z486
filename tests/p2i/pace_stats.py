#!/usr/bin/env python3
"""The statistics of the 486 pacer (pace486.sv, +pace_stats=FILE).

  pace_stats.py report FILE [FILE...] [--slow K]   per opcode: instructions, z486 cycles and
                                                   486 clocks per instruction, cycles per clock
                                                   (--slow K: only the rows above K)
  pace_stats.py rules FILE                         check of tests/p2i/p2i_pace_rules.asm

A statistics line is: ROM index (hex: two-byte flag, opcode, mod == 3, reg), instructions,
cycles from their issue to the next issue, 486 clocks charged to them.
"""
import sys


def load(paths):
    head = {}
    rows = {}
    for path in paths:
        for line in open(path):
            if line.startswith("#"):
                w = line[1:].split()
                for k, v in zip(w[0::2], w[1::2]):
                    head[k] = head.get(k, 0) + int(v) if k != "rate" else int(v)
                continue
            idx, n, c, u = line.split()
            r = rows.setdefault(int(idx, 16), [0, 0, 0])
            r[0] += int(n)
            r[1] += int(c)
            r[2] += int(u)
    return head, rows


def name(idx, modrm=True):
    two, op, reg3, reg = idx >> 12, (idx >> 4) & 0xFF, (idx >> 3) & 1, idx & 7
    s = ("0F " if two else "") + "%02X" % op
    return s + (" %s /%d" % ("reg" if reg3 else "mem", reg) if modrm else "")


def report(paths, slow):
    head, rows = load(paths)
    cyc, clk = head.get("cycles", 0), head.get("clocks", 0)
    fpu = head.get("fpu_half", 0) / 2.0          # x87 instructions, timed by the FPU
    print("cycles %d, 486 clocks %d integer + %.1f x87 (%d x87 instructions), instructions %d: "
          "%.3f cycles per clock (rate %d)" % (
              cyc, clk, fpu, head.get("fpu_instr", 0), head.get("instructions", 0),
              cyc / max(clk + fpu, 1), head.get("rate", 0)))
    # opcodes without ModR/M come under every (mod, reg) value: merge the rows of an opcode
    # whose 16 sub-rows all have the same clocks per instruction? Keep them apart: simpler.
    tot = sorted(rows.items(), key=lambda kv: -kv[1][1])
    print("%-14s %9s %8s %8s %7s %6s" % ("opcode", "instr", "cyc/ins", "clk/ins", "cyc/clk", "%cyc"))
    for idx, (n, c, u) in tot:
        r = c / u if u > 0 else float("inf")
        if slow is not None and r <= slow:
            continue
        print("%-14s %9d %8.2f %8.2f %7.2f %6.2f" % (name(idx), n, c / n, u / n, r,
                                                    100.0 * c / max(cyc, 1)))


# p2i_pace_rules.asm: 486 clocks and instruction count, from the Intel486 manual
RULES_PLAIN = {  # opcodes without ModR/M: summed over their sub-rows
    0x74: (3, 1), 0x75: (1, 1), 0xE2: (20, 3), 0xE3: (13, 2), 0xC8: (57, 3), 0xC9: (15, 3),
    0xA4: (39, 3), 0xAB: (23, 1), 0xA6: (28, 1), 0xAE: (17, 1), 0xAC: (15, 1),
    0xCD: (30, 1), 0xCF: (15, 1), 0xE4: (14, 1), 0xE6: (16, 1), 0xEC: (14, 1), 0xEE: (16, 1),
    0x52: (2, 1), 0x5A: (1, 1),         # assumption 4: PUSH after MOV SP,BP; POP after PUSH
}
RULES_MODRM = {  # (two-byte, opcode, mod == 3, reg): (clocks, instructions)
    (1, 0x94, 1, 0): (4, 1), (1, 0x95, 1, 0): (3, 1), (1, 0xB1, 0, 2): (17, 2),
    (0, 0xF7, 1, 4): (70, 4), (0, 0xF7, 1, 5): (40, 2), (1, 0xAF, 1, 1): (13, 1),
    (0, 0x6B, 1, 1): (17, 1), (0, 0xF7, 0, 4): (19, 1),
    (1, 0xBC, 1, 0): (58, 3), (1, 0xBD, 1, 0): (71, 3), (1, 0xBC, 0, 0): (23, 1),
    (0, 0xD3, 1, 2): (24, 2), (0, 0xD2, 1, 2): (23, 1), (0, 0xC1, 1, 2): (8, 1),
    (0, 0xF6, 1, 6): (16, 1), (0, 0xF7, 1, 6): (65, 2), (0, 0xF7, 1, 7): (27, 1),
    (0, 0x8B, 0, 0): (5, 2), (0, 0xC7, 0, 0): (2, 1), (0, 0x81, 0, 0): (5, 1),
    (0, 0x8A, 0, 1): (2, 1), (0, 0x8A, 0, 5): (1, 1), (0, 0x8A, 0, 2): (2, 1),   # assumption 4
    (0, 0x8B, 0, 2): (4, 1), (0, 0x8B, 0, 6): (1, 1), (0, 0x8B, 0, 7): (7, 2),   # assumption 2
}


def rules(path):
    head, rows = load([path])
    bad = 0
    for op, (clk, n) in sorted(RULES_PLAIN.items()):
        gn = sum(r[0] for i, r in rows.items() if (i >> 12) == 0 and ((i >> 4) & 0xFF) == op)
        gu = sum(r[2] for i, r in rows.items() if (i >> 12) == 0 and ((i >> 4) & 0xFF) == op)
        ok = (gn, gu) == (n, clk)
        bad += not ok
        print("%-14s %2d instr %3d clocks  %s" % ("%02X" % op, gn, gu,
              "ok" if ok else "EXPECTED %d instr %d clocks" % (n, clk)))
    for (two, op, r3, reg), (clk, n) in sorted(RULES_MODRM.items()):
        idx = (two << 12) | (op << 4) | (r3 << 3) | reg
        gn, _, gu = rows.get(idx, [0, 0, 0])
        ok = (gn, gu) == (n, clk)
        bad += not ok
        print("%-14s %2d instr %3d clocks  %s" % (name(idx), gn, gu,
              "ok" if ok else "EXPECTED %d instr %d clocks" % (n, clk)))
    for k, want in (("interrupts", 1), ("iterations", 16), ("mismatch", 0)):
        ok = head.get(k) == want
        bad += not ok
        print("%-14s %d  %s" % (k, head.get(k, -1), "ok" if ok else "EXPECTED %d" % want))
    print("pace rules: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
    return bad


if __name__ == "__main__":
    a = sys.argv[1:]
    if not a or a[0] not in ("report", "rules"):
        sys.exit(__doc__)
    if a[0] == "rules":
        sys.exit(1 if rules(a[1]) else 0)
    slow = None
    if "--slow" in a:
        k = a.index("--slow")
        slow = float(a[k + 1])
        del a[k:k + 2]
    report(a[1:], slow)
