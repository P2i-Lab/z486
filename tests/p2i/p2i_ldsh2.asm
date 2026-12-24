; p2i_ldsh2: a load, then at once a shift, a bit test or another reader of the loaded register, 1,220 pairs, 3 of 3 (oprsh, shvw). The words demanded
; are ours; those of a real Intel processor (i5, /dev/kvm) differ in case start (hexadecimal): the carry behind BSF and BSR, undefined.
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
; 1220 pairs: a load, then at once a shift, a bit test or another reader of the loaded register, twice over
    mov dword [RESUME], CODE_BASE + stop
    mov esp, 0x38000
    mov eax, 0x5A3C9617
    mov dr3, eax
    mov dword [0x23F00], 2
again:
    mov eax, 0x17156075
    call setm
    mov eax, 0x17156075
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2
    mov ebx, 0xD4D53E5F
    mov edx, 0xE8EA150E
    mov ebp, 0xC3C05E2A
    mov eax, 0x1715602F
    mov ecx, 0xD4D53E0D
    pop bx
    shrd edx, ebx, 9
    call show
    mov eax, 0xCC626A9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x5
    mov ebx, 0xBD6EBC6C
    mov edx, 0xFA69618F
    mov ebp, 0x710C86F7
    mov eax, 0xCC623A41
    mov ecx, 0xBD6EBC1C
    pop bx
    shrd dx, bx, 13
    call show
    mov eax, 0x81AF64C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x8
    mov ebx, 0xCC083A78
    mov edx, 0x15E8AE09
    mov ebp, 0x4DA72EB9
    mov eax, 0x81AF141B
    mov ecx, 0xCC083A0B
    pop bx
    shl ebx, 1
    call show
    mov eax, 0x36FBEEE7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB
    mov ebx, 0xDAA1B884
    mov edx, 0x3167FA83
    mov ebp, 0xEC5A5663
    mov eax, 0x36FBEE3D
    mov ecx, 0xDAA1B81A
    pop bx
    sar bx, 3
    call show
    mov eax, 0xEC48E90D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE
    mov ebx, 0xC33B3691
    mov edx, 0x42E74704
    mov ebp, 0x2F73FF9C
    mov eax, 0xEC48C957
    mov ecx, 0xC33B3609
    pop bx
    ror ebx, cl
    call show
    mov eax, 0xA195E333
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x11
    mov ebx, 0xD1D4B49D
    mov edx, 0x5E66937E
    mov ebp, 0x704117AE
    mov eax, 0xA195A369
    mov ecx, 0xD1D4B418
    pop bx
    btc ebx, 5
    call show
    mov eax, 0x56E26D59
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x14
    mov ebx, 0xE06E32A9
    mov edx, 0x79E5DFF8
    mov ebp, 0xB68C4FF0
    mov eax, 0x56E27D03
    mov ecx, 0xE06E3207
    pop bx
    bsf edx, ebx
    call show
    mov eax, 0x0C2F677F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x17
    mov ebx, 0xEF07B0B6
    mov edx, 0x95652C79
    mov ebp, 0xE328E7C9
    mov eax, 0x0C2F5725
    mov ecx, 0xEF07B016
    pop bx
    sar bl, 3
    call show
    mov eax, 0xC17C31A5
    call setm
    mov eax, 0xC17C61A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x1A
    mov ebx, 0xD7A12EC2
    mov edx, 0xA6E478F3
    mov ebp, 0x16DD1F67
    mov eax, 0xC17C317F
    mov ecx, 0xD7A12E05
    pop bx
    xadd edx, ebx
    call show
    mov eax, 0x76C96BCB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x1D
    mov ebx, 0xE63AACCE
    mov edx, 0xC263C56D
    mov ebp, 0x90F3A705
    mov eax, 0x76C90B11
    mov ecx, 0xE63AAC14
    pop bx
    setc bl
    call show
    mov eax, 0x2C15E5F1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x20
    mov ebx, 0xF4D42ADB
    mov edx, 0xDDE311EE
    mov ebp, 0xD8C1CF2A
    mov eax, 0x2C15E52B
    mov ecx, 0xF4D42A03
    pop bx
    mul ebx
    call show
    mov eax, 0xE162E017
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x23
    mov ebx, 0xDD6DA8E7
    mov edx, 0xEF625E68
    mov ebp, 0x3C0F68F0
    mov eax, 0xE162C04D
    mov ecx, 0xDD6DA812
    pop bx
    not bh
    call show
    mov eax, 0x96AFEA3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x26
    mov ebx, 0xEC0726F4
    mov edx, 0x0AE1AAE9
    mov ebp, 0x7AA8BCC9
    mov eax, 0x96AF9A67
    mov ecx, 0xEC072601
    pop bp
    shld ebp, edx, 5
    call show
    mov eax, 0x4BFC6463
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x29
    mov ebx, 0xFAA0A500
    mov edx, 0x2660F763
    mov ebp, 0xB15CD163
    mov eax, 0x4BFC7439
    mov ecx, 0xFAA0A510
    pop bp
    shrd ebp, edx, 3
    call show
    mov eax, 0x01496E89
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2C
    mov ebx, 0x093A230C
    mov edx, 0x41E043DD
    mov ebp, 0x08736D85
    mov eax, 0x01494E53
    mov ecx, 0x093A231F
    pop bp
    shld edx, ebp, cl
    call show
    mov eax, 0xB69668AF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x2F
    mov ebx, 0xF1D3A119
    mov edx, 0x535F905E
    mov ebp, 0x474589B6
    mov eax, 0xB6962875
    mov ecx, 0xF1D3A10E
    pop bp
    shl ebp, 4
    call show
    mov eax, 0x6BE302D5
    call setm
    mov eax, 0x6BE362D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x32
    mov ebx, 0x006D1F25
    mov edx, 0x6EDEDCD8
    mov ebp, 0x6B8E1DF0
    mov eax, 0x6BE3020F
    mov ecx, 0x006D1F1D
    pop bp
    rcr bp, 1
    call show
    mov eax, 0x212FECFB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x35
    mov ebx, 0x0F069D31
    mov edx, 0x8A5E2952
    mov ebp, 0x2E2941CA
    mov eax, 0x212FDC21
    mov ecx, 0x0F069D0C
    pop bp
    bt ebp, edx
    call show
    mov eax, 0xD67CE721
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x38
    mov ebx, 0xF7A01B3E
    mov edx, 0x9BDD75D3
    mov ebp, 0x21DCAC1F
    mov eax, 0xD67CB77B
    mov ecx, 0xF7A01B1B
    pop bp
    btr dx, bp
    call show
    mov eax, 0x8BC9E147
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x3B
    mov ebx, 0x0639994A
    mov edx, 0xB75CC24D
    mov ebp, 0x8DF0080D
    mov eax, 0x8BC9911D
    mov ecx, 0x0639990A
    pop bp
    bsr edx, ebp
    call show
    mov eax, 0x41166B6D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x3E
    mov ebx, 0x14D31756
    mov edx, 0xD2DC0EC7
    mov ebp, 0x55C57C3B
    mov eax, 0x41166B37
    mov ecx, 0x14D31719
    pop bp
    movzx edx, bp
    call show
    mov eax, 0xF6636593
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x41
    mov ebx, 0xFD6C9563
    mov edx, 0xE45B5B48
    mov ebp, 0x0B0FD0F0
    mov eax, 0xF6634549
    mov ecx, 0xFD6C9508
    pop bp
    test ebp, edx
    call show
    mov eax, 0xABB06FB9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x44
    mov ebx, 0x0C06136F
    mov edx, 0xFFDAA7C2
    mov ebp, 0xA7B60CD6
    mov eax, 0xABB01F63
    mov ecx, 0x0C061317
    pop ebx
    shld edx, ebx, 20
    call show
    mov eax, 0x60FCE9DF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x47
    mov ebx, 0x1A9F917B
    mov edx, 0x1B59F43C
    mov ebp, 0x7A6368A4
    mov eax, 0x60FCF905
    mov ecx, 0x1A9F9106
    pop ebx
    shld dx, bx, 5
    call show
    mov eax, 0x1649D405
    call setm
    mov eax, 0x1649E405
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x4A
    mov ebx, 0x29390F88
    mov edx, 0x36D940BD
    mov ebp, 0x3F70DB8D
    mov eax, 0x1649D45F
    mov ecx, 0x29390F15
    pop ebx
    shrd ebx, edx, cl
    call show
    mov eax, 0xCB96EE2B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x4D
    mov ebx, 0x11D28D94
    mov edx, 0x48588D37
    mov ebp, 0xDA4423BF
    mov eax, 0xCB96AE71
    mov ecx, 0x11D28D04
    pop ebx
    shr ebx, cl
    call show
    mov eax, 0x80E3E851
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x50
    mov ebx, 0x206C0BA1
    mov edx, 0x63D7D9B8
    mov ebp, 0xA08F83F0
    mov eax, 0x80E3880B
    mov ecx, 0x206C0B13
    pop ebx
    rcl ebx, 3
    call show
    mov eax, 0x36306277
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x53
    mov ebx, 0x2F0589AD
    mov edx, 0x7F572632
    mov ebp, 0x1935EBDA
    mov eax, 0x3630622D
    mov ecx, 0x2F058902
    pop ebx
    bts edx, ebx
    call show
    mov eax, 0xEB7D6C9D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x56
    mov ebx, 0x179F07B9
    mov edx, 0x90D672AC
    mov ebp, 0xFCE23B24
    mov eax, 0xEB7D3C47
    mov ecx, 0x179F0711
    pop ebx
    bswap ebx
    call show
    mov eax, 0xA0CA66C3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x59
    mov ebx, 0x263885C6
    mov edx, 0xAC55BF2D
    mov ebp, 0x86F29305
    mov eax, 0xA0CA1619
    mov ecx, 0x26388500
    pop ebx
    rol bl, 1
    call show
    mov eax, 0x5616E0E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x5C
    mov ebx, 0x34D203D2
    mov edx, 0xC7D50BA7
    mov ebp, 0x62C4F33B
    mov eax, 0x5616F033
    mov ecx, 0x34D2030F
    pop ebx
    shr bh, cl
    call show
    mov eax, 0x0B63EB0F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x5F
    mov ebx, 0x436B81DE
    mov edx, 0xE3545821
    mov ebp, 0x48084AD1
    mov eax, 0x0B63CB55
    mov ecx, 0x436B811E
    pop ebx
    cmpxchg edx, ebx
    call show
    mov eax, 0xC0B0A535
    call setm
    mov eax, 0xC0B0E535
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x62
    mov ebx, 0x2C04FFEB
    mov edx, 0xF4D3A4A2
    mov ebp, 0xECB45ADE
    mov eax, 0xC0B0A56F
    mov ecx, 0x2C04FF0D
    pop ebx
    movzx edx, bx
    call show
    mov eax, 0x75FD6F5B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x65
    mov ebx, 0x3A9E7DF7
    mov edx, 0x1052F11C
    mov ebp, 0x4F6302AC
    mov eax, 0x75FD7F01
    mov ecx, 0x3A9E7D1C
    pop ebx
    test ebx, edx
    call show
    mov eax, 0x2B4A6981
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x68
    mov ebx, 0x4937FC03
    mov edx, 0x2BD23D96
    mov ebp, 0x627DA582
    mov eax, 0x2B4A595B
    mov ecx, 0x4937FC0B
    pop ebx
    xchg bl, bh
    call show
    mov eax, 0xE09763A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x6B
    mov ebx, 0x31D17A10
    mov edx, 0x3D518A17
    mov ebp, 0xD14649B7
    mov eax, 0xE097337D
    mov ecx, 0x31D17A1A
    pop ebp
    shrd edx, ebp, 9
    call show
    mov eax, 0x95E46DCD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x6E
    mov ebx, 0x406AF81C
    mov edx, 0x58D0D691
    mov ebp, 0xD58EF5D1
    mov eax, 0x95E40D17
    mov ecx, 0x406AF809
    pop ebp
    shrd dx, bp, 13
    call show
    mov eax, 0x4B30E7F3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x71
    mov ebx, 0x4F047629
    mov edx, 0x74502312
    mov ebp, 0x043491DA
    mov eax, 0x4B30E729
    mov ecx, 0x4F047618
    pop ebp
    shl ebp, 1
    call show
    mov eax, 0x007DE219
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x74
    mov ebx, 0x5D9DF435
    mov edx, 0x8FCF6F8C
    mov ebp, 0x5DE0362C
    mov eax, 0x007DC243
    mov ecx, 0x5D9DF407
    pop ebp
    sar bp, 3
    call show
    mov eax, 0xB5CAEC3F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x77
    mov ebx, 0x46377241
    mov edx, 0xA14EBC06
    mov ebp, 0xF3FDEE7E
    mov eax, 0xB5CA9C65
    mov ecx, 0x46377216
    pop ebp
    ror ebp, cl
    call show
    mov eax, 0x6B177665
    call setm
    mov eax, 0x6B176665
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x7A
    mov ebx, 0x54D0F04E
    mov edx, 0xBCCE0887
    mov ebp, 0x3FC7862B
    mov eax, 0x6B17763F
    mov ecx, 0x54D0F005
    pop ebp
    btc ebp, 5
    call show
    mov eax, 0x2064608B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x7D
    mov ebx, 0x636A6E5A
    mov edx, 0xD84D5501
    mov ebp, 0x430E3ED1
    mov eax, 0x20645051
    mov ecx, 0x636A6E14
    pop ebp
    bsf edx, ebp
    call show
    mov eax, 0xD5B16AB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x80
    mov ebx, 0x4C03EC66
    mov edx, 0xE9CCA17B
    mov ebp, 0x99B2C6D7
    mov eax, 0xD5B12A6B
    mov ecx, 0x4C03EC03
    pop ebp
    cmpxchg edx, ebp
    call show
    mov eax, 0x8AFE64D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x83
    mov ebx, 0x5A9D6A73
    mov edx, 0x054BEDFC
    mov ebp, 0xD0636EA4
    mov eax, 0x8AFE040D
    mov ecx, 0x5A9D6A12
    pop ebp
    neg bp
    call show
    mov eax, 0x404AEEFD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x86
    mov ebx, 0x6936E87F
    mov edx, 0x20CB3A76
    mov ebp, 0x297C3682
    mov eax, 0x404ADE27
    mov ecx, 0x6936E801
    pop ax
    shld eax, edx, 5
    call show
    mov eax, 0xF597E923
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x89
    mov ebx, 0x51D0668B
    mov edx, 0x324A86F0
    mov ebp, 0xA447DFA8
    mov eax, 0xF597B979
    mov ecx, 0x51D06610
    pop ax
    shrd eax, edx, 3
    call show
    mov eax, 0xAAE4E349
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x8C
    mov ebx, 0x6069E498
    mov edx, 0x4DC9D371
    mov ebp, 0xCA8D77D1
    mov eax, 0xAAE49313
    mov ecx, 0x6069E41F
    pop ax
    shld edx, eax, cl
    call show
    mov eax, 0x60316D6F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8F
    mov ebx, 0x6F0362A4
    mov edx, 0x69491FEB
    mov ebp, 0x0F320FCB
    mov eax, 0x60316D35
    mov ecx, 0x6F03620E
    pop ax
    shl eax, 4
    call show
    mov eax, 0x157E4795
    call setm
    mov eax, 0x157E6795
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x92
    mov ebx, 0x7D9CE0B0
    mov edx, 0x84C86C65
    mov ebp, 0x68E2A725
    mov eax, 0x157E474F
    mov ecx, 0x7D9CE01D
    pop ax
    rcr ax, 1
    call show
    mov eax, 0xCACB61BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x95
    mov ebx, 0x66365EBD
    mov edx, 0x9647B8E6
    mov ebp, 0xACFD7F06
    mov eax, 0xCACB2161
    mov ecx, 0x66365E0C
    pop ax
    bt eax, edx
    call show
    mov eax, 0x8017EBE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x98
    mov ebx, 0x74CFDCC9
    mov edx, 0xB1C70560
    mov ebp, 0xF4D82728
    mov eax, 0x8017FB3B
    mov ecx, 0x74CFDC1B
    pop ax
    btr dx, ax
    call show
    mov eax, 0x3564E607
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x9B
    mov ebx, 0x83695AD6
    mov edx, 0xCD4651E1
    mov ebp, 0xB60D8CD1
    mov eax, 0x3564D65D
    mov ecx, 0x83695A0A
    pop ax
    bsr edx, eax
    call show
    mov eax, 0xEAB1E02D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x9E
    mov ebx, 0x6C02D8E2
    mov edx, 0xDEC59E5B
    mov ebp, 0x86B368CF
    mov eax, 0xEAB1B077
    mov ecx, 0x6C02D819
    pop ax
    ror ah, 4
    call show
    mov eax, 0x9FFEEA53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA1
    mov ebx, 0x7A9C56EE
    mov edx, 0xFA44EAD5
    mov ebp, 0xE562DCBD
    mov eax, 0x9FFE8A09
    mov ecx, 0x7A9C5608
    pop ax
    xadd al, dl
    call show
    mov eax, 0x554B6479
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA4
    mov ebx, 0x8935D4FB
    mov edx, 0x15C43756
    mov ebp, 0xDC7EB082
    mov eax, 0x554B6423
    mov ecx, 0x8935D417
    pop ax
    movsx edx, al
    call show
    mov eax, 0x0A986E9F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA7
    mov ebx, 0x97CF5307
    mov edx, 0x314383D0
    mov ebp, 0x9D576D98
    mov eax, 0x0A983E45
    mov ecx, 0x97CF5306
    pop ax
    neg ax
    call show
    mov eax, 0xBFE518C5
    call setm
    mov eax, 0xBFE568C5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xAA
    mov ebx, 0x8068D113
    mov edx, 0x42C2D04A
    mov ebp, 0x3F8DC9D6
    mov eax, 0xBFE5181F
    mov ecx, 0x8068D115
    pop ax
    xchg eax, edx
    call show
    mov eax, 0x7531E2EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xAD
    mov ebx, 0x8F024F20
    mov edx, 0x5E421CCB
    mov ebp, 0xFA33BDCB
    mov eax, 0x7531F231
    mov ecx, 0x8F024F04
    mov ebx, [0x22FFE]
    shld edx, ebx, 20
    call show
    mov eax, 0x2A7EED11
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB0
    mov ebx, 0x9D9BCD2C
    mov edx, 0x79C16945
    mov ebp, 0xB7E5003D
    mov eax, 0x2A7ECD4B
    mov ecx, 0x9D9BCD13
    mov ebx, [0x22FFE]
    shld dx, bx, 5
    call show
    mov eax, 0xDFCBE737
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB3
    mov ebx, 0x86354B38
    mov edx, 0x8B40B5BF
    mov ebp, 0x59FEEC0F
    mov eax, 0xDFCBA76D
    mov ecx, 0x86354B02
    mov ebx, [0x22FFE]
    shrd ebx, edx, cl
    call show
    mov eax, 0x9518E15D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB6
    mov ebx, 0x94CEC945
    mov edx, 0xA6C00240
    mov ebp, 0x01D64818
    mov eax, 0x95188107
    mov ecx, 0x94CEC911
    mov ebx, [0x22FFE]
    shr ebx, cl
    call show
    mov eax, 0x4A656B83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB9
    mov ebx, 0xA3684751
    mov edx, 0xC23F4EBA
    mov ebp, 0xE90D1CD2
    mov eax, 0x4A655B59
    mov ecx, 0xA3684700
    mov ebx, [0x22FFE]
    rcl ebx, 3
    call show
    mov eax, 0xFFB265A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xBC
    mov ebx, 0x8C01C55E
    mov edx, 0xD3BE9B3B
    mov ebp, 0x73B3F0F7
    mov eax, 0xFFB23573
    mov ecx, 0x8C01C50F
    mov ebx, [0x22FFE]
    bts edx, ebx
    call show
    mov eax, 0xB4FF6FCF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xBF
    mov ebx, 0x9A9B436A
    mov edx, 0xEF3DE7B5
    mov ebp, 0x2E644CA5
    mov eax, 0xB4FF0F15
    mov ecx, 0x9A9B431E
    mov ebx, [0x22FFE]
    bswap ebx
    call show
    mov eax, 0x6A4BE9F5
    call setm
    mov eax, 0x6A4BE9F5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC2
    mov ebx, 0xA934C176
    mov edx, 0x0ABD342F
    mov ebp, 0xC37F2883
    mov eax, 0x6A4BE92F
    mov ecx, 0xA934C10D
    mov ebx, [0x22FFE]
    rol bl, 1
    call show
    mov eax, 0x1F98E41B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC5
    mov ebx, 0xB7CE3F83
    mov edx, 0x263C80B0
    mov ebp, 0xA856FB98
    mov eax, 0x1F98C441
    mov ecx, 0xB7CE3F1C
    mov ebx, [0x22FFE]
    shr bh, cl
    call show
    mov eax, 0xD4E5EE41
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC8
    mov ebx, 0xA067BD8F
    mov edx, 0x37BBCD2A
    mov ebp, 0x748223CE
    mov eax, 0xD4E59E1B
    mov ecx, 0xA067BD0B
    mov ebx, [0x22FFE]
    cmpxchg edx, ebx
    call show
    mov eax, 0x8A326867
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xCB
    mov ebx, 0xAF013B9B
    mov edx, 0x533B19A4
    mov ebp, 0x253343FC
    mov eax, 0x8A32783D
    mov ecx, 0xAF013B1A
    mov ebx, [0x22FFE]
    movzx edx, bx
    call show
    mov eax, 0x3F7F628D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xCE
    mov ebx, 0xBD9AB9A8
    mov edx, 0x6EBA6625
    mov ebp, 0x82E5EB25
    mov eax, 0x3F7F5257
    mov ecx, 0xBD9AB909
    mov ebx, [0x22FFE]
    test ebx, edx
    call show
    mov eax, 0xF4CC6CB3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD1
    mov ebx, 0xA63437B4
    mov edx, 0x8039B29F
    mov ebp, 0x52F81B07
    mov eax, 0xF4CC2C69
    mov ecx, 0xA6343718
    mov ebx, [0x22FFE]
    xchg bl, bh
    call show
    mov eax, 0xAA1966D9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xD4
    mov ebx, 0xB4CDB5C0
    mov edx, 0x9BB8FF19
    mov ebp, 0x1ED4B319
    mov eax, 0xAA190603
    mov ecx, 0xB4CDB507
    mov bx, [0x22FFF]
    shrd edx, ebx, 9
    call show
    mov eax, 0x5F65E0FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD7
    mov ebx, 0xC36733CD
    mov edx, 0xB7384B9A
    mov ebp, 0x9C02D332
    mov eax, 0x5F65E025
    mov ecx, 0xC3673316
    mov bx, [0x22FFF]
    shrd dx, bx, 13
    call show
    mov eax, 0x14B2BB25
    call setm
    mov eax, 0x14B2EB25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xDA
    mov ebx, 0xD200B1D9
    mov edx, 0xD2B79814
    mov ebp, 0xC6B20AFC
    mov eax, 0x14B2BB7F
    mov ecx, 0xD200B105
    mov bx, [0x22FFF]
    shl ebx, 1
    call show
    mov eax, 0xC9FFE54B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xDD
    mov ebx, 0xBA9A2FE5
    mov edx, 0xE436E48E
    mov ebp, 0x7365BAAE
    mov eax, 0xC9FF9511
    mov ecx, 0xBA9A2F14
    mov bx, [0x22FFF]
    sar bx, 3
    call show
    mov eax, 0x7F4C6F71
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE0
    mov ebx, 0xC933ADF2
    mov edx, 0xFFB6310F
    mov ebp, 0xB67FC283
    mov eax, 0x7F4C6F2B
    mov ecx, 0xC933AD03
    mov bx, [0x22FFF]
    ror ebx, cl
    call show
    mov eax, 0x34996997
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xE3
    mov ebx, 0xD7CD2BFE
    mov edx, 0x1B357D89
    mov ebp, 0xE3546269
    mov eax, 0x3499494D
    mov ecx, 0xD7CD2B12
    mov bx, [0x22FFF]
    btc ebx, 5
    call show
    mov eax, 0xE9E663BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE6
    mov ebx, 0xC066AA0B
    mov edx, 0x2CB4CA0A
    mov ebp, 0x298089B6
    mov eax, 0xE9E62367
    mov ecx, 0xC066AA01
    mov bx, [0x22FFF]
    bsf edx, ebx
    call show
    mov eax, 0x9F32EDE3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE9
    mov ebx, 0xCF002817
    mov edx, 0x48341684
    mov ebp, 0x5032D5F4
    mov eax, 0x9F32FD39
    mov ecx, 0xCF002810
    mov bx, [0x22FFF]
    sar bl, 3
    call show
    mov eax, 0x547FE809
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xEC
    mov ebx, 0xDD99A623
    mov edx, 0x63B362FE
    mov ebp, 0x89E67E2A
    mov eax, 0x547FD853
    mov ecx, 0xDD99A61F
    mov bx, [0x22FFF]
    xadd edx, ebx
    call show
    mov eax, 0x09CCE22F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xEF
    mov ebx, 0xEC332430
    mov edx, 0x7F32AF7F
    mov ebp, 0xE5FF961F
    mov eax, 0x09CCB275
    mov ecx, 0xEC33240E
    mov bx, [0x22FFF]
    setc bl
    call show
    mov eax, 0xBF198C55
    call setm
    mov eax, 0xBF19EC55
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF2
    mov ebx, 0xD4CCA23C
    mov edx, 0x90B1FBF9
    mov ebp, 0x6BD52E69
    mov eax, 0xBF198C0F
    mov ecx, 0xD4CCA21D
    mov bx, [0x22FFF]
    mul ebx
    call show
    mov eax, 0x7466667B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF5
    mov ebx, 0xE3662048
    mov edx, 0xAC314873
    mov ebp, 0x97004633
    mov eax, 0x74666621
    mov ecx, 0xE366200C
    mov bx, [0x22FFF]
    not bh
    call show
    mov eax, 0x29B360A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF8
    mov ebx, 0xF1FF9E55
    mov edx, 0xC7B094F4
    mov ebp, 0xD84CDEF4
    mov eax, 0x29B3407B
    mov ecx, 0xF1FF9E1B
    mov ebp, [ds:0x22FFD]
    shld ebp, edx, 5
    call show
    mov eax, 0xDF006AC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xFB
    mov ebx, 0xDA991C61
    mov edx, 0xD92FE16E
    mov ebp, 0x059906A6
    mov eax, 0xDF001A1D
    mov ecx, 0xDA991C0A
    mov ebp, [ds:0x22FFD]
    shrd ebp, edx, 3
    call show
    mov eax, 0x944CE4ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xFE
    mov ebx, 0xE9329A6D
    mov edx, 0xF4AF2DE8
    mov ebp, 0x7D7E6E80
    mov eax, 0x944CF437
    mov ecx, 0xE9329A19
    mov ebp, [ds:0x22FFD]
    shld edx, ebp, cl
    call show
    mov eax, 0x4999EF13
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x1
    mov ebx, 0xF7CC187A
    mov edx, 0x102E7A69
    mov ebp, 0xBE55D769
    mov eax, 0x4999CF49
    mov ecx, 0xF7CC1808
    mov ebp, [ds:0x22FFD]
    shl ebp, 4
    call show
    mov eax, 0xFEE6E939
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x4
    mov ebx, 0xE0659686
    mov edx, 0x21ADC6E3
    mov ebp, 0x1E833FBF
    mov eax, 0xFEE6A963
    mov ecx, 0xE0659617
    mov ebp, [ds:0x22FFD]
    rcr bp, 1
    call show
    mov eax, 0xB433E35F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x7
    mov ebx, 0xEEFF1492
    mov edx, 0x3D2D135D
    mov ebp, 0x5ACC97CD
    mov eax, 0xB4338305
    mov ecx, 0xEEFF1406
    mov ebp, [ds:0x22FFD]
    bt ebp, edx
    call show
    mov eax, 0x69805D85
    call setm
    mov eax, 0x69806D85
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA
    mov ebx, 0xFD98929F
    mov edx, 0x58AC5FDE
    mov ebp, 0x9418CF1A
    mov eax, 0x69805D5F
    mov ecx, 0xFD989215
    mov ebp, [ds:0x22FFD]
    btr dx, bp
    call show
    mov eax, 0x1ECD67AB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD
    mov ebx, 0x0C3210AB
    mov edx, 0x742BAC58
    mov ebp, 0x12FF2700
    mov eax, 0x1ECD3771
    mov ecx, 0x0C321004
    mov ebp, [ds:0x22FFD]
    bsr edx, ebp
    call show
    mov eax, 0xD41A61D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x10
    mov ebx, 0xF4CB8EB8
    mov edx, 0x85AAF8D9
    mov ebp, 0x20D19F69
    mov eax, 0xD41A110B
    mov ecx, 0xF4CB8E13
    mov ebp, [ds:0x22FFD]
    movzx edx, bp
    call show
    mov eax, 0x8966EBF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x13
    mov ebx, 0x03650CC4
    mov edx, 0xA12A4553
    mov ebp, 0x8A03E733
    mov eax, 0x8966EB2D
    mov ecx, 0x03650C02
    mov ebp, [ds:0x22FFD]
    test ebp, edx
    call show
    mov eax, 0x3EB3E61D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x16
    mov ebx, 0x11FE8AD0
    mov edx, 0xBCA991CD
    mov ebp, 0x2F4D4CCD
    mov eax, 0x3EB3C647
    mov ecx, 0x11FE8A11
    mov bp, [ds:0x22FFF]
    shld edx, ebp, 20
    call show
    mov eax, 0xF400E043
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x19
    mov ebx, 0xFA9808DD
    mov edx, 0xCE28DE4E
    mov ebp, 0x0E98A89E
    mov eax, 0xF400A019
    mov ecx, 0xFA980800
    mov bp, [ds:0x22FFF]
    shld dx, bp, 5
    call show
    mov eax, 0xA94D6A69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x1C
    mov ebx, 0x093186E9
    mov edx, 0xE9A82AC8
    mov ebp, 0xA07CFC80
    mov eax, 0xA94D7A33
    mov ecx, 0x0931860F
    mov bp, [ds:0x22FFF]
    shrd ebp, edx, cl
    call show
    mov eax, 0x5E9A648F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x1F
    mov ebx, 0x17CB04F5
    mov edx, 0x05277742
    mov ebp, 0x4951507A
    mov eax, 0x5E9A5455
    mov ecx, 0x17CB041E
    mov bp, [ds:0x22FFF]
    shr ebp, cl
    call show
    mov eax, 0x13E72EB5
    call setm
    mov eax, 0x13E76EB5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x22
    mov ebx, 0x26648302
    mov edx, 0x20A6C3C3
    mov ebp, 0x3583ADB7
    mov eax, 0x13E72E6F
    mov ecx, 0x2664830D
    mov bp, [ds:0x22FFF]
    rcl ebp, 3
    call show
    mov eax, 0xC93468DB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x25
    mov ebx, 0x0EFE010E
    mov edx, 0x3226103D
    mov ebp, 0xC7CA09D5
    mov eax, 0xC9340801
    mov ecx, 0x0EFE011C
    mov bp, [ds:0x22FFF]
    bts edx, ebp
    call show
    mov eax, 0x7E80E301
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x28
    mov ebx, 0x1D977F1A
    mov edx, 0x4DA55CB7
    mov ebp, 0x63179C1B
    mov eax, 0x7E80E35B
    mov ecx, 0x1D977F0B
    mov bp, [ds:0x22FFF]
    bswap ebp
    call show
    mov eax, 0x33CDED27
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x2B
    mov ebx, 0x2C30FD27
    mov edx, 0x6924A938
    mov ebp, 0x1FFD4000
    mov eax, 0x33CDBD7D
    mov ecx, 0x2C30FD1A
    mov bp, [ds:0x22FFF]
    xadd edx, ebp
    call show
    mov eax, 0xE91AE74D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x2E
    mov ebx, 0x14CA7B33
    mov edx, 0x7AA3F5B2
    mov ebp, 0xFDD0EC7E
    mov eax, 0xE91A9717
    mov ecx, 0x14CA7B09
    mov bp, [ds:0x22FFF]
    mul ebp
    call show
    mov eax, 0x9E676173
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x31
    mov ebx, 0x2363F940
    mov edx, 0x96234233
    mov ebp, 0xBD048833
    mov eax, 0x9E677129
    mov ecx, 0x2363F918
    mov bp, [ds:0x22FFF]
    xchg ebp, edx
    call show
    mov eax, 0x53B46B99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x34
    mov ebx, 0x31FD774C
    mov edx, 0xB1A28EAD
    mov ebp, 0x62493CD5
    mov eax, 0x53B44B43
    mov ecx, 0x31FD7707
    movzx ebx, word [0x22FFF]
    shrd edx, ebx, 9
    call show
    mov eax, 0x090165BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x37
    mov ebx, 0x4096F558
    mov edx, 0xCD21DB27
    mov ebp, 0x4997D0E7
    mov eax, 0x09012565
    mov ecx, 0x4096F516
    movzx ebx, word [0x22FFF]
    shrd dx, bx, 13
    call show
    mov eax, 0xBE4DFFE5
    call setm
    mov eax, 0xBE4DEFE5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x3A
    mov ebx, 0x29307365
    mov edx, 0xDEA127A8
    mov ebp, 0x977D8C80
    mov eax, 0xBE4DFF3F
    mov ecx, 0x29307305
    movzx ebx, word [0x22FFF]
    shl ebx, 1
    call show
    mov eax, 0x739AEA0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x3D
    mov ebx, 0x37C9F171
    mov edx, 0xFA207422
    mov ebp, 0x44532B7A
    mov eax, 0x739ADA51
    mov ecx, 0x37C9F114
    movzx ebx, word [0x22FFF]
    sar bx, 3
    call show
    mov eax, 0x28E7E431
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x40
    mov ebx, 0x46636F7D
    mov edx, 0x159FC09C
    mov ebp, 0x6E84DB4C
    mov eax, 0x28E7B46B
    mov ecx, 0x46636F03
    movzx ebx, word [0x22FFF]
    ror ebx, cl
    call show
    mov eax, 0xDE34EE57
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x43
    mov ebx, 0x2EFCED8A
    mov edx, 0x271F0D1D
    mov ebp, 0xF0C863DD
    mov eax, 0xDE348E0D
    mov ecx, 0x2EFCED12
    movzx ebx, word [0x22FFF]
    btc ebx, 5
    call show
    mov eax, 0x9381687D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x46
    mov ebx, 0x3D966B96
    mov edx, 0x429E5997
    mov ebp, 0xAE1703EB
    mov eax, 0x93816827
    mov ecx, 0x3D966B01
    movzx ebx, word [0x22FFF]
    bsf edx, ebx
    call show
    mov eax, 0x48CE62A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x49
    mov ebx, 0x4C2FE9A2
    mov edx, 0x5E1DA611
    mov ebp, 0x04E1AB01
    mov eax, 0x48CE4279
    mov ecx, 0x4C2FE910
    movzx ebx, word [0x22FFF]
    sar bl, 3
    call show
    mov eax, 0xFE1B6CC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x4C
    mov ebx, 0x34C967AF
    mov edx, 0x6F9CF292
    mov ebp, 0xCAD27B66
    mov eax, 0xFE1B1C13
    mov ecx, 0x34C9671F
    movzx ebx, word [0x22FFF]
    xadd edx, ebx
    call show
    mov eax, 0xB367E6EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4F
    mov ebx, 0x4362E5BB
    mov edx, 0x8B1C3F0C
    mov ebp, 0xF0051354
    mov eax, 0xB367F635
    mov ecx, 0x4362E50E
    movzx ebx, word [0x22FFF]
    setc bl
    call show
    mov eax, 0x68B4D115
    call setm
    mov eax, 0x68B4E115
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x52
    mov ebx, 0x51FC63C7
    mov edx, 0xA69B8B86
    mov ebp, 0x3948B2D2
    mov eax, 0x68B4D14F
    mov ecx, 0x51FC631D
    movzx ebx, word [0x22FFF]
    mul ebx
    call show
    mov eax, 0x1E01EB3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x55
    mov ebx, 0x6095E1D4
    mov edx, 0xC21AD807
    mov ebp, 0x7E944AEF
    mov eax, 0x1E01AB61
    mov ecx, 0x6095E10C
    movzx ebx, word [0x22FFF]
    not bh
    call show
    mov eax, 0xD34EE561
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x58
    mov ebx, 0x492F5FE0
    mov edx, 0xD39A2481
    mov ebp, 0x9A61DA81
    mov eax, 0xD34E853B
    mov ecx, 0x492F5F1B
    movsx ebx, word [0x22FFF]
    shld ebx, edx, 5
    call show
    mov eax, 0x889B6F87
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x5B
    mov ebx, 0x57C8DDED
    mov edx, 0xEF197102
    mov ebp, 0xDF53826A
    mov eax, 0x889B5F5D
    mov ecx, 0x57C8DD0A
    movsx ebx, word [0x22FFF]
    shrd ebx, edx, 3
    call show
    mov eax, 0x3DE869AD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x5E
    mov ebx, 0x66625BF9
    mov edx, 0x0A98BD7C
    mov ebp, 0x5B8A6254
    mov eax, 0x3DE83977
    mov ecx, 0x66625B19
    movsx ebx, word [0x22FFF]
    shld edx, ebx, cl
    call show
    mov eax, 0xF33563D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x61
    mov ebx, 0x4EFBDA05
    mov edx, 0x1C1809F6
    mov ebp, 0xBDCEC9D6
    mov eax, 0xF3351309
    mov ecx, 0x4EFBDA08
    movsx ebx, word [0x22FFF]
    shl ebx, 4
    call show
    mov eax, 0xA881EDF9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x64
    mov ebx, 0x5D955812
    mov edx, 0x37975677
    mov ebp, 0xF514B5EB
    mov eax, 0xA881ED23
    mov ecx, 0x5D955817
    movsx ebx, word [0x22FFF]
    rcr bx, 1
    call show
    mov eax, 0x5DCEE81F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x67
    mov ebx, 0x6C2ED61E
    mov edx, 0x5316A2F1
    mov ebp, 0x31E01E01
    mov eax, 0x5DCEC845
    mov ecx, 0x6C2ED606
    movsx ebx, word [0x22FFF]
    bt ebx, edx
    call show
    mov eax, 0x131BA245
    call setm
    mov eax, 0x131BE245
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x6A
    mov ebx, 0x7AC8542A
    mov edx, 0x6E95EF6B
    mov ebp, 0x69D3F66F
    mov eax, 0x131BA21F
    mov ecx, 0x7AC85415
    movsx ebx, word [0x22FFF]
    btr dx, bx
    call show
    mov eax, 0xC8686C6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x6D
    mov ebx, 0x6361D237
    mov edx, 0x80153BEC
    mov ebp, 0xAB09AE5C
    mov eax, 0xC8687C31
    mov ecx, 0x6361D204
    movsx ebx, word [0x22FFF]
    bsr edx, ebx
    call show
    mov eax, 0x7DB56691
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x70
    mov ebx, 0x71FB5043
    mov edx, 0x9B948866
    mov ebp, 0x0C4E06D2
    mov eax, 0x7DB5564B
    mov ecx, 0x71FB5013
    movsx ebx, word [0x22FFF]
    ror bh, 4
    call show
    mov eax, 0x330260B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x73
    mov ebx, 0x8094CE4F
    mov edx, 0xB713D4E0
    mov ebp, 0xB396FEF8
    mov eax, 0x3302306D
    mov ecx, 0x8094CE02
    movsx ebx, word [0x22FFF]
    xadd bl, dl
    call show
    mov eax, 0xE84F6ADD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x76
    mov ebx, 0x692E4C5C
    mov edx, 0xC8932161
    mov ebp, 0x81614681
    mov eax, 0xE84F0A07
    mov ecx, 0x692E4C11
    movsx ebx, word [0x22FFF]
    movsx edx, bl
    call show
    mov eax, 0x9D9BE503
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x79
    mov ebx, 0x77C7CA68
    mov edx, 0xE4126DDB
    mov ebp, 0xEA5C2F6B
    mov eax, 0x9D9BE559
    mov ecx, 0x77C7CA00
    movsx ebx, word [0x22FFF]
    neg bx
    call show
    mov eax, 0x52E8EF29
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x7C
    mov ebx, 0x86614875
    mov edx, 0xFF91BA5C
    mov ebp, 0xD489F75C
    mov eax, 0x52E8BF73
    mov ecx, 0x8661480F
    movsx ebx, word [0x22FFF]
    xchg ebx, edx
    call show
    mov eax, 0x0835E94F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7F
    mov ebx, 0x94FAC681
    mov edx, 0x1B1106D6
    mov ebp, 0x9CCF5FCE
    mov eax, 0x08359915
    mov ecx, 0x94FAC61E
    mov ebx, [0x2280E]
    shld edx, ebx, 20
    call show
    mov eax, 0xBD827375
    call setm
    mov eax, 0xBD826375
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x82
    mov ebx, 0x7D94448D
    mov edx, 0x2C905350
    mov ebp, 0xC01637F8
    mov eax, 0xBD82732F
    mov ecx, 0x7D94440D
    mov ebx, [0x2280E]
    shld dx, bx, 5
    call show
    mov eax, 0x72CF6D9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x85
    mov ebx, 0x8C2DC29A
    mov edx, 0x480F9FD1
    mov ebp, 0xFEE28F01
    mov eax, 0x72CF4D41
    mov ecx, 0x8C2DC21C
    mov ebx, [0x2280E]
    shrd ebx, edx, cl
    call show
    mov eax, 0x281C67C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x88
    mov ebx, 0x9AC740A6
    mov edx, 0x638EEC4B
    mov ebp, 0xB2DB6767
    mov eax, 0x281C271B
    mov ecx, 0x9AC7400B
    mov ebx, [0x2280E]
    shr ebx, cl
    call show
    mov eax, 0xDD6961E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8B
    mov ebx, 0x8360BEB2
    mov edx, 0x750E38C5
    mov ebp, 0x5E09BF55
    mov eax, 0xDD69013D
    mov ecx, 0x8360BE1A
    mov ebx, [0x2280E]
    rcl ebx, 3
    call show
    mov eax, 0x92B5EC0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x8E
    mov ebx, 0x91FA3CBF
    mov edx, 0x908D8546
    mov ebp, 0x034FE0B2
    mov eax, 0x92B5DC57
    mov ecx, 0x91FA3C09
    mov ebx, [0x2280E]
    bts edx, ebx
    call show
    mov eax, 0x4802E633
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x91
    mov ebx, 0xA093BACB
    mov edx, 0xAC0CD1C0
    mov ebp, 0xE8910CF8
    mov eax, 0x4802B669
    mov ecx, 0xA093BA18
    mov ebx, [0x2280E]
    bswap ebx
    call show
    mov eax, 0xFD4FE059
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x94
    mov ebx, 0x892D38D7
    mov edx, 0xBD8C1E3A
    mov ebp, 0x7462A88E
    mov eax, 0xFD4F9003
    mov ecx, 0x892D3807
    mov ebx, [0x2280E]
    rol bl, 1
    call show
    mov eax, 0xB29C6A7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x97
    mov ebx, 0x97C6B6E4
    mov edx, 0xD90B6ABB
    mov ebp, 0x255ADC9B
    mov eax, 0xB29C6A25
    mov ecx, 0x97C6B616
    mov ebx, [0x2280E]
    shr bh, cl
    call show
    mov eax, 0x67E944A5
    call setm
    mov eax, 0x67E964A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x9A
    mov ebx, 0xA66034F0
    mov edx, 0xF48AB735
    mov ebp, 0xC1897055
    mov eax, 0x67E9447F
    mov ecx, 0xA6603405
    mov ebx, [0x2280E]
    cmpxchg edx, ebx
    call show
    mov eax, 0x1D366ECB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x9D
    mov ebx, 0xB4F9B2FC
    mov edx, 0x100A03AF
    mov ebp, 0xA9CFAC37
    mov eax, 0x1D361E11
    mov ecx, 0xB4F9B214
    mov ebx, [0x2280E]
    movzx edx, bx
    call show
    mov eax, 0xD282E8F1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA0
    mov ebx, 0x9D933109
    mov edx, 0x21895030
    mov ebp, 0x4F11C9F8
    mov eax, 0xD282F82B
    mov ecx, 0x9D933103
    mov ebx, [0x2280E]
    test ebx, edx
    call show
    mov eax, 0x87CFE317
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA3
    mov ebx, 0xAC2CAF15
    mov edx, 0x3D089CAA
    mov ebp, 0x2BE37C02
    mov eax, 0x87CFD34D
    mov ecx, 0xAC2CAF12
    mov ebx, [0x2280E]
    xchg bl, bh
    call show
    mov eax, 0x3D1CED3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA6
    mov ebx, 0xBAC62D22
    mov edx, 0x5887E92B
    mov ebp, 0x87DA801F
    mov eax, 0x3D1CAD67
    mov ecx, 0xBAC62D01
    mov bl, [0x22802]
    shrd edx, ebx, 9
    call show
    mov eax, 0xF269E763
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA9
    mov ebx, 0xA35FAB2E
    mov edx, 0x6A0735A5
    mov ebp, 0x51362C4D
    mov eax, 0xF2698739
    mov ecx, 0xA35FAB10
    mov bl, [0x22802]
    shrd dx, bx, 13
    call show
    mov eax, 0xA7B66189
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xAC
    mov ebx, 0xB1F9293A
    mov edx, 0x8586821F
    mov ebp, 0x164F48B3
    mov eax, 0xA7B66153
    mov ecx, 0xB1F9291F
    mov bl, [0x22802]
    shl ebx, 1
    call show
    mov eax, 0x5D036BAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xAF
    mov ebx, 0xC092A747
    mov edx, 0xA105CEA0
    mov ebp, 0x9D919CE8
    mov eax, 0x5D033B75
    mov ecx, 0xC092A70E
    mov bl, [0x22802]
    sar bx, 3
    call show
    mov eax, 0x125015D5
    call setm
    mov eax, 0x125065D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB2
    mov ebx, 0xCF2C2553
    mov edx, 0xBC851B1A
    mov ebp, 0xDD7C3086
    mov eax, 0x1250150F
    mov ecx, 0xCF2C251D
    mov bl, [0x22802]
    ror ebx, cl
    call show
    mov eax, 0xC79CEFFB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB5
    mov ebx, 0xB7C5A35F
    mov edx, 0xCE046794
    mov ebp, 0x70594CA4
    mov eax, 0xC79CEF21
    mov ecx, 0xB7C5A30C
    mov bl, [0x22802]
    btc ebx, 5
    call show
    mov eax, 0x7CE9EA21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB8
    mov ebx, 0xC65F216C
    mov edx, 0xE983B415
    mov ebp, 0xBAB6EB4D
    mov eax, 0x7CE9CA7B
    mov ecx, 0xC65F211B
    mov bl, [0x22802]
    bsf edx, ebx
    call show
    mov eax, 0x3236E447
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xBB
    mov ebx, 0xD4F89F78
    mov edx, 0x0503008F
    mov ebp, 0xE6CE3B3F
    mov eax, 0x3236A41D
    mov ecx, 0xD4F89F0A
    mov bl, [0x22802]
    sar bl, 3
    call show
    mov eax, 0xE7836E6D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xBE
    mov ebx, 0xBD921D84
    mov edx, 0x16824D09
    mov ebp, 0x5A1163E9
    mov eax, 0xE7837E37
    mov ecx, 0xBD921D19
    mov bl, [0x22802]
    xadd edx, ebx
    call show
    mov eax, 0x9CD06893
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC1
    mov ebx, 0xCC2B9B91
    mov edx, 0x3201998A
    mov ebp, 0x50FBC302
    mov eax, 0x9CD05849
    mov ecx, 0xCC2B9B08
    mov bl, [0x22802]
    setc bl
    call show
    mov eax, 0x521D62B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC4
    mov ebx, 0xDAC5199D
    mov edx, 0x4D80E604
    mov ebp, 0x88D82B24
    mov eax, 0x521D3263
    mov ecx, 0xDAC51917
    mov bl, [0x22802]
    mul ebx
    call show
    mov eax, 0x076A6CDF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC7
    mov ebx, 0xE95E97A9
    mov edx, 0x6900327E
    mov ebp, 0xEE349B76
    mov eax, 0x076A0C05
    mov ecx, 0xE95E9706
    mov bl, [0x22802]
    not bh
    call show
    mov eax, 0xBCB6E705
    call setm
    mov eax, 0xBCB6E705
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xCA
    mov ebx, 0xD1F815B6
    mov edx, 0x7A7F7EFF
    mov ebp, 0x6D4EF2B3
    mov eax, 0xBCB6E75F
    mov ecx, 0xD1F81515
    mov bh, [0x22803]
    shld ebx, edx, 5
    call show
    mov eax, 0x7203E12B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xCD
    mov ebx, 0xE09193C2
    mov edx, 0x95FECB79
    mov ebp, 0x929252E9
    mov eax, 0x7203C171
    mov ecx, 0xE0919304
    mov bh, [0x22803]
    shrd ebx, edx, 3
    call show
    mov eax, 0x2750EB51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xD0
    mov ebx, 0xEF2B11CF
    mov edx, 0xB17E17FA
    mov ebp, 0xC87B8A9E
    mov eax, 0x27509B0B
    mov ecx, 0xEF2B1113
    mov bh, [0x22803]
    shld edx, ebx, cl
    call show
    mov eax, 0xDC9D6577
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD3
    mov ebx, 0xD7C48FDB
    mov edx, 0xC2FD6474
    mov ebp, 0x0B59FAAC
    mov eax, 0xDC9D752D
    mov ecx, 0xD7C48F02
    mov bh, [0x22803]
    shl ebx, 4
    call show
    mov eax, 0x91EA6F9D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD6
    mov ebx, 0xE65E0DE7
    mov edx, 0xDE7CB0EE
    mov ebp, 0x77B4427A
    mov eax, 0x91EA4F47
    mov ecx, 0xE65E0D11
    mov bh, [0x22803]
    rcr bx, 1
    call show
    mov eax, 0x473769C3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD9
    mov ebx, 0xF4F78BF4
    mov edx, 0xF9FBFD6F
    mov ebp, 0xB3C0A237
    mov eax, 0x47372919
    mov ecx, 0xF4F78B00
    mov bh, [0x22803]
    bt ebx, edx
    call show
    mov eax, 0xFC8463E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xDC
    mov ebx, 0xDD910A00
    mov edx, 0x0B7B49E9
    mov ebp, 0x211509E9
    mov eax, 0xFC840333
    mov ecx, 0xDD910A0F
    mov bh, [0x22803]
    btr dx, bx
    call show
    mov eax, 0xB1D0EE0F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xDF
    mov ebx, 0xEC2A880C
    mov edx, 0x26FA9663
    mov ebp, 0x5DFA5603
    mov eax, 0xB1D0DE55
    mov ecx, 0xEC2A881E
    mov bh, [0x22803]
    bsr edx, ebx
    call show
    mov eax, 0x671DB835
    call setm
    mov eax, 0x671DE835
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE2
    mov ebx, 0xFAC40619
    mov edx, 0x4279E2E4
    mov ebp, 0x9DD9BE2C
    mov eax, 0x671DB86F
    mov ecx, 0xFAC4060D
    mov bh, [0x22803]
    ror bh, 4
    call show
    mov eax, 0x1C6AE25B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE5
    mov ebx, 0x095D8425
    mov edx, 0x5DF92F5E
    mov ebp, 0x1537167E
    mov eax, 0x1C6A9201
    mov ecx, 0x095D841C
    mov bh, [0x22803]
    xadd bl, dl
    call show
    mov eax, 0xD1B76C81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE8
    mov ebx, 0xF1F70231
    mov edx, 0x6F787BD8
    mov ebp, 0x20406EB0
    mov eax, 0xD1B76C5B
    mov ecx, 0xF1F7020B
    mov bh, [0x22803]
    movsx edx, bl
    call show
    mov eax, 0x870466A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xEB
    mov ebx, 0x0090803E
    mov edx, 0x8AF7C859
    mov ebp, 0x8794C699
    mov eax, 0x8704467D
    mov ecx, 0x0090801A
    mov bh, [0x22803]
    neg bx
    call show
    mov eax, 0x3C5160CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xEE
    mov ebx, 0x0F29FE4A
    mov edx, 0xA67714D3
    mov ebp, 0x3378DE87
    mov eax, 0x3C512017
    mov ecx, 0x0F29FE09
    mov bh, [0x22803]
    xchg ebx, edx
    call show
    mov eax, 0xF19DEAF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF1
    mov ebx, 0xF7C37C57
    mov edx, 0xB7F66154
    mov ebp, 0x065E86A4
    mov eax, 0xF19DFA29
    mov ecx, 0xF7C37C18
    lodsb
    shld edx, eax, 20
    call show
    mov eax, 0xA6EAE519
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF4
    mov ebx, 0x065CFA63
    mov edx, 0xD375ADCE
    mov ebp, 0xA0B62F7A
    mov eax, 0xA6EAD543
    mov ecx, 0x065CFA07
    lodsb
    shld dx, ax, 5
    call show
    mov eax, 0x5C37EF3F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF7
    mov ebx, 0x14F6786F
    mov edx, 0xEEF4FA48
    mov ebp, 0x48C1D750
    mov eax, 0x5C37AF65
    mov ecx, 0x14F67816
    lodsb
    shrd eax, edx, cl
    call show
    mov eax, 0x11848965
    call setm
    mov eax, 0x1184E965
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xFA
    mov ebx, 0x238FF67C
    mov edx, 0x0A7446C9
    mov ebp, 0x320B7F19
    mov eax, 0x1184893F
    mov ecx, 0x238FF605
    lodsb
    shr eax, cl
    call show
    mov eax, 0xC6D1638B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xFD
    mov ebx, 0x0C297488
    mov edx, 0x1BF39343
    mov ebp, 0xCAF81703
    mov eax, 0xC6D16351
    mov ecx, 0x0C297414
    lodsb
    rcl eax, 3
    call show
    mov eax, 0x7C1E6DB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x0
    mov ebx, 0x1AC2F294
    mov edx, 0x3772DFBD
    mov ebp, 0x66DCCF25
    mov eax, 0x7C1E3D6B
    mov ecx, 0x1AC2F203
    lodsb
    bts edx, eax
    call show
    mov eax, 0x316B67D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3
    mov ebx, 0x295C70A1
    mov edx, 0x52F22C3E
    mov ebp, 0x18376776
    mov eax, 0x316B170D
    mov ecx, 0x295C7012
    lodsb
    bswap eax
    call show
    mov eax, 0xE6B7E1FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x6
    mov ebx, 0x11F5EEAD
    mov edx, 0x647178B8
    mov ebp, 0xF7421F50
    mov eax, 0xE6B7F127
    mov ecx, 0x11F5EE01
    lodsb
    rol al, 1
    call show
    mov eax, 0x9C04EC23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x9
    mov ebx, 0x208F6CB9
    mov edx, 0x7FF0C532
    mov ebp, 0xBC8BA09A
    mov eax, 0x9C04CC79
    mov ecx, 0x208F6C10
    lodsb
    shr ah, cl
    call show
    mov eax, 0x5151E649
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC
    mov ebx, 0x2F28EAC6
    mov edx, 0x9B7011B3
    mov ebp, 0x7E794C8F
    mov eax, 0x5151A613
    mov ecx, 0x2F28EA1F
    lodsb
    cmpxchg edx, eax
    call show
    mov eax, 0x069EE06F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF
    mov ebx, 0x3DC268D2
    mov edx, 0xB6EF5E2D
    mov ebp, 0x3B5CE8BD
    mov eax, 0x069E8035
    mov ecx, 0x3DC2680E
    lodsb
    movzx edx, ax
    call show
    mov eax, 0xBBEB5A95
    call setm
    mov eax, 0xBBEB6A95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x12
    mov ebx, 0x265BE6DE
    mov edx, 0xC86EAAA7
    mov ebp, 0x9DB0BC4B
    mov eax, 0xBBEB5A4F
    mov ecx, 0x265BE61D
    lodsb
    test eax, edx
    call show
    mov eax, 0x713864BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x15
    mov ebx, 0x34F564EB
    mov edx, 0xE3EDF728
    mov ebp, 0x45CD5050
    mov eax, 0x71383461
    mov ecx, 0x34F5640C
    lodsb
    xchg al, ah
    call show
    mov eax, 0x26856EE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x18
    mov ebx, 0x438EE2F7
    mov edx, 0xFF6D43A2
    mov ebp, 0x650BEC16
    mov eax, 0x26850E3B
    mov ecx, 0x438EE21B
    lodsw
    shrd edx, eax, 9
    call show
    mov eax, 0xDBD1E907
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x1B
    mov ebx, 0x2C286104
    mov edx, 0x10EC9023
    mov ebp, 0xF7F98803
    mov eax, 0xDBD1E95D
    mov ecx, 0x2C28610A
    lodsw
    shrd dx, ax, 13
    call show
    mov eax, 0x911EE32D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1E
    mov ebx, 0x3AC1DF10
    mov edx, 0x2C6BDC9D
    mov ebp, 0xABDF1C3D
    mov eax, 0x911EC377
    mov ecx, 0x3AC1DF19
    lodsw
    shl eax, 1
    call show
    mov eax, 0x466BED53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x21
    mov ebx, 0x495B5D1C
    mov edx, 0x47EB2917
    mov ebp, 0x0F30C04F
    mov eax, 0x466B9D09
    mov ecx, 0x495B5D08
    lodsw
    sar ax, 3
    call show
    mov eax, 0xFBB86779
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x24
    mov ebx, 0x31F4DB29
    mov edx, 0x596A7598
    mov ebp, 0xCA4CAC50
    mov eax, 0xFBB87723
    mov ecx, 0x31F4DB17
    lodsw
    ror eax, cl
    call show
    mov eax, 0xB105619F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x27
    mov ebx, 0x408E5935
    mov edx, 0x74E9C212
    mov ebp, 0xF18B08AA
    mov eax, 0xB1055145
    mov ecx, 0x408E5906
    lodsw
    btc eax, 5
    call show
    mov eax, 0x66522BC5
    call setm
    mov eax, 0x66526BC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x2A
    mov ebx, 0x4F27D741
    mov edx, 0x90690E8C
    mov ebp, 0x2975FC84
    mov eax, 0x66522B1F
    mov ecx, 0x4F27D715
    lodsw
    bsf edx, eax
    call show
    mov eax, 0x1B9F65EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x2D
    mov ebx, 0x5DC1554E
    mov edx, 0xABE85B0D
    mov ebp, 0x465E50A5
    mov eax, 0x1B9F0531
    mov ecx, 0x5DC15504
    lodsw
    sar al, 3
    call show
    mov eax, 0xD0EBE011
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x30
    mov ebx, 0x465AD35A
    mov edx, 0xBD67A787
    mov ebp, 0x96B1334B
    mov eax, 0xD0EBE04B
    mov ecx, 0x465AD313
    lodsw
    xadd edx, eax
    call show
    mov eax, 0x8638EA37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x33
    mov ebx, 0x54F45166
    mov edx, 0xD8E6F401
    mov ebp, 0xD2CCEB51
    mov eax, 0x8638BA6D
    mov ecx, 0x54F45102
    lodsw
    setc al
    call show
    mov eax, 0x3B85E45D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x36
    mov ebx, 0x638DCF73
    mov edx, 0xF4664082
    mov ebp, 0x58085B2E
    mov eax, 0x3B859407
    mov ecx, 0x638DCF11
    lodsw
    mul eax
    call show
    mov eax, 0xF0D26E83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x39
    mov ebx, 0x4C274D7F
    mov edx, 0x05E58CFC
    mov ebp, 0xBCF523FC
    mov eax, 0xF0D26E59
    mov ecx, 0x4C274D00
    lodsw
    not ah
    call show
    mov eax, 0xA61F68A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x3C
    mov ebx, 0x5AC0CB8C
    mov edx, 0x2164D97D
    mov ebp, 0xFCDF8325
    mov eax, 0xA61F4873
    mov ecx, 0x5AC0CB0F
    lodsd
    shld eax, edx, 5
    call show
    mov eax, 0x5B6C62CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x3F
    mov ebx, 0x695A4998
    mov edx, 0x3CE425F7
    mov ebp, 0x32366B57
    mov eax, 0x5B6C2215
    mov ecx, 0x695A491E
    lodsd
    shrd eax, edx, 3
    call show
    mov eax, 0x10B8FCF5
    call setm
    mov eax, 0x10B8ECF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x42
    mov ebx, 0x77F3C7A4
    mov edx, 0x58637271
    mov ebp, 0x674B3B51
    mov eax, 0x10B8FC2F
    mov ecx, 0x77F3C70D
    lodsd
    shld edx, eax, cl
    call show
    mov eax, 0xC605E71B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x45
    mov ebx, 0x608D45B1
    mov edx, 0x69E2BEF2
    mov ebp, 0xA68892AA
    mov eax, 0xC605D741
    mov ecx, 0x608D451C
    lodsd
    shl eax, 4
    call show
    mov eax, 0x7B52E141
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x48
    mov ebx, 0x6F26C3BD
    mov edx, 0x85620B6C
    mov ebp, 0x147472FC
    mov eax, 0x7B52B11B
    mov ecx, 0x6F26C30B
    lodsd
    rcr ax, 1
    call show
    mov eax, 0x309FEB67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4B
    mov ebx, 0x7DC041C9
    mov edx, 0xA0E157E6
    mov ebp, 0x4D5FCAAE
    mov eax, 0x309F8B3D
    mov ecx, 0x7DC0411A
    lodsd
    bt eax, edx
    call show
    mov eax, 0xE5EC658D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4E
    mov ebx, 0x6659BFD6
    mov edx, 0xB260A467
    mov ebp, 0x83B5DA5B
    mov eax, 0xE5EC6557
    mov ecx, 0x6659BF09
    lodsd
    btr dx, ax
    call show
    mov eax, 0x9B396FB3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x51
    mov ebx, 0x74F33DE2
    mov edx, 0xCDDFF0E1
    mov ebp, 0xEFCA0251
    mov eax, 0x9B393F69
    mov ecx, 0x74F33D18
    lodsd
    bsr edx, eax
    call show
    mov eax, 0x508669D9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x54
    mov ebx, 0x838CBBEE
    mov edx, 0xE95F3D5B
    mov ebp, 0xD30AA237
    mov eax, 0x50861903
    mov ecx, 0x838CBB07
    lodsd
    ror ah, 4
    call show
    mov eax, 0x05D2E3FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x57
    mov ebx, 0x922639FB
    mov edx, 0x04DE89DC
    mov ebp, 0x97F4CA04
    mov eax, 0x05D2F325
    mov ecx, 0x92263916
    lodsd
    xadd al, dl
    call show
    mov eax, 0xBB1FCE25
    call setm
    mov eax, 0xBB1FEE25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x5A
    mov ebx, 0x7ABFB807
    mov edx, 0x165DD656
    mov ebp, 0xC1A07622
    mov eax, 0xBB1FCE7F
    mov ecx, 0x7ABFB805
    lodsd
    movsx edx, al
    call show
    mov eax, 0x706CE84B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x5D
    mov ebx, 0x89593613
    mov edx, 0x31DD22D0
    mov ebp, 0xF9359E58
    mov eax, 0x706CA811
    mov ecx, 0x89593614
    lodsd
    neg ax
    call show
    mov eax, 0x25B9E271
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x60
    mov ebx, 0x97F2B420
    mov edx, 0x4D5C6F51
    mov ebp, 0xB24B3651
    mov eax, 0x25B9822B
    mov ecx, 0x97F2B403
    lodsd
    xchg eax, edx
    call show
    mov eax, 0xDB066C97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x63
    mov ebx, 0x00022840
    mov edx, 0x5EDBBBCB
    mov ebp, 0x5B8A6EBB
    mov eax, 0xDB065C4D
    mov ecx, 0x808C3212
    xlatb
    shld edx, eax, 20
    call show
    mov eax, 0x905366BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x66
    mov ebx, 0x00022840
    mov edx, 0x7A5B084C
    mov ebp, 0x1F768684
    mov eax, 0x90533667
    mov ecx, 0x8F25B001
    xlatb
    shld dx, ax, 5
    call show
    mov eax, 0x45A060E3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x69
    mov ebx, 0x00022840
    mov edx, 0x95DA54C6
    mov ebp, 0xD81F3EA6
    mov eax, 0x45A01039
    mov ecx, 0x9DBF2E10
    xlatb
    shrd eax, edx, cl
    call show
    mov eax, 0xFAECEB09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x6C
    mov ebx, 0x00022840
    mov edx, 0xA759A140
    mov ebp, 0x7CB44758
    mov eax, 0xFAECEB53
    mov ecx, 0x8658AC1F
    xlatb
    shr eax, cl
    call show
    mov eax, 0xB039E52F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x6F
    mov ebx, 0x00022840
    mov edx, 0xC2D8EDC1
    mov ebp, 0x24CBEF71
    mov eax, 0xB039C575
    mov ecx, 0x94F22A0E
    xlatb
    rcl eax, 3
    call show
    mov eax, 0x65869F55
    call setm
    mov eax, 0x6586EF55
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x72
    mov ebx, 0x00022840
    mov edx, 0xDE583A3B
    mov ebp, 0xC60D373F
    mov eax, 0x65869F0F
    mov ecx, 0xA38BA81D
    xlatb
    bts edx, eax
    call show
    mov eax, 0x1AD3697B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x75
    mov ebx, 0x00022840
    mov edx, 0xF9D786B5
    mov ebp, 0xA8F65F0D
    mov eax, 0x1AD37921
    mov ecx, 0xB225260C
    xlatb
    bswap eax
    call show
    mov eax, 0xD02063A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x78
    mov ebx, 0x00022840
    mov edx, 0x0B56D336
    mov ebp, 0x4A9EF722
    mov eax, 0xD020537B
    mov ecx, 0x9ABEA41B
    xlatb
    rol al, 1
    call show
    mov eax, 0x856D6DC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7B
    mov ebx, 0x00022840
    mov edx, 0x26D61FB0
    mov ebp, 0x2C350F48
    mov eax, 0x856D2D1D
    mov ecx, 0xA958220A
    xlatb
    shr ah, cl
    call show
    mov eax, 0x3ABA67ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7E
    mov ebx, 0x00022840
    mov edx, 0x42556C2A
    mov ebp, 0x8D4BA776
    mov eax, 0x3ABA0737
    mov ecx, 0xB7F1A019
    xlatb
    cmpxchg edx, eax
    call show
    mov eax, 0xF006E213
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x81
    mov ebx, 0x00022840
    mov edx, 0x53D4B8AB
    mov ebp, 0x508DFCBB
    mov eax, 0xF006E249
    mov ecx, 0xA08B1E08
    xlatb
    movzx edx, ax
    call show
    mov eax, 0xA553EC39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x84
    mov ebx, 0x00022840
    mov edx, 0x6F540525
    mov ebp, 0x0A77208D
    mov eax, 0xA553BC63
    mov ecx, 0xAF249C17
    xlatb
    test eax, edx
    call show
    mov eax, 0x5AA0E65F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x87
    mov ebx, 0x00022840
    mov edx, 0x8AD3519F
    mov ebp, 0xE71E8C9F
    mov eax, 0x5AA09605
    mov ecx, 0xBDBE1A06
    xlatb
    xchg al, ah
    call show
    mov eax, 0x0FED7085
    call setm
    mov eax, 0x0FED6085
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x8A
    mov ebx, 0xCC5798CD
    mov edx, 0xA6529E20
    mov ebp, 0xC3BAE848
    mov eax, 0x0FED705F
    mov ecx, 0xCC579815
    xchg ebx, [esi]
    shrd edx, ebx, 9
    call show
    mov eax, 0xC53A6AAB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x8D
    mov ebx, 0xB4F116D9
    mov edx, 0xB7D1EA9A
    mov ebp, 0x71CB5C72
    mov eax, 0xC53A4A71
    mov ecx, 0xB4F11604
    xchg ebx, [esi]
    shrd dx, bx, 13
    call show
    mov eax, 0x7A8764D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x90
    mov ebx, 0xC38A94E6
    mov edx, 0xD351371B
    mov ebp, 0xB90DB037
    mov eax, 0x7A87240B
    mov ecx, 0xC38A9413
    xchg ebx, [esi]
    shl ebx, 1
    call show
    mov eax, 0x2FD3EEF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x93
    mov ebx, 0xD22412F2
    mov edx, 0xEED08395
    mov ebp, 0xFDF7EC05
    mov eax, 0x2FD3FE2D
    mov ecx, 0xD2241202
    xchg ebx, [esi]
    sar bx, 3
    call show
    mov eax, 0xE520E91D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x96
    mov ebx, 0xBABD90FE
    mov edx, 0x004FD00F
    mov ebp, 0x5F9D49E3
    mov eax, 0xE520D947
    mov ecx, 0xBABD9011
    xchg ebx, [esi]
    ror ebx, cl
    call show
    mov eax, 0x9A6DE343
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x99
    mov ebx, 0xC9570F0B
    mov edx, 0x1BCF1C90
    mov ebp, 0x533ABC48
    mov eax, 0x9A6DB319
    mov ecx, 0xC9570F00
    xchg ebx, [esi]
    btc ebx, 5
    call show
    mov eax, 0x4FBAED69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x9C
    mov ebx, 0xD7F08D17
    mov edx, 0x374E690A
    mov ebp, 0x984A007E
    mov eax, 0x4FBA8D33
    mov ecx, 0xD7F08D0F
    xchg ebx, [esi]
    bsf edx, ebx
    call show
    mov eax, 0x0507678F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x9F
    mov ebx, 0xE68A0B23
    mov edx, 0x52CDB584
    mov ebp, 0xE38D6CAC
    mov eax, 0x05076755
    mov ecx, 0xE68A0B1E
    xchg ebx, [esi]
    sar bl, 3
    call show
    mov eax, 0xBA5441B5
    call setm
    mov eax, 0xBA5461B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA2
    mov ebx, 0xCF238930
    mov edx, 0x644D0205
    mov ebp, 0x7577C885
    mov eax, 0xBA54416F
    mov ecx, 0xCF23890D
    xchg ebx, [esi]
    xadd edx, ebx
    call show
    mov eax, 0x6FA16BDB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA5
    mov ebx, 0xDDBD073C
    mov edx, 0x7FCC4E7F
    mov ebp, 0xB21C1CE7
    mov eax, 0x6FA11B01
    mov ecx, 0xDDBD071C
    xchg ebx, [esi]
    setc bl
    call show
    mov eax, 0x24EDE601
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA8
    mov ebx, 0xEC568548
    mov edx, 0x9B4B9AF9
    mov ebp, 0xC8BB7349
    mov eax, 0x24EDF65B
    mov ecx, 0xEC56850B
    xchg ebx, [esi]
    mul ebx
    call show
    mov eax, 0xDA3AE027
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xAB
    mov ebx, 0xD4F00355
    mov edx, 0xACCAE77A
    mov ebp, 0x0ECAD372
    mov eax, 0xDA3AD07D
    mov ecx, 0xD4F0031A
    xchg ebx, [esi]
    not bh
    call show
    mov eax, 0x8F87EA4D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xAE
    mov ebx, 0xE3898161
    mov edx, 0xC84A33F4
    mov ebp, 0x6C0E2B2C
    mov eax, 0x8F87AA17
    mov ecx, 0xE3898109
    xchg bl, [esi]
    shld ebx, edx, 5
    call show
    mov eax, 0x44D4E473
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB1
    mov ebx, 0xF222FF6E
    mov edx, 0xE3C98075
    mov ebp, 0xB6F67B1D
    mov eax, 0x44D48429
    mov ecx, 0xF222FF18
    xchg bl, [esi]
    shrd ebx, edx, 3
    call show
    mov eax, 0xFA216E99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB4
    mov ebx, 0xDABC7D7A
    mov edx, 0xF548CCEF
    mov ebp, 0x209D23E3
    mov eax, 0xFA215E43
    mov ecx, 0xDABC7D07
    xchg bl, [esi]
    shld edx, ebx, cl
    call show
    mov eax, 0xAF6E68BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB7
    mov ebx, 0xE955FB86
    mov edx, 0x10C81969
    mov ebp, 0x463BC339
    mov eax, 0xAF6E3865
    mov ecx, 0xE955FB16
    xchg bl, [esi]
    shl ebx, 4
    call show
    mov eax, 0x64BB12E5
    call setm
    mov eax, 0x64BB62E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xBA
    mov ebx, 0xF7EF7993
    mov edx, 0x2C4765EA
    mov ebp, 0x93546B76
    mov eax, 0x64BB123F
    mov ecx, 0xF7EF7905
    xchg bl, [esi]
    rcr bx, 1
    call show
    mov eax, 0x1A07ED0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xBD
    mov ebx, 0x0688F79F
    mov edx, 0x47C6B264
    mov ebp, 0x1C8F1A94
    mov eax, 0x1A07ED51
    mov ecx, 0x0688F714
    xchg bl, [esi]
    bt ebx, edx
    call show
    mov eax, 0xCF54E731
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC0
    mov ebx, 0xEF2275AB
    mov edx, 0x5945FEDE
    mov ebp, 0x2076B29A
    mov eax, 0xCF54C76B
    mov ecx, 0xEF227503
    xchg bl, [esi]
    btr dx, bx
    call show
    mov eax, 0x84A1E157
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC3
    mov ebx, 0xFDBBF3B8
    mov edx, 0x74C54B5F
    mov ebp, 0x791A52EF
    mov eax, 0x84A1A10D
    mov ecx, 0xFDBBF312
    xchg bl, [esi]
    bsr edx, ebx
    call show
    mov eax, 0x39EE6B7D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC6
    mov ebx, 0x0C5571C4
    mov edx, 0x904497D9
    mov ebp, 0x35BB0AB9
    mov eax, 0x39EE7B27
    mov ecx, 0x0C557101
    xchg bl, [esi]
    ror bh, 4
    call show
    mov eax, 0xEF3B65A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC9
    mov ebx, 0xF4EEEFD0
    mov edx, 0xA1C3E453
    mov ebp, 0x1BD5BA73
    mov eax, 0xEF3B5579
    mov ecx, 0xF4EEEF10
    xchg bl, [esi]
    xadd bl, dl
    call show
    mov eax, 0xA4886FC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xCC
    mov ebx, 0x03886DDD
    mov edx, 0xBD4330D4
    mov ebp, 0xA7004214
    mov eax, 0xA4882F13
    mov ecx, 0x03886D1F
    xchg bl, [esi]
    movsx edx, bl
    call show
    mov eax, 0x59D569EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xCF
    mov ebx, 0x1221EBE9
    mov edx, 0xD8C27D4E
    mov ebp, 0x4BF4E206
    mov eax, 0x59D50935
    mov ecx, 0x1221EB0E
    xchg bl, [esi]
    neg bx
    call show
    mov eax, 0x0F21E415
    call setm
    mov eax, 0x0F21E415
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD2
    mov ebx, 0x20BB69F5
    mov edx, 0xF441C9C8
    mov ebp, 0x2F9A8DE0
    mov eax, 0x0F21E44F
    mov ecx, 0x20BB691D
    xchg bl, [esi]
    xchg ebx, edx
    call show
    mov eax, 0xC46EEE3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD5
    mov ebx, 0x0954E802
    mov edx, 0x05C11649
    mov ebp, 0xCD3A5639
    mov eax, 0xC46EBE61
    mov ecx, 0x0954E80C
    xadd [esi], ebx
    shld edx, ebx, 20
    call show
    mov eax, 0x79BBE861
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD8
    mov ebx, 0x17EE660E
    mov edx, 0x214062C3
    mov ebp, 0x6E55FE6F
    mov eax, 0x79BB983B
    mov ecx, 0x17EE661B
    xadd [esi], ebx
    shld dx, bx, 5
    call show
    mov eax, 0x2F086287
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xDB
    mov ebx, 0x2687E41B
    mov edx, 0x3CBFAF44
    mov ebp, 0x098F969C
    mov eax, 0x2F08725D
    mov ecx, 0x2687E40A
    xadd [esi], ebx
    shrd ebx, edx, cl
    call show
    mov eax, 0xE4556CAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xDE
    mov ebx, 0x0F216227
    mov edx, 0x4E3EFBBE
    mov ebp, 0xEB742E8A
    mov eax, 0xE4554C77
    mov ecx, 0x0F216219
    xadd [esi], ebx
    shr ebx, cl
    call show
    mov eax, 0x99A266D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE1
    mov ebx, 0x1DBAE033
    mov edx, 0x69BE4838
    mov ebp, 0x8418C6E0
    mov eax, 0x99A22609
    mov ecx, 0x1DBAE008
    xadd [esi], ebx
    rcl ebx, 3
    call show
    mov eax, 0x4EEF60F9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE4
    mov ebx, 0x2C545E40
    mov edx, 0x853D94B9
    mov ebp, 0x62BB5EB9
    mov eax, 0x4EEF0023
    mov ecx, 0x2C545E17
    xadd [esi], ebx
    bts edx, ebx
    call show
    mov eax, 0x043BEB1F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE7
    mov ebx, 0x3AEDDC4C
    mov edx, 0xA0BCE133
    mov ebp, 0x3ED60753
    mov eax, 0x043BDB45
    mov ecx, 0x3AEDDC06
    xadd [esi], ebx
    bswap ebx
    call show
    mov eax, 0xB988B545
    call setm
    mov eax, 0xB988E545
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xEA
    mov ebx, 0x23875A58
    mov edx, 0xB23C2DAD
    mov ebp, 0x9A0FEF1D
    mov eax, 0xB988B51F
    mov ecx, 0x23875A15
    xadd [esi], ebx
    rol bl, 1
    call show
    mov eax, 0x6ED5EF6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xED
    mov ebx, 0x3220D865
    mov edx, 0xCDBB7A2E
    mov ebp, 0x5CF5570E
    mov eax, 0x6ED58F31
    mov ecx, 0x3220D804
    xadd [esi], ebx
    shr bh, cl
    call show
    mov eax, 0x24226991
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF0
    mov ebx, 0x40BA5671
    mov edx, 0xE93AC6A8
    mov ebp, 0x64983FE0
    mov eax, 0x2422694B
    mov ecx, 0x40BA5613
    xadd [esi], ebx
    cmpxchg edx, ebx
    call show
    mov eax, 0xD96F63B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF3
    mov ebx, 0x2953D47D
    mov edx, 0xFABA1322
    mov ebp, 0xF03C97CA
    mov eax, 0xD96F436D
    mov ecx, 0x2953D402
    xadd [esi], ebx
    movzx edx, bx
    call show
    mov eax, 0x8EBC6DDD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF6
    mov ebx, 0x37ED528A
    mov edx, 0x16395FA3
    mov ebp, 0xB9514F57
    mov eax, 0x8EBC1D07
    mov ecx, 0x37ED5211
    xadd [esi], ebx
    test ebx, edx
    call show
    mov eax, 0x4408E803
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF9
    mov ebx, 0x4686D096
    mov edx, 0x31B8AC1D
    mov ebp, 0x028E2895
    mov eax, 0x4408F859
    mov ecx, 0x4686D000
    xadd [esi], ebx
    xchg bl, bh
    call show
    mov eax, 0xF955E229
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xFC
    mov ebx, 0x2F204EA3
    mov edx, 0x4337F89E
    mov ebp, 0xD6759C8A
    mov eax, 0xF955D273
    mov ecx, 0x2F204E0F
    imul ebx, [esi], 3
    shrd edx, ebx, 9
    call show
    mov eax, 0xAEA2EC4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xFF
    mov ebx, 0x3DB9CCAF
    mov edx, 0x5EB74518
    mov ebp, 0x931B60E0
    mov eax, 0xAEA2AC15
    mov ecx, 0x3DB9CC1E
    imul ebx, [esi], 3
    shrd dx, bx, 13
    call show
    mov eax, 0x63EF8675
    call setm
    mov eax, 0x63EFE675
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x2
    mov ebx, 0x4C534ABB
    mov edx, 0x7A369192
    mov ebp, 0x2FBCCCCE
    mov eax, 0x63EF862F
    mov ecx, 0x4C534A0D
    imul ebx, [esi], 3
    shl ebx, 1
    call show
    mov eax, 0x193C609B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x5
    mov ebx, 0x5AECC8C8
    mov edx, 0x95B5DE13
    mov ebp, 0x43D0A853
    mov eax, 0x193C6041
    mov ecx, 0x5AECC81C
    imul ebx, [esi], 3
    sar bx, 3
    call show
    mov eax, 0xCE896AC1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x8
    mov ebx, 0x438646D4
    mov edx, 0xA7352A8D
    mov ebp, 0x8D0F7C15
    mov eax, 0xCE893A1B
    mov ecx, 0x4386460B
    imul ebx, [esi], 3
    ror ebx, cl
    call show
    mov eax, 0x83D664E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB
    mov ebx, 0x521FC4E0
    mov edx, 0xC2B47707
    mov ebp, 0xD1C9D007
    mov eax, 0x83D6143D
    mov ecx, 0x521FC41A
    imul ebx, [esi], 3
    btc ebx, 5
    call show
    mov eax, 0x3922EF0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE
    mov ebx, 0x60B942ED
    mov edx, 0xDE33C388
    mov ebp, 0x599BADE0
    mov eax, 0x3922EF57
    mov ecx, 0x60B94209
    imul ebx, [esi], 3
    bsf edx, ebx
    call show
    mov eax, 0xEE6FE933
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x11
    mov ebx, 0x4952C0F9
    mov edx, 0xEFB31002
    mov ebp, 0xA73D09CA
    mov eax, 0xEE6FC969
    mov ecx, 0x4952C018
    imul ebx, [esi], 3
    sar bl, 3
    call show
    mov eax, 0xA3BCE359
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x14
    mov ebx, 0x57EC3F05
    mov edx, 0x0B325C7C
    mov ebp, 0xF4509C5C
    mov eax, 0xA3BCA303
    mov ecx, 0x57EC3F07
    imul ebx, [esi], 3
    xadd edx, ebx
    call show
    mov eax, 0x59096D7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x17
    mov ebx, 0x6685BD12
    mov edx, 0x26B1A8FD
    mov ebp, 0x3F8CC06D
    mov eax, 0x59097D25
    mov ecx, 0x6685BD16
    imul ebx, [esi], 3
    setc bl
    call show
    mov eax, 0x0E5657A5
    call setm
    mov eax, 0x0E5667A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1A
    mov ebx, 0x751F3B1E
    mov edx, 0x4230F577
    mov ebp, 0x7B496CBB
    mov eax, 0x0E56577F
    mov ecx, 0x751F3B05
    imul ebx, [esi], 3
    mul ebx
    call show
    mov eax, 0xC3A361CB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x1D
    mov ebx, 0x5DB8B92A
    mov edx, 0x53B041F1
    mov ebp, 0x9E1B88E1
    mov eax, 0xC3A33111
    mov ecx, 0x5DB8B914
    imul ebx, [esi], 3
    not bh
    call show
    mov eax, 0x78F06BF1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x20
    mov ebx, 0x6C523737
    mov edx, 0x6F2F8E72
    mov ebp, 0x14A23CC6
    mov eax, 0x78F00B2B
    mov ecx, 0x6C523703
    imul bx, [esi], 5
    shld ebx, edx, 5
    call show
    mov eax, 0x2E3CE617
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x23
    mov ebx, 0x7AEBB543
    mov edx, 0x8AAEDAEC
    mov ebp, 0x54D75354
    mov eax, 0x2E3CE64D
    mov ecx, 0x7AEBB512
    imul bx, [esi], 5
    shrd ebx, edx, 3
    call show
    mov eax, 0xE389E03D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x26
    mov ebx, 0x63853350
    mov edx, 0x9C2E276D
    mov ebp, 0x800CF36D
    mov eax, 0xE389C067
    mov ecx, 0x63853301
    imul bx, [esi], 5
    shld edx, ebx, cl
    call show
    mov eax, 0x98D6EA63
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x29
    mov ebx, 0x721EB15C
    mov edx, 0xB7AD73E7
    mov ebp, 0xEAC82B3F
    mov eax, 0x98D69A39
    mov ecx, 0x721EB110
    imul bx, [esi], 5
    shl ebx, 4
    call show
    mov eax, 0x4E236489
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x2C
    mov ebx, 0x80B82F68
    mov edx, 0xD32CC061
    mov ebp, 0xCE9B5BE1
    mov eax, 0x4E237453
    mov ecx, 0x80B82F1F
    imul bx, [esi], 5
    rcr bx, 1
    call show
    mov eax, 0x03706EAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x2F
    mov ebx, 0x8F51AD75
    mov edx, 0xEEAC0CE2
    mov ebp, 0x8C21E3DA
    mov eax, 0x03704E75
    mov ecx, 0x8F51AD0E
    imul bx, [esi], 5
    bt ebx, edx
    call show
    mov eax, 0xB8BD28D5
    call setm
    mov eax, 0xB8BD68D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x32
    mov ebx, 0x77EB2B81
    mov edx, 0x002B595C
    mov ebp, 0xCF560354
    mov eax, 0xB8BD280F
    mov ecx, 0x77EB2B1D
    imul bx, [esi], 5
    btr dx, bx
    call show
    mov eax, 0x6E0A62FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x35
    mov ebx, 0x8684A98D
    mov edx, 0x1BAAA5D6
    mov ebp, 0xE88EAB76
    mov eax, 0x6E0A0221
    mov ecx, 0x8684A90C
    imul bx, [esi], 5
    bsr edx, ebx
    call show
    mov eax, 0x2356ED21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x38
    mov ebx, 0x951E279A
    mov edx, 0x3729F257
    mov ebp, 0xB648FABB
    mov eax, 0x2356DD7B
    mov ecx, 0x951E271B
    imul bx, [esi], 5
    ror bh, 4
    call show
    mov eax, 0xD8A3E747
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x3B
    mov ebx, 0x7DB7A5A6
    mov edx, 0x48A93ED1
    mov ebp, 0xA51412E1
    mov eax, 0xD8A3B71D
    mov ecx, 0x7DB7A50A
    imul bx, [esi], 5
    xadd bl, dl
    call show
    mov eax, 0x8DF0E16D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3E
    mov ebx, 0x8C5123B2
    mov edx, 0x64288B4B
    mov ebp, 0x01A1B2DF
    mov eax, 0x8DF09137
    mov ecx, 0x8C512319
    imul bx, [esi], 5
    movsx edx, bl
    call show
    mov eax, 0x433D6B93
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x41
    mov ebx, 0x9AEAA1BF
    mov edx, 0x7FA7D7CC
    mov ebp, 0xD9D7CA2C
    mov eax, 0x433D6B49
    mov ecx, 0x9AEAA108
    imul bx, [esi], 5
    neg bx
    call show
    mov eax, 0xF88A65B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x44
    mov ebx, 0x83841FCB
    mov edx, 0x91272446
    mov ebp, 0x7B0E5A72
    mov eax, 0xF88A4563
    mov ecx, 0x83841F17
    imul bx, [esi], 5
    xchg ebx, edx
    call show
    mov eax, 0xADD76FDF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x47
    mov ebx, 0x921D9DD7
    mov edx, 0xACA670C0
    mov ebp, 0x3FCA8208
    mov eax, 0xADD71F05
    mov ecx, 0x921D9D06
    bsf ebx, [esi]
    shld edx, ebx, 20
    call show
    mov eax, 0x6323FA05
    call setm
    mov eax, 0x6323EA05
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4A
    mov ebx, 0xA0B71BE4
    mov edx, 0xC825BD41
    mov ebp, 0xC394E1E1
    mov eax, 0x6323FA5F
    mov ecx, 0xA0B71B15
    bsf ebx, [esi]
    shld dx, bx, 5
    call show
    mov eax, 0x1870E42B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x4D
    mov ebx, 0xAF5099F0
    mov edx, 0xE3A509BB
    mov ebp, 0xB7204DDB
    mov eax, 0x1870D471
    mov ecx, 0xAF509904
    bsf ebx, [esi]
    shrd ebx, edx, cl
    call show
    mov eax, 0xCDBDEE51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x50
    mov ebx, 0x97EA17FD
    mov edx, 0xF524563C
    mov ebp, 0x5A57B9AC
    mov eax, 0xCDBDAE0B
    mov ecx, 0x97EA1713
    bsf ebx, [esi]
    shr ebx, cl
    call show
    mov eax, 0x830AE877
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x53
    mov ebx, 0xA6839609
    mov edx, 0x10A3A2B6
    mov ebp, 0x25891E7E
    mov eax, 0x830A882D
    mov ecx, 0xA6839602
    bsf ebx, [esi]
    rcl ebx, 3
    call show
    mov eax, 0x3857629D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x56
    mov ebx, 0xB51D1415
    mov edx, 0x2C22EF30
    mov ebp, 0x8D4A7688
    mov eax, 0x38576247
    mov ecx, 0xB51D1411
    bsf ebx, [esi]
    bts edx, ebx
    call show
    mov eax, 0xEDA46CC3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x59
    mov ebx, 0x9DB69222
    mov edx, 0x3DA23BB1
    mov ebp, 0x7012AEE1
    mov eax, 0xEDA43C19
    mov ecx, 0x9DB69200
    bsf ebx, [esi]
    bswap ebx
    call show
    mov eax, 0xA2F166E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x5C
    mov ebx, 0xAC50102E
    mov edx, 0x5921882B
    mov ebp, 0x0EA106C7
    mov eax, 0xA2F11633
    mov ecx, 0xAC50100F
    bsf ebx, [esi]
    rol bl, 1
    call show
    mov eax, 0x583DE10F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x5F
    mov ebx, 0xBAE98E3A
    mov edx, 0x74A0D4A5
    mov ebp, 0xE2D47F35
    mov eax, 0x583DF155
    mov ecx, 0xBAE98E1E
    bsf ebx, [esi]
    shr bh, cl
    call show
    mov eax, 0x0D8ACB35
    call setm
    mov eax, 0x0D8AEB35
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x62
    mov ebx, 0xC9830C47
    mov edx, 0x90202126
    mov ebp, 0xC409C772
    mov eax, 0x0D8ACB6F
    mov ecx, 0xC9830C0D
    bsf ebx, [esi]
    cmpxchg edx, ebx
    call show
    mov eax, 0xC2D7E55B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x65
    mov ebx, 0xB21C8A53
    mov edx, 0xA19F6DA0
    mov ebp, 0x70CB2F08
    mov eax, 0xC2D7A501
    mov ecx, 0xB21C8A1C
    bsf ebx, [esi]
    movzx edx, bx
    call show
    mov eax, 0x78246F81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x68
    mov ebx, 0xC0B6085F
    mov edx, 0xBD1EBA1A
    mov ebp, 0xB89277DE
    mov eax, 0x78247F5B
    mov ecx, 0xC0B6080B
    bsf ebx, [esi]
    test ebx, edx
    call show
    mov eax, 0x2D7169A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x6B
    mov ebx, 0xCF4F866C
    mov edx, 0xD89E069B
    mov ebp, 0xE23EDFCB
    mov eax, 0x2D71597D
    mov ecx, 0xCF4F861A
    bsf ebx, [esi]
    xchg bl, bh
    call show
    mov eax, 0xE2BE63CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6E
    mov ebx, 0xB7E90478
    mov edx, 0xEA1D5315
    mov ebp, 0x555737B5
    mov eax, 0xE2BE3317
    mov ecx, 0xB7E90409
    mov ebx, cr2
    shrd edx, ebx, 9
    call show
    mov eax, 0x980B6DF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x71
    mov ebx, 0xC6828285
    mov edx, 0x059C9F96
    mov ebp, 0x5E898F76
    mov eax, 0x980B0D29
    mov ecx, 0xC6828218
    mov ebx, cr2
    shrd dx, bx, 13
    call show
    mov eax, 0x4D57E819
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x74
    mov ebx, 0xD51C0091
    mov edx, 0x211BEC10
    mov ebp, 0x984BE888
    mov eax, 0x4D57E843
    mov ecx, 0xD51C0007
    mov ebx, cr2
    shl ebx, 1
    call show
    mov eax, 0x02A4E23F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x77
    mov ebx, 0xE3B57E9D
    mov edx, 0x3C9B388A
    mov ebp, 0xE111BCA2
    mov eax, 0x02A4C265
    mov ecx, 0xE3B57E16
    mov ebx, cr2
    sar bx, 3
    call show
    mov eax, 0xB7F19C65
    call setm
    mov eax, 0xB7F1EC65
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7A
    mov ebx, 0xCC4EFCAA
    mov edx, 0x4E1A850B
    mov ebp, 0x7BBF60CF
    mov eax, 0xB7F19C3F
    mov ecx, 0xCC4EFC05
    mov ebx, cr2
    ror ebx, cl
    call show
    mov eax, 0x6D3E668B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x7D
    mov ebx, 0xDAE87AB6
    mov edx, 0x6999D185
    mov ebp, 0xB7D60C3D
    mov eax, 0x6D3E7651
    mov ecx, 0xDAE87A14
    mov ebx, cr2
    btc ebx, 5
    call show
    mov eax, 0x228B60B1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x80
    mov ebx, 0xE981F8C2
    mov edx, 0x85191DFF
    mov ebp, 0xCB0AA873
    mov eax, 0x228B506B
    mov ecx, 0xE981F803
    mov ebx, cr2
    bsf edx, ebx
    call show
    mov eax, 0xD7D86AD7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x83
    mov ebx, 0xD21B76CF
    mov edx, 0x96986A80
    mov ebp, 0x05C35C18
    mov eax, 0xD7D82A0D
    mov ecx, 0xD21B7612
    mov ebx, cr2
    sar bl, 3
    call show
    mov eax, 0x8D2564FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x86
    mov ebx, 0xE0B4F4DB
    mov edx, 0xB217B6FA
    mov ebp, 0x6D91F026
    mov eax, 0x8D250427
    mov ecx, 0xE0B4F401
    mov ebx, cr2
    xadd edx, ebx
    call show
    mov eax, 0x4271EF23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x89
    mov ebx, 0xEF4E72E7
    mov edx, 0xCD970374
    mov ebp, 0xAD3FADC4
    mov eax, 0x4271DF79
    mov ecx, 0xEF4E7210
    mov ebx, cr2
    setc bl
    call show
    mov eax, 0xF7BEE949
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x8C
    mov ebx, 0xD7E7F0F4
    mov edx, 0xDF164FF5
    mov ebp, 0x205949BD
    mov eax, 0xF7BEB913
    mov ecx, 0xD7E7F01F
    mov ebx, cr2
    mul ebx
    call show
    mov eax, 0xAD0BE36F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x8F
    mov ebx, 0xE6816F00
    mov edx, 0xFA959C6F
    mov ebp, 0x4B8AFC6F
    mov eax, 0xAD0B9335
    mov ecx, 0xE6816F0E
    mov ebx, cr2
    not bh
    call show
    mov eax, 0x62586D95
    call setm
    mov eax, 0x62586D95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x92
    mov ebx, 0xF51AED0C
    mov edx, 0x1614E8E9
    mov ebp, 0x97428099
    mov eax, 0x62586D4F
    mov ecx, 0xF51AED1D
    mov eax, [0x22FFE]
    shld eax, edx, 5
    call show
    mov eax, 0x17A567BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x95
    mov ebx, 0x03B46B19
    mov edx, 0x3194356A
    mov ebp, 0x14112CA2
    mov eax, 0x17A54761
    mov ecx, 0x03B46B0C
    mov eax, [0x22FFE]
    shrd eax, edx, 3
    call show
    mov eax, 0xCCF261E1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x98
    mov ebx, 0xEC4DE925
    mov edx, 0x431381E4
    mov ebp, 0x20BFC8C4
    mov eax, 0xCCF2213B
    mov ecx, 0xEC4DE91B
    mov eax, [0x22FFE]
    shld edx, eax, cl
    call show
    mov eax, 0x823EEC07
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x9B
    mov ebx, 0xFAE76732
    mov edx, 0x5E92CE65
    mov ebp, 0x78D99B35
    mov eax, 0x823EFC5D
    mov ecx, 0xFAE7670A
    mov eax, [0x22FFE]
    shl eax, 4
    call show
    mov eax, 0x378BE62D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9E
    mov ebx, 0x0980E53E
    mov edx, 0x7A121ADF
    mov ebp, 0x3E0B3313
    mov eax, 0x378BD677
    mov ecx, 0x0980E519
    mov eax, [0x22FFE]
    rcr ax, 1
    call show
    mov eax, 0xECD8E053
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA1
    mov ebx, 0xF21A634A
    mov edx, 0x8B916759
    mov ebp, 0x1EC2D319
    mov eax, 0xECD8B009
    mov ecx, 0xF21A6308
    mov eax, [0x22FFE]
    bt eax, edx
    call show
    mov eax, 0xA225EA79
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA4
    mov ebx, 0x00B3E157
    mov edx, 0xA710B3DA
    mov ebp, 0xA2966B2E
    mov eax, 0xA2258A23
    mov ecx, 0x00B3E117
    mov eax, [0x22FFE]
    btr dx, ax
    call show
    mov eax, 0x5772649F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA7
    mov ebx, 0x0F4D5F63
    mov edx, 0xC2900054
    mov ebp, 0x583F3BFC
    mov eax, 0x57726445
    mov ecx, 0x0F4D5F06
    mov eax, [0x22FFE]
    bsr edx, eax
    call show
    mov eax, 0x0CBF3EC5
    call setm
    mov eax, 0x0CBF6EC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xAA
    mov ebx, 0x1DE6DD6F
    mov edx, 0xDE0F4CCE
    mov ebp, 0x1159E3AA
    mov eax, 0x0CBF3E1F
    mov ecx, 0x1DE6DD15
    mov eax, [0x22FFE]
    ror ah, 4
    call show
    mov eax, 0xC20C68EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xAD
    mov ebx, 0x06805B7C
    mov edx, 0xEF8E994F
    mov ebp, 0xC48C4397
    mov eax, 0xC20C1831
    mov ecx, 0x06805B04
    mov eax, [0x22FFE]
    xadd al, dl
    call show
    mov eax, 0x7758E311
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB0
    mov ebx, 0x1519D988
    mov edx, 0x0B0DE5C9
    mov ebp, 0x62412A99
    mov eax, 0x7758F34B
    mov ecx, 0x1519D913
    mov eax, [0x22FFE]
    movsx edx, al
    call show
    mov eax, 0x2CA5ED37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB3
    mov ebx, 0x23B35794
    mov edx, 0x268D3243
    mov ebp, 0x0F169AA3
    mov eax, 0x2CA5CD6D
    mov ecx, 0x23B35702
    mov eax, [0x22FFE]
    neg ax
    call show
    mov eax, 0xE1F2E75D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB6
    mov ebx, 0x0C4CD5A1
    mov edx, 0x380C7EC4
    mov ebp, 0xEDBE72FC
    mov eax, 0xE1F2A707
    mov ecx, 0x0C4CD511
    mov eax, [0x22FFE]
    xchg eax, edx
    call show
    mov eax, 0x973FE183
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB9
    mov ebx, 0x1AE653AD
    mov edx, 0x538BCB3E
    mov ebp, 0x8DD9D22E
    mov eax, 0x973F8159
    mov ecx, 0x1AE65300
    imul ebp, [esi], 7
    shld edx, ebp, 20
    call show
    mov eax, 0x4C8C6BA9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xBC
    mov ebx, 0x297FD1BA
    mov edx, 0x6F0B17BF
    mov ebp, 0x65F38A13
    mov eax, 0x4C8C5B73
    mov ecx, 0x297FD10F
    imul ebp, [esi], 7
    shld dx, bp, 5
    call show
    mov eax, 0x01D965CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xBF
    mov ebx, 0x38194FC6
    mov edx, 0x8A8A6439
    mov ebp, 0x39C07A09
    mov eax, 0x01D93515
    mov ecx, 0x38194F1E
    imul ebp, [esi], 7
    shrd ebp, edx, cl
    call show
    mov eax, 0xB7260FF5
    call setm
    mov eax, 0xB7266FF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC2
    mov ebx, 0x20B2CDD2
    mov edx, 0x9C09B0B3
    mov ebp, 0x9794C227
    mov eax, 0xB7260F2F
    mov ecx, 0x20B2CD0D
    imul ebp, [esi], 7
    shr ebp, cl
    call show
    mov eax, 0x6C72EA1B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC5
    mov ebx, 0x2F4C4BDF
    mov edx, 0xB788FD34
    mov ebp, 0x433EA1C4
    mov eax, 0x6C72EA41
    mov ecx, 0x2F4C4B1C
    imul ebp, [esi], 7
    rcl ebp, 3
    call show
    mov eax, 0x21BFE441
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC8
    mov ebx, 0x3DE5C9EB
    mov edx, 0xD30849AE
    mov ebp, 0x1C5A0DAA
    mov eax, 0x21BFC41B
    mov ecx, 0x3DE5C90B
    imul ebp, [esi], 7
    bts edx, ebp
    call show
    mov eax, 0xD70CEE67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xCB
    mov ebx, 0x267F47F7
    mov edx, 0xE4879628
    mov ebp, 0xF173D990
    mov eax, 0xD70C9E3D
    mov ecx, 0x267F471A
    imul ebp, [esi], 7
    bswap ebp
    call show
    mov eax, 0x8C59688D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xCE
    mov ebx, 0x3518C604
    mov edx, 0x0006E2A9
    mov ebp, 0xB941BE89
    mov eax, 0x8C597857
    mov ecx, 0x3518C609
    imul ebp, [esi], 7
    xadd edx, ebp
    call show
    mov eax, 0x41A662B3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD1
    mov ebx, 0x43B24410
    mov edx, 0x1B862F23
    mov ebp, 0x021416A3
    mov eax, 0x41A65269
    mov ecx, 0x43B24418
    imul ebp, [esi], 7
    mul ebp
    call show
    mov eax, 0xF6F36CD9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD4
    mov ebx, 0x2C4BC21C
    mov edx, 0x2D057B9D
    mov ebp, 0xDAB8EEC5
    mov eax, 0xF6F32C03
    mov ecx, 0x2C4BC207
    imul ebp, [esi], 7
    xchg ebp, edx
    call show
    mov eax, 0xAC4066FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD7
    mov ebx, 0x3AE54029
    mov edx, 0x4884C81E
    mov ebp, 0x96A546D6
    mov eax, 0xAC400625
    mov ecx, 0x3AE54016
    les ebx, [0x22820]
    shrd edx, ebx, 9
    call show
    mov eax, 0x618CE125
    call setm
    mov eax, 0x618CE125
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xDA
    mov ebx, 0x497EBE35
    mov edx, 0x64041498
    mov ebp, 0x28F25F10
    mov eax, 0x618CE17F
    mov ecx, 0x497EBE05
    les ebx, [0x22820]
    shrd dx, bx, 13
    call show
    mov eax, 0x16D9EB4B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xDD
    mov ebx, 0x58183C41
    mov edx, 0x7F836112
    mov ebp, 0x4EC1870A
    mov eax, 0x16D9BB11
    mov ecx, 0x58183C14
    les ebx, [0x22820]
    shl ebx, 1
    call show
    mov eax, 0xCC26E571
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE0
    mov ebx, 0x40B1BA4E
    mov edx, 0x9102AD93
    mov ebp, 0x8C972F3F
    mov eax, 0xCC26952B
    mov ecx, 0x40B1BA03
    les ebx, [0x22820]
    sar bx, 3
    call show
    mov eax, 0x81736F97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE3
    mov ebx, 0x4F4B385A
    mov edx, 0xAC81FA0D
    mov ebp, 0xCE3857CD
    mov eax, 0x81736F4D
    mov ecx, 0x4F4B3812
    les ebx, [0x22820]
    ror ebx, cl
    call show
    mov eax, 0x36C069BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE6
    mov ebx, 0x5DE4B667
    mov edx, 0xC801468E
    mov ebp, 0x6B24FFDA
    mov eax, 0x36C04967
    mov ecx, 0x5DE4B601
    les ebx, [0x22820]
    btc ebx, 5
    call show
    mov eax, 0xEC0D63E3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE9
    mov ebx, 0x467E3473
    mov edx, 0xD9809308
    mov ebp, 0xAA731790
    mov eax, 0xEC0D2339
    mov ecx, 0x467E3410
    les ebx, [0x22820]
    bsf edx, ebx
    call show
    mov eax, 0xA159EE09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xEC
    mov ebx, 0x5517B27F
    mov edx, 0xF4FFDF82
    mov ebp, 0xF44E4C76
    mov eax, 0xA159FE53
    mov ecx, 0x5517B21F
    les ebx, [0x22820]
    sar bl, 3
    call show
    mov eax, 0x56A6E82F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xEF
    mov ebx, 0x63B1308C
    mov edx, 0x107F2C03
    mov ebp, 0x3517E8A3
    mov eax, 0x56A6D875
    mov ecx, 0x63B1300E
    les ebx, [0x22820]
    xadd edx, ebx
    call show
    mov eax, 0x0BF3B255
    call setm
    mov eax, 0x0BF3E255
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF2
    mov ebx, 0x724AAE98
    mov edx, 0x2BFE787D
    mov ebp, 0x79B91CCD
    mov eax, 0x0BF3B20F
    mov ecx, 0x724AAE1D
    les ebx, [0x22820]
    setc bl
    call show
    mov eax, 0xC140EC7B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF5
    mov ebx, 0x5AE42CA4
    mov edx, 0x3D7DC4F7
    mov ebp, 0x9BA4A0DF
    mov eax, 0xC1408C21
    mov ecx, 0x5AE42C0C
    les ebx, [0x22820]
    mul ebx
    call show
    mov eax, 0x768D66A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF8
    mov ebx, 0x697DAAB1
    mov edx, 0x58FD1178
    mov ebp, 0x1FF0CC10
    mov eax, 0x768D667B
    mov ecx, 0x697DAA1B
    les ebx, [0x22820]
    not bh
    call show
    mov eax, 0x2BDA60C7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xFB
    mov ebx, 0x781728BD
    mov edx, 0x747C5DF2
    mov ebp, 0x53CD687A
    mov eax, 0x2BDA401D
    mov ecx, 0x7817280A
    mov ebp, dr3
    shld ebp, edx, 5
    call show
    mov eax, 0xE1276AED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xFE
    mov ebx, 0x60B0A6C9
    mov edx, 0x85FBAA6C
    mov ebp, 0x8197BC24
    mov eax, 0xE1271A37
    mov ecx, 0x60B0A619
    mov ebp, dr3
    shrd ebp, edx, 3
    call show
    mov eax, 0x9673E513
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1
    mov ebx, 0x6F4A24D6
    mov edx, 0xA17AF6ED
    mov ebp, 0xF939D1C5
    mov eax, 0x9673F549
    mov ecx, 0x6F4A2408
    mov ebp, dr3
    shld edx, ebp, cl
    call show
    mov eax, 0x4BC0EF39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4
    mov ebx, 0x7DE3A2E2
    mov edx, 0xBCFA4367
    mov ebp, 0x36236DDB
    mov eax, 0x4BC0CF63
    mov ecx, 0x7DE3A217
    mov ebp, dr3
    shl ebp, 4
    call show
    mov eax, 0x010DE95F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x7
    mov ebx, 0x8C7D20EE
    mov edx, 0xD8798FE1
    mov ebp, 0x8D7089B1
    mov eax, 0x010DA905
    mov ecx, 0x8C7D2006
    mov ebp, dr3
    rcr bp, 1
    call show
    mov eax, 0xB65A8385
    call setm
    mov eax, 0xB65AE385
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA
    mov ebx, 0x75169EFB
    mov edx, 0xE9F8DC62
    mov ebp, 0xC34C1D7E
    mov eax, 0xB65A835F
    mov ecx, 0x75169E15
    mov ebp, dr3
    bt ebp, edx
    call show
    mov eax, 0x6BA76DAB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD
    mov ebx, 0x83B01D07
    mov edx, 0x057828DC
    mov ebp, 0xE81740AC
    mov eax, 0x6BA75D71
    mov ecx, 0x83B01D04
    mov ebp, dr3
    btr dx, bp
    call show
    mov eax, 0x20F467D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x10
    mov ebx, 0x92499B14
    mov edx, 0x20F7755D
    mov ebp, 0xB2BDACC5
    mov eax, 0x20F4370B
    mov ecx, 0x92499B13
    mov ebp, dr3
    bsr edx, ebp
    call show
    mov eax, 0xD64161F7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x13
    mov ebx, 0x7AE31920
    mov edx, 0x3276C1D7
    mov ebp, 0xACA208D7
    mov eax, 0xD641112D
    mov ecx, 0x7AE31902
    mov ebp, dr3
    movzx edx, bp
    call show
    mov eax, 0x8B8DEC1D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x16
    mov ebx, 0x897C972C
    mov edx, 0x4DF60E51
    mov ebp, 0x02F17B31
    mov eax, 0x8B8DEC47
    mov ecx, 0x897C9711
    mov ebp, dr3
    test ebp, edx
    call show
    mov eax, 0x40DAE643
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x19
    mov ebx, 0x98161539
    mov edx, 0x69755AD2
    mov ebp, 0xD8CCD37A
    mov eax, 0x40DAC619
    mov ecx, 0x98161500
    cwde
    shld edx, eax, 20
    call show
    mov eax, 0xF627E069
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x1C
    mov ebx, 0x80AF9345
    mov edx, 0x7AF4A74C
    mov ebp, 0x7688332C
    mov eax, 0xF627A033
    mov ecx, 0x80AF930F
    cwde
    shld dx, ax, 5
    call show
    mov eax, 0xAB746A8F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x1F
    mov ebx, 0x8F491151
    mov edx, 0x9673F3C6
    mov ebp, 0x243D6BDE
    mov eax, 0xAB747A55
    mov ecx, 0x8F49111E
    cwde
    shrd eax, edx, cl
    call show
    mov eax, 0x60C154B5
    call setm
    mov eax, 0x60C164B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x22
    mov ebx, 0x9DE28F5E
    mov edx, 0xB1F34047
    mov ebp, 0xFD23DBEB
    mov eax, 0x60C1546F
    mov ecx, 0x9DE28F0D
    cwde
    shr eax, cl
    call show
    mov eax, 0x160E6EDB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x25
    mov ebx, 0xAC7C0D6A
    mov edx, 0xCD728CC1
    mov ebp, 0xBA7223B1
    mov eax, 0x160E2E01
    mov ecx, 0xAC7C0D1C
    cwde
    rcl eax, 3
    call show
    mov eax, 0xCB5B6901
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x28
    mov ebx, 0x95158B76
    mov edx, 0xDEF1D93B
    mov ebp, 0x5E4E8277
    mov eax, 0xCB5B095B
    mov ecx, 0x95158B0B
    cwde
    bts edx, eax
    call show
    mov eax, 0x80A7E327
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x2B
    mov ebx, 0xA3AF0983
    mov edx, 0xFA7125BC
    mov ebp, 0x2308EAA4
    mov eax, 0x80A7E37D
    mov ecx, 0xA3AF091A
    cwde
    bswap eax
    call show
    mov eax, 0x35F4ED4D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x2E
    mov ebx, 0xB248878F
    mov edx, 0x15F07236
    mov ebp, 0x87BC3AC2
    mov eax, 0x35F4BD17
    mov ecx, 0xB2488709
    cwde
    rol al, 1
    call show
    mov eax, 0xEB41E773
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x31
    mov ebx, 0x9AE2059C
    mov edx, 0x276FBEB7
    mov ebp, 0x71A392EF
    mov eax, 0xEB419729
    mov ecx, 0x9AE20518
    cwde
    shr ah, cl
    call show
    mov eax, 0xA08E6199
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x34
    mov ebx, 0xA97B83A8
    mov edx, 0x42EF0B31
    mov ebp, 0x09F5F231
    mov eax, 0xA08E7143
    mov ecx, 0xA97B8307
    cwde
    cmpxchg edx, eax
    call show
    mov eax, 0x55DB6BBF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x37
    mov ebx, 0xB81501B4
    mov edx, 0x5E6E57AB
    mov ebp, 0xEDCE4A0B
    mov eax, 0x55DB4B65
    mov ecx, 0xB8150116
    cwde
    movzx edx, ax
    call show
    mov eax, 0x0B2825E5
    call setm
    mov eax, 0x0B2865E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3A
    mov ebx, 0xC6AE7FC1
    mov edx, 0x79EDA42C
    mov ebp, 0xCD865A24
    mov eax, 0x0B28253F
    mov ecx, 0xC6AE7F05
    cwde
    test eax, edx
    call show
    mov eax, 0xC075600B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3D
    mov ebx, 0xAF47FDCD
    mov edx, 0x8B6CF0A6
    mov ebp, 0x6F32FDC6
    mov eax, 0xC0750051
    mov ecx, 0xAF47FD14
    cwde
    xchg al, ah
    call show
    mov eax, 0x75C1EA31
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x40
    mov ebx, 0xBDE17BD9
    mov edx, 0xA6EC3D20
    mov ebp, 0xC820A1E8
    mov eax, 0x75C1DA6B
    mov ecx, 0xBDE17B03
    lea ebx, [esi + edi*2 + 5]
    shrd edx, ebx, 9
    call show
    mov eax, 0x2B0EE457
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x43
    mov ebx, 0xCC7AF9E6
    mov edx, 0xC26B89A1
    mov ebp, 0xE7744DB1
    mov eax, 0x2B0EB40D
    mov ecx, 0xCC7AF912
    lea ebx, [esi + edi*2 + 5]
    shrd dx, bx, 13
    call show
    mov eax, 0xE05BEE7D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x46
    mov ebx, 0xB51477F2
    mov edx, 0xD3EAD61B
    mov ebp, 0x554FF98F
    mov eax, 0xE05B8E27
    mov ecx, 0xB5147701
    lea ebx, [esi + edi*2 + 5]
    shl ebx, 1
    call show
    mov eax, 0x95A868A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x49
    mov ebx, 0xC3ADF5FE
    mov edx, 0xEF6A2295
    mov ebp, 0x56059D5D
    mov eax, 0x95A86879
    mov ecx, 0xC3ADF510
    lea ebx, [esi + edi*2 + 5]
    sar bx, 3
    call show
    mov eax, 0x4AF562C9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x4C
    mov ebx, 0xD247740B
    mov edx, 0x0AE96F16
    mov ebp, 0x98B236C2
    mov eax, 0x4AF54213
    mov ecx, 0xD247741F
    lea ebx, [esi + edi*2 + 5]
    ror ebx, cl
    call show
    mov eax, 0x00426CEF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x4F
    mov ebx, 0xE0E0F217
    mov edx, 0x2668BB90
    mov ebp, 0xE0A2EEF8
    mov eax, 0x00421C35
    mov ecx, 0xE0E0F20E
    lea ebx, [esi + edi*2 + 5]
    btc ebx, 5
    call show
    mov eax, 0xB58EF715
    call setm
    mov eax, 0xB58EE715
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x52
    mov ebx, 0xC97A7023
    mov edx, 0x37E8080A
    mov ebp, 0x7CF48736
    mov eax, 0xB58EF74F
    mov ecx, 0xC97A701D
    lea ebx, [esi + edi*2 + 5]
    bsf edx, ebx
    call show
    mov eax, 0x6ADBE13B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x55
    mov ebx, 0xD813EE30
    mov edx, 0x5367548B
    mov ebp, 0xB2C83F0B
    mov eax, 0x6ADBD161
    mov ecx, 0xD813EE0C
    lea ebx, [esi + edi*2 + 5]
    sar bl, 3
    call show
    mov eax, 0x2028EB61
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x58
    mov ebx, 0xE6AD6C3C
    mov edx, 0x6EE6A105
    mov ebp, 0xC685C75D
    mov eax, 0x2028AB3B
    mov ecx, 0xE6AD6C1B
    lea ebx, [esi + edi*2 + 5]
    xadd edx, ebx
    call show
    mov eax, 0xD575E587
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x5B
    mov ebx, 0xCF46EA49
    mov edx, 0x8065ED86
    mov ebp, 0x1A336FCE
    mov eax, 0xD575855D
    mov ecx, 0xCF46EA0A
    lea ebx, [esi + edi*2 + 5]
    setc bl
    call show
    mov eax, 0x8AC26FAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x5E
    mov ebx, 0xDDE06855
    mov edx, 0x9BE53A00
    mov ebp, 0x572237F8
    mov eax, 0x8AC25F77
    mov ecx, 0xDDE06819
    lea ebx, [esi + edi*2 + 5]
    mul ebx
    call show
    mov eax, 0x400F69D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x61
    mov ebx, 0xEC79E661
    mov edx, 0xB764867A
    mov ebp, 0xAC76DFB2
    mov eax, 0x400F3909
    mov ecx, 0xEC79E608
    lea ebx, [esi + edi*2 + 5]
    not bh
    call show
    mov eax, 0xF55C63F9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x64
    mov ebx, 0xD513646E
    mov edx, 0xC8E3D2FB
    mov ebp, 0x204F7797
    mov eax, 0xF55C1323
    mov ecx, 0xD5136417
    pop cx
    shl edx, cl
    call show
    mov eax, 0xAAA8EE1F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x67
    mov ebx, 0xE3ACE27A
    mov edx, 0xE4631F75
    mov ebp, 0x49040C65
    mov eax, 0xAAA8EE45
    mov ecx, 0xE3ACE206
    pop cx
    shld edx, ebx, cl
    call show
    mov eax, 0x5FF5C845
    call setm
    mov eax, 0x5FF5E845
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6A
    mov ebx, 0xF2466086
    mov edx, 0xFFE26BEF
    mov ebp, 0xADB3A8C3
    mov eax, 0x5FF5C81F
    mov ecx, 0xF2466015
    pop cx
    rcl ebx, cl
    call show
    mov eax, 0x1542E26B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6D
    mov ebx, 0x00DFDE93
    mov edx, 0x1B61B870
    mov ebp, 0x159D7CF8
    mov eax, 0x1542A231
    mov ecx, 0x00DFDE04
    pop cx
    ror cx, cl
    call show
    mov eax, 0xCA8F6C91
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x70
    mov ebx, 0xE9795C9F
    mov edx, 0x2CE104EA
    mov ebp, 0x23F6200E
    mov eax, 0xCA8F7C4B
    mov ecx, 0xE9795C13
    pop ecx
    shl edx, cl
    call show
    mov eax, 0x7FDC66B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x73
    mov ebx, 0xF812DAAB
    mov edx, 0x48605164
    mov ebp, 0x87CE8C1C
    mov eax, 0x7FDC566D
    mov ecx, 0xF812DA02
    pop ecx
    shld edx, ebx, cl
    call show
    mov eax, 0x352960DD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x76
    mov ebx, 0x06AC58B8
    mov edx, 0x63DF9DE5
    mov ebp, 0x33856865
    mov eax, 0x35293007
    mov ecx, 0x06AC5811
    pop ecx
    rcl ebx, cl
    call show
    mov eax, 0xEA766B03
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x79
    mov ebx, 0xEF45D6C4
    mov edx, 0x755EEA5F
    mov ebp, 0x0533DDC7
    mov eax, 0xEA760B59
    mov ecx, 0xEF45D600
    pop ecx
    ror cx, cl
    call show
    mov eax, 0x9FC2E529
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x7C
    mov ebx, 0xFDDF54D1
    mov edx, 0x90DE36E0
    mov ebp, 0x621DB1F8
    mov eax, 0x9FC2E573
    mov ecx, 0xFDDF540F
    mov ecx, [0x22FFE]
    shl edx, cl
    call show
    mov eax, 0x550FEF4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x7F
    mov ebx, 0x0C78D2DD
    mov edx, 0xAC5D835A
    mov ebp, 0x59776D92
    mov eax, 0x550FBF15
    mov ecx, 0x0C78D21E
    mov ecx, [0x22FFE]
    shld edx, ebx, cl
    call show
    mov eax, 0x0A5C9975
    call setm
    mov eax, 0x0A5CE975
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x82
    mov ebx, 0x1B1250E9
    mov edx, 0xC7DCCFD4
    mov ebp, 0x114EC99C
    mov eax, 0x0A5C992F
    mov ecx, 0x1B12500D
    mov ecx, [0x22FFE]
    rcl ebx, cl
    call show
    mov eax, 0xBFA9639B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x85
    mov ebx, 0x03ABCEF6
    mov edx, 0xD95C1C55
    mov ebp, 0xBC02BD6D
    mov eax, 0xBFA97341
    mov ecx, 0x03ABCE1C
    mov ecx, [0x22FFE]
    ror cx, cl
    call show
    mov eax, 0x74F66DC1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x88
    mov ebx, 0x12454D02
    mov edx, 0xF4DB68CF
    mov ebp, 0x66B300C3
    mov eax, 0x74F64D1B
    mov ecx, 0x12454D0B
    mov cx, [0x22FFF]
    shl edx, cl
    call show
    mov eax, 0x2A4367E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x8B
    mov ebx, 0x20DECB0E
    mov edx, 0x105AB549
    mov ebp, 0x0A9DECE9
    mov eax, 0x2A43273D
    mov ecx, 0x20DECB1A
    mov cx, [0x22FFF]
    shld edx, ebx, cl
    call show
    mov eax, 0xDF90620D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x8E
    mov ebx, 0x0978491B
    mov edx, 0x21DA01CA
    mov ebp, 0xD6E84B16
    mov eax, 0xDF900257
    mov ecx, 0x09784909
    mov cx, [0x22FFF]
    rcl ebx, cl
    call show
    mov eax, 0x94DCEC33
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x91
    mov ebx, 0x1811C727
    mov edx, 0x3D594E44
    mov ebp, 0x8CCD1B14
    mov eax, 0x94DCDC69
    mov ecx, 0x1811C718
    mov cx, [0x22FFF]
    ror cx, cl
    call show
    mov eax, 0x4A29E659
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x94
    mov ebx, 0x26AB4533
    mov edx, 0x58D89ABE
    mov ebp, 0x6C82F36A
    mov eax, 0x4A29B603
    mov ecx, 0x26AB4507
    mov cl, [0x22804]
    shl edx, cl
    call show
    mov eax, 0xFF76E07F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x97
    mov ebx, 0x0F44C340
    mov edx, 0x6A57E73F
    mov ebp, 0xF032533F
    mov eax, 0xFF769025
    mov ecx, 0x0F44C316
    mov cl, [0x22804]
    shld edx, ebx, cl
    call show
    mov eax, 0xB4C36AA5
    call setm
    mov eax, 0xB4C36AA5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9A
    mov ebx, 0x1DDE414C
    mov edx, 0x85D733B9
    mov ebp, 0xA91D2BE9
    mov eax, 0xB4C36A7F
    mov ecx, 0x1DDE4105
    mov cl, [0x22804]
    rcl ebx, cl
    call show
    mov eax, 0x6A1064CB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x9D
    mov ebx, 0x2C77BF58
    mov edx, 0xA1568033
    mov ebp, 0x4667FB93
    mov eax, 0x6A104411
    mov ecx, 0x2C77BF14
    mov cl, [0x22804]
    ror cx, cl
    call show
    mov eax, 0x1F5D6EF1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA0
    mov ebx, 0x3B113D65
    mov edx, 0xBCD5CCB4
    mov ebp, 0x244C2394
    mov eax, 0x1F5D1E2B
    mov ecx, 0x3B113D03
    mov ch, [0x22805]
    shl edx, cl
    call show
    mov eax, 0xD4A9E917
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA3
    mov ebx, 0x23AABB71
    mov edx, 0xCE55192E
    mov ebp, 0xF7034266
    mov eax, 0xD4A9F94D
    mov ecx, 0x23AABB12
    mov ch, [0x22805]
    shld edx, ebx, cl
    call show
    mov eax, 0x89F6E33D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA6
    mov ebx, 0x3244397E
    mov edx, 0xE9D465AF
    mov ebp, 0xBBB2EA43
    mov eax, 0x89F6D367
    mov ecx, 0x32443901
    mov ch, [0x22805]
    rcl ebx, cl
    call show
    mov eax, 0x3F43ED63
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA9
    mov ebx, 0x40DDB78A
    mov edx, 0x0553B229
    mov ebp, 0x7F9E1AE9
    mov eax, 0x3F43AD39
    mov ecx, 0x40DDB710
    mov ch, [0x22805]
    ror cx, cl
    call show
    mov eax, 0xF490E789
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xAC
    mov ebx, 0x29773596
    mov edx, 0x16D2FEA3
    mov ebp, 0xDDE7B21F
    mov eax, 0xF4908753
    mov ecx, 0x2977351F
    imul ecx, [esi], 3
    shl edx, cl
    call show
    mov eax, 0xA9DD61AF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xAF
    mov ebx, 0x3810B3A3
    mov edx, 0x32524B24
    mov ebp, 0x91CDD20C
    mov eax, 0xA9DD6175
    mov ecx, 0x3810B30E
    imul ecx, [esi], 3
    shld edx, ebx, cl
    call show
    mov eax, 0x5F2A3BD5
    call setm
    mov eax, 0x5F2A6BD5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB2
    mov ebx, 0x46AA31AF
    mov edx, 0x4DD1979E
    mov ebp, 0x19800A7A
    mov eax, 0x5F2A3B0F
    mov ecx, 0x46AA311D
    imul ecx, [esi], 3
    rcl ebx, cl
    call show
    mov eax, 0x147765FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB5
    mov ebx, 0x5543AFBB
    mov edx, 0x6950E418
    mov ebp, 0x4134BA40
    mov eax, 0x14771521
    mov ecx, 0x5543AF0C
    imul ecx, [esi], 3
    ror cx, cl
    call show
    mov eax, 0xC9C3E021
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB8
    mov ebx, 0x3DDD2DC8
    mov edx, 0x7AD03099
    mov ebp, 0xF41EDDE9
    mov eax, 0xC9C3F07B
    mov ecx, 0x3DDD2D1B
    bsf ecx, [esi]
    shl edx, cl
    call show
    mov eax, 0x7F10EA47
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xBB
    mov ebx, 0x4C76ABD4
    mov edx, 0x964F7D13
    mov ebp, 0x33666193
    mov eax, 0x7F10CA1D
    mov ecx, 0x4C76AB0A
    bsf ecx, [esi]
    shld edx, ebx, cl
    call show
    mov eax, 0x345DE46D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xBE
    mov ebx, 0x5B1029E0
    mov edx, 0xB1CEC98D
    mov ebp, 0x6F4D8D8D
    mov eax, 0x345DA437
    mov ecx, 0x5B102919
    bsf ecx, [esi]
    rcl ebx, cl
    call show
    mov eax, 0xE9AA6E93
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC1
    mov ebx, 0x43A9A7ED
    mov edx, 0xC34E160E
    mov ebp, 0xAA03D97E
    mov eax, 0xE9AA7E49
    mov ecx, 0x43A9A708
    bsf ecx, [esi]
    ror cx, cl
    call show
    dec dword [0x23F00]
    jnz near again
    jmp near stop
