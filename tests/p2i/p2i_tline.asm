; p2i_tline.asm (P2i Lab): the branch targets that the prefetch keeps (prefetch.sv).
;
; A taken branch can start from a line that was fetched earlier, for another branch. Such a line must
; end when its bytes, its address or the right to read it change. Each case first runs a target T
; ("mov eax, imm32", then JMP ESI) three times, so that its lines are kept, changes something, jumps to
; T at once, checks EAX, and jumps to T again (a line kept too early shows there). 60 cases:
;  A  stores into T's immediate, 0 to 8 NOPs before the branch: MOV r8 / r16 / r32, XOR [m], STOSD,
;     PUSH, FSTP m32, MOV through another linear address; T at offset 0 to 15 of its line, so that the
;     immediate lies in T's line, in both, or in the next one. Branches: JMP, JZ / JNZ rel32, CALL.
;  B  a store from the line before T over T's opcode (MOV EAX <-> TEST EAX).
;  C  the store through the other linear address misses the TLB: it waits in the paging unit; also
;     with a branch to T behind it that is not taken.
;  D  T's page given another frame, then INVLPG / MOV CR3 / paging off and on.
;  E  T's page taken away: #PF with CR2 in T's line, the handler brings it back.
;  F  T in the last line of a page, its code goes on in the next page; the page's first line is kept.
;  G  a line of a supervisor page fetched at CPL 0, then a jump to it at CPL 3: #PF, error code 5.
; Port E4: the number of cases; after a failure: the case, the pass, EAX, the value expected. Status
; port E0: 01 pass, FF fail. Run it at several memory timings (+mem_latency=N +mem_beat_gap=N).
; It must fail with +p2i_spkill_break=1 (z486.sv; part D on the Fast core, part E on the 486 core), with =2 on the 486 core
; (part G), and with each +p2i_tline_break=1 to 6 (prefetch.sv) on the Fast core.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base (CS); data segments are flat
ALIAS       equ 0x00070000              ; linear 80000h + x maps the same memory as linear 10000h + x
STACK0      equ 0x0004F000
STACK3      equ 0x0004E000
SPARE       equ 0x00060000              ; the other frame of part D
%define PTE(l) (0x1000 + (((CODEB + (l - start)) >> 12) << 2))

start:
    jmp near begin

align 8
gdt:    dq 0
        dq 0x00cf9b010000ffff           ; 08h: code, base 10000h
        dq 0x00cf93000000ffff           ; 10h: data, base 0
        dq 0x00cffb010000ffff           ; 18h: code, base 10000h, DPL 3
        dq 0x00cff3000000ffff           ; 20h: data, base 0, DPL 3
tssd:   dw 0x67, (tss - start), 0x8901, 0
gdtr:   dw gdtr - gdt - 1
        dd CODEB + gdt
idtr:   dw 0x41 * 8 - 1
        dd CODEB + idt
align 4
tss:    dd 0, STACK0, 0x10
        times 22 dd 0
        dw 0, 0x68
align 8
idt:
%assign v 0
%rep 0x41
  %if v == 14
        dw pf, 0x0008, 0x8E00, 0
  %elif v == 0x20
        dw irq, 0x0008, 0x8E00, 0
  %elif v == 0x40
        dw r3back, 0x0008, 0xEE00, 0
  %else
        dw other, 0x0008, 0x8E00, 0
  %endif
  %assign v v + 1
%endrep

case_n: dd 0
pass_n: dd 0
fval:   dd 0
pf_pte: dd 0                            ; #PF: the entry to bring back (its value in pf_val); 0: go to pf_go
pf_val: dd 0
pf_go:  dd 0
pf_err: dd 0
pf_n:   dd 0

; ------------------------------------------------------------------ the macros
%assign caseno 0
%macro NEWCASE 0
  %assign caseno caseno + 1
    mov dword [CODEB + case_n], caseno
%endmacro

; GO target: run it, back at the next instruction with EAX
%macro GO 1
    mov esi, %%b
    jmp near %1
%%b:
%endmacro

; CHKEAX: EAX against EDX
%macro CHKEAX 0
    cmp eax, edx
    jne near fail
%endmacro

; SMC t_offset, nops, branch, {store}, {the new EDX}: part A
%macro SMC 5
    NEWCASE
    mov ebx, CODEB + %%t + 1
    mov edx, 0x41213141 + caseno * 0x10000
    mov [ebx], edx
    mov ebp, 4
