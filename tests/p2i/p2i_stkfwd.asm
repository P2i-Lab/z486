; P2i Lab: stack operations behind every kind of write of the stack pointer (a move, a load, a shift, an addition, the operation
; before, 16 or 32 bits of it), on 16-bit and 32-bit stacks whose base is not a multiple of 64 KB, with the pointer at every place
; where its 16 low bits or the linear address's carry: in 16-bit and 32-bit protected mode code, then in real mode with the two
; kinds of stack descriptor left in SS. One word for each start value (every pointer and popped value folded together), one for
; the memory around the limits of each stack.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
STK         equ 0x40000             ; linear address of the stacks

%macro REC 0                        ; the pointer
    mov edx, esp
    rol edi, 5
    add edi, edx
%endmacro
%macro RECR 1                       ; a value
    rol edi, 3
    xor edi, %1
%endmacro

%macro BODY 1                       ; every sequence for every start value, on the stack [cur_ss]; returns through [back]
body%1:
    mov ss, [cur_ss]
    mov ax, esptab                  ; the start values: those of a 16-bit stack, or of a 32-bit one
    mov bx, esptab_end
    test byte [cur_big], 1
    jz %%small
    mov ax, esptab32
    mov bx, esptab32_end
%%small:
    mov [tix], ax
    mov [tend], bx
%%next:
    movzx esi, word [tix]
    mov ecx, [esi]
    mov [val], ecx
    mov eax, ecx
    shr eax, 1
    mov [valh], eax
    mov ebx, 0x1B2B3B4B
    mov edi, ecx
    ; a move, then a push
    mov esp, ecx
    push eax
    REC
    ; pushes and pops in a row
    mov esp, ecx
    push ax
    push bx
    push ecx
    push si
    push edi
    pop ebx
    pop dx
    RECR edx
    pop ax
    pop edx
    RECR edx
    RECR ebx
    REC
    ; nothing before
    mov esp, ecx
    nop
    nop
    nop
    nop
    nop
    push cx
    nop
    nop
    nop
    nop
    push ecx
    nop
    nop
    nop
    nop
    pop ebx
    RECR ebx
    REC
    ; a load
    mov esp, [val]
    push ecx
    REC
    mov esp, [val]
    pop ebx
    RECR ebx
    REC
    mov sp, [val]
    push cx
    REC
    ; its low half alone
    mov esp, ecx
    mov sp, cx
    push ecx
    REC
    mov esp, 0x00010020
    mov sp, cx
    push cx
    REC
    mov esp, 0x00010020
    nop
    nop
    nop
    nop
    mov sp, cx
    pop bx
    RECR ebx
    REC
    mov esp, 0x00010020
    nop
    nop
    nop
    nop
    mov sp, [val]
    push ecx
    REC
    ; a shift
    mov ebx, [valh]
    mov esp, ebx
    shl esp, 1
    push ecx
    REC
    mov esp, ebx
    shl esp, 1
    pop dx
    RECR edx
    REC
    ; an address
    lea esp, [ecx]
    push cx
    lea esp, [esp + 4]
    push ecx
    REC
    ; additions
    mov esp, ecx
    add esp, 8
    push ecx
    sub esp, 6
    pop ebx
    add esp, 3
    push cx
    RECR ebx
    REC
    mov esp, 0x0001FFF0
    add sp, cx
    push ecx
    REC
    ; the pointer from the stack
    mov esp, ecx
    push ecx
    pop esp
    push ax
    REC
    mov esp, ecx
    push cx
    pop sp
    REC
    mov esp, 0x00010020
    push cx
    pop sp
    push eax
    REC
    ; an exchange
    mov ebx, ecx
    mov esp, 0x300
    xchg esp, ebx
    push ecx
    REC
    xchg ebx, esp
    RECR ebx
    ; a call
    mov esp, ecx
    call %%sub
    RECR ebx
    REC
    jmp %%over
%%sub:
    push cx
    push ecx
    pop ebx
    pop dx
    ret
