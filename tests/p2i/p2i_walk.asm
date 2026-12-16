; p2i_walk.asm (P2i Lab): page walks and the Accessed and Dirty bits they set in memory.
;
; The i486 sets a page entry's Accessed bit when a walk uses it, and the table entry's Dirty bit when
; the access is a write; an entry whose bits are already set is left alone. The Fast core's shorter
; walk (walkq) writes only the entries with a bit to set. This program checks the entries in memory
; after each access, for every combination of the bits before it:
;   part 1: 8 accesses (load, store, read-modify-write, loads and stores across two pages, REP STOSD,
;           REP MOVSD, PUSH) x directory Accessed x table Accessed x table Dirty, after a CR3 reload;
;   part 2: a load, then a store without a flush between them: the store's own walk sets Dirty;
;   part 3: INVLPG, then a load: one page's entry is walked again, its neighbour's is not;
;   part 4: faults: an absent table entry (read, write), an absent directory entry, a read-only page
;           written with CR0.WP set: the error code, CR2, the table entry unchanged; the handler
;           repairs the entry, the access runs again and sets the bits;
;   part 5: a call into a page whose bits are clear: the fetch's walk sets Accessed, not Dirty.
; Port E4: the number of checks; after a failure: the case, the entry found, the entry expected.
; Status port E0: 01 pass, FF fail.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
PD          equ 0x00000000              ; CR3 = 0
PT1         equ 0x00002000              ; the table of linear 00400000-007FFFFF
PT2         equ 0x00003000              ;                     00800000-00BFFFFF
L1          equ 0x00400000
L2          equ 0x00800000
FR          equ 0x00030000              ; data frames 30000-33FFF
CFR         equ 0x00038000              ; the called function's frame
P_A         equ 0x20
P_D         equ 0x40
CODEB       equ 0x00010000              ; this program's base

start:
    mov esp, 0x0004F000
    cld
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov dword [CODEB + checks], 0
    mov edi, PT1                        ; both tables empty
    xor eax, eax
    mov ecx, 2048
    rep stosd
    mov edi, FR                         ; the data
    mov eax, 0x10203040
    mov ecx, 4096
.fill:
    stosd
    add eax, 0x01010107
    loop .fill

; ---------------------------------------------------------------- part 1
    xor ebx, ebx                        ; case number: access * 8 + directory A * 4 + table A * 2 + table D
p1_next:
    mov eax, PT1 + 7                    ; the directory entry
    test bl, 4
    jz .a
    or eax, P_A
.a: mov [PD + 4], eax
    mov eax, FR + 7                     ; two table entries: pages 2n and 2n + 1 of table 1
    test bl, 2
    jz .b
    or eax, P_A
.b: test bl, 1
    jz .c
    or eax, P_D
.c: mov esi, ebx
    shl esi, 1                          ; page 2n
    mov [PT1 + esi * 4], eax
    add eax, 0x1000
    mov [PT1 + esi * 4 + 4], eax
    mov [CODEB + was], eax
    mov eax, cr3
    mov cr3, eax
    mov edi, esi
    shl edi, 12
    add edi, L1                         ; its linear address
    mov eax, ebx
    shr eax, 3
    mov edx, [CODEB + p1_tab + eax * 4]
    mov ecx, [CODEB + p1_want + eax * 4]
    push ecx
    push ebx
    push esi
    call edx
    pop esi
    pop ebx
    pop ecx                             ; the bits each page must have gained
    mov eax, [PD + 4]
    mov edx, PT1 + 7 + P_A
    call same
    mov eax, [PT1 + esi * 4]
    mov edx, [CODEB + was]
    sub edx, 0x1000
    movzx ebp, cl
    or edx, ebp
    call same
    mov eax, [PT1 + esi * 4 + 4]
    mov edx, [CODEB + was]
    movzx ebp, ch
    or edx, ebp
    call same
    inc ebx
    cmp ebx, 64
    jb near p1_next