%%p:
    mov [CODEB + pass_n], ebp
    GO %%t
    GO %%t
    GO %%t
    CHKEAX
    %5
    mov edi, ebx
    mov [CODEB + fval], edx
    fld dword [CODEB + fval]
    mov esi, %%r
    mov eax, 0x01010101
    cmp ebp, ebp
    jmp near %%go
    align 16, db 0xCC
%%go:
    %4
    times %2 nop
    %3 near %%t
    jmp near fail                       ; (a conditional branch that was not taken)
    align 16, db 0xCC
    times %1 db 0xCC
%%t:
    mov eax, strict dword 0
    jmp esi
    align 16, db 0xCC
%%r:
    mov esp, STACK0
    fninit
    CHKEAX
    GO %%t
    CHKEAX
    GO %%t
    CHKEAX
    dec ebp
    jnz near %%p
%endmacro

; NEWHI: the immediate's upper half changes (a word store, from CX)
%macro NEWHI 0
    add edx, 0x01010000
    mov ecx, edx
    shr ecx, 16
%endmacro

; OPC t_offset, nops, size: part B, a store whose last byte is T's opcode, its first bytes in the line before (T at offset 0 to size - 2)
%macro OPC 3
    NEWCASE
    mov ebp, 6
%%p:
    mov [CODEB + pass_n], ebp
    GO %%t
    GO %%t
    mov esi, %%r
    mov edx, 0x05EED000                 ; B8h: MOV EAX, imm32
    mov ecx, 0xB8CCCCCC
    test ebp, 1
    jz short %%v
    mov edx, 0x0BAD0000                 ; A9h: TEST EAX, imm32: EAX stays
    mov ecx, 0xA9CCCCCC
%%v:
  %if %3 == 2
    shr ecx, 16
  %endif
    mov eax, 0x0BAD0000
    mov ebx, CODEB + %%t - (%3 - 1)
    jmp near %%go
    align 16, db 0xCC
%%go:
  %if %3 == 2
    mov [ebx], cx
  %else
    mov [ebx], ecx
  %endif
    times %2 nop
    jmp near %%t
    align 16, db 0xCC
    times 16 + %1 db 0xCC
%%t:
    mov eax, strict dword 0x05EED000
    jmp esi
    align 16, db 0xCC
%%r:
    CHKEAX
    mov eax, 0x0BAD0000
    GO %%t
    CHKEAX
    dec ebp
    jnz near %%p
%endmacro

; INVLPG ends every kept line, which takes 128 clocks: wait for it before the lines are read again
%macro SWEEP 0
    mov ecx, 120
%%w:
    dec ecx
    jnz %%w
%endmacro

; WLK t_offset, nops: part C
%macro WLK 2
    NEWCASE
    mov ebx, CODEB + ALIAS + %%t + 1
    mov edx, 0x51525354 + caseno * 0x10000
    mov [ebx], edx                      ; the page's accessed and dirty bits are set
    mov ebp, 4
%%p:
    mov [CODEB + pass_n], ebp
    invlpg [ebx]                        ; the other linear page leaves the TLB (and every kept line ends)
    SWEEP
    GO %%t
    GO %%t
    GO %%t
    CHKEAX
    add edx, 0x01010101
    mov esi, %%r
    jmp near %%go
    align 16, db 0xCC
%%go:
    mov [ebx], edx
    times %2 nop
    jmp near %%t
    align 16, db 0xCC
    times %1 db 0xCC
%%t:
    mov eax, strict dword 0
    jmp esi
    align 16, db 0xCC
%%r:
    CHKEAX
    GO %%t
    CHKEAX
    dec ebp
    jnz near %%p
%endmacro

; WLB t_offset, nops: part C, a branch to T that is not taken follows the waiting store: T's line is asked for and comes
; back while the store waits
%macro WLB 2
    NEWCASE
    mov ebx, CODEB + ALIAS + %%t + 1
    mov edx, 0x51525354 + caseno * 0x10000
    mov [ebx], edx
    mov ebp, 4
%%p:
    mov [CODEB + pass_n], ebp
    GO %%t
    CHKEAX
    add edx, 0x01010101
    mov esi, %%r
    invlpg [ebx]
    SWEEP
    clc
    jmp near %%go
    align 16, db 0xCC
