; P2i Lab (r1 ldsles, TAG LDSLES): LDS / LES in protected mode (the 386 routine, which the
; change must keep) and in V86 mode (the decoder's real-mode lane: the new copies), with paging.
; Compare the words sent to port E4 between base7 and the changed core (tests/p2i/e4_diff.sh):
; they must be the same.
;
; Part 1, 16-bit protected mode, CPL 0: LDS / LES with a data selector (descriptor base: the
; word at DS:0 / ES:0 is the segment's signature), a null selector, an execute-only code
; selector (#GP(40h)), a selector past the GDT limit (#GP(F8h)), a not-present segment
; (#NP(48h)), an LDT selector without an LDT (#GP(3Ch)), RPL 3 on a DPL 0 segment (#GP(50h)),
; 32-bit operands, the mod = 11 form (#UD).
; Part 2, V86 mode (IOPL 3; the TSS I/O bitmap opens ports 00h-FFh): LDS / LES with 16- and
; 32-bit operands and addressing, SS-based forms, a segment override, the segment end FFFFh
; (#GP(0) / #SS(0) with the V86 frame), mod = 11 and LOCK (#UD), and page faults: a pointer
; whose selector word lies on a not-present page (#PF on the second read: CR2, error code 4,
; the frame's EIP is the LDS, its destination and DS / ES unchanged), its 32-bit form, a
; pointer on that page (#PF on the first read), an offset across the page boundary; the
; handler maps the page and the instruction restarts (or, for one case, is skipped).
; Words: a case reports 50000000h | n (protected) or 56000000h | n (V86), then its registers,
; DS | ES << 16 and the words at DS:0 | ES:0 << 16; a fault handler reports FA000000h | vector,
; the error code, saved EIP - instruction address (0), saved CS | VM << 16, CR2 (#PF) or 0,
; ESI, EDI and the interrupted DS | ES << 16. At the end 01 goes to port E0.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

SEL_CODE16  equ 0x08
SEL_DATA16  equ 0x10
SEL_STACK0  equ 0x18
SEL_TSS     equ 0x20
SEL_FLAT    equ 0x28
SEL_DA      equ 0x30            ; data, base 60000h
SEL_DB      equ 0x38            ; data, base 61000h, limit 0FFFh
SEL_XO      equ 0x40            ; code, execute only
SEL_NP      equ 0x48            ; data, not present
SEL_D0      equ 0x50            ; data, base 62000h (used with RPL 3)

STACK0_TOP  equ 0x0FF0
PD_BASE     equ 0x20000
PT_BASE     equ 0x21000
GSEG        equ 0x3000          ; V86 DS / ES / FS / GS
GSS         equ 0x2C00          ; V86 SS
GSP         equ 0x3FF0
PF_PTE      equ PT_BASE + 0x35 * 4
PF_PAGE     equ 0x35000         ; V86 DS offset 5000h-5FFFh

    jmp start

align 16
case_no     dw 0
            dw 0
cur_ins     dd 0
skip        dd 0
pf_fix      db 0                ; #PF: 1 map the page and restart, else map and skip
            db 0, 0, 0

; protected-mode pointers (offset, selector)
pm_p1       dw 0x1234, SEL_DA
pm_p2       dw 0x2345, SEL_DB
pm_p3       dw 0x3456, 0
pm_p4       dw 0x4567, SEL_XO
pm_p5       dw 0x5678, 0x00F8
pm_p6       dw 0x6789, SEL_NP
pm_p7       dd 0x89ABCDEF
            dw SEL_DA
pm_p8       dd 0x12345678
            dw SEL_DB | 4       ; TI = 1, no LDT
pm_p9       dw 0x789A, SEL_D0 | 3
pm_p10      dd 0xFEDCBA98
            dw SEL_DB

start:
    cli
    mov eax, 0x0DEADBE0             ; (gen_p2i_dr.py) an execution breakpoint armed at an address that is never reached
    mov dr0, eax
    mov eax, 0x00000001
    mov dr7, eax
    mov eax, dr7                    ; (it must be armed: the second word on port E4)
    test al, 1
    jnz short .dr_armed
    mov al, 0xEE
    out STATUS_PORT, al
.dr_armed:
    cld
    mov ax, cs
    mov ds, ax
    ; signatures: the V86 pool selectors 5000h + 10h * j (word 0 = A000h + j), the
    ; protected-mode data segments, the V86 data segment
    mov cx, 16
    mov bx, 0x5000
    mov dx, 0xA000
.pool:
    mov es, bx
    mov [es:0], dx
    add bx, 0x10
    inc dx
    loop .pool
    mov ax, 0x6000
    mov es, ax
    mov word [es:0], 0x6060
    mov ax, 0x6100
    mov es, ax
    mov word [es:0], 0x6161
    mov ax, 0x6200
    mov es, ax
    mov word [es:0], 0x6262
    mov ax, GSEG
    mov es, ax
    mov word [es:0], 0x3030

    lgdt [gdt_desc]
    lidt [idt_desc]
    mov eax, cr0
    or eax, 1
    mov cr0, eax
    jmp SEL_CODE16:pm_entry

pm_entry:
    mov ax, SEL_DATA16
    mov ds, ax
    mov ax, SEL_STACK0
    mov ss, ax
    mov sp, STACK0_TOP
    mov ax, SEL_FLAT
    mov es, ax
    mov fs, ax
    ; page directory and table at 20000h / 21000h: 0-7FFFFh identity, user, writable
    mov edi, PD_BASE
    xor eax, eax
    mov ecx, 2048
    a32 rep stosd
    mov dword [fs:dword PD_BASE], PT_BASE | 7
    mov edi, PT_BASE
    mov eax, 7
    mov cx, 128
.pt:
    mov [fs:edi], eax
    add eax, 0x1000
    add edi, 4
    loop .pt
    mov eax, PD_BASE
    mov cr3, eax
    mov eax, cr0
    or eax, 0x80000000
    mov cr0, eax
    jmp short .paged
.paged:
    mov ax, SEL_DATA16
    mov es, ax
    mov ax, SEL_TSS
    ltr ax

; ---------------------------------------------------------------------------------------
; Part 1: protected mode (the 386 routines 0BB / 0C2 and their protected-mode tails)
; ---------------------------------------------------------------------------------------
%macro PMPRO 2                  ; case number, instruction label (label_end follows it)
    mov word [case_no], %1
    mov dword [cur_ins], %2
    mov dword [skip], %2_end - %2
    mov esi, 0xC5C50000 | %1
    mov edi, 0xC4C40000 | %1
%endmacro
%macro PMREP 2                  ; case number, signature source: 0 none, 1 DS:0, 2 ES:0
    mov dx, DATA_PORT
    mov eax, 0x50000000 | %1
    out dx, eax
    mov eax, esi
    out dx, eax
    mov eax, edi
    out dx, eax
    mov ax, es
    shl eax, 16
    mov ax, ds
    out dx, eax
%if %2 == 1
    movzx eax, word [ds:0]
%elif %2 == 2
    movzx eax, word [es:0]
%else
    xor eax, eax
%endif
    out dx, eax
    mov ax, SEL_DATA16
    mov ds, ax
    mov es, ax
%endmacro

    PMPRO 1, p1
p1: lds si, [pm_p1]
p1_end:
    PMREP 1, 1
    PMPRO 2, p2
p2: les di, [pm_p2]
p2_end:
    PMREP 2, 2
    PMPRO 3, p3
p3: lds si, [pm_p3]             ; null selector: allowed
p3_end:
    PMREP 3, 0
    PMPRO 4, p4
p4: les di, [pm_p4]             ; execute-only code: #GP(40h)
p4_end:
    PMREP 4, 0
    PMPRO 5, p5
p5: lds si, [pm_p5]             ; past the GDT limit: #GP(F8h)
p5_end:
    PMREP 5, 0
    PMPRO 6, p6
p6: les di, [pm_p6]             ; not present: #NP(48h)
p6_end:
    PMREP 6, 0
    PMPRO 7, p7
p7: lds esi, [pm_p7]
p7_end:
    PMREP 7, 1
    PMPRO 8, p8
p8: les edi, [pm_p8]            ; LDT selector, LDTR null: #GP(3Ch)
p8_end:
    PMREP 8, 0
    PMPRO 9, p9
p9: lds si, [pm_p9]             ; RPL 3 > DPL 0: #GP(50h)
p9_end:
    PMREP 9, 0
    PMPRO 10, p10
p10: db 0xC4, 0xC0              ; les ax, ax: #UD
p10_end:
    PMREP 10, 0
    PMPRO 11, p11
p11: les edi, [pm_p10]
p11_end:
    PMREP 11, 2
    PMPRO 12, p12
    mov bx, pm_p1 - 4
p12: lds si, [bx+4]             ; a ModR/M form with a base register
p12_end:
    PMREP 12, 1

; ---------------------------------------------------------------------------------------
; Part 2: V86 mode
; ---------------------------------------------------------------------------------------
    push dword GSEG             ; GS
    push dword GSEG             ; FS
    push dword GSEG             ; DS
    push dword GSEG             ; ES
    push dword GSS              ; SS
    push dword GSP              ; ESP
    push dword 0x00023002       ; VM = 1, IOPL = 3, IF = 0
    push dword 0x1000           ; CS
    push dword v86_entry        ; EIP
    iretd

%macro VPRO 2                   ; case number, instruction label
    mov word [cs:case_no], %1
    mov dword [cs:cur_ins], %2
    mov dword [cs:skip], %2_end - %2
    mov byte [cs:pf_fix], 0
    mov ax, GSEG
    mov ds, ax
    mov es, ax
    mov esi, 0x56560000 | %1
    mov edi, 0x57570000 | %1
    mov ebx, 0x58580000 | %1
%endmacro
%macro VREP 1
    mov dx, DATA_PORT
    mov eax, 0x56000000 | %1
    out dx, eax
    mov eax, esi
    out dx, eax
    mov eax, edi
    out dx, eax
    mov eax, ebx
    out dx, eax
    mov ax, es
    shl eax, 16
    mov ax, ds
    out dx, eax
    mov ax, [es:0]
    shl eax, 16
    mov ax, [ds:0]
    out dx, eax
%endmacro

v86_entry:
    VPRO 21, v21
    mov word [0x1000], 0x1111
    mov word [0x1002], 0x5010
v21: lds si, [0x1000]
v21_end:
    VREP 21
    VPRO 22, v22
    mov word [0x1010], 0x2222
    mov word [0x1012], 0x5020
v22: les di, [0x1010]
v22_end:
    VREP 22
    VPRO 23, v23
    mov dword [0x1020], 0x33333333
    mov word [0x1024], 0x5030
v23: lds esi, [0x1020]
v23_end:
    VREP 23
    VPRO 24, v24
    mov dword [0x1030], 0x44444444
    mov word [0x1034], 0x5040
v24: les edi, [0x1030]
v24_end:
    VREP 24
    VPRO 25, v25
    mov word [0x1040], 0x5555
    mov word [0x1042], 0x5050
    mov eax, 0x1000
    mov ecx, 0x20
v25: lds bx, [eax+ecx*2]
v25_end:
    VREP 25
    VPRO 26, v26
    mov word [ss:GSP + 8], 0x6666
    mov word [ss:GSP + 10], 0x5060
v26: les si, [esp+8]
v26_end:
    VREP 26
    VPRO 27, v27
    mov word [ss:0x2010], 0x7777
    mov word [ss:0x2012], 0x5070
    mov bp, 0x2000
v27: lds di, [bp+0x10]
v27_end:
    VREP 27
    VPRO 28, v28
    mov word [fs:0x1060], 0x8888
    mov word [fs:0x1062], 0x5080
    mov bx, 0x1000
    mov si, 0x0060
v28: les bx, [fs:bx+si]
v28_end:
    VREP 28
    VPRO 29, v29
    mov word [0xFFFE], 0x9999
v29: lds si, [0xFFFE]           ; selector at 10000h: #GP(0)
v29_end:
    VREP 29
    VPRO 30, v30
    mov byte [ss:0xFFFD], 0xAA
    mov byte [ss:0xFFFE], 0xAA
    mov byte [ss:0xFFFF], 0x90
    mov bp, 0xFFFD
v30: les di, [bp+0]             ; selector across FFFFh: #SS(0)
v30_end:
    VREP 30
    VPRO 31, v31
    mov dword [0xFFFA], 0xBBBBBBBB
    mov word [0xFFFE], 0x50A0
v31: lds esi, [0xFFFA]          ; selector at FFFEh: no fault
v31_end:
    VREP 31
    VPRO 32, v32
    mov dword [0xFFFC], 0xCCCCCCCC
v32: les edi, [0xFFFC]          ; selector at 10000h: #GP(0)
v32_end:
    VREP 32
    VPRO 33, v33
v33: db 0xC5, 0xC3              ; lds ax, bx: #UD
v33_end:
    VREP 33
    VPRO 34, v34
    mov word [0x1080], 0xDDDD
    mov word [0x1082], 0x50B0
v34: db 0xF0                    ; LOCK LDS SI, [1080h]: #UD
    lds si, [0x1080]
v34_end:
    VREP 34

    ; page faults: page 35000h (DS offsets 5000h-5FFFh) is unmapped by INT 41h first
    VPRO 35, v35
    mov word [0x4FFE], 0x1357
    mov word [0x5000], 0x50C0
    int 0x41
    mov byte [cs:pf_fix], 1
v35: lds si, [0x4FFE]           ; selector on the missing page: #PF, CR2 35000h, restart
v35_end:
    VREP 35
    VPRO 36, v36
    mov word [0x5010], 0x2468
    mov word [0x5012], 0x50D0
    int 0x41
    mov byte [cs:pf_fix], 1
v36: les di, [0x5010]           ; offset on the missing page: #PF, CR2 35010h, restart
v36_end:
    VREP 36
    VPRO 37, v37
    mov dword [0x4FFC], 0x13572468
    mov word [0x5000], 0x50E0
    int 0x41
    mov byte [cs:pf_fix], 1
v37: lds esi, [0x4FFC]          ; 32-bit: selector on the missing page, restart
v37_end:
    VREP 37
    VPRO 38, v38
    mov byte [0x4FFF], 0x11
    mov byte [0x5000], 0x22
    mov word [0x5001], 0x50F0
    int 0x41
    mov byte [cs:pf_fix], 1
v38: les di, [0x4FFF]           ; offset across the page boundary, restart
v38_end:
    VREP 38
    VPRO 39, v39
    mov word [0x4FFE], 0x3579
    mov word [0x5000], 0x5010
    int 0x41
    mov byte [cs:pf_fix], 2
v39: les di, [0x4FFE]           ; #PF, page mapped, instruction skipped: nothing changed
v39_end:
    VREP 39
    VPRO 40, v40
    mov word [0x2000], 0x4680
    mov word [0x2002], 0x5020
    mov ax, 0x5030
    mov es, ax
    mov word [es:0x0100], 0x1234
    mov ax, GSEG
    mov es, ax
v40: lds si, [0x2000]           ; then an access through the new DS:SI and ES
v40_end:
    mov ax, [si]
    mov bx, ax
    VREP 40
    int 0x42                    ; end

; ---------------------------------------------------------------------------------------
; Handlers (16-bit code, 386 interrupt gates: 32-bit frames)
; ---------------------------------------------------------------------------------------
h_ud:
    push dword 0xFFFFFFFF       ; no error code: a placeholder, so all frames match
    push word 6
    jmp short h_common
h_np:
    push word 11
    jmp short h_common
h_ss:
    push word 12
    jmp short h_common
h_gp:
    push word 13
    jmp short h_common
h_pf:
    push word 14
h_common:
    push bp
    push eax
    push dx
    push fs
    push ds
    mov bp, sp
    ; [bp+0] ds, +2 fs, +4 dx, +6 eax, +10 bp, +12 vector, +14 error code, +18 EIP, +22 CS,
    ; +26 EFLAGS, then for V86: +30 ESP, +34 SS, +38 ES, +42 DS, +46 FS, +50 GS
    mov ax, SEL_DATA16
    mov ds, ax
    mov ax, SEL_FLAT
    mov fs, ax
    mov dx, DATA_PORT
    movzx eax, word [bp + 12]
    or eax, 0xFA000000
    out dx, eax
    mov eax, [bp + 14]
    out dx, eax
    mov eax, [bp + 18]
    sub eax, [cur_ins]
    out dx, eax
    mov eax, [bp + 26]
    shr eax, 17
    and eax, 1
    shl eax, 16
    mov ax, [bp + 22]
    out dx, eax
    xor eax, eax
    cmp word [bp + 12], 14
    jne .nocr2
    mov eax, cr2
.nocr2:
    out dx, eax
    mov eax, esi
    out dx, eax
    mov eax, edi
    out dx, eax
    test dword [bp + 26], 0x00020000
    jz .pmsegs
    mov ax, [bp + 38]           ; V86: the frame's ES and DS
    shl eax, 16
    mov ax, [bp + 42]
    jmp short .segs
.pmsegs:
    mov ax, es                  ; protected mode: ES as interrupted, DS saved above
    shl eax, 16
    mov ax, [bp + 0]
.segs:
    out dx, eax
    cmp word [bp + 12], 14
    jne .skip
    or dword [fs:dword PF_PTE], 1
    invlpg [fs:dword PF_PAGE]
    cmp byte [pf_fix], 1
    je .done                    ; restart the instruction
.skip:
    mov eax, [skip]
    add [bp + 18], eax
.done:
    pop ds
    pop fs
    pop dx
    pop eax
    pop bp
    add sp, 6                   ; vector and error code
    iretd

h_unmap:                        ; INT 41h from V86: page 35000h not present
    push ax
    mov ax, SEL_FLAT
    mov fs, ax                  ; (IRETD reloads the V86 FS from the frame)
    and dword [fs:dword PF_PTE], 0xFFFFFFFE
    invlpg [fs:dword PF_PAGE]
    pop ax
    iretd

h_exit:                         ; INT 42h from V86: the end
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp h_exit

; ---------------------------------------------------------------------------------------
align 8
gdt:
    dq 0
    dw 0xFFFF, 0x0000           ; 08: code, base 10000h, limit FFFFh, 16-bit
    db 0x01, 0x9B, 0x00, 0x00
    dw 0xFFFF, 0x0000           ; 10: data, base 10000h
    db 0x01, 0x93, 0x00, 0x00
    dw 0x0FFF, 0x8000           ; 18: ring-0 stack, base 28000h, limit 0FFFh
    db 0x02, 0x93, 0x00, 0x00
    dw tss_end - tss - 1, tss   ; 20: 386 TSS, base 10000h + tss
    db 0x01, 0x89, 0x00, 0x00
    dw 0xFFFF, 0x0000           ; 28: flat data, 4 GB
    db 0x00, 0x93, 0xCF, 0x00
    dw 0xFFFF, 0x0000           ; 30: data, base 60000h
    db 0x06, 0x93, 0x00, 0x00
    dw 0x0FFF, 0x1000           ; 38: data, base 61000h, limit 0FFFh
    db 0x06, 0x93, 0x00, 0x00
    dw 0xFFFF, 0x0000           ; 40: code, execute only
    db 0x00, 0x98, 0x00, 0x00
    dw 0xFFFF, 0x0000           ; 48: data, not present
    db 0x06, 0x13, 0x00, 0x00
    dw 0xFFFF, 0x2000           ; 50: data, base 62000h, DPL 0
    db 0x06, 0x93, 0x00, 0x00
gdt_end:

gdt_desc:
    dw gdt_end - gdt - 1
    dd gdt + 0x00010000

%macro GATE 2                   ; handler, type (8Eh DPL 0, EEh DPL 3)
    dw %1, SEL_CODE16
    db 0, %2
    dw 0
%endmacro
align 8
idt:
    times 6 dq 0
    GATE h_ud, 0x8E             ; 6
    times 4 dq 0                ; 7-10
    GATE h_np, 0x8E             ; 11
    GATE h_ss, 0x8E             ; 12
    GATE h_gp, 0x8E             ; 13
    GATE h_pf, 0x8E             ; 14
    times (0x41 - 15) dq 0
    GATE h_unmap, 0xEE          ; 41h
    GATE h_exit, 0xEE           ; 42h
idt_end:

idt_desc:
    dw idt_end - idt - 1
    dd idt + 0x00010000

align 4
tss:
    dd 0                        ; +00 backlink
    dd STACK0_TOP               ; +04 ESP0
    dd SEL_STACK0               ; +08 SS0
    times 22 dd 0               ; +0C through +63
    dw 0                        ; +64 debug trap
    dw io_bitmap - tss          ; +66 I/O bitmap base
io_bitmap:
    times 0x20 db 0x00          ; ports 00h-FFh allowed
    db 0xFF                     ; terminator
tss_end:
