; p2i_moffsh.asm - P2i Lab (oprsh, the Fast core): in real mode MOV AL/AX/EAX,[moffs] goes through its routine, which leaves the data in OPR_R;
; right behind it, then one and two clocks later, a shift, a rotate or a double shift of the register that it loads (hardwired_control.sv
; "P2i Lab (oprsh)", data_unit.sv "P2I SHVW"). EAX, EBX and the flags of each case go to port E4.
BITS 16
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
start:
    cli
    cld
    mov ax, cs
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0xFF00
    mov word [rounds], 3
    jmp round
send:
    pushfd
    out DATA_PORT, eax
    mov eax, ebx
    out DATA_PORT, eax
    pop eax
    and eax, 0x0C5
    out DATA_PORT, eax
    ret
%macro C 3                              ; the load, what stands between, the shift
    mov eax, 0x11223344
    mov ebx, 0x8899AABB
    mov cl, 5
    nop
    nop
    %1
    %2
    %3
    call send
%endmacro
%macro N2 0
    nop
    nop
%endmacro
%macro ALL 1
    C {mov eax, [vals + %1]}, {}, {shl eax, 1}
    C {mov eax, [vals + %1]}, {}, {shl eax, 7}
    C {mov eax, [vals + %1]}, {}, {shr eax, cl}
    C {mov eax, [vals + %1]}, {}, {sar eax, 3}
    C {mov eax, [vals + %1]}, {}, {rol eax, 9}
    C {mov eax, [vals + %1]}, {}, {ror eax, 1}
    C {mov eax, [vals + %1]}, {}, {shld ebx, eax, 12}
    C {mov eax, [vals + %1]}, {}, {shrd eax, ebx, 4}
    C {mov eax, [vals + %1]}, {nop}, {shl eax, 2}
    C {mov eax, [vals + %1]}, {N2}, {ror eax, 2}
    C {mov ax, [vals + %1]}, {}, {shl ax, 1}
    C {mov ax, [vals + %1]}, {}, {shr ax, 4}
    C {mov ax, [vals + %1]}, {}, {sar ax, cl}
    C {mov ax, [vals + %1]}, {}, {rol ax, 3}
    C {mov ax, [vals + %1]}, {}, {shl eax, 6}
    C {mov ax, [vals + %1]}, {nop}, {ror ax, 1}
    C {mov al, [vals + %1]}, {}, {shl al, 1}
    C {mov al, [vals + %1]}, {}, {shr al, 3}
    C {mov al, [vals + %1]}, {}, {sar al, cl}
    C {mov al, [vals + %1]}, {}, {rol al, 2}
    C {mov al, [vals + %1]}, {}, {ror ah, 1}
    C {mov al, [vals + %1]}, {}, {shl ax, 3}
    C {mov al, [vals + %1]}, {}, {shr eax, 2}
%endmacro
round:
%assign k 0
%rep 8
    ALL k
%assign k k + 5
%endrep
    dec word [rounds]
    jnz near round
    mov al, 1
    out STATUS_PORT, al
    hlt
    jmp $
align 4
rounds: dw 0
        dw 0
vals:   dd 0x80C1E2F3, 0x7F3E1D0C, 0x00000001, 0xFFFFFFFF, 0x13579BDF, 0xECA86420, 0x55AA55AA, 0x0F0FF0F0, 0x98765432, 0x89ABCDEF, 0x01020408, 0