%%go:
    mov [ebx], edx
    times %2 nop
    jc near %%t
    mov eax, [ebx]                      ; waits for the store
    xor eax, eax
    jmp near %%t
    align 16, db 0xCC
    times %1 db 0xCC
%%t:
    mov eax, strict dword 0
    jmp esi
    align 16, db 0xCC
%%r:
    CHKEAX
    GO %%t
    CHKEAX
    dec ebp
    jnz near %%p
%endmacro

; RMP nops, {what makes the change count}: part D
%macro RMP 2
    NEWCASE
    mov ebp, 4
%%p:
    mov [CODEB + pass_n], ebp
    GO remap_t
    GO remap_t
    GO remap_t
    mov edx, [CODEB + remap_now]
    CHKEAX
    xor dword [PTE(remap_pg)], SPARE ^ (CODEB + (remap_pg - start))     ; the other frame
    xor dword [CODEB + remap_now], 0x11111111 ^ 0x22222222
    mov edx, [CODEB + remap_now]
    mov esi, %%r
    jmp near %%go
    align 16, db 0xCC
%%go:
    %2
    times %1 nop
    jmp near remap_t
    align 16, db 0xCC
%%r:
    CHKEAX
    GO remap_t
    CHKEAX
    dec ebp
    jnz near %%p
%endmacro

; ------------------------------------------------------------------ the program
begin:
    cld
    mov esp, STACK0
    lgdt [CODEB + gdtr]
    lidt [CODEB + idtr]
    mov ax, 0x28
    ltr ax
    mov eax, cr0
    or eax, 0x20                        ; CR0.NE
    mov cr0, eax
    fninit
    ; part D's other frame: the same page with another immediate
    mov esi, CODEB + remap_pg
    mov edi, SPARE
    mov ecx, 1024
    rep movsd
    mov dword [SPARE + (remap_t - remap_pg) + 1], 0x22222222
    sti

