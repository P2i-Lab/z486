#!/usr/bin/env python3
"""x87rand.py SEED NOPS OUTDIR: one random x87 program in two forms that execute the same
instruction bytes on the same data:
  OUTDIR/xr_SEED.asm   16-bit real-mode NASM source for the z486 protected-mode bench; at the
                       end it sends its FNSAVE image and its result area to port E4, word by
                       word, then 01 to port E0
  OUTDIR/xr_SEED.S     64-bit GNU as source for a real x86 CPU (Linux): writes the same bytes
                       (its FNSAVE image, then the result area) to standard output
The x87 instructions are emitted as bytes (opcode, ModR/M with a base register and a 16- or
32-bit displacement), so both programs run the very same operations. All exceptions stay
masked. Memory operands come from a table of constants and from results stored earlier
(a store followed by a load of the same place is a wanted case); instructions follow each
other with no FWAIT unless one is drawn.
"""
import random
import struct
import sys

seed, nops, outdir = int(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
# MODE 2 (optional fourth argument) adds: integer writes of a memory operand right before an
# x87 load of it, integer reads of a result right after its x87 store, and more instruction
# kinds (FUCOM*, FCOMPP, FPREM, FPREM1, FSCALE, FXTRACT, FBSTP, FBLD)
mode = int(sys.argv[4]) if len(sys.argv) > 4 else 1
rnd = random.Random(seed)

# ---------------------------------------------------------------- the constant table
data = bytearray()
consts = {"f32": [], "f64": [], "f80": [], "i16": [], "i32": [], "i64": [], "cw": []}


def add(kind, raw):
    consts[kind].append(len(data))
    data.extend(raw)


def f80(sign, exp, mant):
    return struct.pack("<QH", mant, (sign << 15) | exp)


F = [0.0, -0.0, 1.0, -1.0, 2.0, 0.5, 3.0, 10.0, 0.1, -0.3, 1.5, 123456.789, -98765.4321, 1e10, -1e-10,
     3.141592653589793, 2.718281828459045, 1e30, -1e30, 1e-30, 16777216.0, 16777217.0, 0.3333333333333333]
for v in F:
    add("f32", struct.pack("<f", v))
    add("f64", struct.pack("<d", v))
for _ in range(10):
    v = rnd.uniform(-1, 1) * 10 ** rnd.randint(-6, 6)
    add("f32", struct.pack("<f", v))
    add("f64", struct.pack("<d", v))
# specials: infinities, NaNs, denormals, the largest and smallest
for raw in (0x7F800000, 0xFF800000, 0x7FC00000, 0x7FA00000, 0x00000001, 0x807FFFFF, 0x7F7FFFFF, 0x00800000):
    add("f32", struct.pack("<I", raw))
for raw in (0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000, 0x7FF4000000000000,
            0x0000000000000001, 0x800FFFFFFFFFFFFF, 0x7FEFFFFFFFFFFFFF, 0x0010000000000000):
    add("f64", struct.pack("<Q", raw))
for s, e, m in ((0, 0x3FFF, 0x8000000000000000), (1, 0x4000, 0xC90FDAA22168C235), (0, 0x3FFE, 0xAAAAAAAAAAAAAAAB),
                (0, 0x7FFF, 0x8000000000000000), (1, 0x7FFF, 0xC000000000000000), (0, 0x0000, 0x0000000000000001),
                (0, 0x0001, 0x8000000000000000), (0, 0x7FFE, 0xFFFFFFFFFFFFFFFF), (0, 0x0000, 0x0000000000000000),
                (1, 0x3F00, 0x8000000000000001), (0, 0x403E, 0xFFFFFFFFFFFFFFFF), (0, 0x4005, 0x9A40000000000000)):
    add("f80", f80(s, e, m))
for _ in range(6):
    add("f80", f80(rnd.randint(0, 1), rnd.randint(0x3FC0, 0x4040), rnd.getrandbits(63) | (1 << 63)))
for v in (0, 1, -1, 2, 7, -7, 100, 32767, -32768, 12345, -300):
    add("i16", struct.pack("<h", v))
for v in (0, 1, -1, 3, 1000, -1000, 2147483647, -2147483648, 65536, 123456789, -7):
    add("i32", struct.pack("<i", v))
for v in (0, 1, -1, 5, 2 ** 40, -(2 ** 40), 2 ** 63 - 1, -(2 ** 63), 10 ** 15, -12345678901234):
    add("i64", struct.pack("<q", v))
for rc in range(4):
    for pc in (0, 2, 3):
        add("cw", struct.pack("<H", 0x007F | (pc << 8) | (rc << 10)))
if mode >= 2:
    # packed decimal operands for FBLD: 18 digits, two per byte, then the sign byte
    consts["bcd"] = []
    for digits, neg in ((0, 0), (1, 0), (123456789, 1), (999999999999999999, 0), (100000000000000000, 1),
                        (31415926535897932, 0)):
        raw = bytearray(10)
        for i in range(9):
            raw[i] = (digits // 10 ** (2 * i)) % 10 | ((digits // 10 ** (2 * i + 1)) % 10) << 4
        raw[9] = 0x80 if neg else 0
        add("bcd", bytes(raw))
while len(data) % 16:
    data.append(0)
RES = len(data)                     # the result area follows the constants
res_off = RES
stored = {"f32": [], "f64": [], "f80": [], "i16": [], "i32": [], "i64": []}
SIZE = {"f32": 4, "f64": 8, "f80": 10, "i16": 2, "i32": 4, "i64": 8, "sw": 2, "cw": 2}

prog = []                           # ("x87", bytes, kind_of_memory or None, offset) / ("txt", nasm, gas)


def mem_ins(op, digit, off):
    prog.append(("mem", op, digit, off))


def reg_ins(b0, b1):
    prog.append(("raw", bytes([b0, b1])))


def src(kind):
    """offset of a memory operand of this kind: a constant, or a result stored earlier"""
    pool = consts[kind]
    if stored.get(kind) and rnd.random() < 0.45:
        # mostly a recent one: a store right before a load of the same place
        return stored[kind][-1] if rnd.random() < 0.6 else rnd.choice(stored[kind])
    return rnd.choice(pool)


def dst(kind):
    global res_off
    off = res_off
    res_off += SIZE[kind] + (SIZE[kind] & 1)
    if kind in stored:
        stored[kind].append(off)
    slots.append((off - RES, SIZE[kind], kind, len(prog)))
    return off


slots = []
depth = 0
LOAD = {"f32": (0xD9, 0), "f64": (0xDD, 0), "f80": (0xDB, 5), "i16": (0xDF, 0), "i32": (0xDB, 0), "i64": (0xDF, 5)}
ARITH = {"f32": 0xD8, "f64": 0xDC, "i32": 0xDA, "i16": 0xDE}
STORE = {"f32": (0xD9, 2), "f64": (0xDD, 2), "i16": (0xDF, 2), "i32": (0xDB, 2)}
STOREP = {"f32": (0xD9, 3), "f64": (0xDD, 3), "f80": (0xDB, 7), "i16": (0xDF, 3), "i32": (0xDB, 3), "i64": (0xDF, 7)}

PAT32 = [0x00000000, 0x3F800000, 0xBF800000, 0x40490FDB, 0x7F800000, 0xFF800000, 0x7FC00001, 0x7FA00000,
         0x00000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF, 0x4B800000, 0xCB000001, 0x3EAAAAAB, 0x00012345]

def imov(kind):
    """an integer write of a fresh memory operand of this kind; returns its offset"""
    off = dst(kind)
    if kind == "i16":
        v = rnd.choice([0, 1, 0xFFFF, 0x7FFF, 0x8000, rnd.getrandbits(16)])
        prog.append(("txt", "    mov word [bx+%d], 0x%04X" % (off, v), "    mov word ptr [rbx+%d], 0x%04X" % (off, v)))
    else:
        for k in range(SIZE[kind] // 4):
            v = rnd.choice(PAT32) if rnd.random() < 0.7 else rnd.getrandbits(32)
            if kind == "f64" and k == 1 and rnd.random() < 0.7:
                v = rnd.choice([0x3FF00000, 0xBFF00000, 0x40091EB8, 0x7FF00000, 0x7FF80000, 0x7FF40000,
                                0x00000000, 0x000FFFFF, 0x00100000, 0x41E00000])
            prog.append(("txt", "    mov dword [bx+%d], 0x%08X" % (off + 4 * k, v),
                         "    mov dword ptr [rbx+%d], 0x%08X" % (off + 4 * k, v)))
    return off


def iread(kind, off):
    """an integer copy of a memory operand to a fresh result slot"""
    new = dst(kind)
    pos = 0
    while pos < SIZE[kind]:
        if SIZE[kind] - pos >= 4:
            prog.append(("txt", "    mov eax, [bx+%d]\n    mov [bx+%d], eax" % (off + pos, new + pos),
                         "    mov eax, dword ptr [rbx+%d]\n    mov dword ptr [rbx+%d], eax" % (off + pos, new + pos)))
            pos += 4
        else:
            prog.append(("txt", "    mov ax, [bx+%d]\n    mov [bx+%d], ax" % (off + pos, new + pos),
                         "    mov ax, word ptr [rbx+%d]\n    mov word ptr [rbx+%d], ax" % (off + pos, new + pos)))
            pos += 2


n = 0
while n < nops:
    r = rnd.random()
    if mode >= 2 and rnd.random() < 0.22:
        c = rnd.random()
        if c < 0.40:
            kind = rnd.choice(["f32", "f32", "i32", "i16", "f64", "i64"])
            off = imov(kind)
            if depth < 7 and rnd.random() < 0.75:
                mem_ins(LOAD[kind][0], LOAD[kind][1], off)          # the load of it, at once
                depth += 1
            elif depth >= 1 and kind in ARITH and rnd.random() < 0.8:
                mem_ins(ARITH[kind], rnd.choice([0, 1, 4, 5, 6, 7, 2]), off)
        elif c < 0.70:
            have = [k for k in ("f32", "f64", "f80", "i16", "i32", "i64") if stored[k]]
            if have:
                kind = rnd.choice(have)
                iread(kind, stored[kind][-1] if rnd.random() < 0.8 else rnd.choice(stored[kind]))
        elif c < 0.80 and depth >= 2:
            i = rnd.randrange(1, depth)
            w = rnd.random()
            if w < 0.35:
                reg_ins(0xDD, 0xE0 + i)                             # FUCOM ST(i)
            elif w < 0.6:
                reg_ins(0xDD, 0xE8 + i)                             # FUCOMP ST(i)
                depth -= 1
            elif w < 0.8:
                reg_ins(0xDA, 0xE9)                                 # FUCOMPP
                depth -= 2
            else:
                reg_ins(0xDE, 0xD9)                                 # FCOMPP
                depth -= 2
        elif c < 0.90 and depth >= 2:
            reg_ins(0xD9, rnd.choice([0xF8, 0xF5, 0xFD]))           # FPREM FPREM1 FSCALE
        elif c < 0.94 and 1 <= depth < 7:
            reg_ins(0xD9, 0xF4)                                     # FXTRACT
            depth += 1
        elif c < 0.98 and depth >= 1:
            mem_ins(0xDF, 6, dst("f80"))                            # FBSTP m80
            stored["f80"].pop()                                     # (not an m80 real: never loaded as one)
            depth -= 1
        elif depth < 7 and consts.get("bcd"):
            mem_ins(0xDF, 4, rnd.choice(consts["bcd"]))             # FBLD m80
            depth += 1
        n += 1
        continue
    if depth == 0 or (r < 0.22 and depth < 7):
        if rnd.random() < 0.75:
            kind = rnd.choice(["f32", "f32", "f64", "f64", "f80", "i16", "i32", "i64"])
            mem_ins(LOAD[kind][0], LOAD[kind][1], src(kind))
        elif depth >= 1 and rnd.random() < 0.4:
            reg_ins(0xD9, 0xC0 + rnd.randrange(depth))                  # FLD ST(i)
        else:
            reg_ins(0xD9, rnd.choice([0xE8, 0xE9, 0xEA, 0xEB, 0xEC, 0xED, 0xEE]))   # FLD1 ... FLDZ
        depth += 1
    elif r < 0.50:
        kind = rnd.choice(["f32", "f32", "f64", "f64", "i16", "i32"])
        digit = rnd.choice([0, 1, 4, 5, 6, 7, 0, 1, 4, 2, 3])            # add mul sub subr div divr com comp
        mem_ins(ARITH[kind], digit, src(kind))
        if digit == 3:
            depth -= 1
    elif r < 0.62 and depth >= 2:
        i = rnd.randrange(1, depth)
        c = rnd.random()
        if c < 0.35:
            reg_ins(0xD8, 0xC0 + 8 * rnd.choice([0, 1, 4, 5, 6, 7]) + i)       # op ST, ST(i)
        elif c < 0.55:
            reg_ins(0xDC, 0xC0 + 8 * rnd.choice([0, 1, 4, 5, 6, 7]) + i)       # op ST(i), ST
        elif c < 0.80:
            reg_ins(0xDE, 0xC0 + 8 * rnd.choice([0, 1, 4, 5, 6, 7]) + i)       # op ST(i), ST and pop
            depth -= 1
        elif c < 0.92:
            reg_ins(0xD9, 0xC8 + i)                                             # FXCH
        else:
            reg_ins(0xD8, 0xD0 + i)                                             # FCOM ST(i)
    elif r < 0.70:
        reg_ins(0xD9, rnd.choice([0xE0, 0xE1, 0xFA, 0xFC, 0xE4, 0xE5]))         # FCHS FABS FSQRT FRNDINT FTST FXAM
    elif r < 0.88:
        if rnd.random() < 0.3 and depth >= 1:
            kind = rnd.choice(["f32", "f64", "i16", "i32"])
            mem_ins(STORE[kind][0], STORE[kind][1], dst(kind))
        else:
            kind = rnd.choice(["f32", "f32", "f64", "f64", "f80", "i16", "i32", "i64"])
            mem_ins(STOREP[kind][0], STOREP[kind][1], dst(kind))
            depth -= 1
    elif r < 0.93:
        c = rnd.random()
        if c < 0.4:
            off = dst("sw")
            prog.append(("raw", bytes([0xDF, 0xE0])))                            # FNSTSW AX
            prog.append(("txt", "    mov [bx+%d], ax" % off, "    mov word ptr [rbx+%d], ax" % off))
        elif c < 0.7:
            mem_ins(0xDD, 7, dst("sw"))                                          # FNSTSW m16
        else:
            mem_ins(0xD9, 7, dst("cw"))                                          # FNSTCW m16
    elif r < 0.965:
        mem_ins(0xD9, 5, rnd.choice(consts["cw"]))                               # FLDCW m16
    else:
        c = rnd.random()
        if c < 0.3:
            prog.append(("raw", bytes([0x9B])))                                  # FWAIT
        elif c < 0.6:
            prog.append(("raw", bytes([0x90])))                                  # NOP
        elif c < 0.8:
            prog.append(("txt", "    inc cx", "    inc cx"))
        elif c < 0.9:
            prog.append(("raw", bytes([0xDB, 0xE2])))                            # FNCLEX
        else:
            prog.append(("txt", "    push ax\n    pop ax", "    push rax\n    pop rax"))
    n += 1

res_end = res_off + (-res_off) % 4
SAVE = res_end                       # FNSAVE image after the results
TOTAL16 = SAVE + 94 + 2
TOTAL64 = SAVE + 108

# ---------------------------------------------------------------- the two sources
MODES16 = [("bx", 0x87), ("bx+si", 0x80), ("di", 0x85), ("bp", 0x86), (None, 0x06)]   # mod=10 forms; direct


def nasm_mem(op, digit, off):
    name, rm = rnd.choice(MODES16)
    if name is None:
        return "    db 0x%02X, 0x%02X\n    dw dat + %d" % (op, (digit << 3) | 0x06, off)
    return "    db 0x%02X, 0x%02X\n    dw %d" % (op, rm | (digit << 3), off)


def gas_mem(op, digit, off):
    return "    .byte 0x%02X, 0x%02X\n    .long %d" % (op, 0x83 | (digit << 3), off)


na = ["; generated by x87rand.py, seed %d, %d operations" % (seed, nops), "BITS 16", "org 0", "start:",
      "    cli", "    cld", "    mov ax, cs", "    mov ds, ax", "    mov es, ax", "    mov ss, ax",
      "    mov sp, 0xFFF0", "    mov bx, dat", "    mov di, dat", "    mov bp, dat", "    xor si, si",
      "    xor cx, cx", "    fninit"]
ga = ["# generated by x87rand.py, seed %d, %d operations" % (seed, nops), ".intel_syntax noprefix",
      ".globl _start", ".text", "_start:", "    lea rbx, [rip+dat]", "    xor ecx, ecx", "    fninit"]
for item in prog:
    if item[0] == "mem":
        _, op, digit, off = item
        na.append(nasm_mem(op, digit, off))
        ga.append(gas_mem(op, digit, off))
    elif item[0] == "raw":
        na.append("    db " + ", ".join("0x%02X" % b for b in item[1]))
        ga.append("    .byte " + ", ".join("0x%02X" % b for b in item[1]))
    else:
        na.append(item[1])
        ga.append(item[2])
na += ["    fnsave [bx+%d]" % SAVE, "    mov si, dat + %d" % RES, "    mov cx, %d" % ((SAVE + 94 - RES + 1) // 2),
       "    mov dx, 0xE4", "outl:", "    lodsw", "    out dx, ax", "    loop outl", "    mov al, 0x01",
       "    out 0xE0, al", "    hlt", "    jmp $", "align 16", "dat:"]
ga += ["    fnsave [rbx+%d]" % SAVE, "    mov eax, 1", "    mov edi, 1", "    lea rsi, [rbx+%d]" % RES,
       "    mov edx, %d" % (SAVE + 108 - RES), "    syscall", "    mov eax, 60", "    xor edi, edi", "    syscall",
       ".data", ".balign 16", "dat:"]
for i in range(0, len(data), 16):
    chunk = ", ".join("0x%02X" % b for b in data[i:i + 16])
    na.append("    db " + chunk)
    ga.append("    .byte " + chunk)
na.append("    times %d db 0x5A" % (TOTAL16 - RES))
ga.append("    .fill %d, 1, 0x5A" % (TOTAL64 - RES))
open("%s/xr_%d.asm" % (outdir, seed), "w").write("\n".join(na) + "\n")
open("%s/xr_%d.S" % (outdir, seed), "w").write("\n".join(ga) + "\n")
with open("%s/xr_%d.map" % (outdir, seed), "w") as f:
    print("# results %d image %d" % (SAVE - RES, SAVE - RES), file=f)
    for off, size, kind, idx in slots:
        print("%d %d %s %d" % (off, size, kind, idx), file=f)
    for i, item in enumerate(prog):
        if item[0] == "mem":
            print("# op %d: %02X /%d [+%d]" % (i, item[1], item[2], item[3]), file=f)
        elif item[0] == "raw":
            print("# op %d: %s" % (i, " ".join("%02X" % b for b in item[1])), file=f)
        else:
            print("# op %d: %s" % (i, " ; ".join(item[1].split())), file=f)
print("seed %d: %d operations, results %d bytes, image at +%d" % (seed, nops, SAVE - RES, SAVE))
