# gen_p2i_segld.py DIR: p2i_segld.asm, p2i_segld1.asm, p2i_segld2.asm and their .json: the instruction right behind a load of a segment register, in 32-bit protected mode
import sys, json
d = sys.argv[1]
# the instructions right behind the load: ({s} = the segment loaded; [{s}:ebx] = its data; W: writes the data)
W = 1
FULL = [('mov ecx, [{s}:ebx]', 0), ('mov ecx, [{s}:ebx + 0x7D]', 0), ('mov cl, [{s}:ebx + 0x7F]', 0), ('mov [{s}:ebx], edx', W), ('add [{s}:ebx + 8], edx', W),
        ('push {s}', 0), ('mov ecx, {s}', 0), ('mov {s}, dx', 0), ('inc ecx', 0), ('cmp [{s}:ebx + 12], edx', 0), ('push dword [cs:selx]\n    pop {s}', 0),
        ('fld dword [{s}:ebx + 4]\n    fstp st0', 0), ('{s} lodsd', 0), ('l{s} esi, [cs:fptx]', 0), ('mov ecx, eax', 0), ('ud2', 0), ('jmp short $ + 2', 0),
        ('push dword [{s}:ebx + 4]', 0), ('mov [{s}:ebx + 0x34], {s}', W), ('call near leaf', 0), ('mov ecx, [{s}:ebx + 0x1000]', 0), ('int 0x40', 0),
        ('mov dword [{s}:ebx + 0x7D], 7', W), ('jz short $ + 2', 0),
        # --- up to here also behind the loads of the short list
        ('movzx ecx, word [{s}:ebx + 0x1F]', 0), ('movsx ecx, byte [{s}:ebx + 3]', 0), ('mov [{s}:ebx + 0x7E], dx', W), ('mov byte [{s}:ebx + 5], 0x5A', W),
        ('add ecx, [{s}:ebx + 8]', 0), ('xor byte [{s}:ebx + 0x7F], 0x11', W), ('inc word [{s}:ebx + 0x7F]', W), ('mov cx, {s}', 0),
        ('pop dword [{s}:ebx + 16]', W), ('nop', 0), ('lea ecx, [{s}:ebx + 4]', 0), ('{s} movsb', W), ('{s} cmpsb', 0), ('stosd', W), ('scasb', 0),
        ('{s} xlatb', 0), ('movsd', W), ('rep stosb', W), ('rep movsd', W), ('fild word [{s}:ebx + 0x7F]\n    fnclex\n    ffree st0\n    fincstp', 0),
        ('fnstcw [{s}:ebx + 6]', W), ('fst qword [{s}:ebx + 0x70]\n    fnclex', W), ('les ecx, [{s}:ebx + 0x20]', 0), ('lar ecx, eax', 0), ('lsl ecx, eax', 0),
        ('verr ax', 0), ('verw ax', 0), ('sgdt [{s}:ebx + 0x30]', W), ('imul ecx, [{s}:ebx + 4], 3', 0), ('bt dword [{s}:ebx], 5', 0), ('bts dword [{s}:ebx], 6', W),
        ('xchg [{s}:ebx + 4], ecx', W), ('cmpxchg [{s}:ebx + 4], ecx', W), ('xadd [{s}:ebx + 4], ecx', W), ('shl dword [{s}:ebx + 4], 3', W),
        ('test dword [{s}:ebx + 4], 0x80', 0), ('jmp dword [{s}:ebx + 0x28]', 0), ('call dword [{s}:ebx + 0x2C]', 0), ('pushad\n    popad', 0), ('pushfd\n    popfd', 0),
        ('enter 8, 0\n    leave', 0), ('bound ecx, [{s}:ebx + 0x18]', 0), ('mov ecx, cr0', 0), ('cli\n    sti', 0), ('cwde', 0), ('mov ecx, [{s}:0xFFFFFFFE]', 0),
        ('mov esi, [{s}:ebx + 0x40]\n    mov ecx, [{s}:esi]', 0), ('div byte [{s}:ebx + 0x44]', 0), ('wait', 0), ('lock add dword [{s}:ebx + 8], 1', W),
        ('bsf ecx, [{s}:ebx]', 0), ('mov bx, {s}\n    mov ecx, ebx', 0), ('verr word [{s}:ebx + 0x38]', 0), ('setc byte [{s}:ebx + 9]', W), ('not dword [{s}:ebx + 4]', W)]