; A
    SMC 0, 0, jmp,  {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 9, 1, jmp,  {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 13, 2, jmp, {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 15, 3, jmp, {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 12, 0, jz,  {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 14, 0, jmp, {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 15, 0, call, {mov [ebx], edx},           {add edx, 0x01010101}
    SMC 4, 5, jz,   {mov [ebx], edx},            {add edx, 0x01010101}
    SMC 13, 8, call, {mov [ebx], edx},           {add edx, 0x01010101}
    SMC 1, 0, jmp,  {mov [ebx], dl},             {inc dl}
    SMC 15, 1, jmp, {mov [ebx], dl},             {inc dl}
    SMC 11, 2, jz,  {mov [ebx], dl},             {inc dl}
    SMC 14, 3, call, {mov [ebx + 1], dh},        {inc dh}
    SMC 13, 0, jmp, {mov [ebx + 2], cx},         {NEWHI}
    SMC 0, 0, jnz,  {xor [ebx], eax},            {xor edx, 0x01010101}
    SMC 15, 0, jnz, {xor [ebx], eax},            {xor edx, 0x01010101}
    SMC 13, 1, jmp, {xor [ebx], eax},            {xor edx, 0x01010101}
    SMC 9, 2, call, {xor [ebx], eax},            {xor edx, 0x01010101}
    SMC 14, 3, jnz, {xor [ebx], eax},            {xor edx, 0x01010101}
    SMC 2, 0, jmp,  {db 0x89, 0xD0, 0xAB},       {add edx, 0x01010101}     ; MOV EAX, EDX / STOSD
    SMC 15, 0, jz,  {db 0x89, 0xD0, 0xAB},       {add edx, 0x01010101}
    SMC 13, 2, jmp, {db 0x89, 0xD0, 0xAB},       {add edx, 0x01010101}
    cli
    SMC 0, 0, jmp,  {db 0x8D, 0x63, 0x04, 0x52}, {add edx, 0x01010101}     ; LEA ESP, [EBX + 4] / PUSH EDX
    SMC 15, 0, jz,  {db 0x8D, 0x63, 0x04, 0x52}, {add edx, 0x01010101}
    SMC 13, 1, jmp, {db 0x8D, 0x63, 0x04, 0x52}, {add edx, 0x01010101}
    SMC 5, 3, jz,   {db 0x8D, 0x63, 0x04, 0x52}, {add edx, 0x01010101}
    sti
    SMC 0, 0, jmp,  {fstp dword [ebx]},          {add edx, 0x01010101}
    SMC 15, 0, jz,  {fstp dword [ebx]},          {add edx, 0x01010101}
    SMC 13, 1, jmp, {fstp dword [ebx]},          {add edx, 0x01010101}
    SMC 9, 2, call, {fstp dword [ebx]},          {add edx, 0x01010101}
    SMC 0, 0, jmp,  {mov [ebx + ALIAS], edx},    {add edx, 0x01010101}
    SMC 15, 0, jz,  {mov [ebx + ALIAS], edx},    {add edx, 0x01010101}
    SMC 13, 1, jmp, {mov [ebx + ALIAS], edx},    {add edx, 0x01010101}
    SMC 14, 4, call, {mov [ebx + ALIAS], dl},    {inc dl}
; B
    OPC 0, 0, 4
    OPC 0, 1, 2
    OPC 1, 2, 4
    OPC 2, 3, 4
    OPC 0, 5, 4
; C
    WLK 0, 0
    WLK 13, 1
    WLK 15, 2
    WLK 5, 4
    WLK 15, 0
    WLK 13, 7
    WLK 2, 12
    WLB 0, 0
    WLB 13, 1
    WLB 15, 2
    WLB 3, 3
    WLB 9, 5
; D
    RMP 0, {invlpg [CODEB + remap_t]}
    RMP 1, {invlpg [CODEB + remap_pg + 0x800]}
    RMP 4, {invlpg [CODEB + remap_t]}
    RMP 0, {db 0x0F, 0x20, 0xD9, 0x0F, 0x22, 0xD9}      ; MOV ECX, CR3 / MOV CR3, ECX
    RMP 3, {db 0x0F, 0x20, 0xD9, 0x0F, 0x22, 0xD9}
    ; paging off: T's own frame; then on again: the frame of its entry
    NEWCASE
    mov ebp, 4
    mov eax, 0x22222222
    cmp dword [CODEB + remap_now], eax
    je short .d0
    xor dword [PTE(remap_pg)], SPARE ^ (CODEB + (remap_pg - start))
    mov [CODEB + remap_now], eax
    mov ecx, cr3
    mov cr3, ecx
.d0:
    mov [CODEB + pass_n], ebp
    GO remap_t
    GO remap_t
    mov edx, 0x22222222
    CHKEAX
    mov ecx, cr0
    and ecx, 0x7FFFFFFF
    mov esi, .d1
    mov cr0, ecx
    jmp near remap_t
    align 16, db 0xCC
.d1:
    mov edx, 0x11111111
    CHKEAX
    GO remap_t
    CHKEAX
    or ecx, 0x80000000
    mov esi, .d2
    mov cr0, ecx
    jmp near remap_t
    align 16, db 0xCC
.d2:
    mov edx, 0x22222222
    CHKEAX
    GO remap_t
    CHKEAX
    dec ebp
    jnz near .d0
; E
    NEWCASE
    mov ebp, 3
.e0:
    mov [CODEB + pass_n], ebp
    GO remap_t
    GO remap_t
    mov edx, eax
    mov eax, [PTE(remap_pg)]
    mov [CODEB + pf_val], eax
    mov dword [CODEB + pf_pte], PTE(remap_pg)
    mov dword [CODEB + pf_n], 0
    mov esi, .e1
    xor eax, eax
    mov [PTE(remap_pg)], eax
    invlpg [CODEB + remap_t]
    jmp near remap_t
    align 16, db 0xCC
.e1:
    CHKEAX
    mov eax, [CODEB + pf_n]
    mov edx, 1
    CHKEAX
    mov eax, cr2                        ; (the core reports the 16-byte line that it fetched)
    and eax, ~15
    mov edx, CODEB + remap_l
    CHKEAX
    dec ebp
    jnz near .e0
    mov dword [CODEB + pf_pte], 0
; F
    NEWCASE
    mov ebp, 6
.f0:
    mov [CODEB + pass_n], ebp
    GO edge_0                           ; the page's first line is kept
    GO edge_0
    mov edx, 0x7777
    CHKEAX
    GO edge_t
    mov edx, 0x00010101
    CHKEAX
    GO edge_t
    CHKEAX
    GO edge_n                           ; the next page's first line
    mov edx, 0x9999
    CHKEAX
    dec ebp
    jnz near .f0
; G
    and dword [PTE(sup_pg)], ~4         ; a supervisor page
    mov ecx, cr3
    mov cr3, ecx
    NEWCASE
    mov ebp, 4
.g0:
    mov [CODEB + pass_n], ebp
    GO sup_t                            ; CPL 0: kept
    GO sup_t
    GO sup_t
    mov edx, 0x31313131
    CHKEAX
    mov dword [CODEB + pf_n], 0
    mov dword [CODEB + pf_go], .g2
    mov ax, 0x23
    mov ds, ax
    mov es, ax
    push dword 0x23
    push dword STACK3
    push dword 0x202
    push dword 0x1B
    push dword .g1
    iretd
    align 16, db 0xCC
.g1:                                    ; CPL 3
    mov esi, .g3
    xor eax, eax
    jmp near sup_t
    align 16, db 0xCC
.g3:
    int 0x40                            ; the supervisor page ran: a failure
.g2:                                    ; CPL 0 again, from the #PF handler
    mov ax, 0x10
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov esp, STACK0
    mov eax, [CODEB + pf_n]
    mov edx, 1
    CHKEAX
    mov eax, [CODEB + pf_err]
    mov edx, 5
    CHKEAX
    mov eax, cr2
    and eax, ~15
    mov edx, CODEB + sup_t              ; (at offset 0 of its line)
    CHKEAX
    sti
    GO sup_t
    mov edx, 0x31313131
    CHKEAX
    dec ebp
    jnz near .g0
    mov dword [CODEB + pf_go], 0

    mov eax, [CODEB + case_n]
    mov dx, DATA_PORT
    out dx, eax
    mov al, 0x01
    out STATUS_PORT, al
    hlt

fail:
    cli
    mov ecx, eax
    mov ebx, edx
    mov dx, DATA_PORT
    mov eax, [CODEB + case_n]
    out dx, eax
    mov eax, [CODEB + pass_n]
    out dx, eax
    mov eax, ecx
    out dx, eax
    mov eax, ebx
    out dx, eax
    mov al, 0xFF
    out STATUS_PORT, al
    hlt

other:                                  ; an exception that no case expects: EAX, EDX in the report
    mov ax, 0x10
    mov ds, ax
    pop eax
    pop edx
    jmp near fail
r3back:
    mov ax, 0x10
    mov ds, ax
    mov eax, 0xBAD3BAD3
    xor edx, edx
    jmp near fail
irq:
    iretd
pf:
    push eax
    push ds
    mov ax, 0x10
    mov ds, ax
    inc dword [CODEB + pf_n]
    mov eax, [esp + 8]
    mov [CODEB + pf_err], eax
    cmp dword [CODEB + pf_go], 0
    jne near .go
    cmp dword [CODEB + pf_pte], 0
    je near other
    push ebx
    mov ebx, [CODEB + pf_pte]
    mov eax, [CODEB + pf_val]
    mov [ebx], eax
    pop ebx
    pop ds
    pop eax
    add esp, 4
    iretd
.go:
    jmp dword [CODEB + pf_go]

align 4
remap_now:
    dd 0x11111111

    align 4096, db 0xCC
remap_pg:
    times 0x7A0 db 0xCC
remap_l:
    times 5 db 0xCC
remap_t:
    mov eax, strict dword 0x11111111
    jmp esi

    align 4096, db 0xCC
edge_0:                                 ; a decoy: the bytes 1 to 4 are another immediate
    db 0xB8, 0x77, 0x77, 0x00, 0x00     ; MOV EAX, 7777h
    jmp esi
    times 4096 - 11 - ($ - edge_0) db 0xCC
edge_t:
    db 0xB8, 0x01, 0x01, 0x00, 0x00     ; FF5h: MOV EAX, 101h
    db 0x05, 0x00, 0x00, 0x00, 0x00     ; FFAh: ADD EAX, 0
    db 0x05                             ; FFFh: ADD EAX, 10000h, its immediate in the next page
    db 0x00, 0x00, 0x01, 0x00
    jmp esi
    align 16, db 0xCC
edge_n:
    mov eax, 0x9999
    jmp esi

    align 4096, db 0xCC
sup_pg:
    times 0x5C0 db 0xCC
sup_t:
    mov eax, 0x31313131
    jmp esi
    align 4096, db 0xCC