%%over:
    ; a frame
    mov esp, ecx
    mov ebp, ecx
    enter 8, 0
    push cx
    leave
    push ecx
    RECR ebp
    REC
    ; flags and segments
    mov esp, ecx
    pushf
    push es
    push ds
    pop ds
    pop es
    popf
    pushfd
    popfd
    REC
    ; constants and memory
    mov esp, ecx
    push byte 5
    push word 0x1234
    push dword 0x12345678
    push word [val]
    push dword [val]
    pop dword [scratch]
    pop word [scratch + 4]
    mov ebx, [scratch]
    RECR ebx
    REC
    ; every register
    mov esp, ecx
    pushaw
    popaw
    REC
    mov esp, ecx
    pushad
    popad
    REC
    ; one more, one less
    mov esp, ecx
    inc esp
    push cx
    dec sp
    push ecx
    REC
    movzx esp, cx
    add esp, 0x10000
    push ecx
    and sp, 0xFFFE
    push cx
    REC
    ; a load into another register, an addition from memory
    mov esp, ecx
    mov ebx, [val]
    push ebx
    pop ebx
    RECR ebx
    REC
    mov esp, ecx
    add esp, [eight]
    push ecx
    sub sp, [eight]
    pop ebx
    RECR ebx
    REC
    mov eax, edi
    mov dx, DATA_PORT
    out dx, eax
    add word [tix], 4
    mov ax, [tix]
    cmp ax, [tend]
    jb near %%next
    ; the memory around both ends and the middle of the first 64 KB
    xor edi, edi
    mov esi, [cur_base]
    sub esi, 0x40
%%win:
    mov ecx, 0x28
%%sum:
    rol edi, 3
    add edi, [fs:esi]
    add esi, 4
    dec ecx
    jnz %%sum
    add esi, 0x8000 - 0xA0
    mov edx, [cur_base]
    add edx, 0x10000
    cmp esi, edx
    jbe near %%win
    mov eax, edi
    mov dx, DATA_PORT
    out dx, eax
%if %1 = 16
    jmp word [back]
%else
    movzx eax, word [back]
    jmp eax
%endif
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov [realseg], ax
    mov [realseg2], ax
    movzx eax, ax
    shl eax, 4                      ; the linear address of this image
    mov bx, gdt + 8                 ; the bases of the image's segments
    mov cx, 3
.rebase:
    mov [bx + 2], ax
    mov edx, eax
    shr edx, 16
    mov [bx + 4], dl
    add bx, 8
    loop .rebase
    add eax, gdt
    mov [gdtr + 2], eax
    lgdt [gdtr]
    mov eax, cr0
    or al, 1
    mov cr0, eax
    jmp 0x08:pm16
pm16:
    mov ax, 0x18
    mov ds, ax
    mov es, ax
    mov ax, 0x20
    mov fs, ax
    mov gs, ax
    mov word [ix], 0
.next:
    mov si, [ix]
    cmp si, 8
    setae [cur_big]
    mov ax, [pmss + si]
    mov [cur_ss], ax
    add si, si
    mov eax, [pmbase + si]
    mov [cur_base], eax
    mov word [back], .done
    jmp body16
.done:
    add word [ix], 2
    cmp word [ix], 16
    jb .next
    jmp 0x10:pm32
BITS 32
pm32:
    mov word [ix], 0
.next:
    movzx esi, word [ix]
    cmp esi, 8
    setae [cur_big]
    mov ax, [pmss + esi]
    mov [cur_ss], ax
    mov eax, [pmbase + esi*2]
    mov [cur_base], eax
    mov word [back], .done
    jmp body32
.done:
    add word [ix], 2
    cmp word [ix], 16
    jb .next
    jmp 0x08:realss0
BITS 16
realss0:
    mov ax, 0x28                    ; a 16-bit stack of 4 GB, kept in real mode
    mov bx, realrun