SHORT = 24
LOADS = [('es', 'mov es, ax', 0, 1), ('ds', 'mov ds, [cs:selw]', 0, 1), ('fs', 'pop fs', 1, 1), ('gs', 'mov gs, ax', 0, 0), ('es', 'pop es', 1, 0), ('ds', 'lds edi, [cs:fptr]', 0, 0),
         ('es', 'les edi, [cs:fptr]', 0, 1), ('fs', 'lfs edi, [cs:fptr]', 0, 0), ('es', 'o16 mov es, ax', 0, 0), ('gs', 'o16 pop gs', 2, 0), ('ds', 'o16 lds di, [cs:fptr2]', 0, 0),
         ('ss', 'mov ss, ax', 0, 1), ('ss', 'mov ss, [cs:selw]', 0, 0), ('ss', 'pop ss', 1, 0), ('ss', 'lss edi, [cs:fptr]', 0, 0)]
out, n, first_ss, groups = [], 0, 0, []
for s, text, pop, full in LOADS:
    if s == 'ss' and not first_ss: first_ss = n
    for f, w in (FULL if full else FULL[:SHORT]):
        out.append('c%d:\n    call setup' % n)
        if pop: out.append('    push dword [cs:selw]' if pop == 1 else '    push word [cs:selw]')
        out.append('    call arm\n    %s\n    %s\n    jmp near %s' % (text, f.replace('{s}', s), 'donew' if w else 'done'))
        n += 1
    groups.append(n)