; ---------------------------------------------------------------- part 2
    mov ebx, 100
    mov dword [PD + 8], PT2 + 7
    mov dword [PT2], FR + 7
    mov eax, cr3
    mov cr3, eax
    mov eax, [L2 + 0x10]
    mov eax, [PT2]
    mov edx, FR + 7 + P_A
    call same
    inc ebx
    mov dword [L2 + 0x10], 0x12345678
    mov eax, [PT2]
    mov edx, FR + 7 + P_A + P_D
    call same
    inc ebx
    mov eax, [FR + 0x10]
    mov edx, 0x12345678
    call same

; ---------------------------------------------------------------- part 3
    mov ebx, 110
    mov dword [PT2 + 4], FR + 0x1000 + 7
    mov eax, [L2 + 0x1020]              ; both pages are in the TLB now
    mov eax, [L2 + 0x20]
    mov dword [PT2], FR + 7             ; bits cleared in memory, both
    mov dword [PT2 + 4], FR + 0x1000 + 7
    invlpg [L2 + 0x1FF0]
    mov eax, [L2 + 0x1020]
    mov eax, [PT2 + 4]
    mov edx, FR + 0x1000 + 7 + P_A
    call same

; ---------------------------------------------------------------- part 4
    mov ebx, 120                        ; an absent table entry, read
    mov dword [PT2 + 8], FR + 0x2000 + 6
    mov dword [CODEB + fix_at], PT2 + 8
    mov dword [CODEB + fix_to], FR + 0x2000 + 7
    mov eax, [L2 + 0x2044]
    call pf_seen
    dd 0, L2 + 0x2044, FR + 0x2000 + 6, FR + 0x2000 + 7 + P_A
    mov ebx, 125                        ; written
    mov dword [PT2 + 12], FR + 0x3000 + 6
    mov dword [CODEB + fix_at], PT2 + 12
    mov dword [CODEB + fix_to], FR + 0x3000 + 7
    mov dword [L2 + 0x3044], 0x55AA55AA
    call pf_seen
    dd 2, L2 + 0x3044, FR + 0x3000 + 6, FR + 0x3000 + 7 + P_A + P_D
    mov ebx, 130                        ; an absent directory entry
    mov dword [PT2 + 16], FR + 0x1000 + 7
    mov dword [PD + 8], PT2 + 6
    mov eax, cr3
    mov cr3, eax
    mov dword [CODEB + fix_at], PD + 8
    mov dword [CODEB + fix_to], PT2 + 7
    mov eax, [L2 + 0x4048]
    call pf_seen
    dd 0, L2 + 0x4048, PT2 + 6, PT2 + 7 + P_A
    mov ebx, 135                        ; a read-only page written, CR0.WP set
    mov eax, cr0
    or eax, 0x00010000
    mov cr0, eax
    mov dword [PT2 + 20], FR + 0x1000 + 5
    mov dword [CODEB + fix_at], PT2 + 20
    mov dword [CODEB + fix_to], FR + 0x1000 + 7
    mov dword [L2 + 0x5050], 0x0BADF00D
    call pf_seen
    dd 3, L2 + 0x5050, FR + 0x1000 + 5, FR + 0x1000 + 7 + P_A + P_D

; ---------------------------------------------------------------- part 5
    mov ebx, 140
    mov esi, CODEB + func
    mov edi, CFR + 0x340
    mov ecx, func_end - func
    rep movsb
    mov dword [PT2 + 0x40], CFR + 7     ; linear L2 + 10000
    mov dword [PT2 + 0x44], CFR + 7     ; and the next page (the fetch may go on into it)
    mov dword [PD + 8], PT2 + 7
    mov eax, cr3
    mov cr3, eax
    mov ecx, 0x1111
    mov eax, L2 + 0x10340 - CODEB
    call eax
    mov eax, ecx
    mov edx, 0x1112
    call same
    inc ebx
    mov eax, [PT2 + 0x40]
    mov edx, CFR + 7 + P_A
    call same
    inc ebx
    mov eax, [PD + 8]
    mov edx, PT2 + 7 + P_A
    call same

    mov eax, [CODEB + checks]
    out DATA_PORT, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

