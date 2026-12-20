; P2i Lab: x87 instructions that cross the code segment's limit (real mode, FFFFh): #GP before anything of them is done.
; Each case puts an instruction so that its last byte (or its last bytes) lies at 10000h or beyond, jumps to it, and looks at the
; frame, at the x87's whole state (FNSAVE) and at the memory operand in the handler. A command that has already gone to the x87 when the
; fault is taken changes ST(0), the stack's top or the tags.
; Port E4: for each case the fault's IP, the status and tag words, ST(0)..ST(2) as m32, the memory operand; BAD000Fn after a failure.
; Status port E0: 01 pass, F1 a wrong IP, F2 a wrong CS, F3 the x87 state, F4 the memory operand, F5 the x87's FIP, F6 no fault, FE another fault.

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    mov ax, cs
    mov ds, ax
    mov ss, ax
    mov sp, 0x0F00
    add ax, 0x1000
    mov fs, ax                  ; FS:0 = CS:10000h
    xor ax, ax
    mov es, ax
    xor di, di                  ; every vector of 0..1Fh to a stub that reports its number
    mov bx, stubs
.vec:
    mov [es:di], bx
    mov [es:di + 2], cs
    add bx, 5
    add di, 4
    cmp di, 32*4
    jb .vec
    mov word [es:13*4], gp_handler
    mov eax, cr0
    and al, 0xF3                ; EM = TS = 0
    mov cr0, eax
    xor bp, bp                  ; three rounds: the second and the third with everything in the caches
round:
    mov si, cases
next_case:
    mov di, [si]                ; the instruction's first byte
    cmp di, 0
    je round_end
    ; its bytes: up to FFFFh through DS, the others through FS
    lea bx, [si + 2]
    mov cx, 4
.put:
    mov al, [bx]
    inc bx
    cmp di, 0
    je .beyond
    mov [di], al
    inc di
    loop .put
    jmp .placed
.beyond:
    xor di, di
.more:
    mov [fs:di], al
    inc di
    mov al, [bx]
    inc bx
    loop .more
    mov dword [fs:di], 0x90909090       ; (reached only without the fault)
.placed:
    ; behind the instruction (10000h + what is left of it): NOPs, then MOV AL,F5 / OUT E0,AL / HLT
    mov dword [operand], 0x40A00000     ; 5.0
    fninit
    fld dword [c3]
    fld dword [c2]
    fld dword [c1]              ; ST(0) = 1, ST(1) = 2, ST(2) = 3
last_x87:
    fnop
    mov ax, 0x1234
    jmp [si]

gp_handler:
    mov bx, sp
    mov dx, [ss:bx]             ; the fault's IP
    mov cx, [ss:bx + 2]
    add sp, 6
    mov ax, dx
    out DATA_PORT, ax
    cmp dx, [si]
    jne fail1
    mov ax, cs
    cmp cx, ax
    jne fail2
    fnsave [state]
    fwait
    mov eax, [state + 2]        ; status, tag
    out DATA_PORT, eax
    cmp word [state + 2], 0x2800        ; three values: the top is 5
    jne fail3
    cmp word [state + 4], 0x03FF        ; registers 5, 6, 7 in use
    jne fail3
    mov ax, cs                          ; the x87's instruction pointer: the FNOP's, not the faulting one's
    shl ax, 4
    add ax, last_x87
    sub ax, [state + 6]
    out DATA_PORT, ax
    cmp ax, 0
    jne fail5
    frstor [state]
    fstp dword [v0]
    fstp dword [v1]
    fstp dword [v2]
    fwait
    mov eax, [v0]
    out DATA_PORT, eax
    cmp eax, [c1]
    jne fail3
    mov eax, [v1]
    out DATA_PORT, eax
    cmp eax, [c2]
    jne fail3
    mov eax, [v2]
    out DATA_PORT, eax
    cmp eax, [c3]
    jne fail3
    mov eax, [operand]
    out DATA_PORT, eax
    cmp eax, 0x40A00000
    jne fail4
    add si, 6
    jmp next_case
round_end:
    inc bp
    cmp bp, 3
    jb round
    mov al, [result]
    out STATUS_PORT, al
    hlt

fail1:
    mov al, 0xF1
    jmp failed
fail2:
    mov al, 0xF2
    jmp failed
fail3:
    mov al, 0xF3
    jmp failed
fail5:
    mov al, 0xF5
    jmp failed
fail4:
    mov al, 0xF4
failed:                         ; the first failure gives the result; the other cases still run
    cmp byte [result], 1
    jne .not_first
    mov [result], al
