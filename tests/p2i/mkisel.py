# mkisel.py DIR: p2i_isel.asm (pops near the ends of a 16-bit stack, behind instructions that keep the cache or the load pipeline busy)
import sys
d = sys.argv[1]; t = open(d + '/p2i_isel.asm').read()
t = t[:t.index('%macro CASE 3+')]
SEQ = [(4, ['mov ax, [bx]', 'pop cx', 'pop dx']), (4, ['mov [bx], ax', 'pop cx', 'pop dx']),
       (4, ['mov [bx], ax', 'mov [bx + 2], dx', 'pop cx', 'inc cx', 'pop dx']), (4, ['add [bx], ax', 'pop cx', 'pop dx']),
       (4, ['mov ax, [si]', 'pop cx', 'pop dx']), (4, ['inc ax', 'pop cx', 'push cx', 'pop dx', 'pop ax']),
       (4, ['mov ax, [bx]', 'add ax, [bx + 2]', 'mov [bx + 4], ax', 'pop cx', 'mov [bx + 6], cx', 'pop dx']),
       (4, ['add ax, [si + 4]', 'pop cx', 'mov ax, [bx]', 'pop dx']), (4, ['mov [bx], ax', 'call near leaf', 'pop cx', 'pop dx']),
       (4, ['mov ax, [si]', 'call near leaf', 'pop cx', 'pop dx']), (4, ['pop dword [bx]', 'mov cx, [bx]', 'mov dx, [bx + 2]']),
       (2, ['mov ax, [bx]', 'pop bx', 'mov cx, bx']), (4, ['mov [bx], ax', 'pop ecx', 'mov ax, cx', 'shr ecx, 16'])]
SPS = [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 0xFFE0, 0xFFEC, 0xFFEE, 0xFFF0, 0xFFF2, 0xFFF4, 0xFFF6, 0xFFF8, 0xFFFA, 0xFFFC, 0xFFFE]
t += 'round:\n'; n = 0
for sp in SPS:
    for k, (add, code) in enumerate(SEQ):
        if sp == 0xFFFE and any('dword' in c or 'ecx' in c for c in code): continue      # (a double word across FFFFh faults)
        n += 1
        t += '; SP %04X, sequence %d\n    mov [save_sp], sp\n    mov ax, STK\n    mov ss, ax\n    mov sp, 0x%04X\n' % (sp, k + 1, sp)
        t += '    mov ax, 0x7777\n    mov dx, 0x2222\n    mov cx, 0x3333\n    mov bx, var\n    mov si, [cold]\n    nop\n    nop\n    nop\n'
        t += ''.join('    %s\n' % c for c in code)
        t += '    mov bp, 0x%04X\n    call near check\n' % ((sp + add) & 0xFFFF)
t += '''    dec word [rounds]
    jnz near round
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
leaf:
    ret
check:                                   ; BP = the SP expected before this CALL; the return address is taken from the test's own stack
    mov [res_ax], ax
    mov [res_cx], cx
    mov [res_dx], dx
    mov bx, sp
    mov ax, [ss:bx]
    mov [ret_ip], ax
    add bx, 2
    mov ax, cs
    mov ss, ax
    mov sp, [save_sp]
    cmp bx, bp
    jne near fail
    add word [cold], 16
    mov ax, bx
    out DATA_PORT, ax
    mov ax, [res_cx]
    out DATA_PORT, ax
    mov ax, [res_ax]
    out DATA_PORT, ax
    mov ax, [res_dx]
    out DATA_PORT, ax
    jmp word [ret_ip]
align 4
var:     dw 0x1111, 0x2221, 0x3331, 0x4441, 0x5551
save_sp: dw 0
res_ax:  dw 0
res_cx:  dw 0
res_dx:  dw 0
ret_ip:  dw 0
cold:    dw 0
rounds:  dw 0
'''
open(d + '/p2i_isel.asm', 'w', newline='\n').write(t); print(n, 'cases')
j = open(d + '/p2i_isel.json', 'w', newline='\n')
j.write('''{
  "asm": "p2i_isel.asm",
  "start_mode": "real",
  "cr0": "0x00000010",
  "cr3": 0,
  "eip": 0,
  "initial_selectors": {
    "DS": 0,
    "SS": 0,
    "ES": 0,
    "FS": 0,
    "GS": 0
  },
  "d_init": 0,
  "cycles": 400000,
  "page_tables": []
}
'''); j.close()
