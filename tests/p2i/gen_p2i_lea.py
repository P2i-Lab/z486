#!/usr/bin/env python3
# gen_p2i_lea.py SEED DIR [ub386]: every effective-address form of LEA, checked against a model that
# a real x86 CPU checks in turn. Writes into DIR:
#   p2i_lea32.asm / .json  real mode, 32-bit addressing (67h), 32-bit operand size (66h): every
#                          ModR/M form with mod 00, 01 and 10 and every SIB byte in each mod (index
#                          100 with scale 1, base 101 with mod 00, ESP and EBP as base), disp8 and
#                          disp32;
#   p2i_lea16.asm / .json  real mode: the 24 forms of 16-bit addressing with 16-bit and 32-bit
#                          operand sizes (only the low halves of BX, BP, SI, DI count, the sum
#                          wraps at 64K, a 32-bit destination gets it zero-extended), and a sample
#                          of 32-bit-addressing forms with a 16-bit destination (the upper half of
#                          the register stays);
#   lea32_x86.S, lea16_x86.S  the same sequences for Linux on a real x86 CPU (64-bit GNU as; 67h
#                          gives 32-bit addressing there too); the forms a 64-bit CPU cannot run
#                          (16-bit addressing, mod 00 rm 101 = RIP-relative in 64-bit mode) are
#                          replaced by a MOV of the model's result, so that every register keeps the
#                          same value in both programs. Each program writes the destination of every
#                          case (4 bytes, little-endian) to stdout;
#   lea32.model, lea16.model  the model's destination of every case, one hex word per line
#                          (lea_ref.sh compares them with the CPU's).
# A SIB byte whose index field is 100 (no index) with a scale other than 1 (SIB 60-67, A0-A7,
# E0-E7) is left out: Intel's tables show no index for it, but a real 386 applies the scale to the
# base register there (SingleStepTests 80386, test386.asm, which treats it as undefined), a recent
# CPU ignores the scale, and no 486 measurement is known; z486 follows the 386. With "ub386" as a
# third argument those forms are put in as well, with the 386's result (the base shifted by the
# scale); the CPU programs then replace them by a MOV too, since a recent CPU does not scale.
# Each bench program loads the registers a form reads with new values (random, or one of a few
# edge values) right before its LEA, compares the destination with the model's value, and on the
# first difference sends the value read and the case number to port E4 and status F1 to port E0;
# status 01 when every case matches. The LEA never touches memory: a 32-bit address above FFFFh
# must not fault in real mode either.
import random, sys, os

M32 = 0xFFFFFFFF
R32 = ['eax', 'ecx', 'edx', 'ebx', 'esp', 'ebp', 'esi', 'edi']
R16 = ['ax', 'cx', 'dx', 'bx', 'sp', 'bp', 'si', 'di']
EDGE = [0, 1, 0xFFFFFFFF, 0x80000000, 0x7FFFFFFF, 0x0000FFFF, 0x00010000, 0xFFFF0000, 0x00008000, 0x00007FFF]

seed, out = int(sys.argv[1]), sys.argv[2]
UB386 = len(sys.argv) > 3 and sys.argv[3] == 'ub386'
rng = random.Random(seed)

def val():
    return rng.choice(EDGE) if rng.random() < 0.3 else rng.getrandbits(32)

def sib_ub(sib):
    """index 100 with a scale other than 1: the scale's effect is undefined"""
    return ((sib >> 3) & 7) == 4 and (sib >> 6) != 0

def form32(mod, rm, sib):
    """registers read, displacement size, description"""
    if rm != 4:
        if mod == 0 and rm == 5:
            return [], 4, 'disp32'
        return [rm], {0: 0, 1: 1, 2: 4}[mod], R32[rm]
    ss, idx, b = sib >> 6, (sib >> 3) & 7, sib & 7
    regs, parts = [], []
    if b == 5 and mod == 0:
        dsz = 4
    else:
        regs.append(b); parts.append(R32[b]); dsz = {0: 0, 1: 1, 2: 4}[mod]
    if idx == 4:
        parts.append('none*%d' % (1 << ss))
    else:
        if idx not in regs:
            regs.append(idx)
        parts.append('%s*%d' % (R32[idx], 1 << ss))
    if dsz == 4 and mod == 0:
        parts.append('disp32')
    return regs, dsz, '+'.join(parts)

def ea32(mod, rm, sib, disp, r):
    if rm != 4:
        if mod == 0 and rm == 5:
            return disp & M32
        return (r[rm] + disp) & M32
    ss, idx, b = sib >> 6, (sib >> 3) & 7, sib & 7
    base = 0 if (b == 5 and mod == 0) else r[b]
    if idx == 4:
        index = 0
        base <<= ss   # only reached for ss != 0 in ub386 mode: the 386 scales the base
    else:
        index = r[idx] << ss
    return (base + index + disp) & M32

