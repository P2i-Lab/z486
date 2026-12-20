# mklpsh.py DIR: p2i_lpsh.asm: LOOPs with a stack instruction behind them that jump to a shift, and shifts behind loads that cross a page
import sys
d = sys.argv[1]
H = '''; p2i_lpsh.asm - P2i Lab: 1. a LOOP, LOOPE, LOOPNE, DEC / JNZ with an instruction of the stack right behind it and a shift, a rotate or another
; instruction of registers at its target: the LOOP's own word writes its count into SIGMA beside a stack instruction that does not
; go, and the one-word shift at the target must take its operand from its register (z486.sv "P2I SGSUP", data_unit.sv "P2I SIGSEL");
; 2. a load that crosses a page, so that it goes through its routine, and right behind it a shift of the register that it loads
; (hardwired_control.sv "P2i Lab (oprsh)"), then one or two clocks later; 3. the same with the load in the first 4 KB page of another kind.
; Port E4: the registers after each case. Status port E0: 01 at the end.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
DATA        equ 0x00020000
start:
    cli
    mov esp, 0x38000
    mov ebp, DATA
    mov edi, DATA
    mov eax, 0x13579BDF                       ; the operands, around the ends of the pages
    mov ecx, 0x1400
fill:
    mov [edi], eax
    rol eax, 5
    add eax, 0x01234567
    add edi, 4
    dec ecx
    jnz fill
    mov dword [rounds], 2
round:
'''
T = '''    dec dword [rounds]
    jnz near round
    mov al, 1
    out STATUS_PORT, al
    hlt
leaf:
    ret
send:                                         ; EAX EBX ECX EDX ESI and the flags
    pushfd
    push edx
    push eax
    mov edx, DATA_PORT
    out dx, eax
    mov eax, ebx
    out dx, eax
    mov eax, ecx
    out dx, eax
    mov eax, esi
    out dx, eax
    mov eax, [esp + 4]
    out dx, eax
    mov eax, [esp + 8]
    and eax, 0x0C5
    out dx, eax
    pop eax
    pop edx
    popfd
    ret
align 4
rounds: dd 0
'''
t = H; n = 0
REGS = {'eax': 4, 'ebx': 4, 'edx': 4, 'ax': 2, 'bx': 2, 'dx': 2, 'al': 1, 'bl': 1, 'ah': 1, 'bh': 1}
def init():
    return ['mov eax, 0x8123C5E7', 'mov ebx, 0x7EDCBA91', 'mov edx, 0xF00FA55A', 'mov esi, 0x0BADCAFE', 'mov ecx, 4']
STK = [['push eax'], ['pop esi'], ['push dword 0x55AA1234'], ['call near leaf'], ['push bx', 'pop si'], ['pushfd', 'pop esi'], ['push byte -3']]
AFTER = [['add esp, 4'], [], ['pop esi'], [], [], ['and esi, 0x8D5'], ['pop esi']]
first = [(op, r, c) for op in ('shl', 'shr', 'sar', 'rol', 'ror') for r, c in (('eax', 1), ('ebx', 3), ('dx', 1), ('bx', 7), ('al', 1), ('bh', 5), ('ah', 1), ('edx', 31))]
first += [('x', 'add eax, ebx', 0), ('x', 'neg edx', 0), ('x', 'shl eax, cl', 0), ('x', 'shld eax, ebx, 5', 0), ('x', 'movsx eax, bl', 0), ('x', 'bswap eax', 0), ('x', 'adc eax, edx', 0),
          ('x', 'rcl eax, 1', 0), ('x', 'imul eax, ebx, 7', 0), ('x', 'not ebx', 0), ('x', 'xchg eax, ebx', 0), ('x', 'lea eax, [eax + ebx * 2 + 5]', 0)]
JMP = ['loop %s', 'loopne %s', 'dec ecx\n    jnz %s', 'loop %s']
for k, f in enumerate(first):
    for s in range(len(STK)):
        j = JMP[(k + s) % 4]; lab = 'l%d' % n; n += 1
        ins = f[1] if f[0] == 'x' else '%s %s, %d' % f
        c = init()
        if STK[s] == ['pop esi']: c.append('push dword 0x600DF00D')
        if (k + s) % 3 == 0: c.append('align 16')
        c += [lab + ':', ins]
        if (k + s) % 2: c.append('inc ebx')
        if 'loopne' in j: c.append('or edx, edx')                      # (ZF clear: goes round as LOOP)
        c.append(j % lab); c += STK[s] + AFTER[s] + ['call near send']
        t += ''.join(('%s\n' % x) if x.endswith(':') else ('    %s\n' % x) for x in c)
LOADS = [('eax', 'mov eax, [ebp + %d]', 4), ('ebx', 'mov ebx, [ebp + %d]', 4), ('dx', 'mov dx, [ebp + %d]', 2), ('bx', 'mov bx, [ebp + %d]', 2),
         ('eax', 'movzx eax, word [ebp + %d]', 2), ('ebx', 'movsx ebx, word [ebp + %d]', 2), ('ax', 'mov ax, [ebp + %d]', 2), ('edx', 'mov edx, [ebp + esi + %d]', 4)]
for k, (r, ld, size) in enumerate(LOADS):
    for op in ('shl', 'shr', 'sar', 'rol', 'ror'):
        for cnt in ('1', '3', '%d' % (REGS[r] * 8 - 1), 'cl'):
            for gap in (0, 1, 2):
                for cross in (1, 2, 3) if size == 4 else (1,):
                    page = 4096 * (1 + (n % 3)); off = page - cross; n += 1
                    c = ['mov eax, 0x8123C5E7', 'mov ebx, 0x7EDCBA91', 'mov edx, 0xF00FA55A', 'xor esi, esi', 'mov ecx, 5', 'mov edi, 0x11223344']
                    sr = r if (n % 4) else {'eax': 'ax', 'ebx': 'bl', 'edx': 'dh', 'ax': 'ah', 'bx': 'bh', 'dx': 'dl'}[r]       # part of it, at times
                    c += [ld % off] + ['inc edi'] * gap + ['%s %s, %s' % (op, sr, cnt if (cnt in ('1', '3', 'cl')) else '%d' % (REGS[sr] * 8 - 1)), 'call near send'] if sr in REGS else []
                    if sr not in REGS:
                        c = c[:6] + [ld % off] + ['inc edi'] * gap + ['%s %s, 1' % (op, sr), 'call near send']
                    t += ''.join('    %s\n' % x for x in c)
t += T
open(d + '/p2i_lpsh.asm', 'w', newline='\n').write(t)
open(d + '/p2i_lpsh.json', 'w', newline='\n').write(open(d + '/p2i_ldbyt.json').read().replace('p2i_ldbyt', 'p2i_lpsh').replace('"requires_x87": true', '"requires_x87": true').replace('"0x200"', '"0x0"').replace('400000', '4000000')
    .replace('"CS": { "base": "0x00010000"', '"CS": { "base": "0x00010000"'))
print(n, 'cases')
