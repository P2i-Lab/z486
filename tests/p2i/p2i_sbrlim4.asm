; p2i_sbrlim4: real mode: 639 pairs of instructions across the end of the code segment (sbrlim, firstlim). The words demanded are a real Intel
; processor's (i5, /dev/kvm).
BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODE_BASE   equ 0x00010000
DATA        equ 0x00020000
PTAB        equ 0x00001000              ; the bench's page table (identity, 128 pages)
LDTB        equ 0x0002F000              ; one page; the next one (30000h) is not there
GDT2        equ 0x00031FF8              ; entry 0 at the end of a page that is not there, the others on the next one
RESUME      equ 0x00020400
FARP        equ 0x00020500
%macro DESC 4                   ; base, limit, access byte, flags nibble (G, D/B)
    dw (%2) & 0xFFFF
    dw (%1) & 0xFFFF
    db ((%1) >> 16) & 0xFF
    db %3
    db (((%2) >> 16) & 0x0F) | ((%4) << 4)
    db ((%1) >> 24) & 0xFF
%endmacro
%macro GATE 3                   ; selector, offset, access byte
    dw %2
    dw %1
    db 0
    db %3
    dw 0
%endmacro
align 8
gdt:
    dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC      ; 08 code, ring 0
    DESC 0, 0xFFFFF, 0x93, 0xC              ; 10 data, ring 0
    DESC LDTB, 0xFFF, 0x82, 0x0             ; 18 LDT, one page
    DESC DATA, 0xFFFFF, 0x93, 0xC           ; 20 data, ring 0, another base
    dq 0                                    ; 28
    GATE 0x08, cgate, 0x8C                  ; 30 386 call gate, ring 0
    DESC DATA, 0xFFFFF, 0x92, 0xC           ; 38 data, not yet accessed
    DESC DATA, 0xFFFFF, 0x13, 0xC           ; 40 data, not present
    DESC DATA, 0xFFFFF, 0x99, 0xC           ; 48 code, execute only
gdt_end:
gdt_desc:
    dw gdt_end - gdt - 1
    dd CODE_BASE + gdt
gdt2_desc:
    dw gdt_end - gdt - 1
    dd GDT2
align 8
idt:
    times 6 dq 0
    GATE 0x08, ud_handler, 0x8E             ; 06 #UD
    times 4 dq 0
    GATE 0x08, np_handler, 0x8E             ; 0B #NP
    GATE 0x08, ss_handler, 0x8E             ; 0C #SS
    GATE 0x08, gp_handler, 0x8E             ; 0D #GP
    GATE 0x08, pf_handler, 0x8E             ; 0E #PF
    times (0x30 - 15) dq 0
    GATE 0x100C, cgate, 0x8E                ; 30 interrupt gate, its target past the LDT's limit
idt_end:
idt_desc:
    dw idt_end - idt - 1
    dd CODE_BASE + idt
cgate:
    iretd
ud_handler:
    push dword 0
    mov eax, 0xFA000006
    jmp short fault
np_handler:
    mov eax, 0xFA00000B
    jmp short fault
ss_handler:
    mov eax, 0xFA00000C
    jmp short fault
gp_handler:
    mov eax, 0xFA00000D
    jmp short fault
pf_handler:
    mov eax, 0xFA00000E
fault:
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov eax, cr2
    out DATA_PORT, eax
    mov esp, 0x38000
    jmp dword [ss:RESUME]
%assign CASE 0
%macro BEGIN 0
    %assign CASE CASE + 1
    mov eax, 0xCA000000 + CASE
    out DATA_PORT, eax
    xor eax, eax
    mov cr2, eax
%endmacro
%macro TRY 1+
    mov dword [ss:RESUME], %%next
    %1
%%next:
%endmacro
%macro OUTR 1
    mov eax, %1
    out DATA_PORT, eax
%endmacro
%macro DSDS 0
    mov ax, 0x10
    mov ds, ax
%endmacro
times 0x600 - ($ - $$) db 0x90
start:
    cli
    lgdt [cs:gdt_desc]
    lidt [cs:idt_desc]
    mov esp, 0x38000
    mov ax, 0x10
    mov ds, ax
    mov ss, ax
    mov ax, 0x18
    lldt ax
    mov edi, LDTB                           ; an LDT of null descriptors but the first one
    mov ecx, 1024
    xor eax, eax
    mov ax, 0x10
    mov es, ax
    xor eax, eax
    cld
    rep stosd
; real mode: instructions that cross the end of their code segment (genm.py)
    mov dword [CODE_BASE + gdt + 0x28], 0x0000FFFF        ; 28: 16-bit code, this program
    mov dword [CODE_BASE + gdt + 0x2C], 0x00009B01
    mov dword [CODE_BASE + gdt + 0x40], 0x0000FFFF        ; 40: 16-bit data, limit FFFFh
    mov dword [CODE_BASE + gdt + 0x44], 0x00009300
    mov edi, 0x2E000                                      ; the interrupt table
    xor ecx, ecx
.v: lea eax, [ecx * 4 + ecx + hhs - $$]
    or eax, 0x10000000
    stosd
    inc ecx
    cmp ecx, 0x50
    jb .v
    jmp 0x28:p16
BITS 16
p16:
    mov ax, 0x40
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov eax, cr0
    and eax, 0x7FFFFFFF
    mov cr0, eax
    and eax, 0xFFFFFFDE
    mov cr0, eax
    jmp 0x1000:go
hhs:
%rep 80
    db 0xE8                                 ; CALL hcom: the vector's number from the return address
    dw hcom - ($ + 2)
    nop
    nop
%endrep
align 4
idr: dw 0x3FF
    dd 0x2E000
align 4
vcase: dd 0
sv: dd 0                                    ; vector
    times 27 dd 0
hcom:
    mov [cs:sv + 4], esp
    mov [cs:sv + 8], eax
    mov [cs:sv + 12], ecx
    mov [cs:sv + 16], edx
    mov [cs:sv + 20], ebx
    mov [cs:sv + 24], ebp
    mov [cs:sv + 28], esi
    mov [cs:sv + 32], edi
    mov [cs:sv + 36], ds
    mov [cs:sv + 38], es
    mov [cs:sv + 40], fs
    mov [cs:sv + 42], gs
    mov [cs:sv + 44], ss
    mov eax, [ds:0x100]
    mov [cs:sv + 48], eax
    mov eax, [es:0x100]
    mov [cs:sv + 52], eax
    mov eax, [fs:0x100]
    mov [cs:sv + 56], eax
    mov eax, [gs:0x100]
    mov [cs:sv + 60], eax
    mov eax, [ss:0x100]
    mov [cs:sv + 64], eax
    mov bp, sp
    mov eax, [bp + 2]
    mov [cs:sv + 68], eax                   ; IP, CS
    movzx eax, word [bp + 6]
    mov [cs:sv + 72], eax                   ; FLAGS
    mov ax, [bp]
    sub ax, hhs + 3
    xor cx, cx