setm:                                ; the memory that the loads read
    mov [0x22FFC], eax
    mov [0x23000], eax
    mov [0x22800], eax
    mov [0x22804], eax
    mov [0x2280C], eax
    mov [0x22810], eax
    mov [0x22814], eax
    mov [0x22818], eax
    rol eax, 5
    mov [0x22820], eax
    mov dword [0x22824], 0x10
    ror eax, 5
    push edi
    push ecx
    push eax
    mov edi, 0x22840
    mov ecx, 64
.f: mov [edi], eax
    rol eax, 3
    add eax, 0x01020305
    add edi, 4
    dec ecx
    jnz .f
    pop eax
    pop ecx
    pop edi
    ret
show:                                ; every register and the carry, as one word
    pushfd
    pushad
    mov ebx, 0x10
    mov es, ebx
    mov eax, [esp + 28]
    rol eax, 5
    add eax, [esp + 24]
    rol eax, 5
    add eax, [esp + 20]
    rol eax, 5
    add eax, [esp + 16]
    rol eax, 5
    add eax, [esp + 8]
    rol eax, 5
    add eax, [esp + 4]
    mov ebx, [esp + 32]
    and ebx, 1
    rol eax, 1
    add eax, ebx
    out DATA_PORT, eax
    popad
    popfd
    mov ecx, [esp]
    mov esp, 0x38000
    jmp ecx
stop:

    mov al, 1
    out STATUS_PORT, al
    hlt