.not_first:
    movzx eax, al
    or eax, 0xBAD00000
    out DATA_PORT, eax
    add si, 6
    jmp next_case
stubs:
%assign v 0
%rep 32
    mov al, v
    jmp near other
%assign v v+1
%endrep
other:                          ; a fault of another kind: its vector to port E4
    movzx eax, al
    or eax, 0xBADF0000
    out DATA_PORT, eax
    mov al, 0xFE
report:
    out STATUS_PORT, al
    hlt

align 4
c1: dd 1.0
c2: dd 2.0
c3: dd 3.0
v0: dd 0
v1: dd 0
v2: dd 0
operand: dd 0
result: db 1
align 2
; the first byte's place, four bytes
cases:
    dw 0xFFFF
    db 0xD8, 0xC1, 0x90, 0x90           ; FADD ST,ST(1)
    dw 0xFFFF
    db 0xD9, 0xC9, 0x90, 0x90           ; FXCH
    dw 0xFFFF
    db 0xDD, 0xD9, 0x90, 0x90           ; FSTP ST(1)
    dw 0xFFFF
    db 0xD9, 0xE0, 0x90, 0x90           ; FCHS
    dw 0xFFFF
    db 0xDE, 0xC9, 0x90, 0x90           ; FMULP ST(1)
    dw 0xFFFF
    db 0xD9, 0xE8, 0x90, 0x90           ; FLD1
    dw 0xFFFF
    db 0xD9, 0xC1, 0x90, 0x90           ; FLD ST(1)
    dw 0xFFFF
    db 0xDF, 0xE0, 0x90, 0x90           ; FNSTSW AX
    dw 0xFFFF
    db 0xDB, 0xE3, 0x90, 0x90           ; FNINIT
    dw 0xFFFD
    db 0xD8, 0x06
    dw operand                          ; FADD m32
    dw 0xFFFE
    db 0xD9, 0x06
    dw operand                          ; FLD m32
    dw 0xFFFF
    db 0xD8, 0x0E
    dw operand                          ; FMUL m32
    dw 0xFFFD
    db 0xD9, 0x1E
    dw operand                          ; FSTP m32
    dw 0xFFFE
    db 0xDB, 0x1E
    dw operand                          ; FISTP m32
    dw 0xFFFF
    db 0xD9, 0x16
    dw operand                          ; FST m32
    dw 0xFFFE
    db 0xDD, 0x06
    dw operand                          ; FLD m64
    dw 0xFFFE
    db 0xDF, 0x1E
    dw operand                          ; FISTP m16
    dw 0xFFFF
    db 0xDC, 0x06
    dw operand                          ; FADD m64
    dw 0xFFFE
    db 0x8B, 0x46, 0x10, 0x90           ; MOV AX,[BP+10h]: a stack operand, but #GP
    dw 0xFFFE
    db 0x89, 0x46, 0x10, 0x90           ; MOV [BP+10h],AX
    dw 0xFFFE
    db 0xD8, 0x46, 0x10, 0x90           ; FADD m32 [BP+10h]
    dw 0xFFFE
    db 0xD9, 0x5E, 0x10, 0x90           ; FSTP m32 [BP+10h]
    dw 0xFFFF
    db 0xFF, 0x76, 0x10, 0x90           ; PUSH [BP+10h]
    ; stores across two double words (xflt: the first of the store's two parts must not go either)
    dw 0xFFFD
    db 0x66, 0xA3                       ; MOV [operand+1],EAX
    dw operand + 1
    dw 0xFFFD
    db 0x66, 0xA3                       ; MOV [operand+2],EAX
    dw operand + 2
    dw 0xFFFD
    db 0x66, 0xA3                       ; MOV [operand+3],EAX
    dw operand + 3
    dw 0xFFFE
    db 0xA3                             ; MOV [operand+3],AX
    dw operand + 3
    db 0x90
    dw 0xFFFD
    db 0x66, 0x89, 0x46, 0x0E           ; MOV [BP+0Eh],EAX: BP counts the rounds, so two of the three cross a double word
    dw 0xFFFD
    db 0x66, 0x89, 0x46, 0x0D
    dw 0xFFFE
    db 0x89, 0x46, 0x0F, 0x90           ; MOV [BP+0Fh],AX
    dw 0xFFFE
    db 0x89, 0x46, 0x0E, 0x90
    dw 0xFFFE
    db 0x89, 0x46, 0x0D, 0x90
    dw 0
align 4
state: times 108 db 0

times 0xFFF0 - ($ - $$) db 0x90
times 16 db 0x90
    ; 10000h: reached only without the fault
    times 8 db 0x90
    mov al, 0xF6
    out STATUS_PORT, al
    hlt