.dv: sub ax, 5
    jb .dd
    inc cx
    jmp short .dv
.dd: movzx eax, cx
    shl eax, 16
    or eax, 0xE0000000
    mov [cs:sv], eax
    mov eax, cr0
    and eax, 0xFFFFFFFF
    mov [cs:sv + 76], eax
    mov eax, dr7
    and eax, 0xFFFF00FF
    mov [cs:sv + 80], eax
    mov ax, 0x1000
    mov ds, ax
    mov eax, cr0
    and eax, 0xFFFFFFD1
    mov cr0, eax
    fnstsw [sv + 84]
    fnstcw [sv + 86]
    sidt [sv + 88]
    mov word [sv + 94], 0
    lidt [idr]
    cld
    mov si, sv
    mov cx, 24
.p: lodsd
    out DATA_PORT, eax
    dec cx
    jnz .p
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    xor eax, eax
    mov ax, 0x5000
    mov ds, ax
    xor eax, eax
    mov si, 0x80
    mov cx, 0x3C0 / 4
.h: rol eax, 5
    xor eax, [si]
    add si, 4
    dec cx
    jnz .h
    out DATA_PORT, eax
nextc:
    xor ax, ax
    mov ss, ax
    mov esp, 0x7E00
    mov ax, 0x1000
    mov ds, ax
    cld
    xor eax, eax
    mov dr7, eax
    inc dword [vcase]
    mov ebx, [vcase]
    cmp ebx, NCASE
    ja near fin
    mov eax, ebx
    or eax, 0xCA000000
    out DATA_PORT, eax
    lea bx, [ctab + ebx * 4 - 4]             ; A, B, k's number, state
    mov ax, 0x5000
    mov es, ax
    mov di, 0x80
    mov cx, 0x3C0 / 4
    mov eax, 0x50005020
.f: stosd
    add eax, 0x00070001
    dec cx
    jnz .f
    ; lengths
    movzx si, byte [bx]
    shl si, 2
    add si, atab
    mov bp, [si + 2]                        ; A's length
    movzx di, byte [bx + 1]
    shl di, 2
    add di, btab
    mov cx, [di + 2]                        ; B's length
    movzx ax, byte [bx + 2]
    test ax, ax
    jz .k0
    dec ax
    dec cx
.dm: cmp ax, cx
    jb .dn
    sub ax, cx
    jmp short .dm
.dn: inc ax
.k0:                                         ; AX = k, the bytes of B inside
    push ax
    push di
    ; A at 3000:(10000h - k - lenA)
    mov dx, 0x3F00                          ; ES = 3F00: offset 1000h is the segment's end
    mov es, dx
    mov di, 0x1000
    sub di, ax
    sub di, bp
    push di
    mov cx, bp
    mov si, [si]
    rep movsb
    pop bp                                  ; A's address (ES 3F00)
    pop si
    mov cx, [si + 2]
    mov si, [si]
    rep movsb
    mov ax, 0x49CD
    stosw
    mov ax, 0x9090
    stosw
    stosw
    stosw
    pop ax
    add bp, 0xF000                          ; its IP in the segment 3000
    mov al, [bx + 3]
    mov cx, 0x5000
    mov es, cx
    test al, 1
    jz .n1
    wbinvd
.n1:
    fninit
    fld1
    fldpi
    mov cx, 0x5008
    mov ss, cx
    mov esp, 0x380
    push word 0x08D7
    push word 0x3000
    push bp
    mov cx, 0x5000
    mov ds, cx
    mov cx, 0x5002
    mov es, cx
    mov cx, 0x5004
    mov fs, cx
    mov cx, 0x5006
    mov gs, cx
    mov eax, 0x0000500A
    mov ebx, 0x0000500C
    mov ecx, 0x33330003
    mov edx, 0x4444500E
    mov esi, 0x200
    mov edi, 0x240
    mov ebp, 0x260
    iret
go: mov ax, 0x1000
    mov ds, ax
    lidt [idr]
    jmp nextc
align 4

as0: nop
ae0:
as1: nop
ae1:
as2: mov cx, [si]
ae2:
as3: add cx, [si]
ae3:
as4: mov ecx, [si]
ae4:
as5: pop cx
ae5:
as6: and cl, [si]
ae6:
as7: cmp word [si], 5
ae7:
as8: lodsw
ae8:
as9: mov [di], ax
ae9:
as10: add [di], ax
ae10:
as11: mov es, bx
ae11:
as12: inc dx
ae12:
as13: xor cx, [si]
ae13:
as14: sub ecx, [si + 4]
ae14:
align 4
atab:
    dw as0, ae0 - as0
    dw as1, ae1 - as1
    dw as2, ae2 - as2
    dw as3, ae3 - as3
    dw as4, ae4 - as4
    dw as5, ae5 - as5
    dw as6, ae6 - as6
    dw as7, ae7 - as7
    dw as8, ae8 - as8
    dw as9, ae9 - as9
    dw as10, ae10 - as10
    dw as11, ae11 - as11
    dw as12, ae12 - as12
    dw as13, ae13 - as13
    dw as14, ae14 - as14
