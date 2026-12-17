; p2i_outx.asm - P2i Lab: the bytes of OUT and OUTS at every offset inside a double word of ports
;
; A port write leaves the processor as a double word with byte enables: its data are placed behind a register
; (paging_unit.sv, dcache_io_wdata), and a write across a double word in two halves. Bytes, words and double words go to
; ports E4h-E7h by OUT imm8, OUT DX and OUTSB / OUTSW / OUTSD, alone and behind REP. The bench prints the double word that
; port E4h receives; the halves that fall on E8h or E0h hold values without meaning there.
; Port E4: for each width the words of the four offsets, then 1. Port E0: 01 = done. The words are compared with those of
; the version before (or with the list at the end of this file, made by hand).

BITS 16
org 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

%macro OUTB 2                           ; port, value: OUT imm8, AL then OUT DX, AL with the value's complement
    mov eax, 0xA5C3F100 | (%2)
    out %1, al
    mov dx, %1
    not eax
    out dx, al
%endmacro
%macro OUTW 2
    mov eax, 0xA5C30000 | (%2)
    out %1, ax
    mov dx, %1
    not eax
    out dx, ax
%endmacro
%macro OUTD 2
    mov eax, %2
    out %1, eax
    mov dx, %1
    not eax
    out dx, eax
%endmacro
%macro STRS 1                           ; port: OUTSB, OUTSW, OUTSD, then REP OUTSB / OUTSW of two elements
    mov dx, %1
    mov si, str
    outsb
    outsw
    outsd
    mov si, str+1
    mov cx, 2
    rep outsb
    mov cx, 2
    rep outsw
%endmacro

start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    xor ax, ax
    mov ss, ax
    mov sp, 0x7000
    OUTB 0xE4, 0x5A
    OUTB 0xE5, 0x6B
    OUTB 0xE6, 0x7C
    OUTB 0xE7, 0x8D
    OUTW 0xE4, 0x5A96
    OUTW 0xE5, 0x6BA7
    OUTW 0xE6, 0x7CB8
    OUTW 0xE7, 0x8DC9                   ; the high byte on E8h
    OUTW 0xE3, 0x9EDA                   ; the low byte on E3h, the high one on E4h
    OUTD 0xE4, 0x5A96E178
    OUTD 0xE5, 0x6BA7F289
    OUTD 0xE6, 0x7CB8739A
    OUTD 0xE7, 0x8DC984AB
    OUTD 0xE1, 0x9EDA95BC               ; its last byte on E4h
    OUTD 0xE2, 0xAFEBA6CD
    OUTD 0xE3, 0xB0FCB7DE
    STRS 0xE4
    STRS 0xE5
    STRS 0xE6
    STRS 0xE7
    xor eax, eax
    inc ax
    out DATA_PORT, eax
    out STATUS_PORT, al
    hlt
    jmp $

align 4
str:    db 0x31, 0x42, 0x53, 0x64, 0x75, 0x86, 0x97, 0xA8, 0xB9, 0xCA, 0xDB, 0xEC

; The words of port E4, made from the manual's rules (the last one is the end):
;   0000005a 000000a5 00006b00 00009400 007c0000 00830000 8d000000 72000000
;   00005a96 0000a569 006ba700 00945800 7cb80000 83470000 c9000000 36000000
;   0000009e 00000061 5a96e178 a5691e87 a7f28900 580d7600 739a0000 8c650000
;   ab000000 54000000 0000009e 00000061 0000afeb 00005014 00b0fcb7 004f0348
;   00000031 00005342 97867564 00000042 00000053 00007564 00009786 00003100
;   00534200 86756400 00004200 00005300 00756400 00978600 00310000 53420000
;   75640000 00420000 00530000 75640000 97860000 31000000 42000000 64000000
;   42000000 53000000 64000000 86000000 00000001