toreal:                             ; SS from AX, then real mode at BX
    mov ss, ax
    mov [realptr], bx
    mov eax, cr0
    and al, 0xFE
    mov cr0, eax
    jmp far [realptr]
realrun:
    mov ds, [cs:realseg]
    mov es, [cs:realseg]
    mov word [ix], 0
.next:
    mov al, [second]
    mov [cur_big], al
    mov si, [ix]
    mov ax, [rmss + si]
    mov [cur_ss], ax
    movzx eax, ax
    shl eax, 4
    mov [cur_base], eax
    mov word [back], .done
    jmp body16
.done:
    add word [ix], 2
    cmp word [ix], 8
    jb .next
    cmp byte [second], 0
    jne finish
    mov byte [second], 1
    mov eax, cr0                    ; once more with a 32-bit stack's descriptor left in SS
    or al, 1
    mov cr0, eax
    jmp 0x08:realss1
realss1:
    mov ax, 0x18
    mov ds, ax
    mov ax, 0x48
    mov bx, realrun
    jmp toreal
finish:
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp finish

    BODY 16
BITS 32
    BODY 32
BITS 16

align 8
gdt:
    dq 0
    dw 0xFFFF, 0, 0x9A00, 0x0000    ; 08 16-bit code, the image
    dw 0xFFFF, 0, 0x9A00, 0x0040    ; 10 32-bit code
    dw 0xFFFF, 0, 0x9200, 0x00CF    ; 18 data
    dw 0xFFFF, 0, 0x9200, 0x00CF    ; 20 flat data
%macro STKD 2                       ; base, the bits G and B
    dw 0xFFFF, (%1) & 0xFFFF, 0x9200 | ((%1) >> 16), %2 | 0x000F
%endmacro
    STKD STK, 0x80                  ; 28 16-bit stacks of 4 GB
    STKD STK + 2, 0x80              ; 30
    STKD STK + 0x8001, 0x80         ; 38
    STKD STK + 0xFFFE, 0x80         ; 40
    STKD STK, 0xC0                  ; 48 32-bit stacks
    STKD STK + 2, 0xC0              ; 50
    STKD STK + 0x8001, 0xC0         ; 58
    STKD STK + 0xFFFE, 0xC0         ; 60
gdt_end:
gdtr:
    dw gdt_end - gdt - 1
    dd 0
pmss:
    dw 0x28, 0x30, 0x38, 0x40, 0x48, 0x50, 0x58, 0x60
pmbase:
    dd STK, STK + 2, STK + 0x8001, STK + 0xFFFE, STK, STK + 2, STK + 0x8001, STK + 0xFFFE
rmss:
    dw STK >> 4, (STK >> 4) + 1, (STK >> 4) + 0x7FF, (STK >> 4) + 0xFFF
align 4
esptab:
    dd 0, 1, 2, 3, 4, 5, 6, 8, 0x0C, 0x13, 0x7FFC, 0x7FFF, 0x8000, 0xFFF8, 0xFFFC, 0xFFFD, 0xFFFE, 0xFFFF
    dd 0x10000, 0x10001, 0x10002, 0x10004, 0x10009
esptab_end:
esptab32:                           ; (nothing that would cross the 4 GB limit)
    dd 0x10000, 0x10001, 0x10002, 0x10003, 0x10004, 0x10005, 0x10006, 0x10008, 0x1000C, 0x10013, 0x7FFC, 0x7FFF
    dd 0x8000, 0xFFF8, 0xFFFC, 0xFFFD, 0xFFFE, 0xFFFF, 0x20000, 0x20001, 0x20002, 0x20004, 0x20009
esptab32_end:
val:      dd 0
valh:     dd 0
eight:    dd 8
scratch:  dd 0, 0
cur_base: dd 0
cur_ss:   dw 0
tix:      dw 0
tend:     dw 0
ix:       dw 0
back:     dw 0
realptr:  dw 0
realseg:  dw 0
realseg2: dw 0
second:   db 0
cur_big:  db 0