bs0: mov ds, ax
be0:
bs1: mov es, ax
be1:
bs2: mov ss, ax
be2:
bs3: mov fs, ax
be3:
bs4: mov gs, ax
be4:
bs5: mov ds, bx
be5:
bs6: mov ss, dx
be6:
bs7: mov ds, [si]
be7:
bs8: mov ss, [si]
be8:
bs9: mov es, [di]
be9:
bs10: pop fs
be10:
bs11: pop gs
be11:
bs12: push fs
be12:
bs13: mov ax, ds
be13:
bs14: mov ecx, ss
be14:
bs15: mov [di], ds
be15:
bs16: in al, 0x20
be16:
bs17: out DATA_PORT, eax
be17:
bs18: out DATA_PORT, al
be18:
bs19: in eax, DATA_PORT
be19:
bs20: int 0x21
be20:
bs21: int 0x49
be21:
bs22: mov eax, cr0
be22:
bs23: mov cr0, eax
be23:
bs24: mov cr3, eax
be24:
bs25: mov eax, cr2
be25:
bs26: mov dr7, eax
be26:
bs27: mov dr0, eax
be27:
bs28: mov eax, dr7
be28:
bs29: lmsw ax
be29:
bs30: smsw dx
be30:
bs31: clts
be31:
bs32: wbinvd
be32:
bs33: invd
be33:
bs34: invlpg [si]
be34:
bs35: lgdt [si]
be35:
bs36: lidt [si]
be36:
bs37: sgdt [di]
be37:
bs38: sidt [di]
be38:
bs39: lds cx, [si]
be39:
bs40: les cx, [si]
be40:
bs41: lss cx, [si]
be41:
bs42: lfs cx, [si]
be42:
bs43: lgs cx, [si]
be43:
bs44: sldt ax
be44:
bs45: arpl ax, bx
be45:
bs46: lar ax, bx
be46:
bs47: mov al, [0x200]
be47:
bs48: mov [0x200], al
be48:
bs49: mov cx, 0x1234
be49:
bs50: mov cl, 5
be50:
bs51: add ax, 5
be51:
bs52: add ax, 0x1234
be52:
bs53: add dx, 5
be53:
bs54: inc ecx
be54:
bs55: dec edx
be55:
bs56: add dl, 5
be56:
bs57: lea cx, [si + 3]
be57:
bs58: lea ecx, [esi + 3]
be58:
bs59: enter 8, 0
be59:
bs60: enter 8, 2
be60:
bs61: bound cx, [si]
be61:
bs62: shl dx, 1
be62:
bs63: shl dx, cl
be63:
bs64: shl dx, 5
be64:
bs65: rol dl, 1
be65:
bs66: rcr dx, 1
be66:
bs67: sar edx, 3
be67:
bs68: shld dx, cx, 3
be68:
bs69: shrd dx, cx, cl
be69:
bs70: mul dx
be70:
bs71: div dx
be71:
bs72: imul cx, dx
be72:
bs73: imul cx, dx, 7
be73:
bs74: imul ecx, edx
be74:
bs75: neg dx
be75:
bs76: not cx
be76:
bs77: aam
be77:
bs78: aad
be78:
bs79: aam 0
be79:
bs80: cwde
be80:
bs81: cdq
be81:
bs82: rep movsb
be82:
bs83: rep stosw
be83:
bs84: repe cmpsb
be84:
bs85: repne scasb
be85:
bs86: rep lodsw
be86:
bs87: movsd
be87:
bs88: es lodsb
be88:
bs89: cs xlatb
be89:
bs90: bt dx, 3
be90:
bs91: bts dx, 3
be91:
bs92: bts dx, cx
be92:
bs93: bsf dx, cx
be93:
bs94: bsr dx, cx
be94:
bs95: setc dl
be95:
bs96: setnz [di]
be96:
bs97: movzx edx, cl
be97:
bs98: movsx dx, cl
be98:
bs99: movzx dx, byte [si]
be99:
bs100: cmpxchg dx, cx
be100:
bs101: xadd dx, cx
be101:
bs102: xadd [di], cx
be102:
bs103: bswap edx
be103:
bs104: xchg dx, cx
be104:
bs105: xchg edx, eax
be105:
bs106: xchg [di], cx
be106:
bs107: lock inc word [di]
be107:
bs108: db 0xF0, 0x42
be108:
bs109: ud2
be109:
bs110: ret 4
be110:
bs111: retf 4
be111:
bs112: iretd
be112:
bs113: pushfd
be113:
bs114: popfd
be114:
bs115: pushad
be115:
bs116: popad
be116:
bs117: push edx
be117:
bs118: pop edx
be118:
bs119: pop word [di]
be119:
bs120: push word [si]
be120:
bs121: push word 5
be121:
bs122: push word 0x1234
be122:
bs123: jmp short $ + 0x10
be123:
bs124: jmp near $ - 0x300
be124:
bs125: jmp 0x4000:0
be125:
bs126: call near $ - 0x300
be126:
bs127: call 0x4000:0
be127:
bs128: loop $ - 0x20
be128:
bs129: loope $ - 0x20
be129:
bs130: jcxz $ - 0x20
be130:
bs131: jz short $ - 0x20
be131:
bs132: jnz short $ - 0x20
be132:
bs133: jz near $ - 0x300
be133:
bs134: jnz near $ - 0x300
be134:
bs135: jmp [si]
be135:
bs136: call [si]
be136:
bs137: jmp dx
be137:
bs138: call dx
be138:
bs139: jmp far [si]
be139:
bs140: call far [si]
be140:
bs141: mov [di], ax
be141:
bs142: mov byte [di], 5
be142:
bs143: mov word [di], 0x1234
be143:
bs144: add [di], ax
be144:
bs145: add word [di], 5
be145:
bs146: inc word [di]
be146:
bs147: mov cx, [si]
be147:
bs148: add cx, [si]
be148:
bs149: cmp cx, [si]
be149:
bs150: cmp cx, dx
be150:
bs151: test dx, dx
be151:
bs152: mov dx, cx
be152:
bs153: adc dx, cx
be153:
bs154: sbb dx, dx
be154:
bs155: or dx, cx
be155:
bs156: mul word [si]
be156:
bs157: div word [si]
be157:
bs158: not word [di]
be158:
bs159: shl word [di], 1
be159:
bs160: fld1
be160:
bs161: fldz
be161:
bs162: fld dword [si]
be162:
bs163: fst dword [di]
be163:
bs164: fstp st0
be164:
bs165: fadd st0, st1
be165:
bs166: fnstsw ax
be166:
bs167: fnstcw [di]
be167:
bs168: fldcw [si]
be168:
bs169: fninit
be169:
bs170: fnclex
be170:
bs171: fnstenv [di]
be171:
bs172: fwait
    nop