func:
    inc ecx
    ret
func_end:

; EAX must be EDX (case EBX)
same:
    inc dword [CODEB + checks]
    cmp eax, edx
    je .ok
    push edx
    push eax
    mov eax, ebx
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    pop eax
    out DATA_PORT, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt
.ok:
    ret

; after a faulting access: one fault, its error code, CR2, the entry the handler found; the entry now.
; The four values follow the call.
pf_seen:
    pop esi
    add esi, CODEB
    mov eax, [CODEB + pf_n]
    mov edx, 1
    call same
    mov dword [CODEB + pf_n], 0
    inc ebx
    mov eax, [CODEB + pf_code]
    mov edx, [esi]
    call same
    inc ebx
    mov eax, [CODEB + pf_cr2]
    mov edx, [esi + 4]
    call same
    inc ebx
    mov eax, [CODEB + pf_entry]
    mov edx, [esi + 8]
    call same
    inc ebx
    mov eax, [CODEB + fix_at]
    mov eax, [eax]
    mov edx, [esi + 12]
    call same
    add esi, 16 - CODEB
    jmp esi

; page fault: note what it says, repair the entry, run the access again
pf:
    push eax
    push edx
    inc dword [CODEB + pf_n]
    mov eax, [esp + 8]
    mov [CODEB + pf_code], eax
    mov eax, cr2
    mov [CODEB + pf_cr2], eax
    mov edx, [CODEB + fix_at]
    mov eax, [edx]
    mov [CODEB + pf_entry], eax
    mov eax, [CODEB + fix_to]
    mov [edx], eax
    mov eax, cr3
    mov cr3, eax
    pop edx
    pop eax
    add esp, 4
    iretd

; part 1's accesses: EDI = the first page's linear address
a_load:  mov eax, [edi + 0x100]
         ret
a_store: mov [edi + 0x104], ebx
         ret
a_rmw:   add dword [edi + 0x108], 0x11
         ret
a_loadx: mov eax, [edi + 0xFFE]
         ret
a_storx: mov [edi + 0xFFD], ebx
         ret
a_stos:  lea edi, [edi + 0xFF8]
         mov ecx, 4
         mov eax, ebx
         rep stosd
         ret
a_movs:  lea esi, [edi + 0x200]
         lea edi, [edi + 0x1200]
         mov ecx, 3
         rep movsd
         ret
a_push:  mov edx, esp
         lea esp, [edi + 0x1004]
         push eax
         push ebx
         mov esp, edx
         ret

align 4
p1_tab:  dd a_load, a_store, a_rmw, a_loadx, a_storx, a_stos, a_movs, a_push
; the bits gained: first page, second page
p1_want: db P_A, 0, 0, 0
         db P_A + P_D, 0, 0, 0
         db P_A + P_D, 0, 0, 0
         db P_A, P_A, 0, 0
         db P_A + P_D, P_A + P_D, 0, 0
         db P_A + P_D, P_A + P_D, 0, 0
         db P_A, P_A + P_D, 0, 0
         db P_A + P_D, P_A + P_D, 0, 0
was      dd 0
checks   dd 0
pf_n     dd 0
pf_code  dd 0
pf_cr2   dd 0
pf_entry dd 0
fix_at   dd 0
fix_to   dd 0
idtr     dw 15 * 8 - 1
         dd CODEB + idt
gdtr     dw 3 * 8 - 1
         dd CODEB + gdt
align 8
gdt      dq 0
         dw 0xFFFF, 0, 0x9B01, 0x00CF   ; 08h: this code, base 10000h
         dw 0xFFFF, 0, 0x9300, 0x00CF   ; 10h: data, flat
idt      times 14 dq 0
         dw pf, CSEL, 0x8E00, 0
CSEL     equ 0x08
