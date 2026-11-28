; p2i_iretac_rm.asm - P2i Lab, lot r4 (iretac): which EFLAGS bits a real-mode IRET / IRETD
; loads. Intel486 PRM (1992), IRET, real-address mode: "IF OperandSize = 32 ... EFLAGS <- Pop()
; ELSE FLAGS <- Pop()": IRETD loads the whole flags image, AC (bit 18) included; IRET (16-bit)
; loads FLAGS[15:0] and leaves the upper half. z486 up to 6ef44dc masks the IRETD image with
; 0001FFFFh (the 386 microcode's mask, kept as ALUSRC_CONST_1FFFF), which drops AC.
; Not asserted here: VM (bit 17; the Pentium manual keeps it from the current EFLAGS, the 486
; manual says nothing more) and RF (bit 16). Bits 19-31 must read 0 (no VIF / VIP; ID only with
; CPUID, which z486 does not have).
; Cases (EFLAGS after the return, AND the mask of the bits judged, to port E4, then the expected
; value; a mismatch counts as an error):
;   1 IRETD, AC 0 -> image AC 1                 expect AC 1
;   2 IRETD, AC 1 -> image AC 0                 expect AC 0
;   3 IRET (16-bit), AC 1 -> FLAGS image        expect AC 1 (upper half kept)
;   4 IRET (16-bit), AC 0 -> FLAGS image        expect AC 0
;   5 IRETD, image AC 1 and bits 19-31 set      expect AC 1, bits 19-31 0
;   6 IRETD, image with the low flags 0FD5h     expect them (the low half, unchanged rule)
;   7 POPFD, image AC 1 (the control: POPFD loads AC on z486)   expect AC 1
; Status E0: 01 when no case differs, else FF.

BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
AC          equ 0x00040000
HI          equ 0xFFF80000          ; bits 19-31

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFFF0
    mov word [errs], 0

; set or clear AC with POPFD (IF stays 0)
%macro SETAC 1
    pushfd
    pop eax
%if %1
    or eax, AC
%else
    and eax, ~AC
%endif
    and eax, ~0x200
    push eax
    popfd
%endmacro

; IRETD to the next label with the flags image in EAX
%macro DO_IRETD 0
    push eax                         ; EFLAGS image
    xor ebx, ebx
    mov bx, cs
    push ebx                         ; CS slot (32 bits)
    push dword %%back                ; EIP
    iretd
%%back:
%endmacro

; IRET (16-bit) to the next label with the FLAGS image in AX
%macro DO_IRET 0
    push ax
    push cs
    push word %%back
    iret
%%back:
%endmacro

; report: EFLAGS AND %1 (read once, right after the return) to E4, then %2 (the expected value);
; count a mismatch
%macro REPORT 2
    pushfd
    pop eax
    and eax, %1
    mov esi, eax
    mov dx, DATA_PORT
    out dx, eax
    mov eax, %2
    out dx, eax
    cmp esi, %2
    je %%ok
    inc word [errs]
%%ok:
%endmacro

    ; 1: IRETD, AC 0 -> image AC 1
    SETAC 0
    pushfd
    pop eax
    or eax, AC
    DO_IRETD
    REPORT AC, AC
    ; 2: IRETD, AC 1 -> image AC 0
    SETAC 1
    pushfd
    pop eax
    and eax, ~AC
    DO_IRETD
    REPORT AC, 0
    ; 3: IRET (16-bit), AC 1 -> FLAGS image
    SETAC 1
    pushf
    pop ax
    DO_IRET
    REPORT AC, AC
    ; 4: IRET (16-bit), AC 0
    SETAC 0
    pushf
    pop ax
    DO_IRET
    REPORT AC, 0
    ; 5: IRETD, image AC 1 and bits 19-31 set
    SETAC 0
    pushfd
    pop eax
    or eax, AC | HI
    DO_IRETD
    REPORT AC | HI, AC
    ; 6: IRETD, the low flags 0FD5h (CF PF AF ZF SF TF? no: TF and IF kept 0) -> 08D5h
    SETAC 0
    pushfd
    pop eax
    and eax, ~0xFFFF
    or eax, 0x08D5                   ; CF PF AF ZF SF OF
    DO_IRETD
    REPORT 0x0FFF, 0x08D7            ; bit 1 reads 1
    ; 7: POPFD, image AC 1 (control)
    SETAC 0
    pushfd
    pop eax
    or eax, AC
    push eax
    popfd
    REPORT AC, AC

    mov ax, [errs]
    mov dx, DATA_PORT
    out dx, ax
    mov al, 0x01
    cmp word [errs], 0
    je .ok
    mov al, 0xFF
.ok:
    out STATUS_PORT, al
    hlt
    jmp $

align 2
errs: dw 0