be172:
bs173: fcom st1
be173:
bs174: fcompp
be174:
bs175: fxch
be175:
bs176: ffree st0
be176:
bs177: fincstp
be177:
bs178: fild word [si]
be178:
bs179: fistp word [di]
be179:
bs180: fbstp [di]
be180:
bs181: fsqrt
be181:
bs182: cs cli
be182:
bs183: cs sti
be183:
bs184: cs cld
be184:
bs185: cs std
be185:
bs186: cs stc
be186:
bs187: cs cmc
be187:
bs188: cs sahf
be188:
bs189: cs lahf
be189:
bs190: cs hlt
be190:
bs191: cs cbw
be191:
bs192: cs salc
be192:
bs193: cs daa
be193:
bs194: cs push ds
be194:
bs195: cs pop ds
be195:
bs196: cs pop es
be196:
bs197: cs pop ss
be197:
bs198: cs into
be198:
bs199: cs int3
be199:
bs200: cs iret
be200:
bs201: cs ret
be201:
bs202: cs retf
be202:
bs203: cs leave
be203:
bs204: cs nop
be204:
bs205: cs inc cx
be205:
bs206: cs xchg ax, bx
be206:
bs207: cs push ax
be207:
bs208: cs pop ax
be208:
bs209: cs pusha
be209:
bs210: cs popa
be210:
bs211: cs in al, dx
be211:
bs212: cs out dx, al
be212:
align 4
btab:
    dw bs0, be0 - bs0
    dw bs1, be1 - bs1
    dw bs2, be2 - bs2
    dw bs3, be3 - bs3
    dw bs4, be4 - bs4
    dw bs5, be5 - bs5
    dw bs6, be6 - bs6
    dw bs7, be7 - bs7
    dw bs8, be8 - bs8
    dw bs9, be9 - bs9
    dw bs10, be10 - bs10
    dw bs11, be11 - bs11
    dw bs12, be12 - bs12
    dw bs13, be13 - bs13
    dw bs14, be14 - bs14
    dw bs15, be15 - bs15
    dw bs16, be16 - bs16
    dw bs17, be17 - bs17
    dw bs18, be18 - bs18
    dw bs19, be19 - bs19
    dw bs20, be20 - bs20
    dw bs21, be21 - bs21
    dw bs22, be22 - bs22
    dw bs23, be23 - bs23
    dw bs24, be24 - bs24
    dw bs25, be25 - bs25
    dw bs26, be26 - bs26
    dw bs27, be27 - bs27
    dw bs28, be28 - bs28
    dw bs29, be29 - bs29
    dw bs30, be30 - bs30
    dw bs31, be31 - bs31
    dw bs32, be32 - bs32
    dw bs33, be33 - bs33
    dw bs34, be34 - bs34
    dw bs35, be35 - bs35
    dw bs36, be36 - bs36
    dw bs37, be37 - bs37
    dw bs38, be38 - bs38
    dw bs39, be39 - bs39
    dw bs40, be40 - bs40
    dw bs41, be41 - bs41
    dw bs42, be42 - bs42
    dw bs43, be43 - bs43
    dw bs44, be44 - bs44
    dw bs45, be45 - bs45
    dw bs46, be46 - bs46
    dw bs47, be47 - bs47
    dw bs48, be48 - bs48
    dw bs49, be49 - bs49
    dw bs50, be50 - bs50
    dw bs51, be51 - bs51
    dw bs52, be52 - bs52
    dw bs53, be53 - bs53
    dw bs54, be54 - bs54
    dw bs55, be55 - bs55
    dw bs56, be56 - bs56
    dw bs57, be57 - bs57
    dw bs58, be58 - bs58
    dw bs59, be59 - bs59
    dw bs60, be60 - bs60
    dw bs61, be61 - bs61
    dw bs62, be62 - bs62
    dw bs63, be63 - bs63
    dw bs64, be64 - bs64
    dw bs65, be65 - bs65
    dw bs66, be66 - bs66
    dw bs67, be67 - bs67
    dw bs68, be68 - bs68
    dw bs69, be69 - bs69
    dw bs70, be70 - bs70
    dw bs71, be71 - bs71
    dw bs72, be72 - bs72
    dw bs73, be73 - bs73
    dw bs74, be74 - bs74
    dw bs75, be75 - bs75
    dw bs76, be76 - bs76
    dw bs77, be77 - bs77
    dw bs78, be78 - bs78
    dw bs79, be79 - bs79
    dw bs80, be80 - bs80
    dw bs81, be81 - bs81
    dw bs82, be82 - bs82
    dw bs83, be83 - bs83
    dw bs84, be84 - bs84
    dw bs85, be85 - bs85
    dw bs86, be86 - bs86
    dw bs87, be87 - bs87
    dw bs88, be88 - bs88
    dw bs89, be89 - bs89
    dw bs90, be90 - bs90
    dw bs91, be91 - bs91
    dw bs92, be92 - bs92
    dw bs93, be93 - bs93
    dw bs94, be94 - bs94
    dw bs95, be95 - bs95
    dw bs96, be96 - bs96
    dw bs97, be97 - bs97
    dw bs98, be98 - bs98
    dw bs99, be99 - bs99
    dw bs100, be100 - bs100
    dw bs101, be101 - bs101
    dw bs102, be102 - bs102
    dw bs103, be103 - bs103
    dw bs104, be104 - bs104
    dw bs105, be105 - bs105
    dw bs106, be106 - bs106
    dw bs107, be107 - bs107
    dw bs108, be108 - bs108
    dw bs109, be109 - bs109
    dw bs110, be110 - bs110
    dw bs111, be111 - bs111
    dw bs112, be112 - bs112
    dw bs113, be113 - bs113
    dw bs114, be114 - bs114
    dw bs115, be115 - bs115
    dw bs116, be116 - bs116
    dw bs117, be117 - bs117
    dw bs118, be118 - bs118
    dw bs119, be119 - bs119
    dw bs120, be120 - bs120
    dw bs121, be121 - bs121
    dw bs122, be122 - bs122
    dw bs123, be123 - bs123
    dw bs124, be124 - bs124
    dw bs125, be125 - bs125
    dw bs126, be126 - bs126
    dw bs127, be127 - bs127
    dw bs128, be128 - bs128
    dw bs129, be129 - bs129
    dw bs130, be130 - bs130
    dw bs131, be131 - bs131
    dw bs132, be132 - bs132
    dw bs133, be133 - bs133
    dw bs134, be134 - bs134
    dw bs135, be135 - bs135
    dw bs136, be136 - bs136
    dw bs137, be137 - bs137
    dw bs138, be138 - bs138
    dw bs139, be139 - bs139
    dw bs140, be140 - bs140
    dw bs141, be141 - bs141
    dw bs142, be142 - bs142
    dw bs143, be143 - bs143
    dw bs144, be144 - bs144
    dw bs145, be145 - bs145
    dw bs146, be146 - bs146
    dw bs147, be147 - bs147
    dw bs148, be148 - bs148
    dw bs149, be149 - bs149
    dw bs150, be150 - bs150
    dw bs151, be151 - bs151
    dw bs152, be152 - bs152
    dw bs153, be153 - bs153
    dw bs154, be154 - bs154
    dw bs155, be155 - bs155
    dw bs156, be156 - bs156
    dw bs157, be157 - bs157
    dw bs158, be158 - bs158
    dw bs159, be159 - bs159
    dw bs160, be160 - bs160
    dw bs161, be161 - bs161
    dw bs162, be162 - bs162
    dw bs163, be163 - bs163
    dw bs164, be164 - bs164
    dw bs165, be165 - bs165
    dw bs166, be166 - bs166
    dw bs167, be167 - bs167
    dw bs168, be168 - bs168
    dw bs169, be169 - bs169
    dw bs170, be170 - bs170
    dw bs171, be171 - bs171
    dw bs172, be172 - bs172
    dw bs173, be173 - bs173
    dw bs174, be174 - bs174
    dw bs175, be175 - bs175
    dw bs176, be176 - bs176
    dw bs177, be177 - bs177
    dw bs178, be178 - bs178
    dw bs179, be179 - bs179
    dw bs180, be180 - bs180
    dw bs181, be181 - bs181
    dw bs182, be182 - bs182
    dw bs183, be183 - bs183
    dw bs184, be184 - bs184
    dw bs185, be185 - bs185
    dw bs186, be186 - bs186
    dw bs187, be187 - bs187
    dw bs188, be188 - bs188
    dw bs189, be189 - bs189
    dw bs190, be190 - bs190
    dw bs191, be191 - bs191
    dw bs192, be192 - bs192
    dw bs193, be193 - bs193
    dw bs194, be194 - bs194
    dw bs195, be195 - bs195
    dw bs196, be196 - bs196
    dw bs197, be197 - bs197
    dw bs198, be198 - bs198
    dw bs199, be199 - bs199
    dw bs200, be200 - bs200
    dw bs201, be201 - bs201
    dw bs202, be202 - bs202
    dw bs203, be203 - bs203
    dw bs204, be204 - bs204
    dw bs205, be205 - bs205
    dw bs206, be206 - bs206
    dw bs207, be207 - bs207
    dw bs208, be208 - bs208
    dw bs209, be209 - bs209
    dw bs210, be210 - bs210
    dw bs211, be211 - bs211
    dw bs212, be212 - bs212