F16 = {0: ([3, 6], 'bx+si'), 1: ([3, 7], 'bx+di'), 2: ([5, 6], 'bp+si'), 3: ([5, 7], 'bp+di'),
       4: ([6], 'si'), 5: ([7], 'di'), 6: ([5], 'bp'), 7: ([3], 'bx')}

def ea16(mod, rm, disp, r):
    regs = [] if (mod == 0 and rm == 6) else F16[rm][0]
    return (sum(r[i] & 0xFFFF for i in regs) + disp) & 0xFFFF

def sext(v, bits):
    return v - (1 << bits) if v & (1 << (bits - 1)) else v

def make_case(asz, osz, mod, rm, sib, reg):
    """one case: dict with the registers to load, the LEA bytes for the bench (real mode) and for
    64-bit Linux (None if a recent 64-bit CPU cannot run it the same way), the description"""
    c = {'asz': asz, 'osz': osz, 'mod': mod, 'rm': rm, 'sib': sib, 'reg': reg}
    modrm = (mod << 6) | (reg << 3) | rm
    if asz == 32:
        regs, dsz, desc = form32(mod, rm, sib)
        body = [modrm] + ([sib] if rm == 4 else [])
    else:
        if mod == 0 and rm == 6:
            regs, dsz, desc = [], 2, 'disp16'
        else:
            regs, dsz, desc = F16[rm][0], {0: 0, 1: 1, 2: 2}[mod], F16[rm][1]
        body = [modrm]
    disp = rng.getrandbits(8 * dsz) if dsz else 0
    body += [(disp >> (8 * i)) & 0xFF for i in range(dsz)]
    c['disp'] = sext(disp, 8) if dsz == 1 else disp
    c['loads'] = [(i, val()) for i in regs]
    pre_bench = ([0x66] if osz == 32 else []) + ([0x67] if asz == 32 else [])
    c['bench'] = pre_bench + [0x8D] + body
    c['ub'] = asz == 32 and rm == 4 and sib_ub(sib)
    if asz == 32 and not (mod == 0 and rm == 5) and not c['ub']:
        c['x86'] = ([0x66] if osz == 16 else []) + [0x67, 0x8D] + body
    else:
        c['x86'] = None
    dname = (R32 if osz == 32 else R16)[reg]
    c['desc'] = 'lea %s, [%s%s]' % (dname, desc, '' if not dsz or 'disp' in desc else ('%+d' % c['disp'] if dsz == 1 else '+disp%d' % (8 * dsz)))
    if c['ub']:
        c['desc'] += ' (undefined: the 386 scales the base)'
    return c

def run_model(cases, init):
    r = list(init)
    for c in cases:
        for i, v in c['loads']:
            r[i] = v
        if c['asz'] == 32:
            ea = ea32(c['mod'], c['rm'], c['sib'], c['disp'], r)
        else:
            ea = ea16(c['mod'], c['rm'], c['disp'], r)
        if c['osz'] == 32:
            r[c['reg']] = ea & (M32 if c['asz'] == 32 else 0xFFFF)
        else:
            r[c['reg']] = (r[c['reg']] & 0xFFFF0000) | (ea & 0xFFFF)
        c['result'] = r[c['reg']]
    return r

def write_bench(name, cases, init, title):
    L = ['; P2i Lab: %s.' % title,
         '; gen_p2i_lea.py seed %d%s, %d cases. The expected values come from the model of' % (seed, ' ub386' if UB386 else '', len(cases)),
         '; gen_p2i_lea.py, which lea_ref.sh checks against a real x86 CPU for every form a 64-bit CPU can',
         '; run. %s' % ('SIB index 100 with a scale other than 1 is in, with the 386 result (the base shifted).'
                        if UB386 else 'SIB index 100 with a scale other than 1 (undefined) is left out.'),
         '; Status port E0: 01 every case matches; F1 the first case that differs, after the value read',
         '; and the case number (from 1) on port E4.',
         'BITS 16', 'org 0', '', 'STATUS_PORT equ 0xE0', 'DATA_PORT   equ 0xE4', '', 'start:', '    cli']
    for i in range(8):
        L.append('    mov %s, 0x%08X' % (R32[i], init[i]))
    for k, c in enumerate(cases, 1):
        L.append('    ; case %d: %s' % (k, c['desc']))
        for i, v in c['loads']:
            L.append('    mov %s, 0x%08X' % (R32[i], v))
        L.append('    db ' + ', '.join('0x%02X' % b for b in c['bench']))
        d = R32[c['reg']]
        L.append('    cmp %s, 0x%08X' % (d, c['result']))
        L.append('    je ok%d' % k)
        if d != 'eax':
            L.append('    mov eax, %s' % d)
        L.append('    mov dx, %d' % k)
        L.append('    jmp fail')
        L.append('ok%d:' % k)
    L += ['    mov al, 0x01', '    out STATUS_PORT, al', '    hlt', '',
          'fail:', '    out DATA_PORT, eax', '    movzx eax, dx', '    out DATA_PORT, eax',
          '    mov al, 0xF1', '    out STATUS_PORT, al', '    hlt', '']
    open(os.path.join(out, name + '.asm'), 'w', newline='\n').write('\n'.join(L))
    js = ('{\n  "asm": "%s.asm",\n  "start_mode": "real",\n  "cr0": "0x00000010",\n  "cr3": 0,\n  "eip": 0,\n'
          '  "initial_selectors": {\n    "DS": 0,\n    "SS": 0,\n    "ES": 0,\n    "FS": 0,\n    "GS": 0\n  },\n'
          '  "d_init": 0,\n  "cycles": %d,\n  "page_tables": []\n}\n') % (name, 400000)
    open(os.path.join(out, name + '.json'), 'w', newline='\n').write(js)