code = '\n'.join(out)
t = '''; p2i_segld.asm - P2i Lab (seg1): the instruction right behind a load of a segment register (MOV, POP, Lxx), 32-bit protected mode.
; Written by gen_p2i_segld.py: %d pairs, each with several descriptors: Accessed set or clear (a short limit), read only, null, in the LDT.
; Kinds of round (p2i_segld: 0; p2i_segld1: 1 and 3; p2i_segld2: 2): 0 plain; 1 under the trap flag (the handler notes and reloads every segment register); 2 an interrupt a few clocks
; ahead (the handler reloads them too; its place is not part of the result); 3 the data's page is not there (the handler brings it,
; reloads the segment registers, and the instruction starts again).
; Port E4: a sum of every register, flag, segment register, fault and of the data, after each load of the list; after each kind of round
; its number and the number of pairs. Status port E0 = 01. The words must be the same on a processor without the lever, and with
; +p2i_ldfend_off, +p2i_seg1ss_off, +p2i_ldf_off.
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SIGNAL_PORT equ 0xE8
SIGNAL_CYCLES_PORT equ 0xEC
SIGNAL_VECTOR_PORT equ 0xF4
CODEB   equ 0x00010000
GDT     equ 0x00060000              ; linear addresses: DS is flat outside of the pairs
LDT     equ 0x00060800
IDT     equ 0x00061000
PTAB    equ 0x00001000              ; the bench's page table (identity, 128 pages)
BA      equ 0x00070000              ; the data of the descriptors, the pair's stack 800h above when SS takes them
BB      equ 0x00072010
BC      equ 0x00074004
BN      equ 0x00076000
STKB    equ 0x00068000
SP0     equ 0x800
FLAT    equ 0x10
OTHER   equ 0x68
''' % n
t += '''
start:
    cli
    cld
    mov esp, STKB + SP0
    mov edi, GDT
    mov esi, CODEB + gdt0
    mov ecx, (gdt0_end - gdt0) / 4
    rep movsd
    mov edi, LDT
    mov esi, CODEB + ldt0
    mov ecx, 4
    rep movsd
    lgdt [CODEB + gdtr]
    mov ax, 0x60
    lldt ax
    xor ecx, ecx                         ; the IDT: 32-bit interrupt gates
idtl:
    lea eax, [ecx * 8 + hv]
    mov edx, eax
    and eax, 0xFFFF
    or eax, 0x00080000
    mov [IDT + ecx * 8], eax
    mov eax, edx
    and eax, 0xFFFF0000
    mov ax, 0xEE00
    mov [IDT + ecx * 8 + 4], eax
    inc ecx
    cmp ecx, 0x50
    jb idtl
    lidt [CODEB + idtr]
    jmp 0x08:reload
reload:
    mov ax, OTHER
    mov ss, ax
    mov esp, SP0
    mov ax, FLAT
    mov ds, ax
    mov es, ax
    fninit
    fld1
    fnclex
    mov al, 0x20
    out SIGNAL_VECTOR_PORT, al
    mov edi, BA
    call fill
    mov edi, BB
    call fill
    mov edi, BC
    call fill
    mov edi, BN
    call fill
    mov dword [CODEB + knum], 0
round:
    mov eax, [CODEB + knum]
    mov eax, [CODEB + eax * 4 + klist]
    mov [CODEB + kind], eax
    mov ecx, 200                         ; (an interrupt of the round before may still wait)
    sti
.w: dec ecx
    jnz .w
    cli
    mov dword [CODEB + desc], 0
    mov dword [CODEB + pcnt], 0
dloop:
    mov dword [CODEB + pair], 0
    mov dword [CODEB + grp], 0
    mov dword [CODEB + hash], 0x1234567
ploop:
    mov eax, [CODEB + pair]
    cmp dword [CODEB + kind], 0          ; the rounds 1 to 3: descriptors 0 and 1 only
    je .go
    cmp dword [CODEB + desc], 2
    jae pend
.go:
    mov dword [CODEB + fcnt], 0
    mov dword [CODEB + dcnt], 0
    jmp dword [CODEB + eax * 4 + table]
pnext:
    mov eax, [CODEB + pair]
    inc eax
    mov [CODEB + pair], eax
    mov ecx, [CODEB + grp]
    cmp eax, [CODEB + ecx * 4 + groups]
    jb ploop
    inc dword [CODEB + grp]
    mov edx, [CODEB + hash]
    xchg eax, edx
    out DATA_PORT, eax
    xchg eax, edx
    cmp eax, NPAIRS
    jb ploop
pend:
    mov eax, [CODEB + desc]
    inc eax
    mov [CODEB + desc], eax
    cmp eax, NDESC
    jb dloop
    mov eax, [CODEB + kind]
    out DATA_PORT, eax
    mov eax, [CODEB + pcnt]
    out DATA_PORT, eax
    mov eax, [CODEB + knum]
    inc eax
    mov [CODEB + knum], eax
    cmp eax, NKIND
    jb round
    mov al, 1
    out STATUS_PORT, al
    hlt
fail:
    mov eax, FLAT
    mov ds, ax
    mov eax, [CODEB + kind]
    out DATA_PORT, eax
    mov eax, [CODEB + desc]
    out DATA_PORT, eax
    mov eax, [CODEB + pair]
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

fill:                                    ; EDI: 35 dwords from the pattern
    mov esi, CODEB + pattern
    mov ecx, 35
    rep movsd
    ret

; the state in front of a pair: the descriptor chosen, not yet Accessed where it says so; the registers; every data segment = OTHER
setup:
    mov byte [GDT + 0x25], 0x92
    mov byte [LDT + 0x0D], 0x92
    mov byte [GDT + 0x3D], 0x92
    mov edx, [CODEB + desc]
    cmp dword [CODEB + pair], FIRSTSS
    jb .d
    add edx, NDESC                       ; SS: descriptors with room for the stack
.d: mov eax, [CODEB + edx * 4 + sels]
    mov [CODEB + selw], eax
    mov [CODEB + fptr + 4], ax
    mov [CODEB + fptr2 + 2], ax
    mov ecx, [CODEB + edx * 4 + bases]
    mov [CODEB + last], ecx
    cmp dword [CODEB + kind], 3
    jne .n
    cmp edx, NDESC
    jae .n
    shr ecx, 12
    and dword [PTAB + ecx * 4], ~1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
.n: mov ebx, 0
    mov ecx, 3
    mov esi, 0x48
    mov edi, 0x50
    mov ebp, 0x60
    mov edx, OTHER
    mov es, dx
    mov fs, dx
    mov gs, dx
    mov ds, dx
    ret

arm:                                     ; the kind of the round
    push eax
    mov eax, [cs:kind]
    cmp eax, 1
    je .tf
    cmp eax, 2
    je .irq
    pop eax
    clc
    ret
.tf:
    pop eax
    pushfd
    or dword [ss:esp], 0x100
    popfd
    clc
    ret
.irq:                                    ; 2 to 42 clocks ahead
    push edx
    push ecx
    mov eax, [cs:pair]
    lea eax, [eax * 8 + 5]
    add eax, [cs:desc]
    xor edx, edx
    mov ecx, 41
    div ecx
    lea eax, [edx + 2]
    out SIGNAL_CYCLES_PORT, ax
    mov al, 1
    out SIGNAL_PORT, al
    pop ecx
    pop edx
    pop eax
    clc
    sti
    ret

leaf:
    ret

; the end of a pair: everything into the sum; DONEW: its data too, then the pattern again
donew:
    cli
    push dword 1
    jmp short dend
done:
    cli
    push dword 0
dend:
    push eax
    pushfd
    push ds
    mov eax, FLAT
    mov ds, ax
    pop eax
    and eax, 0xFFFF
    mov [CODEB + r_ds], eax
    pop eax
    and eax, ~0x300                      ; (IF and TF belong to the round's kind)
    mov [CODEB + r_efl], eax
    pop dword [CODEB + r_eax]
    pop eax
    mov [CODEB + wflag], eax
    mov [CODEB + r_ecx], ecx
    mov [CODEB + r_edx], edx
    mov [CODEB + r_ebx], ebx
    mov [CODEB + r_esi], esi
    mov [CODEB + r_edi], edi
    mov [CODEB + r_ebp], ebp
    mov [CODEB + r_esp], esp
    mov [CODEB + r_es], es
    mov [CODEB + r_fs], fs
    mov [CODEB + r_gs], gs
    mov [CODEB + r_ss], ss
    mov ax, OTHER
    mov ss, ax
    mov esp, SP0
    mov ax, FLAT
    mov es, ax
    cld
    cmp dword [CODEB + kind], 3
    jne .p
    mov ecx, [CODEB + last]              ; the page back in its place
    shr ecx, 12
    or dword [PTAB + ecx * 4], 1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
.p: mov ebx, [CODEB + hash]
%assign k 0
%rep 14
    xor ebx, [CODEB + r_eax + k]
    rol ebx, 7
    lea ebx, [ebx + ebx * 4 + 0x35]
%assign k k + 4
%endrep
    add ebx, [GDT + 0x24]                ; the Accessed bits
    rol ebx, 3
    add ebx, [LDT + 0x0C]
    rol ebx, 3
    add ebx, [GDT + 0x3C]
    rol ebx, 3
    add ebx, [CODEB + fcnt]
    rol ebx, 3
    add ebx, [CODEB + dcnt]
    cmp dword [CODEB + wflag], 0
    je .x
    mov esi, [CODEB + last]
%assign k 0
%rep 35
    add ebx, [esi + k]
    rol ebx, 3
%assign k k + 4
%endrep
    mov edi, BA                          ; (a string instruction may have written another segment's data)
    mov [CODEB + hash], ebx
    mov edi, [CODEB + last]
    call fill
    mov edi, STKB
    add ebx, [edi + 0x50]
    rol ebx, 3
    add ebx, [edi + 0x54]
    mov dword [edi + 0x50], 0x50505050
    mov dword [edi + 0x54], 0x54545454
.x: mov [CODEB + hash], ebx
    inc dword [CODEB + pcnt]
    jmp pnext

; the gates' first level: vector n at hv + 8 n
align 8
hv:
'''
t += ''.join('    push byte 0x%02X\n    jmp near hcom\n    align 8, nop\n' % v for v in range(0x50))
t += '''
hcom:                                    ; the stack: vector, [error code], EIP, CS, EFLAGS
    push eax
    mov eax, [ss:esp + 4]
    cmp al, 8
    je .ec
    cmp al, 17
    je .ec
    cmp al, 10
    jb .noec
    cmp al, 14
    jbe .ec
.noec:                                   ; room for a code of zero
    push dword [ss:esp]
    mov eax, [ss:esp + 8]
    mov [ss:esp + 4], eax
    mov dword [ss:esp + 8], 0
.ec:
    push ds
    push es
    push fs
    push gs
    push ecx
    push edx                             ; EDX, ECX, GS +8, FS +12, ES +16, DS +20, EAX +24, vector +28, code +32, EIP +36, CS, EFLAGS +44
    mov eax, FLAT
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov edx, [ss:esp + 28]
    cmp edx, 0x20
    je hirq
    cmp edx, 1
    je hdb
    cmp edx, 0x40
    je hint
    cmp edx, 14
    jne hflt
    cmp dword [CODEB + kind], 3
    jne hflt
    mov ecx, [CODEB + last]              ; the page that the round took away
    shr ecx, 12
    test dword [PTAB + ecx * 4], 1
    jnz hflt
    or dword [PTAB + ecx * 4], 1
    invlpg [BA]
    invlpg [BB]
    invlpg [BC]
    invlpg [BN]
    mov ecx, cr2
    add ecx, [ss:esp + 32]
    add [CODEB + hash], ecx
    rol dword [CODEB + hash], 5
    jmp hret
hirq:
    inc dword [CODEB + icnt]
    jmp hret
hint:
    add dword [CODEB + hash], 0x40
    rol dword [CODEB + hash], 9
    jmp hret
hdb:                                     ; a trap: where, and what the segment registers hold
    inc dword [CODEB + dcnt]
    mov ecx, [CODEB + hash]
    xor ecx, [ss:esp + 36]
    rol ecx, 5
%assign k 8
%rep 4
    movzx eax, word [ss:esp + k]
    add ecx, eax
    rol ecx, 5
%assign k k + 4
%endrep
    mov [CODEB + hash], ecx
    xor ecx, ecx
    mov dr6, ecx
    mov ecx, [ss:esp + 36]               ; the trap flag goes at the end of the pair
    cmp ecx, done
    je .end
    cmp ecx, donew
    jne hret
.end:
    and dword [ss:esp + 44], ~0x100
hret:
    pop edx
    pop ecx
    pop gs
    pop fs
    pop es
    pop ds
    pop eax
    add esp, 8
    iretd
hflt:                                    ; a fault: what, where, its code; the pair is over
    mov ecx, [CODEB + hash]
    xor ecx, edx
    rol ecx, 5
    add ecx, [ss:esp + 32]
    rol ecx, 5
    add ecx, [ss:esp + 36]
    rol ecx, 5
    mov [CODEB + hash], ecx
    inc dword [CODEB + fcnt]
    cmp dword [CODEB + fcnt], 1
    jne near fail
    mov dword [ss:esp + 36], done
    and dword [ss:esp + 44], ~0x100
    jmp hret

align 4
gdtr:   dw gdt0_end - gdt0 - 1
        dd GDT
align 4
idtr:   dw 0x50 * 8 - 1
        dd IDT
align 4
%macro DESC 4                            ; base, limit (20 bits), access, G D 0 0
    dw (%2) & 0xFFFF, (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF, %3, (((%2) >> 16) & 0xF) | (%4), ((%1) >> 24) & 0xFF
%endmacro
gdt0:
    dd 0, 0
    DESC CODEB, 0xFFFFF, 0x9B, 0xC0      ; 08 the code
    DESC 0, 0xFFFFF, 0x93, 0xC0          ; 10 flat data
    DESC BA, 0x00FFF, 0x93, 0x40         ; 18 A: Accessed
    DESC BB, 0x0007F, 0x92, 0x40         ; 20 B: not Accessed, a short limit
    DESC BC, 0x00000, 0x91, 0xC0         ; 28 C: read only, one page
    DESC BA, 0x0FFFF, 0x93, 0x00         ; 30 a 16-bit stack
    DESC BB, 0xFFFFF, 0x92, 0xC0         ; 38 flat from another base, not Accessed
    DESC BA, 0x0FFFF, 0x13, 0x40         ; 40 not present
    DESC BB, 0x00FFF, 0x97, 0x40         ; 48 expand down
    DESC CODEB, 0x0FFFF, 0x98, 0x40      ; 50 execute only
    DESC BC, 0x0007F, 0x93, 0x40         ; 58
    DESC LDT, 0x0000F, 0x82, 0x00        ; 60 the LDT
    DESC STKB, 0xFFFFF, 0x93, 0xC0       ; 68 OTHER
gdt0_end:
ldt0:
    dd 0, 0
    DESC BC, 0x00FFF, 0x92, 0x40         ; 0C in the LDT, not Accessed
NDESC equ 5
sels:   dd 0x18, 0x20, 0x28, 0x00, 0x0C
        dd 0x18, 0x38, 0x30, 0x40, 0x0C  ; for SS
bases:  dd BA, BB, BC, BN, BC
        dd BA, BB, BA, BA, BC
kind:   dd 0
knum:   dd 0
klist:  dd @KLIST@
desc:   dd 0
pair:   dd 0
grp:    dd 0
hash:   dd 0
fcnt:   dd 0
dcnt:   dd 0
icnt:   dd 0
pcnt:   dd 0
last:   dd 0
wflag:  dd 0
selw:   dd 0
selx:   dd OTHER
fptr:   dd 0x40, 0
fptr2:  dw 0x40, 0
fptx:   dd 0x44, OTHER
r_eax:  dd 0
r_ecx:  dd 0
r_edx:  dd 0
r_ebx:  dd 0
r_esi:  dd 0
r_edi:  dd 0
r_ebp:  dd 0
r_esp:  dd 0
r_efl:  dd 0
r_es:   dd 0
r_ds:   dd 0
r_fs:   dd 0
r_gs:   dd 0
r_ss:   dd 0
pattern:
'''
v, pat = 0x10203040, []
for k in range(35):
    pat.append('0x%08X' % v); v = ((v << 5 | v >> 27) + 0x01010307) & 0xFFFFFFFF