ctab:
    db 9, 0, 2, 1
    db 11, 1, 2, 0
    db 0, 2, 0, 0
    db 0, 3, 2, 1
    db 2, 4, 2, 1
    db 12, 5, 2, 1
    db 10, 6, 2, 0
    db 11, 7, 2, 0
    db 9, 8, 1, 0
    db 10, 9, 2, 0
    db 6, 10, 1, 0
    db 11, 11, 1, 1
    db 4, 12, 1, 1
    db 1, 13, 1, 1
    db 1, 14, 1, 1
    db 12, 15, 1, 0
    db 8, 16, 1, 0
    db 6, 17, 1, 0
    db 11, 18, 0, 1
    db 1, 19, 0, 1
    db 4, 20, 2, 1
    db 10, 21, 1, 1
    db 13, 22, 1, 0
    db 5, 23, 1, 1
    db 0, 24, 1, 0
    db 14, 25, 1, 1
    db 0, 26, 2, 1
    db 1, 27, 2, 0
    db 3, 28, 2, 0
    db 12, 29, 2, 0
    db 10, 30, 1, 0
    db 1, 31, 2, 0
    db 14, 32, 1, 1
    db 5, 33, 2, 1
    db 8, 34, 1, 1
    db 13, 35, 1, 0
    db 12, 36, 1, 1
    db 12, 37, 2, 0
    db 5, 38, 1, 1
    db 1, 39, 1, 0
    db 9, 40, 2, 0
    db 1, 41, 2, 1
    db 10, 42, 2, 1
    db 9, 43, 2, 0
    db 9, 44, 2, 0
    db 8, 45, 2, 1
    db 11, 46, 1, 0
    db 14, 47, 2, 0
    db 2, 48, 2, 1
    db 7, 49, 1, 0
    db 4, 50, 2, 0
    db 6, 51, 2, 0
    db 6, 52, 2, 0
    db 11, 53, 1, 1
    db 11, 54, 1, 0
    db 11, 55, 1, 1
    db 2, 56, 2, 1
    db 5, 57, 1, 0
    db 5, 58, 2, 0
    db 13, 59, 2, 1
    db 14, 60, 2, 0
    db 3, 61, 1, 1
    db 3, 62, 2, 1
    db 1, 63, 1, 0
    db 3, 64, 1, 1
    db 8, 65, 2, 0
    db 2, 66, 2, 0
    db 5, 67, 2, 1
    db 7, 68, 1, 0
    db 10, 69, 0, 1
    db 2, 70, 1, 0
    db 3, 71, 1, 0
    db 0, 72, 1, 1
    db 7, 73, 1, 1
    db 8, 74, 0, 0
    db 2, 75, 2, 1
    db 13, 76, 1, 1
    db 9, 77, 1, 0
    db 3, 78, 2, 1
    db 1, 79, 1, 1
    db 0, 80, 1, 1
    db 6, 81, 1, 0
    db 7, 82, 2, 0
    db 6, 83, 2, 0
    db 4, 84, 1, 0
    db 3, 85, 2, 1
    db 12, 86, 1, 0
    db 8, 87, 1, 0
    db 8, 88, 1, 1
    db 4, 89, 2, 1
    db 9, 90, 1, 0
    db 12, 91, 1, 1
    db 3, 92, 1, 1
    db 2, 93, 2, 0
    db 1, 94, 1, 0
    db 2, 95, 2, 1
    db 11, 96, 1, 0
    db 7, 97, 1, 1
    db 3, 98, 1, 1
    db 14, 99, 1, 0
    db 13, 100, 1, 1
    db 10, 101, 1, 0
    db 2, 102, 2, 1
    db 5, 103, 2, 0
    db 3, 104, 1, 0
    db 13, 105, 1, 1
    db 14, 106, 0, 0
    db 12, 107, 1, 0
    db 7, 108, 2, 1
    db 13, 109, 2, 1
    db 7, 110, 2, 0
    db 13, 111, 2, 0
    db 13, 112, 1, 1
    db 2, 113, 2, 0
    db 3, 114, 2, 1
    db 3, 115, 1, 0
    db 12, 116, 0, 0
    db 2, 117, 1, 0
    db 2, 118, 2, 1
    db 13, 119, 2, 1
    db 10, 120, 0, 1
    db 9, 121, 1, 1
    db 14, 122, 2, 1
    db 7, 123, 1, 1
    db 14, 124, 2, 1
    db 10, 125, 2, 0
    db 12, 126, 1, 0
    db 2, 127, 2, 1
    db 7, 128, 1, 1
    db 13, 129, 2, 1
    db 14, 130, 1, 1
    db 11, 131, 2, 1
    db 6, 132, 1, 0
    db 4, 133, 0, 0
    db 14, 134, 1, 1
    db 0, 135, 1, 0
    db 1, 136, 1, 0
    db 13, 137, 1, 1
    db 7, 138, 1, 1
    db 3, 139, 2, 0
    db 10, 140, 2, 1
    db 4, 141, 1, 0
    db 11, 142, 1, 1
    db 9, 143, 1, 0
    db 10, 144, 2, 1
    db 9, 145, 0, 1
    db 6, 146, 2, 1
    db 10, 147, 1, 0
    db 13, 148, 1, 1
    db 7, 149, 0, 0
    db 9, 150, 1, 0
    db 6, 151, 1, 0
    db 8, 152, 1, 0
    db 3, 153, 1, 1
    db 12, 154, 1, 1
    db 2, 155, 1, 1
    db 9, 156, 1, 0
    db 1, 157, 0, 0
    db 10, 158, 2, 1
    db 7, 159, 2, 1
    db 2, 160, 1, 1
    db 8, 161, 2, 0
    db 14, 162, 1, 1
    db 3, 163, 2, 0
    db 1, 164, 1, 1
    db 0, 165, 1, 1
    db 5, 166, 2, 0
    db 5, 167, 1, 0
    db 6, 168, 1, 0
    db 9, 169, 0, 1
    db 4, 170, 2, 1
    db 2, 171, 2, 1
    db 11, 172, 1, 0
    db 14, 173, 1, 1
    db 11, 174, 0, 0
    db 3, 175, 2, 0
    db 14, 176, 1, 0
    db 7, 177, 2, 1
    db 2, 178, 2, 1
    db 1, 179, 2, 0
    db 1, 180, 2, 1
    db 4, 181, 2, 1
    db 10, 182, 1, 1
    db 11, 183, 2, 0
    db 14, 184, 2, 0
    db 0, 185, 1, 0
    db 3, 186, 2, 1
    db 1, 187, 1, 0
    db 1, 188, 1, 1
    db 0, 189, 1, 1
    db 4, 190, 2, 0
    db 9, 191, 2, 0
    db 11, 192, 2, 1
    db 8, 193, 2, 0
    db 9, 194, 2, 1
    db 3, 195, 0, 1
    db 3, 196, 1, 1
    db 7, 197, 2, 1
    db 3, 198, 1, 1
    db 8, 199, 2, 0
    db 10, 200, 1, 1
    db 3, 201, 2, 0
    db 6, 202, 2, 1
    db 4, 203, 0, 0
    db 3, 204, 2, 0
    db 0, 205, 1, 0
    db 13, 206, 2, 0
    db 12, 207, 1, 0
    db 10, 208, 1, 0
    db 10, 209, 1, 1
    db 3, 210, 1, 1
    db 12, 211, 2, 1
    db 2, 212, 0, 1
    db 7, 0, 2, 0
    db 8, 1, 2, 0
    db 4, 2, 2, 0
    db 14, 3, 3, 0
    db 13, 4, 3, 0
    db 10, 5, 2, 1
    db 9, 6, 3, 1
    db 2, 7, 3, 0
    db 6, 8, 3, 0
    db 4, 9, 2, 0
    db 10, 10, 3, 1
    db 1, 11, 2, 1
    db 14, 12, 2, 0
    db 4, 13, 2, 1
    db 1, 14, 2, 1
    db 1, 15, 2, 0
    db 5, 16, 2, 1
    db 14, 17, 2, 1
    db 9, 18, 2, 1
    db 6, 19, 2, 0
    db 12, 20, 2, 1
    db 12, 21, 2, 0
    db 3, 22, 2, 0
    db 11, 23, 2, 1
    db 0, 24, 2, 1
    db 13, 25, 2, 0
    db 5, 26, 2, 0
    db 6, 27, 3, 1
    db 1, 28, 2, 0
    db 0, 29, 2, 1
    db 9, 30, 3, 0
    db 11, 31, 2, 0
    db 6, 32, 2, 0
    db 1, 33, 2, 0
    db 14, 34, 3, 0
    db 11, 35, 3, 1
    db 10, 36, 3, 0
    db 6, 37, 2, 1
    db 9, 38, 2, 0
    db 13, 39, 3, 0
    db 12, 40, 2, 1
    db 8, 41, 3, 0
    db 7, 42, 3, 0
    db 13, 43, 3, 1
    db 11, 44, 3, 1
    db 11, 45, 3, 0
    db 6, 46, 3, 1
    db 3, 47, 3, 0
    db 5, 48, 3, 0
    db 6, 49, 3, 1
    db 3, 50, 3, 0
    db 1, 51, 0, 1
    db 6, 52, 3, 0
    db 7, 53, 2, 1
    db 0, 54, 3, 1
    db 2, 55, 2, 1
    db 7, 56, 3, 0
    db 4, 57, 3, 0
    db 13, 58, 2, 0
    db 1, 59, 2, 0
    db 11, 60, 2, 0
    db 3, 61, 3, 0
    db 6, 62, 3, 1
    db 2, 63, 3, 0
    db 11, 64, 3, 1
    db 8, 65, 3, 1
    db 0, 66, 3, 0
    db 14, 67, 2, 1
    db 0, 68, 0, 1
    db 3, 69, 3, 1
    db 4, 70, 2, 0
    db 10, 71, 2, 1
    db 1, 72, 3, 1
    db 7, 73, 3, 0
    db 12, 74, 3, 0
    db 5, 75, 3, 0
    db 2, 76, 2, 0
    db 12, 77, 3, 0
    db 12, 78, 3, 1
    db 11, 79, 2, 1
    db 13, 80, 3, 1
    db 14, 81, 3, 1
    db 5, 82, 3, 1
    db 2, 83, 3, 1
    db 8, 84, 3, 0
    db 6, 85, 2, 0
    db 12, 86, 2, 0
    db 4, 87, 0, 0
    db 12, 88, 0, 0
    db 10, 89, 3, 0
    db 11, 90, 2, 1
    db 0, 91, 3, 0
    db 7, 92, 2, 0
    db 5, 93, 3, 1
    db 2, 94, 3, 0
    db 2, 95, 3, 1
    db 1, 96, 3, 0
    db 13, 97, 3, 0
    db 13, 98, 3, 1
    db 4, 99, 3, 0
    db 2, 100, 2, 0
    db 2, 101, 2, 1
    db 11, 102, 3, 1
    db 14, 103, 2, 1
    db 6, 104, 3, 0
    db 2, 105, 0, 0
    db 12, 106, 2, 1
    db 13, 107, 3, 0
    db 11, 108, 2, 0
    db 13, 109, 2, 0
    db 9, 110, 3, 0
    db 10, 111, 3, 1
    db 10, 112, 2, 0
    db 7, 113, 3, 0
    db 12, 114, 3, 0
    db 5, 115, 3, 1
    db 1, 116, 2, 1
    db 1, 117, 2, 0
    db 6, 118, 0, 0
    db 9, 119, 3, 0
    db 4, 120, 0, 0
    db 10, 121, 2, 0
    db 10, 122, 2, 1
    db 8, 123, 3, 1
    db 4, 124, 2, 1
    db 1, 125, 3, 0
    db 6, 126, 0, 0
    db 7, 127, 3, 0
    db 2, 128, 3, 0
    db 1, 129, 3, 1
    db 11, 130, 2, 1
    db 6, 131, 0, 1
    db 2, 132, 3, 0
    db 9, 133, 2, 1
    db 3, 134, 2, 0
    db 13, 135, 2, 0
    db 0, 136, 2, 1
    db 7, 137, 2, 0
    db 2, 138, 3, 0
    db 12, 139, 3, 1
    db 13, 140, 2, 0
    db 14, 141, 2, 1
    db 14, 142, 3, 0
    db 0, 143, 2, 1
    db 4, 144, 2, 0
    db 12, 145, 3, 1
    db 0, 146, 2, 0
    db 11, 147, 2, 0
    db 10, 148, 2, 0
    db 9, 149, 3, 1
    db 12, 150, 3, 1
    db 10, 151, 0, 1
    db 8, 152, 3, 1
    db 10, 153, 2, 1
    db 5, 154, 2, 1
    db 1, 155, 3, 0
    db 1, 156, 2, 0
    db 14, 157, 2, 1
    db 10, 158, 2, 1
    db 12, 159, 2, 0
    db 1, 160, 2, 1
    db 0, 161, 2, 0
    db 9, 162, 3, 1
    db 6, 163, 2, 0
    db 7, 164, 3, 1
    db 7, 165, 2, 0
    db 4, 166, 0, 0
    db 8, 167, 3, 0
    db 9, 168, 3, 1
    db 6, 169, 3, 1
    db 12, 170, 3, 1
    db 3, 171, 0, 1
    db 5, 172, 3, 0
    db 3, 173, 3, 0
    db 4, 174, 3, 1
    db 1, 175, 2, 1
    db 8, 176, 3, 1
    db 11, 177, 3, 0
    db 13, 178, 3, 0
    db 11, 179, 2, 1
    db 2, 180, 3, 1
    db 14, 181, 3, 0
    db 1, 182, 2, 0
    db 13, 183, 2, 0
    db 11, 184, 2, 0
    db 14, 185, 2, 1
    db 13, 186, 3, 1
    db 4, 187, 0, 1
    db 8, 188, 3, 1
    db 10, 189, 3, 0
    db 0, 190, 3, 1
    db 12, 191, 3, 1
    db 14, 192, 2, 1
    db 0, 193, 2, 1
    db 3, 194, 3, 0
    db 4, 195, 2, 1
    db 13, 196, 2, 1
    db 7, 197, 2, 1
    db 1, 198, 2, 0
    db 14, 199, 2, 1
    db 3, 200, 3, 0
    db 14, 201, 2, 1
    db 13, 202, 3, 0
    db 3, 203, 3, 1
    db 11, 204, 3, 0
    db 14, 205, 2, 0
    db 0, 206, 3, 0
    db 10, 207, 3, 1
    db 4, 208, 3, 1
    db 0, 209, 3, 0
    db 7, 210, 2, 1
    db 3, 211, 2, 1
    db 14, 212, 2, 0
    db 10, 0, 4, 1
    db 9, 1, 3, 0
    db 8, 2, 3, 0
    db 11, 3, 0, 0
    db 12, 4, 3, 0
    db 1, 5, 4, 1
    db 13, 6, 3, 1
    db 10, 7, 4, 1
    db 11, 8, 3, 1
    db 0, 9, 3, 1
    db 1, 10, 4, 0
    db 10, 11, 4, 0
    db 6, 12, 3, 0
    db 10, 13, 3, 1
    db 7, 14, 4, 1
    db 1, 15, 3, 1
    db 5, 16, 3, 0
    db 4, 17, 4, 0
    db 7, 18, 4, 0
    db 0, 19, 3, 1
    db 14, 20, 4, 1
    db 14, 21, 3, 1
    db 9, 22, 4, 0
    db 0, 23, 3, 0
    db 12, 24, 4, 0
    db 14, 25, 0, 0
    db 1, 26, 4, 1
    db 2, 27, 3, 1
    db 6, 28, 4, 0
    db 12, 29, 3, 0
    db 0, 30, 4, 0
    db 4, 31, 3, 1
    db 7, 32, 4, 1
    db 10, 33, 3, 0
    db 1, 34, 3, 0
    db 11, 35, 3, 1
    db 4, 36, 4, 1
    db 14, 37, 3, 1
    db 7, 38, 4, 1
    db 3, 39, 0, 0
    db 0, 40, 4, 1
    db 10, 41, 0, 1
    db 8, 42, 4, 1
    db 3, 43, 4, 0
    db 7, 44, 4, 0
    db 10, 45, 4, 0
    db 4, 46, 3, 1
    db 11, 47, 0, 1
    db 12, 48, 4, 0
    db 9, 49, 3, 0
    db 13, 50, 3, 0
    db 11, 51, 4, 0
    db 11, 52, 4, 1
    db 8, 53, 3, 0
    db 6, 54, 4, 0
    db 2, 55, 3, 0
    db 9, 56, 4, 0
    db 6, 57, 3, 1
    db 4, 58, 4, 0
    db 7, 59, 4, 0
    db 3, 60, 3, 0
    db 12, 61, 4, 0
    db 6, 62, 3, 1
    db 1, 63, 3, 0
    db 6, 64, 3, 0
    db 12, 65, 4, 0
    db 2, 66, 3, 0
    db 0, 67, 3, 1
    db 14, 68, 4, 1
    db 13, 69, 4, 1
    db 12, 70, 4, 1
    db 7, 71, 3, 1
    db 3, 72, 3, 1
    db 3, 73, 3, 1
    db 6, 74, 3, 1
    db 12, 75, 4, 1
    db 11, 76, 4, 1
    db 14, 77, 0, 1
    db 9, 78, 4, 1
    db 12, 79, 3, 1
    db 8, 80, 3, 0
    db 14, 81, 4, 0
    db 14, 82, 4, 0
    db 12, 83, 3, 1
    db 3, 84, 3, 1
    db 13, 85, 3, 1
    db 14, 86, 3, 1
    db 9, 87, 3, 1
    db 5, 88, 3, 0
    db 10, 89, 4, 0
    db 6, 90, 4, 0
    db 6, 91, 3, 1
    db 11, 92, 4, 1
    db 0, 93, 0, 1
    db 3, 94, 4, 0
    db 9, 95, 0, 0
    db 12, 96, 3, 0
    db 0, 97, 4, 0
    db 7, 98, 0, 1
    db 2, 99, 0, 0
    db 5, 100, 4, 0
    db 10, 101, 3, 1
    db 11, 102, 3, 0
    db 1, 103, 3, 0
    db 1, 104, 4, 0
    db 11, 105, 4, 0
    db 11, 106, 4, 1
    db 9, 107, 4, 1
    db 6, 108, 4, 1
    db 1, 109, 3, 1
    db 8, 110, 4, 0
    db 13, 111, 4, 1
    db 3, 112, 4, 0
    db 10, 113, 4, 1
    db 4, 114, 4, 1
    db 6, 115, 4, 0
    db 4, 116, 3, 1
    db 13, 117, 3, 1
    db 8, 118, 0, 1
    db 5, 119, 3, 1
    db 8, 120, 4, 1
    db 13, 121, 4, 0
    db 9, 122, 4, 0
    db 14, 123, 4, 0
    db 7, 124, 4, 0
    db 10, 125, 4, 0
    db 5, 126, 4, 0
    db 12, 127, 4, 0
    db 9, 128, 4, 0
    db 3, 129, 3, 0
    db 4, 130, 3, 1
    db 12, 131, 3, 1
    db 8, 132, 3, 1
    db 4, 133, 3, 1
    db 2, 134, 3, 0
    db 13, 135, 3, 0
    db 4, 136, 0, 0
    db 2, 137, 4, 1
    db 8, 138, 4, 0
    db 9, 139, 3, 1
    db 9, 140, 4, 1
    db 4, 141, 3, 1
    db 1, 142, 4, 0
    db 12, 143, 3, 1
    db 13, 144, 4, 1
    db 10, 145, 3, 0
    db 2, 146, 3, 0
    db 8, 147, 3, 0
    db 6, 148, 3, 1
    db 0, 149, 3, 0
    db 0, 150, 3, 1
    db 6, 151, 4, 1
    db 11, 152, 3, 1
    db 9, 153, 4, 1
    db 12, 154, 3, 1
    db 7, 155, 4, 0
    db 0, 156, 4, 1
    db 14, 157, 3, 1
    db 0, 158, 4, 1
    db 3, 159, 4, 0
    db 5, 160, 3, 0
    db 13, 161, 4, 1
    db 3, 162, 3, 1
    db 2, 163, 3, 1
    db 9, 164, 3, 1
    db 6, 165, 3, 1
    db 1, 166, 4, 1
    db 2, 167, 3, 1
    db 0, 168, 3, 1
    db 2, 169, 3, 0
    db 1, 170, 4, 0
    db 10, 171, 4, 1
    db 12, 172, 3, 1
    db 4, 173, 0, 0
    db 6, 174, 3, 0
    db 8, 175, 4, 1
    db 0, 176, 0, 0
    db 13, 177, 3, 0
    db 6, 178, 4, 0
    db 6, 179, 4, 0
    db 10, 180, 3, 1
    db 13, 181, 3, 1
    db 3, 182, 3, 0
    db 7, 183, 3, 0
    db 6, 184, 3, 1
    db 3, 185, 4, 1
    db 4, 186, 3, 1
    db 6, 187, 0, 1
    db 8, 188, 3, 0
    db 0, 189, 4, 1
    db 11, 190, 4, 0
    db 13, 191, 3, 0
    db 4, 192, 4, 0
    db 9, 193, 3, 1
    db 0, 194, 4, 1
    db 7, 195, 3, 0
    db 3, 196, 0, 0
    db 14, 197, 4, 1
    db 14, 198, 3, 0
    db 2, 199, 4, 1
    db 2, 200, 3, 1
    db 14, 201, 3, 0
    db 7, 202, 4, 1
    db 10, 203, 4, 1
    db 14, 204, 3, 1
    db 1, 205, 4, 1
    db 1, 206, 3, 1
    db 1, 207, 4, 1
    db 7, 208, 3, 1
    db 5, 209, 3, 0
    db 9, 210, 3, 0
    db 2, 211, 3, 1
    db 11, 212, 4, 1
NCASE equ 639
fin:
    xor ax, ax
    mov ds, ax
    mov ss, ax
    mov esp, 0x7E00
    lidt [cs:ridt3]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp dword 0x08:dback
ridt3: dw 0x3FF
    dd 0
BITS 32
dback:
    mov ax, 0x10
    mov ss, ax
    mov esp, 0x30000
    mov ds, ax
    mov es, ax

    mov al, 1
    out STATUS_PORT, al
    hlt
