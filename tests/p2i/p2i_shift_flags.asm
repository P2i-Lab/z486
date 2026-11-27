; P2i Lab: p2i_shift_flags.asm: the group-2 shifts and rotates whose carry flag depends on the
; cases the flags_cf rewrite in shifter.sv must keep (check "P2I SHFLAGS MISMATCH"): RCR and RCL
; with a last bit out of 1, SAR of a negative value by a count >= the width, byte SHL / ROR / RCL
; by 1 whose result's top bit differs from the carry, SHLD / SHRD, SHL / SHR by a count above
; the width; ROL / SHR / SAR within the width too. Two broken versions of that change (RCR's term
; dropped, the count-above-width test dropped) fire only here: random programs and the other
; bench programs have no RCR and no count above the width.
; Real mode. After each shift its flags go to port E4 (AX), then 01 to port E0. DX holds E4
; throughout: the shifts use BX, SI, CL and one word at DS:1000h.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
MEMW        equ 0x1000

%macro FL 0                         ; the flags of the shift just done, to port E4
    pushf
    pop ax
    out dx, ax
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x1F00
    mov dx, DATA_PORT
    mov di, MEMW

    ; ---- BAD=1: RCR, the last bit out is 1 (CF = 1 after each)
    clc
    mov bx, 0x0003
    rcr bx, 1                       ; D1 /3
    FL
    clc
    mov bl, 0x81
    rcr bl, 1                       ; D0 /3
    FL
    stc
    mov ebx, 0xFFFFFFFF
    rcr ebx, 1                      ; 66 D1 /3
    FL
    clc
    mov bx, 0x0010
    mov cl, 5
    rcr bx, cl                      ; D3 /3: the last bit out is bit 4
    FL
    clc
    mov bl, 0x04
    rcr bl, 3                       ; C0 /3: the last bit out is bit 2
    FL
    clc
    mov word [di], 0x0001
    rcr word [di], 1                ; D1 /3 memory
    FL

    ; ---- BAD=2: SAR of a negative value by a count >= the width (CF = the sign = 1)
    mov bl, 0x80
    mov cl, 12
    sar bl, cl                      ; D2 /7: 12 > 8
    FL
    mov bx, 0x8001
    sar bx, 16                      ; C1 /7: 16 = the width
    FL
    mov bx, 0xC000
    sar bx, 20                      ; C1 /7: 20 > 16
    FL

    ; ---- BAD=4: byte shifts by 1, the result's top bit differs from the carry
    mov bl, 0x40
    shl bl, 1                       ; D0 /4: 80h, CF = 0
    FL
    mov bl, 0x80
    shl bl, 1                       ; D0 /4: 00h, CF = 1
    FL
    mov bl, 0x01
    ror bl, 1                       ; D0 /1: 80h, CF = 1
    FL
    clc
    mov bl, 0x80
    rcl bl, 1                       ; D0 /2: 00h, CF = 1
    FL

    ; ---- BAD=5: SHLD / SHRD
    mov bx, 0x8421
    mov si, 0xF00F
    shld bx, si, 4                  ; 0F A4
    FL
    mov bx, 0x0001
    shrd bx, si, 1                  ; 0F AC: CF = 1
    FL
    mov bx, 0x8421
    mov cl, 3
    shld bx, si, cl                 ; 0F A5
    FL
    mov bx, 0x8421
    shrd bx, si, cl                 ; 0F AD
    FL

    ; ---- BAD=7: SHL / SHR by a count above the width, bit 0 (SHL) or the sign (SHR) = 1
    mov bl, 0x01
    shl bl, 12                      ; C0 /4: 12 > 8
    FL
    mov bl, 0xFF
    mov cl, 9
    shl bl, cl                      ; D2 /4: 9 > 8
    FL
    mov bx, 0x8000
    shr bx, 20                      ; C1 /5: 20 > 16
    FL
    mov bx, 0xFFFF
    mov cl, 17
    shr bx, cl                      ; D3 /5: 17 > 16
    FL
    mov word [di], 0x0001
    shl word [di], 31               ; C1 /4 memory: 31 > 16
    FL

    ; ---- BAD=8: RCL, the last bit out is 1 (CF = 1 after each)
    stc
    mov bx, 0xFFFF
    rcl bx, 1                       ; D1 /2
    FL
    clc
    mov bx, 0x1234
    mov cl, 4
    rcl bx, cl                      ; D3 /2: the last bit out is bit 12
    FL
    clc
    mov bl, 0x80
    rcl bl, 1                       ; D0 /2
    FL

    ; ---- within the width (any BAD; BAD=3 at the latest here)
    mov bx, 0x8001
    rol bx, 1                       ; D1 /0: CF = 1
    FL
    mov bx, 0x0003
    shr bx, 1                       ; D1 /5: CF = 1
    FL
    mov bx, 0x8001
    sar bx, 1                       ; D1 /7: CF = 1
    FL
    mov ebx, 0x80000000
    shl ebx, 1                      ; 66 D1 /4: CF = 1
    FL

    mov ax, [di]
    out dx, ax
    mov al, 0x01
    out STATUS_PORT, al
    hlt
    jmp $
%if ($ - $$) > MEMW
%error "the program reaches its data word"
%endif
