# gen_p2i_sibnx.py OUT.asm : p2i_sibnx, SIB bytes without an index (100b) whose scale field is not 0
import sys, random
random.seed(20261217); M = 0xFFFFFFFF; R = ['eax', 'ecx', 'edx', 'ebx', 'esp', 'ebp', 'esi', 'edi']
H = '''; p2i_sibnx.asm - P2i Lab: 32-bit addresses with a SIB byte that names no index (100b) while its scale field is not 0. Intel
; calls the result undefined; the 80386 scales the base (captures of a real 386EX, SingleStepTests 678D and 67668D: 28 cases of
; 28 each), and this core does the same. Without a base either ([disp32]) the displacement is taken as it is (no capture of that).
; gen_p2i_sibnx.py, seed 20261217: LEA with every scale, base and displacement size, then loads.
; Status port E0: 01 every case matches; F1 the first case that differs, after the value read and the case number on port E4.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEGX        equ 0x3000

start:
    cli
    mov ax, SEGX
    mov ds, ax
'''
out = []; n = 0
def regs(): return [random.choice((random.getrandbits(32), random.getrandbits(16), M, 0x80000000, 1, 0x7FFFFFFF)) for _ in range(8)]
def case(txt, body, dst, val):
    global n; n += 1
    out.append('    ; case %d: %s\n%s\n    cmp %s, 0x%08X\n    je ok%d\n    mov eax, %s\n    mov dx, %d\n    jmp fail\nok%d:' % (n, txt, body, dst, val, n, dst, n, n))
for rep in range(2):
    for sc in (1, 2, 3):
        for ba in range(8):
            for mod in (0, 1, 2):
                g = regs(); nob = ba == 5 and mod == 0; d8 = random.randrange(-128, 128); d32 = random.choice((random.getrandbits(32), random.getrandbits(8) << 24, 0xFFFFFFF0, 0x40000001))
                disp = d8 if mod == 1 else d32 if (mod == 2 or nob) else 0
                dst = random.choice([r for r in range(8) if r != 4]); val = (disp + (0 if nob else (g[ba] << sc))) & M
                by = [0x66, 0x67, 0x8D, (mod << 6) | (dst << 3) | 4, (sc << 6) | (4 << 3) | ba]
                by += [d8 & 0xFF] if mod == 1 else list((d32).to_bytes(4, 'little')) if (mod == 2 or nob) else []
                body = ('' if nob else '    mov %s, 0x%08X\n' % (R[ba], g[ba])) + '    db ' + ', '.join('0x%02X' % x for x in by)
                case('lea %s, [%s%s], scale field %d' % (R[dst], '' if nob else R[ba] + '*%d' % (1 << sc), '' if mod == 0 and not nob else ' + disp%d' % (8 if mod == 1 else 32), sc), body, R[dst], val)
out.append('''    ; the loads read a table whose dword at offset x holds x * 10001h + 1234h
    xor ebx, ebx
fill:
    mov eax, ebx
    imul eax, eax, 0x10001
    add eax, 0x1234
    mov [bx], eax
    add bx, 4
    cmp bx, 0x2000
    jb fill''')
for sc in (1, 2, 3):
    for ba in (0, 1, 2, 3, 5, 5, 6, 7):
        for mod in (0, 1, 2):
            nob = ba == 5 and mod == 0; v = random.randrange(0x20, 0x300) & ~3; d8 = random.randrange(-16, 16) * 4; d32 = random.randrange(0, 0x400) * 4
            disp = d8 if mod == 1 else d32 if (mod == 2 or nob) else 0; a = disp + (0 if nob else (v << sc)); dst = random.choice([r for r in (0, 1, 2, 3, 6, 7)])
            by = [0x66, 0x67, 0x3E, 0x8B, (mod << 6) | (dst << 3) | 4, (sc << 6) | (4 << 3) | ba]      # DS, also where the base is EBP
            by += [d8 & 0xFF] if mod == 1 else list((d32).to_bytes(4, 'little')) if (mod == 2 or nob) else []
            body = ('' if nob else '    mov %s, 0x%08X\n' % (R[ba], v)) + '    db ' + ', '.join('0x%02X' % x for x in by)
            case('mov %s, [%s%s], scale field %d' % (R[dst], '' if nob else R[ba] + '*%d' % (1 << sc), '' if mod == 0 and not nob else ' + disp%d' % (8 if mod == 1 else 32), sc), body, R[dst], (a * 0x10001 + 0x1234) & M)
open(sys.argv[1], 'w', newline='\n').write(H + '\n'.join(out) + '''
    mov eax, %d
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

fail:
    out DATA_PORT, eax
    movzx eax, dx
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
''' % n)
print(n, 'cases')