def write_x86(name, cases, init):
    L = ['# %s for Linux on a real x86 CPU (gen_p2i_lea.py seed %d%s): gcc -nostdlib -static' % (name, seed, ' ub386' if UB386 else ''),
         '    .intel_syntax noprefix', '    .globl _start', '    .text', '_start:',
         '    mov r14, rsp', '    lea r15, [rip + results]']
    for i in range(8):
        L.append('    mov %s, 0x%08X' % (R32[i], init[i]))
    for k, c in enumerate(cases):
        L.append('    # case %d: %s' % (k + 1, c['desc']))
        for i, v in c['loads']:
            L.append('    mov %s, 0x%08X' % (R32[i], v))
        why = 'the 386 result' if c['ub'] else 'no such form in 64-bit mode'
        if c['x86'] is not None:
            L.append('    .byte ' + ', '.join('0x%02X' % b for b in c['x86']))
        elif c['osz'] == 32:
            L.append('    mov %s, 0x%08X        # model (%s)' % (R32[c['reg']], c['result'], why))
        else:
            L.append('    mov %s, 0x%04X        # model (%s)' % (R16[c['reg']], c['result'] & 0xFFFF, why))
        L.append('    mov dword ptr [r15 + %d], %s' % (4 * k, R32[c['reg']]))
    L += ['    mov rsp, r14', '    mov eax, 1', '    mov edi, 1', '    lea rsi, [rip + results]',
          '    mov edx, %d' % (4 * len(cases)), '    syscall', '    mov eax, 60', '    xor edi, edi', '    syscall',
          '    .bss', '    .align 16', 'results:', '    .space %d' % (4 * len(cases)), '']
    open(os.path.join(out, name + '_x86.S'), 'w', newline='\n').write('\n'.join(L))
    open(os.path.join(out, name + '.model'), 'w', newline='\n').write(
        ''.join('%08x %s\n' % (c['result'], 'cpu' if c['x86'] is not None else 'model') for c in cases))

SIBS = [s for s in range(256) if UB386 or not sib_ub(s)]

# p2i_lea32: every form of 32-bit addressing, 32-bit destination
c32 = []
n = 0
for mod in (0, 1, 2):
    for rm in range(8):
        for sib in (SIBS if rm == 4 else [0]):
            c32.append(make_case(32, 32, mod, rm, sib, n % 8)); n += 1
init32 = [val() for _ in range(8)]
run_model(c32, init32)
write_bench('p2i_lea32', c32, init32, 'LEA with every 32-bit addressing form, 32-bit destination')
write_x86('lea32', c32, init32)

# p2i_lea16: 16-bit addressing (every form, both destination sizes, three times) and a sample of
# 32-bit addressing with a 16-bit destination
c16 = []
n = 0
for rep in range(3):
    for osz in (16, 32):
        for mod in (0, 1, 2):
            for rm in range(8):
                c16.append(make_case(16, osz, mod, rm, 0, n % 8)); n += 1
for mod in (0, 1, 2):
    for rm in range(8):
        sibs = sorted(rng.sample(SIBS, 48)) if rm == 4 else [0]
        for sib in sibs:
            c16.append(make_case(32, 16, mod, rm, sib, n % 8)); n += 1
rng.shuffle(c16)
init16 = [val() for _ in range(8)]
run_model(c16, init16)
write_bench('p2i_lea16', c16, init16, 'LEA with 16-bit addressing, and 32-bit addressing into a 16-bit register')
write_x86('lea16', c16, init16)

for nm, cs in (('p2i_lea32', c32), ('p2i_lea16', c16)):
    print('%s: %d cases, %d run on the CPU too, %d with SIB index 100 and a scale (undefined)' % (
        nm, len(cs), sum(1 for c in cs if c['x86'] is not None), sum(1 for c in cs if c['ub'])))