pat[6], pat[7], pat[8], pat[9], pat[10], pat[11], pat[14], pat[16], pat[17] = '0', '0x7FFFFFFF', '0x99', 'OTHER', 'done', 'leaf', '0x18', '8', '0x11'
t += '\n'.join('    dd ' + ', '.join(pat[i:i + 7]) for i in range(0, 35, 7))
t += '\nNPAIRS  equ %d\nFIRSTSS equ %d\nNKIND   equ @NKIND@\ngroups: dd %s\ntable:\n' % (n, first_ss, ', '.join(map(str, groups)))
t += '\n'.join('    dd ' + ', '.join('c%d' % j for j in range(i, min(i + 12, n))) for i in range(0, n, 12))
t += '\nalign 16\n' + code + '\n'
seg = lambda b, fl: {"base": b, "limit": "0xffffffff", "flags": fl}
for name, kl in (('p2i_segld', (0,)), ('p2i_segld1', (1, 3)), ('p2i_segld2', (2,))):
    u = t.replace('@KLIST@', ', '.join(map(str, kl))).replace('@NKIND@', str(len(kl))).replace('; p2i_segld.asm -', '; %s.asm -' % name)
    open(d + '/' + name + '.asm', 'w', newline='\n').write(u)
    j = {"asm": name + ".asm", "requires_x87": True, "start_mode": "protected", "cr0": "0x80000011", "cr3": 0, "eip": 0,
         "initial_selectors": {"CS": "0x0008", "DS": "0x0010", "SS": "0x0010", "ES": "0x0010", "FS": "0x0010", "GS": "0x0010"}, "d_init": 1, "cycles": 20000000,
         "seg_cache": dict([("CS", seg("0x00010000", "0xa9e0"))] + [(s, seg("0x00000000", "0x29e0")) for s in ("DS", "SS", "ES", "FS", "GS")]),
         "page_tables": [["0x00000000", "0x00000000", 128, "RWU"]]}
    open(d + '/' + name + '.json', 'w', newline='\n').write(json.dumps(j, indent=2) + '\n')
print(n, 'pairs,', len(FULL), 'instructions behind,', len(LOADS), 'loads')
