; p2i_ldsh1: a load, then at once a shift, a bit test or another reader of the loaded register, 1,220 pairs, 2 of 3 (oprsh, shvw). The words demanded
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
    mov eax, 0xDAA66D13
    call setm
    mov eax, 0xDAA66D13
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x1
    mov ebx, 0x614CBF06
    mov edx, 0x83BFA63D
    mov ebp, 0xBBEAD215
    mov eax, 0xDAA66D49
    mov ecx, 0x614CBF08
    pop bx
    shld edx, ebx, 20
    call show
    mov eax, 0x8FF36739
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x4
    mov ebx, 0x6FE63D12
    mov edx, 0x9F3EF2B7
    mov ebp, 0xE0157A2B
    mov eax, 0x8FF34763
    mov ecx, 0x6FE63D17
    pop bx
    shld dx, bx, 5
    call show
    mov eax, 0x4540615F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x7
    mov ebx, 0x7E7FBB1E
    mov edx, 0xBABE3F31
    mov ebp, 0x3B3F9A41
    mov eax, 0x45402105
    mov ecx, 0x7E7FBB06
    pop bx
    shrd ebx, edx, cl
    call show
    mov eax, 0xFA8CEB85
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA
    mov ebx, 0x6719392B
    mov edx, 0xCC3D8BB2
    mov ebp, 0x9D95C2AE
    mov eax, 0xFA8CFB5F
    mov ecx, 0x67193915
    pop bx
    shr ebx, cl
    call show
    mov eax, 0xAFD9E5AB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD
    mov ebx, 0x75B2B737
    mov edx, 0xE7BCD82C
    mov ebp, 0xDA6B629C
    mov eax, 0xAFD9D571
    mov ecx, 0x75B2B704
    pop bx
    rcl ebx, 3
    call show
    mov eax, 0x6526EFD1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x10
    mov ebx, 0x844C3544
    mov edx, 0x033C24AD
    mov ebp, 0xE16A9A95
    mov eax, 0x6526AF0B
    mov ecx, 0x844C3513
    pop bx
    bts edx, ebx
    call show
    mov eax, 0x1A73E9F7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x13
    mov ebx, 0x92E5B350
    mov edx, 0x1EBB7127
    mov ebp, 0x88963AA7
    mov eax, 0x1A73892D
    mov ecx, 0x92E5B302
    pop bx
    bswap ebx
    call show
    mov eax, 0xCFC0641D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x16
    mov ebx, 0x7B7F315C
    mov edx, 0x303ABDA1
    mov ebp, 0xB4BF5541
    mov eax, 0xCFC06447
    mov ecx, 0x7B7F3111
    pop bx
    rol bl, 1
    call show
    mov eax, 0x850D3E43
    call setm
    mov eax, 0x850D6E43
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x19
    mov ebx, 0x8A18AF69
    mov edx, 0x4BBA0A22
    mov ebp, 0x0F15912A
    mov eax, 0x850D3E19
    mov ecx, 0x8A18AF00
    pop bx
    shr bh, cl
    call show
    mov eax, 0x3A5A6869
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x1C
    mov ebx, 0x98B22D75
    mov edx, 0x6739569C
    mov ebp, 0xA2E8351C
    mov eax, 0x3A5A1833
    mov ecx, 0x98B22D0F
    pop bx
    cmpxchg edx, ebx
    call show
    mov eax, 0xEFA6E28F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1F
    mov ebx, 0x814BAB81
    mov edx, 0x78B8A316
    mov ebp, 0x6EED590E
    mov eax, 0xEFA6F255
    mov ecx, 0x814BAB1E
    pop bx
    movzx edx, bx
    call show
    mov eax, 0xA4F3ECB5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x22
    mov ebx, 0x8FE5298E
    mov edx, 0x9437EF97
    mov ebp, 0x2B16E53B
    mov eax, 0xA4F3CC6F
    mov ecx, 0x8FE5290D
    pop bx
    test ebx, edx
    call show
    mov eax, 0x5A40E6DB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x25
    mov ebx, 0x9E7EA79A
    mov edx, 0xAFB73C11
    mov ebp, 0xC43E0141
    mov eax, 0x5A40A601
    mov ecx, 0x9E7EA71C
    pop bx
    xchg bl, bh
    call show
    mov eax, 0x0F8DE101
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x28
    mov ebx, 0xAD1825A6
    mov edx, 0xCB36888B
    mov ebp, 0xA295A4A7
    mov eax, 0x0F8D815B
    mov ecx, 0xAD18250B
    pop bp
    shrd edx, ebp, 9
    call show
    mov eax, 0xC4DA6B27
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x2B
    mov ebx, 0x95B1A3B3
    mov edx, 0xDCB5D50C
    mov ebp, 0x516BF894
    mov eax, 0xC4DA5B7D
    mov ecx, 0x95B1A31A
    pop bp
    shrd dx, bp, 13
    call show
    mov eax, 0x7A27654D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x2E
    mov ebx, 0xA44B21BF
    mov edx, 0xF8352186
    mov ebp, 0xDE6C14F2
    mov eax, 0x7A273517
    mov ecx, 0xA44B2109
    pop bp
    shl ebp, 1
    call show
    mov eax, 0x2F740F73
    call setm
    mov eax, 0x2F746F73
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x31
    mov ebx, 0xB2E49FCC
    mov edx, 0x13B46E07
    mov ebp, 0x9D9090BF
    mov eax, 0x2F740F29
    mov ecx, 0xB2E49F18
    pop bp
    sar bp, 3
    call show
    mov eax, 0xE4C0E999
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x34
    mov ebx, 0x9B7E1DD8
    mov edx, 0x2533BA81
    mov ebp, 0x7FBEF441
    mov eax, 0xE4C0E943
    mov ecx, 0x9B7E1D07
    pop bp
    ror ebp, cl
    call show
    mov eax, 0x9A0DE3BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x37
    mov ebx, 0xAA179BE4
    mov edx, 0x40B306FB
    mov ebp, 0x301A585B
    mov eax, 0x9A0DC365
    mov ecx, 0xAA179B16
    pop bp
    btc ebp, 5
    call show
    mov eax, 0x4F5AEDE5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x3A
    mov ebx, 0xB8B119F1
    mov edx, 0x5C32537C
    mov ebp, 0xF7EB8414
    mov eax, 0x4F5A9D3F
    mov ecx, 0xB8B11905
    pop bp
    bsf edx, ebp
    call show
    mov eax, 0x04A7680B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x3D
    mov ebx, 0xC74A97FD
    mov edx, 0x77B19FF6
    mov ebp, 0xC3EDEFF6
    mov eax, 0x04A77851
    mov ecx, 0xC74A9714
    pop bp
    cmpxchg edx, ebp
    call show
    mov eax, 0xB9F46231
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x40
    mov ebx, 0xAFE41609
    mov edx, 0x8930EC70
    mov ebp, 0x16104438
    mov eax, 0xB9F4526B
    mov ecx, 0xAFE41603
    pop bp
    neg bp
    call show
    mov eax, 0x6F416C57
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x43
    mov ebx, 0xBE7D9416
    mov edx, 0xA4B038F1
    mov ebp, 0xD13CB841
    mov eax, 0x6F412C0D
    mov ecx, 0xBE7D9412
    pop ebx
    shld ebx, edx, 5
    call show
    mov eax, 0x248E667D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x46
    mov ebx, 0xCD171222
    mov edx, 0xC02F856B
    mov ebp, 0xE999145F
    mov eax, 0x248E0627
    mov ecx, 0xCD171201
    pop ebx
    shrd ebx, edx, 3
    call show
    mov eax, 0xD9DAE0A3
    call setm
    mov eax, 0xD9DAE0A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x49
    mov ebx, 0xB5B0902E
    mov edx, 0xD1AED1E5
    mov ebp, 0x6C6A708D
    mov eax, 0xD9DAE079
    mov ecx, 0xB5B09010
    pop ebx
    shld edx, ebx, cl
    call show
    mov eax, 0x8F27EAC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4C
    mov ebx, 0xC44A0E3B
    mov edx, 0xED2E1E66
    mov ebp, 0x4B6DB4F2
    mov eax, 0x8F27BA13
    mov ecx, 0xC44A0E1F
    pop ebx
    shl ebx, 4
    call show
    mov eax, 0x4474E4EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4F
    mov ebx, 0xD2E38C47
    mov edx, 0x08AD6AE0
    mov ebp, 0x969718A8
    mov eax, 0x44749435
    mov ecx, 0xD2E38C0E
    pop ebx
    rcr bx, 1
    call show
    mov eax, 0xF9C16F15
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x52
    mov ebx, 0xBB7D0A53
    mov edx, 0x1A2CB75A
    mov ebp, 0x42BC6546
    mov eax, 0xF9C16F4F
    mov ecx, 0xBB7D0A1D
    pop ebx
    bt ebx, edx
    call show
    mov eax, 0xAF0E693B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x55
    mov ebx, 0xCA168860
    mov edx, 0x35AC03DB
    mov ebp, 0x6518C15B
    mov eax, 0xAF0E4961
    mov ecx, 0xCA16880C
    pop ebx
    btr dx, bx
    call show
    mov eax, 0x645B6361
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x58
    mov ebx, 0xD8B0066C
    mov edx, 0x512B5055
    mov ebp, 0xBCEB250D
    mov eax, 0x645B233B
    mov ecx, 0xD8B0061B
    pop ebx
    bsr edx, ebx
    call show
    mov eax, 0x19A7ED87
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x5B
    mov ebx, 0xE7498479
    mov edx, 0x6CAA9CD6
    mov ebp, 0xFEEE79FE
    mov eax, 0x19A7FD5D
    mov ecx, 0xE749840A
    pop ebx
    ror bh, 4
    call show
    mov eax, 0xCEF4E7AD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x5E
    mov ebx, 0xCFE30285
    mov edx, 0x7E29E950
    mov ebp, 0x0117D528
    mov eax, 0xCEF4D777
    mov ecx, 0xCFE30219
    pop ebx
    xadd bl, dl
    call show
    mov eax, 0x8441B1D3
    call setm
    mov eax, 0x8441E1D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x61
    mov ebx, 0xDE7C8091
    mov edx, 0x99A935CA
    mov ebp, 0x5A3D3142
    mov eax, 0x8441B109
    mov ecx, 0xDE7C8008
    pop ebx
    movsx edx, bl
    call show
    mov eax, 0x398EEBF9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x64
    mov ebx, 0xED15FE9E
    mov edx, 0xB528824B
    mov ebp, 0xD49B7567
    mov eax, 0x398E8B23
    mov ecx, 0xED15FE17
    pop ebx
    neg bx
    call show
    mov eax, 0xEEDB661F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x67
    mov ebx, 0xD5AF7CAA
    mov edx, 0xC6A7CEC5
    mov ebp, 0x3B741AB5
    mov eax, 0xEEDB6645
    mov ecx, 0xD5AF7C06
    pop ebx
    xchg ebx, edx
    call show
    mov eax, 0xA4286045
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x6A
    mov ebx, 0xE448FAB6
    mov edx, 0xE2271B3F
    mov ebp, 0x4060BAF3
    mov eax, 0xA428401F
    mov ecx, 0xE448FA15
    pop ebp
    shld edx, ebp, 20
    call show
    mov eax, 0x59756A6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x6D
    mov ebx, 0xF2E278C3
    mov edx, 0xFDA667C0
    mov ebp, 0xAB9762A8
    mov eax, 0x59751A31
    mov ecx, 0xF2E27804
    pop ebp
    shld dx, bp, 5
    call show
    mov eax, 0x0EC1E491
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x70
    mov ebx, 0x017BF6CF
    mov edx, 0x1925B43A
    mov ebp, 0x0FBA025E
    mov eax, 0x0EC1F44B
    mov ecx, 0x017BF613
    pop ebp
    shrd ebp, edx, cl
    call show
    mov eax, 0xC40EEEB7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x73
    mov ebx, 0xEA1574DB
    mov edx, 0x2AA500B4
    mov ebp, 0x2E1BBA6C
    mov eax, 0xC40ECE6D
    mov ecx, 0xEA157402
    pop ebp
    shr ebp, cl
    call show
    mov eax, 0x795BE8DD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x76
    mov ebx, 0xF8AEF2E8
    mov edx, 0x46244D35
    mov ebp, 0x81F55A35
    mov eax, 0x795BA807
    mov ecx, 0xF8AEF211
    pop ebp
    rcl ebp, 3
    call show
    mov eax, 0x2EA88303
    call setm
    mov eax, 0x2EA8E303
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x79
    mov ebx, 0x074870F4
    mov edx, 0x61A399AF
    mov ebp, 0x29E0F3F7
    mov eax, 0x2EA88359
    mov ecx, 0x07487000
    pop ebp
    bts edx, ebp
    call show
    mov eax, 0xE3F56D29
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7C
    mov ebx, 0xEFE1EF01
    mov edx, 0x7322E630
    mov ebp, 0x0C14B228
    mov eax, 0xE3F55D73
    mov ecx, 0xEFE1EF0F
    pop ebp
    bswap ebp
    call show
    mov eax, 0x9942674F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7F
    mov ebx, 0xFE7B6D0D
    mov edx, 0x8EA232AA
    mov ebp, 0x67395A42
    mov eax, 0x99423715
    mov ecx, 0xFE7B6D1E
    pop ebp
    xadd edx, ebp
    call show
    mov eax, 0x4E8F6175
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x82
    mov ebx, 0x0D14EB19
    mov edx, 0xAA217F24
    mov ebp, 0x439BFA6C
    mov eax, 0x4E8F112F
    mov ecx, 0x0D14EB0D
    pop ebp
    mul ebp
    call show
    mov eax, 0x03DBEB9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x85
    mov ebx, 0x1BAE6926
    mov edx, 0xC5A0CBA5
    mov ebp, 0x187582BD
    mov eax, 0x03DBEB41
    mov ecx, 0x1BAE691C
    pop ebp
    xchg ebp, edx
    call show
    mov eax, 0xB928E5C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x88
    mov ebx, 0x0447E732
    mov edx, 0xD720181F
    mov ebp, 0xBD6F22F3
    mov eax, 0xB928C51B
    mov ecx, 0x0447E70B
    pop ax
    shrd edx, eax, 9
    call show
    mov eax, 0x6E75EFE7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x8B
    mov ebx, 0x12E1653E
    mov edx, 0xF29F6499
    mov ebp, 0x7C94FAD9
    mov eax, 0x6E759F3D
    mov ecx, 0x12E1651A
    pop ax
    shrd dx, ax, 13
    call show
    mov eax, 0x23C26A0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x8E
    mov ebx, 0x217AE34B
    mov edx, 0x0E1EB11A
    mov ebp, 0x02B89946
    mov eax, 0x23C27A57
    mov ecx, 0x217AE309
    pop ax
    shl eax, 1
    call show
    mov eax, 0xD90F5433
    call setm
    mov eax, 0xD90F6433
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x91
    mov ebx, 0x0A146157
    mov edx, 0x1F9DFD94
    mov ebp, 0xD31B3564
    mov eax, 0xD90F5469
    mov ecx, 0x0A146118
    pop ax
    sar ax, 3
    call show
    mov eax, 0x8E5C6E59
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x94
    mov ebx, 0x18ADDF63
    mov edx, 0x3B1D4A0E
    mov ebp, 0x96F1F13A
    mov eax, 0x8E5C2E03
    mov ecx, 0x18ADDF07
    pop ax
    ror eax, cl
    call show
    mov eax, 0x43A9687F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x97
    mov ebx, 0x27475D70
    mov edx, 0x569C968F
    mov ebp, 0x64EE550F
    mov eax, 0x43A90825
    mov ecx, 0x27475D16
    pop ax
    btc eax, 5
    call show
    mov eax, 0xF8F5E2A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x9A
    mov ebx, 0x0FE0DB7C
    mov edx, 0x681BE309
    mov ebp, 0xF71539D9
    mov eax, 0xF8F5E27F
    mov ecx, 0x0FE0DB05
    pop ax
    bsf edx, eax
    call show
    mov eax, 0xAE42ECCB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x9D
    mov ebx, 0x1E7A5988
    mov edx, 0x839B2F83
    mov ebp, 0xB038E543
    mov eax, 0xAE42BC11
    mov ecx, 0x1E7A5914
    pop ax
    sar al, 3
    call show
    mov eax, 0x638FE6F1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA0
    mov ebx, 0x2D13D795
    mov edx, 0x9F1A7C04
    mov ebp, 0x4E9C4164
    mov eax, 0x638F962B
    mov ecx, 0x2D13D703
    pop ax
    xadd edx, eax
    call show
    mov eax, 0x18DC6117
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA3
    mov ebx, 0x3BAD55A1
    mov edx, 0xBA99C87E
    mov ebp, 0x237124B6
    mov eax, 0x18DC714D
    mov ecx, 0x3BAD5512
    pop ax
    setc al
    call show
    mov eax, 0xCE296B3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA6
    mov ebx, 0x2446D3AE
    mov edx, 0xCC1914FF
    mov ebp, 0xEA6F9893
    mov eax, 0xCE294B67
    mov ecx, 0x2446D301
    pop ax
    mul eax
    call show
    mov eax, 0x83762563
    call setm
    mov eax, 0x83766563
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA9
    mov ebx, 0x32E051BA
    mov edx, 0xE7986179
    mov ebp, 0xB19674D9
    mov eax, 0x83762539
    mov ecx, 0x32E05110
    pop ax
    not ah
    call show
    mov eax, 0x38C2EF89
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xAC
    mov ebx, 0x4179CFC6
    mov edx, 0x0317ADF3
    mov ebp, 0x79BB304F
    mov eax, 0x38C2FF53
    mov ecx, 0x4179CF1F
    mov ebx, [0x22FFE]
    shld ebx, edx, 5
    call show
    mov eax, 0xEE0FE9AF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xAF
    mov ebx, 0x2A134DD3
    mov edx, 0x1496FA74
    mov ebp, 0xC41C947C
    mov eax, 0xEE0FD975
    mov ecx, 0x2A134D0E
    mov ebx, [0x22FFE]
    shrd ebx, edx, 3
    call show
    mov eax, 0xA35CE3D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB2
    mov ebx, 0x38ACCBDF
    mov edx, 0x301646EE
    mov ebp, 0x9BF0780A
    mov eax, 0xA35CB30F
    mov ecx, 0x38ACCB1D
    mov ebx, [0x22FFE]
    shld edx, ebx, cl
    call show
    mov eax, 0x58A9EDFB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB5
    mov ebx, 0x474649EB
    mov edx, 0x4B959368
    mov ebp, 0x1FEFC410
    mov eax, 0x58A98D21
    mov ecx, 0x4746490C
    mov ebx, [0x22FFE]
    shl ebx, 4
    call show
    mov eax, 0x0DF66821
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB8
    mov ebx, 0x55DFC7F8
    mov edx, 0x6714DFE9
    mov ebp, 0x5829AFD9
    mov eax, 0x0DF6687B
    mov ecx, 0x55DFC71B
    mov ebx, [0x22FFE]
    rcr bx, 1
    call show
    mov eax, 0xC3436247
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xBB
    mov ebx, 0x3E794604
    mov edx, 0x78942C63
    mov ebp, 0xFD3A0443
    mov eax, 0xC343421D
    mov ecx, 0x3E79460A
    mov ebx, [0x22FFE]
    bt ebx, edx
    call show
    mov eax, 0x78906C6D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xBE
    mov ebx, 0x4D12C410
    mov edx, 0x941378DD
    mov ebp, 0x3582D87D
    mov eax, 0x78901C37
    mov ecx, 0x4D12C419
    mov ebx, [0x22FFE]
    btr dx, bx
    call show
    mov eax, 0x2DDCF693
    call setm
    mov eax, 0x2DDCE693
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC1
    mov ebx, 0x5BAC421D
    mov edx, 0xAF92C55E
    mov ebp, 0x7670B48E
    mov eax, 0x2DDCF649
    mov ecx, 0x5BAC4208
    mov ebx, [0x22FFE]
    bsr edx, ebx
    call show
    mov eax, 0xE329E0B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC4
    mov ebx, 0x4445C029
    mov edx, 0xC11211D8
    mov ebp, 0xA76C1090
    mov eax, 0xE329D063
    mov ecx, 0x4445C017
    mov ebx, [0x22FFE]
    ror bh, 4
    call show
    mov eax, 0x9876EADF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC7
    mov ebx, 0x52DF3E35
    mov edx, 0xDC915E52
    mov ebp, 0xCAA994EA
    mov eax, 0x9876AA05
    mov ecx, 0x52DF3E06
    mov ebx, [0x22FFE]
    xadd bl, dl
    call show
    mov eax, 0x4DC3E505
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xCA
    mov ebx, 0x6178BC42
    mov edx, 0xF810AAD3
    mov ebp, 0x2CBB3947
    mov eax, 0x4DC3855F
    mov ecx, 0x6178BC15
    mov ebx, [0x22FFE]
    movsx edx, bl
    call show
    mov eax, 0x03106F2B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xCD
    mov ebx, 0x70123A4E
    mov edx, 0x138FF74D
    mov ebp, 0x73026565
    mov eax, 0x03105F71
    mov ecx, 0x70123A04
    mov ebx, [0x22FFE]
    neg bx
    call show
    mov eax, 0xB85D6951
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD0
    mov ebx, 0x58ABB85B
    mov edx, 0x250F43CE
    mov ebp, 0xE0F6810A
    mov eax, 0xB85D390B
    mov ecx, 0x58ABB813
    mov ebx, [0x22FFE]
    xchg ebx, edx
    call show
    mov eax, 0x6DAA6377
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD3
    mov ebx, 0x67453667
    mov edx, 0x408E9048
    mov ebp, 0x0AEF2510
    mov eax, 0x6DAA132D
    mov ecx, 0x67453602
    mov bx, [0x22FFF]
    shld edx, ebx, 20
    call show
    mov eax, 0x22F6ED9D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD6
    mov ebx, 0x75DEB473
    mov edx, 0x5C0DDCC2
    mov ebp, 0x572859EE
    mov eax, 0x22F6ED47
    mov ecx, 0x75DEB411
    mov bx, [0x22FFF]
    shld dx, bx, 5
    call show
    mov eax, 0xD843C7C3
    call setm
    mov eax, 0xD843E7C3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD9
    mov ebx, 0x5E783280
    mov edx, 0x6D8D2943
    mov ebp, 0x863BF543
    mov eax, 0xD843C719
    mov ecx, 0x5E783200
    mov bx, [0x22FFF]
    shrd ebx, edx, cl
    call show
    mov eax, 0x8D90E1E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xDC
    mov ebx, 0x6D11B08C
    mov edx, 0x890C75BD
    mov ebp, 0xE0811165
    mov eax, 0x8D90A133
    mov ecx, 0x6D11B00F
    mov bx, [0x22FFF]
    shr ebx, cl
    call show
    mov eax, 0x42DD6C0F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xDF
    mov ebx, 0x7BAB2E98
    mov edx, 0xA48BC237
    mov ebp, 0x39765297
    mov eax, 0x42DD7C55
    mov ecx, 0x7BAB2E1E
    mov bx, [0x22FFF]
    rcl ebx, 3
    call show
    mov eax, 0xF82A6635
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE2
    mov ebx, 0x6444ACA5
    mov edx, 0xB60B0EB8
    mov ebp, 0x9C6EFA90
    mov eax, 0xF82A566F
    mov ecx, 0x6444AC0D
    mov bx, [0x22FFF]
    bts edx, ebx
    call show
    mov eax, 0xAD77605B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE5
    mov ebx, 0x72DE2AB1
    mov edx, 0xD18A5B32
    mov ebp, 0xDFA91AEA
    mov eax, 0xAD773001
    mov ecx, 0x72DE2A1C
    mov bx, [0x22FFF]
    bswap ebx
    call show
    mov eax, 0x62C46A81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE8
    mov ebx, 0x8177A8BD
    mov edx, 0xED09A7AC
    mov ebp, 0xE3B3A23C
    mov eax, 0x62C40A5B
    mov ecx, 0x8177A80B
    mov bx, [0x22FFF]
    rol bl, 1
    call show
    mov eax, 0x1810E4A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xEB
    mov ebx, 0x901126CA
    mov edx, 0x0888F42D
    mov ebp, 0x8801C26D
    mov eax, 0x1810E47D
    mov ecx, 0x9011261A
    mov bx, [0x22FFF]
    shr bh, cl
    call show
    mov eax, 0xCD5DEECD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xEE
    mov ebx, 0x78AAA4D6
    mov edx, 0x1A0840A7
    mov ebp, 0xB5F71A1B
    mov eax, 0xCD5DBE17
    mov ecx, 0x78AAA409
    mov bx, [0x22FFF]
    cmpxchg edx, ebx
    call show
    mov eax, 0x82AA98F3
    call setm
    mov eax, 0x82AAE8F3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF1
    mov ebx, 0x874422E3
    mov edx, 0x35878D28
    mov ebp, 0x05EEBA10
    mov eax, 0x82AA9829
    mov ecx, 0x87442218
    mov bx, [0x22FFF]
    movzx edx, bx
    call show
    mov eax, 0x37F76319
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF4
    mov ebx, 0x95DDA0EF
    mov edx, 0x5106D9A2
    mov ebp, 0xA22AD3F6
    mov eax, 0x37F77343
    mov ecx, 0x95DDA007
    mov bx, [0x22FFF]
    test ebx, edx
    call show
    mov eax, 0xED446D3F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF7
    mov ebx, 0x7E771EFB
    mov edx, 0x6286261C
    mov ebp, 0x933353C4
    mov eax, 0xED444D65
    mov ecx, 0x7E771E16
    mov bx, [0x22FFF]
    xchg bl, bh
    call show
    mov eax, 0xA2916765
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xFA
    mov ebx, 0x8D109D08
    mov edx, 0x7E05729D
    mov ebp, 0x2F81BA6D
    mov eax, 0xA291273F
    mov ecx, 0x8D109D05
    mov ebp, [ds:0x22FFD]
    shrd edx, ebp, 9
    call show
    mov eax, 0x57DE618B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xFD
    mov ebx, 0x9BAA1B14
    mov edx, 0x9984BF17
    mov ebp, 0xCC741A9F
    mov eax, 0x57DE0151
    mov ecx, 0x9BAA1B14
    mov ebp, [ds:0x22FFD]
    shrd dx, bp, 13
    call show
    mov eax, 0x0D2AEBB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x0
    mov ebx, 0xAA439920
    mov edx, 0xB5040B91
    mov ebp, 0xA7694291
    mov eax, 0x0D2ADB6B
    mov ecx, 0xAA439903
    mov ebp, [ds:0x22FFD]
    shl ebp, 1
    call show
    mov eax, 0xC277E5D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3
    mov ebx, 0x92DD172D
    mov edx, 0xC6835812
    mov ebp, 0x50AAA2FA
    mov eax, 0xC277B50D
    mov ecx, 0x92DD1712
    mov ebp, [ds:0x22FFD]
    sar bp, 3
    call show
    mov eax, 0x77C4EFFD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6
    mov ebx, 0xA1769539
    mov edx, 0xE202A48C
    mov ebp, 0xD6B21AC4
    mov eax, 0x77C48F27
    mov ecx, 0xA1769501
    mov ebp, [ds:0x22FFD]
    ror ebp, cl
    call show
    mov eax, 0x2D116A23
    call setm
    mov eax, 0x2D116A23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x9
    mov ebx, 0xB0101345
    mov edx, 0xFD81F106
    mov ebp, 0x9D017966
    mov eax, 0x2D116A79
    mov ecx, 0xB0101310
    mov ebp, [ds:0x22FFD]
    btc ebp, 5
    call show
    mov eax, 0xE25E6449
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC
    mov ebx, 0x98A99152
    mov edx, 0x0F013D87
    mov ebp, 0x7AF7D51B
    mov eax, 0xE25E4413
    mov ecx, 0x98A9911F
    mov ebp, [ds:0x22FFD]
    bsf edx, ebp
    call show
    mov eax, 0x97AB6E6F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF
    mov ebx, 0xA7430F5E
    mov edx, 0x2A808A01
    mov ebp, 0x30E81131
    mov eax, 0x97AB1E35
    mov ecx, 0xA7430F0E
    mov ebp, [ds:0x22FFD]
    cmpxchg edx, ebp
    call show
    mov eax, 0x4CF7E895
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x12
    mov ebx, 0xB5DC8D6A
    mov edx, 0x45FFD67B
    mov ebp, 0xF92B75FF
    mov eax, 0x4CF7F84F
    mov ecx, 0xB5DC8D1D
    mov ebp, [ds:0x22FFD]
    neg bp
    call show
    mov eax, 0x0244E2BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x15
    mov ebx, 0xC4760B77
    mov edx, 0x617F22FC
    mov ebp, 0xC632D9CC
    mov eax, 0x0244D261
    mov ecx, 0xC4760B0C
    mov bp, [ds:0x22FFF]
    shld ebp, edx, 5
    call show
    mov eax, 0xB791ECE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x18
    mov ebx, 0xAD0F8983
    mov edx, 0x72FE6F76
    mov ebp, 0x1A9E2562
    mov eax, 0xB791AC3B
    mov ecx, 0xAD0F891B
    mov bp, [ds:0x22FFF]
    shrd ebp, edx, 3
    call show
    mov eax, 0x6CDEE707
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1B
    mov ebx, 0xBBA90790
    mov edx, 0x8E7DBBF7
    mov ebp, 0xD7778097
    mov eax, 0x6CDE875D
    mov ecx, 0xBBA9070A
    mov bp, [ds:0x22FFF]
    shld edx, ebp, cl
    call show
    mov eax, 0x222B612D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x1E
    mov ebx, 0xCA42859C
    mov edx, 0xA9FD0871
    mov ebp, 0xE869E4B1
    mov eax, 0x222B6177
    mov ecx, 0xCA428519
    mov bp, [ds:0x22FFF]
    shl ebp, 4
    call show
    mov eax, 0xD7783B53
    call setm
    mov eax, 0xD7786B53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x21
    mov ebx, 0xB2DC03A8
    mov edx, 0xBB7C54EB
    mov ebp, 0x65A438FB
    mov eax, 0xD7783B09
    mov ecx, 0xB2DC0308
    mov bp, [ds:0x22FFF]
    rcr bp, 1
    call show
    mov eax, 0x8CC56579
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x24
    mov ebx, 0xC17581B5
    mov edx, 0xD6FBA16C
    mov ebp, 0x4DB094CC
    mov eax, 0x8CC51523
    mov ecx, 0xC1758117
    mov bp, [ds:0x22FFF]
    bt ebp, edx
    call show
    mov eax, 0x4211EF9F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x27
    mov ebx, 0xD00EFFC1
    mov edx, 0xF27AEDE6
    mov ebp, 0x921F105E
    mov eax, 0x4211EF45
    mov ecx, 0xD00EFF06
    mov bp, [ds:0x22FFF]
    btr dx, bp
    call show
    mov eax, 0xF75EE9C5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x2A
    mov ebx, 0xB8A87DCD
    mov edx, 0x03FA3A60
    mov ebp, 0x4FF6B408
    mov eax, 0xF75EC91F
    mov ecx, 0xB8A87D15
    mov bp, [ds:0x22FFF]
    bsr edx, ebp
    call show
    mov eax, 0xACABE3EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x2D
    mov ebx, 0xC741FBDA
    mov edx, 0x1F7986E1
    mov ebp, 0x6BEA5831
    mov eax, 0xACABA331
    mov ecx, 0xC741FB04
    mov bp, [ds:0x22FFF]
    movzx edx, bp
    call show
    mov eax, 0x61F86E11
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x30
    mov ebx, 0xD5DB79E6
    mov edx, 0x3AF8D35B
    mov ebp, 0xB42307F7
    mov eax, 0x61F87E4B
    mov ecx, 0xD5DB7913
    mov bp, [ds:0x22FFF]
    test ebp, edx
    call show
    mov eax, 0x17456837
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x33
    mov ebx, 0xE474F7F2
    mov edx, 0x56781FD5
    mov ebp, 0xF331AFC5
    mov eax, 0x1745586D
    mov ecx, 0xE474F702
    movzx ebx, word [0x22FFF]
    shld edx, ebx, 20
    call show
    mov eax, 0xCC92625D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x36
    mov ebx, 0xCD0E75FF
    mov edx, 0x67F76C56
    mov ebp, 0x019C47A2
    mov eax, 0xCC923207
    mov ecx, 0xCD0E7511
    movzx ebx, word [0x22FFF]
    shld dx, bx, 5
    call show
    mov eax, 0x81DF0C83
    call setm
    mov eax, 0x81DF6C83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x39
    mov ebx, 0xDBA7F40B
    mov edx, 0x8376B8D0
    mov ebp, 0x5A78F888
    mov eax, 0x81DF0C59
    mov ecx, 0xDBA7F400
    movzx ebx, word [0x22FFF]
    shrd ebx, edx, cl
    call show
    mov eax, 0x372BE6A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x3C
    mov ebx, 0xEA417218
    mov edx, 0x9EF60551
    mov ebp, 0xDD6A94B1
    mov eax, 0x372BE673
    mov ecx, 0xEA41720F
    movzx ebx, word [0x22FFF]
    shr ebx, cl
    call show
    mov eax, 0xEC78E0CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3F
    mov ebx, 0xD2DAF024
    mov edx, 0xB07551CB
    mov ebp, 0x3EA230EB
    mov eax, 0xEC78C015
    mov ecx, 0xD2DAF01E
    movzx ebx, word [0x22FFF]
    rcl ebx, 3
    call show
    mov eax, 0xA1C5EAF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x42
    mov ebx, 0xE1746E30
    mov edx, 0xCBF49E45
    mov ebp, 0x40B1F4C5
    mov eax, 0xA1C59A2F
    mov ecx, 0xE1746E0D
    movzx ebx, word [0x22FFF]
    bts edx, ebx
    call show
    mov eax, 0x5712651B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x45
    mov ebx, 0xF00DEC3D
    mov edx, 0xE773EAC6
    mov ebp, 0xA71F9926
    mov eax, 0x57127541
    mov ecx, 0xF00DEC1C
    movzx ebx, word [0x22FFF]
    bswap ebx
    call show
    mov eax, 0x0C5F6F41
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x48
    mov ebx, 0xFEA76A49
    mov edx, 0x02F33740
    mov ebp, 0xF2F82508
    mov eax, 0x0C5F4F1B
    mov ecx, 0xFEA76A0B
    movzx ebx, word [0x22FFF]
    rol bl, 1
    call show
    mov eax, 0xC1AC6967
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4B
    mov ebx, 0xE740E855
    mov edx, 0x147283BA
    mov ebp, 0x26ECC132
    mov eax, 0xC1AC293D
    mov ecx, 0xE740E81A
    movzx ebx, word [0x22FFF]
    shr bh, cl
    call show
    mov eax, 0x76F9638D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x4E
    mov ebx, 0xF5DA6662
    mov edx, 0x2FF1D03B
    mov ebp, 0x832365EF
    mov eax, 0x76F90357
    mov ecx, 0xF5DA6609
    movzx ebx, word [0x22FFF]
    cmpxchg edx, ebx
    call show
    mov eax, 0x2C45DDB3
    call setm
    mov eax, 0x2C45EDB3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x51
    mov ebx, 0x0473E46E
    mov edx, 0x4B711CB5
    mov ebp, 0x283639DD
    mov eax, 0x2C45DD69
    mov ecx, 0x0473E418
    movzx ebx, word [0x22FFF]
    movzx edx, bx
    call show
    mov eax, 0xE192E7D9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x54
    mov ebx, 0xED0D627A
    mov edx, 0x5CF0692F
    mov ebp, 0x0C9FD5A3
    mov eax, 0xE192B703
    mov ecx, 0xED0D6207
    movzx ebx, word [0x22FFF]
    test ebx, edx
    call show
    mov eax, 0x96DFE1FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x57
    mov ebx, 0xFBA6E087
    mov edx, 0x786FB5B0
    mov ebp, 0x6D797178
    mov eax, 0x96DF9125
    mov ecx, 0xFBA6E016
    movzx ebx, word [0x22FFF]
    xchg bl, bh
    call show
    mov eax, 0x4C2C6C25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x5A
    mov ebx, 0x0A405E93
    mov edx, 0x93EF022A
    mov ebp, 0x466C32B6
    mov eax, 0x4C2C6C7F
    mov ecx, 0x0A405E05
    movsx ebx, word [0x22FFF]
    shrd edx, ebx, 9
    call show
    mov eax, 0x0179664B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x5D
    mov ebx, 0x18D9DC9F
    mov edx, 0xAF6E4EA4
    mov ebp, 0x19A09AD4
    mov eax, 0x01794611
    mov ecx, 0x18D9DC14
    movsx ebx, word [0x22FFF]
    shrd dx, bx, 13
    call show
    mov eax, 0xB6C66071
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x60
    mov ebx, 0x01735AAC
    mov edx, 0xC0ED9B25
    mov ebp, 0xB7B57ADD
    mov eax, 0xB6C6202B
    mov ecx, 0x01735A03
    movsx ebx, word [0x22FFF]
    shl ebx, 1
    call show
    mov eax, 0x6C12EA97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x63
    mov ebx, 0x100CD8B8
    mov edx, 0xDC6CE79F
    mov ebp, 0x7C1E222F
    mov eax, 0x6C12FA4D
    mov ecx, 0x100CD812
    movsx ebx, word [0x22FFF]
    sar bx, 3
    call show
    mov eax, 0x215FE4BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x66
    mov ebx, 0x1EA656C5
    mov edx, 0xF7EC3420
    mov ebp, 0x3FF98278
    mov eax, 0x215FD467
    mov ecx, 0x1EA65601
    movsx ebx, word [0x22FFF]
    ror ebx, cl
    call show
    mov eax, 0xD6ACAEE3
    call setm
    mov eax, 0xD6ACEEE3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x69
    mov ebx, 0x073FD4D1
    mov edx, 0x096B809A
    mov ebp, 0xD1937A32
    mov eax, 0xD6ACAE39
    mov ecx, 0x073FD410
    movsx ebx, word [0x22FFF]
    btc ebx, 5
    call show
    mov eax, 0x8BF9E909
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x6C
    mov ebx, 0x15D952DD
    mov edx, 0x24EACD14
    mov ebp, 0x9E20DBD4
    mov eax, 0x8BF98953
    mov ecx, 0x15D9521F
    movsx ebx, word [0x22FFF]
    bsf edx, ebx
    call show
    mov eax, 0x4146632F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6F
    mov ebx, 0x2472D0EA
    mov edx, 0x406A1995
    mov ebp, 0x6534B3C5
    mov eax, 0x41466375
    mov ecx, 0x2472D00E
    movsx ebx, word [0x22FFF]
    sar bl, 3
    call show
    mov eax, 0xF6936D55
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x72
    mov ebx, 0x0D0C4EF6
    mov edx, 0x51E9660F
    mov ebp, 0xFB9F73A3
    mov eax, 0xF6933D0F
    mov ecx, 0x0D0C4E1D
    movsx ebx, word [0x22FFF]
    xadd edx, ebx
    call show
    mov eax, 0xABE0677B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x75
    mov ebx, 0x1BA5CD02
    mov edx, 0x6D68B289
    mov ebp, 0xB045DA79
    mov eax, 0xABE01721
    mov ecx, 0x1BA5CD0C
    movsx ebx, word [0x22FFF]
    setc bl
    call show
    mov eax, 0x612CE1A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x78
    mov ebx, 0x2A3F4B0F
    mov edx, 0x88E7FF0A
    mov ebp, 0x4B13BAAE
    mov eax, 0x612CF17B
    mov ecx, 0x2A3F4B1B
    movsx ebx, word [0x22FFF]
    mul ebx
    call show
    mov eax, 0x1679EBC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7B
    mov ebx, 0x38D8C91B
    mov edx, 0xA4674B84
    mov ebp, 0x2EA102DC
    mov eax, 0x1679CB1D
    mov ecx, 0x38D8C90A
    movsx ebx, word [0x22FFF]
    not bh
    call show
    mov eax, 0xCBC6E5ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x7E
    mov ebx, 0x21724727
    mov edx, 0xB5E697FE
    mov ebp, 0xEAB4E2CA
    mov eax, 0xCBC6A537
    mov ecx, 0x21724719
    mov ebx, [0x2280E]
    shld ebx, edx, 5
    call show
    mov eax, 0x81138013
    call setm
    mov eax, 0x8113E013
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x81
    mov ebx, 0x300BC534
    mov edx, 0xD165E47F
    mov ebp, 0xB1184527
    mov eax, 0x81138049
    mov ecx, 0x300BC508
    mov ebx, [0x2280E]
    shrd ebx, edx, 3
    call show
    mov eax, 0x36606A39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x84
    mov ebx, 0x3EA54340
    mov edx, 0xECE530F9
    mov ebp, 0x08C51979
    mov eax, 0x36605A63
    mov ecx, 0x3EA54317
    mov ebx, [0x2280E]
    shld edx, ebx, cl
    call show
    mov eax, 0xEBAD645F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x87
    mov ebx, 0x273EC14C
    mov edx, 0xFE647D73
    mov ebp, 0xCC93F513
    mov eax, 0xEBAD3405
    mov ecx, 0x273EC106
    mov ebx, [0x2280E]
    shl ebx, 4
    call show
    mov eax, 0xA0FA6E85
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x8A
    mov ebx, 0x35D83F59
    mov edx, 0x19E3C9F4
    mov ebp, 0x952231DC
    mov eax, 0xA0FA0E5F
    mov ecx, 0x35D83F15
    mov ebx, [0x2280E]
    rcr bx, 1
    call show
    mov eax, 0x5646E8AB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x8D
    mov ebx, 0x4471BD65
    mov edx, 0x3563166E
    mov ebp, 0x123755CE
    mov eax, 0x5646E871
    mov ecx, 0x4471BD04
    mov ebx, [0x2280E]
    bt ebx, edx
    call show
    mov eax, 0x0B93E2D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x90
    mov ebx, 0x530B3B72
    mov edx, 0x50E262EF
    mov ebp, 0x5898F9A3
    mov eax, 0x0B93C20B
    mov ecx, 0x530B3B13
    mov ebx, [0x2280E]
    btr dx, bx
    call show
    mov eax, 0xC0E0ECF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x93
    mov ebx, 0x3BA4B97E
    mov edx, 0x6261AF69
    mov ebp, 0xFB442589
    mov eax, 0xC0E09C2D
    mov ecx, 0x3BA4B902
    mov ebx, [0x2280E]
    bsr edx, ebx
    call show
    mov eax, 0x762D671D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x96
    mov ebx, 0x4A3E378A
    mov edx, 0x7DE0FBE3
    mov ebp, 0x3C134097
    mov eax, 0x762D7747
    mov ecx, 0x4A3E3711
    mov ebx, [0x2280E]
    ror bh, 4
    call show
    mov eax, 0x2B7A5143
    call setm
    mov eax, 0x2B7A6143
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x99
    mov ebx, 0x58D7B597
    mov edx, 0x99604864
    mov ebp, 0x73ADE4D4
    mov eax, 0x2B7A5119
    mov ecx, 0x58D7B500
    mov ebx, [0x2280E]
    xadd bl, dl
    call show
    mov eax, 0xE0C76B69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x9C
    mov ebx, 0x417133A3
    mov edx, 0xAADF94DE
    mov ebp, 0xA1B618CA
    mov eax, 0xE0C72B33
    mov ecx, 0x4171330F
    mov ebx, [0x2280E]
    movsx edx, bl
    call show
    mov eax, 0x9614658F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9F
    mov ebx, 0x500AB1AF
    mov edx, 0xC65EE158
    mov ebp, 0xC61EB420
    mov eax, 0x96140555
    mov ecx, 0x500AB11E
    mov ebx, [0x2280E]
    neg bx
    call show
    mov eax, 0x4B60EFB5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA2
    mov ebx, 0x5EA42FBC
    mov edx, 0xE1DE2DD9
    mov ebp, 0x15C4F009
    mov eax, 0x4B60DF6F
    mov ecx, 0x5EA42F0D
    mov ebx, [0x2280E]
    xchg ebx, edx
    call show
    mov eax, 0x00ADE9DB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA5
    mov ebx, 0x6D3DADC8
    mov edx, 0xFD5D7A53
    mov ebp, 0x6D901413
    mov eax, 0x00ADB901
    mov ecx, 0x6D3DAD1C
    mov bl, [0x22802]
    shld edx, ebx, 20
    call show
    mov eax, 0xB5FAE401
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA8
    mov ebx, 0x55D72BD4
    mov edx, 0x0EDCC6CD
    mov ebp, 0xE02DBFD5
    mov eax, 0xB5FA945B
    mov ecx, 0x55D72B0B
    mov bl, [0x22802]
    shld dx, bx, 5
    call show
    mov eax, 0x6B476E27
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xAB
    mov ebx, 0x6470A9E1
    mov edx, 0x2A5C134E
    mov ebp, 0x0F37C7C6
    mov eax, 0x6B476E7D
    mov ecx, 0x6470A91A
    mov bl, [0x22802]
    shrd ebx, edx, cl
    call show
    mov eax, 0x2094684D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xAE
    mov ebx, 0x730A27ED
    mov edx, 0x45DB5FC8
    mov ebp, 0x539E6FA0
    mov eax, 0x20944817
    mov ecx, 0x730A2709
    mov bl, [0x22802]
    shr ebx, cl
    call show
    mov eax, 0xD5E12273
    call setm
    mov eax, 0xD5E16273
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB1
    mov ebx, 0x5BA3A5FA
    mov edx, 0x575AAC49
    mov ebp, 0x8E428789
    mov eax, 0xD5E12229
    mov ecx, 0x5BA3A518
    mov bl, [0x22802]
    rcl ebx, 3
    call show
    mov eax, 0x8B2DEC99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB4
    mov ebx, 0x6A3D2406
    mov edx, 0x72D9F8C3
    mov ebp, 0xE110D89F
    mov eax, 0x8B2DFC43
    mov ecx, 0x6A3D2407
    mov bl, [0x22802]
    bts edx, ebx
    call show
    mov eax, 0x407AE6BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB7
    mov ebx, 0x78D6A212
    mov edx, 0x8E59453D
    mov ebp, 0x38AC74AD
    mov eax, 0x407AD665
    mov ecx, 0x78D6A216
    mov bl, [0x22802]
    bswap ebx
    call show
    mov eax, 0xF5C7E0E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xBA
    mov ebx, 0x6170201F
    mov edx, 0x9FD891BE
    mov ebp, 0x94B790FA
    mov eax, 0xF5C7B03F
    mov ecx, 0x61702005
    mov bl, [0x22802]
    rol bl, 1
    call show
    mov eax, 0xAB14EB0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xBD
    mov ebx, 0x70099E2B
    mov edx, 0xBB57DE38
    mov ebp, 0xDB1D1520
    mov eax, 0xAB148B51
    mov ecx, 0x70099E14
    mov bl, [0x22802]
    shr bh, cl
    call show
    mov eax, 0x60616531
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC0
    mov ebx, 0x7EA31C37
    mov edx, 0xD6D72AB2
    mov ebp, 0x1EC27906
    mov eax, 0x6061656B
    mov ecx, 0x7EA31C03
    mov bl, [0x22802]
    cmpxchg edx, ebx
    call show
    mov eax, 0x15AE6F57
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC3
    mov ebx, 0x8D3C9A44
    mov edx, 0xF2567733
    mov ebp, 0x9892A513
    mov eax, 0x15AE3F0D
    mov ecx, 0x8D3C9A12
    mov bl, [0x22802]
    movzx edx, bx
    call show
    mov eax, 0xCAFB697D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC6
    mov ebx, 0x75D61850
    mov edx, 0x03D5C3AD
    mov ebp, 0xBF2D012D
    mov eax, 0xCAFB1927
    mov ecx, 0x75D61801
    mov bl, [0x22802]
    test ebx, edx
    call show
    mov eax, 0x8047F3A3
    call setm
    mov eax, 0x8047E3A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC9
    mov ebx, 0x846F965C
    mov edx, 0x1F551027
    mov ebp, 0x042865FF
    mov eax, 0x8047F379
    mov ecx, 0x846F9610
    mov bl, [0x22802]
    xchg bl, bh
    call show
    mov eax, 0x3594EDC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xCC
    mov ebx, 0x93091469
    mov edx, 0x3AD45CA8
    mov ebp, 0xA69DD9A0
    mov eax, 0x3594CD13
    mov ecx, 0x9309141F
    mov bh, [0x22803]
    shrd edx, ebx, 9
    call show
    mov eax, 0xEAE1E7EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xCF
    mov ebx, 0x7BA29275
    mov edx, 0x4C53A922
    mov ebp, 0x9143359A
    mov eax, 0xEAE1A735
    mov ecx, 0x7BA2920E
    mov bh, [0x22803]
    shrd dx, bx, 13
    call show
    mov eax, 0xA02EE215
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD2
    mov ebx, 0x8A3C1081
    mov edx, 0x67D2F59C
    mov ebp, 0x2A129294
    mov eax, 0xA02E824F
    mov ecx, 0x8A3C101D
    mov bh, [0x22803]
    shl ebx, 1
    call show
    mov eax, 0x557B6C3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD5
    mov ebx, 0x98D58E8E
    mov edx, 0x8352421D
    mov ebp, 0xCDAED2B5
    mov eax, 0x557B5C61
    mov ecx, 0x98D58E0C
    mov bh, [0x22803]
    sar bx, 3
    call show
    mov eax, 0x0AC86661
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD8
    mov ebx, 0xA76F0C9A
    mov edx, 0x9ED18E97
    mov ebp, 0xADA73AFB
    mov eax, 0x0AC8363B
    mov ecx, 0xA76F0C1B
    mov bh, [0x22803]
    ror ebx, cl
    call show
    mov eax, 0xC0156087
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xDB
    mov ebx, 0x90088AA7
    mov edx, 0xB050DB18
    mov ebp, 0x501D9A20
    mov eax, 0xC015105D
    mov ecx, 0x90088A0A
    mov bh, [0x22803]
    btc ebx, 5
    call show
    mov eax, 0x7561EAAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xDE
    mov ebx, 0x9EA208B3
    mov edx, 0xCBD02792
    mov ebp, 0xEBC3E21E
    mov eax, 0x7561EA77
    mov ecx, 0x9EA20819
    mov bh, [0x22803]
    bsf edx, ebx
    call show
    mov eax, 0x2AAEC4D3
    call setm
    mov eax, 0x2AAEE4D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE1
    mov ebx, 0xAD3B86BF
    mov edx, 0xE74F740C
    mov ebp, 0x8795426C
    mov eax, 0x2AAEC409
    mov ecx, 0xAD3B8608
    mov bh, [0x22803]
    sar bl, 3
    call show
    mov eax, 0xDFFBEEF9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE4
    mov ebx, 0x95D504CC
    mov edx, 0xF8CEC08D
    mov ebp, 0x4A2E9A35
    mov eax, 0xDFFB9E23
    mov ecx, 0x95D50417
    mov bh, [0x22803]
    xadd edx, ebx
    call show
    mov eax, 0x9548691F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE7
    mov ebx, 0xA46E82D8
    mov edx, 0x144E0D07
    mov ebp, 0x3126FBC7
    mov eax, 0x95487945
    mov ecx, 0xA46E8206
    mov bh, [0x22803]
    setc bl
    call show
    mov eax, 0x4A956345
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xEA
    mov ebx, 0xB30800E4
    mov edx, 0x2FCD5981
    mov ebp, 0xF99D53A1
    mov eax, 0x4A95531F
    mov ecx, 0xB3080015
    mov bh, [0x22803]
    mul ebx
    call show
    mov eax, 0xFFE26D6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xED
    mov ebx, 0x9BA17EF1
    mov edx, 0x414CA602
    mov ebp, 0x6443539A
    mov eax, 0xFFE22D31
    mov ecx, 0x9BA17E04
    mov bh, [0x22803]
    not bh
    call show
    mov eax, 0xB52F6791
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF0
    mov ebx, 0xAA3AFCFD
    mov edx, 0x5CCBF27C
    mov ebp, 0x1F15FB6C
    mov eax, 0xB52F074B
    mov ecx, 0xAA3AFC13
    lodsb
    shld eax, edx, 5
    call show
    mov eax, 0x6A7BE1B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF3
    mov ebx, 0xB8D47B09
    mov edx, 0x784B3EF6
    mov ebp, 0xD2AF9ABE
    mov eax, 0x6A7BE16D
    mov ecx, 0xB8D47B02
    lodsb
    shrd eax, edx, 3
    call show
    mov eax, 0x1FC8EBDD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF6
    mov ebx, 0xC76DF916
    mov edx, 0x93CA8B77
    mov ebp, 0xD8A542CB
    mov eax, 0x1FC8BB07
    mov ecx, 0xC76DF911
    lodsb
    shld edx, eax, cl
    call show
    mov eax, 0xD5159603
    call setm
    mov eax, 0xD515E603
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF9
    mov ebx, 0xB0077722
    mov edx, 0xA549D7F1
    mov ebp, 0x6512E121
    mov eax, 0xD5159659
    mov ecx, 0xB0077700
    lodsb
    shl eax, 4
    call show
    mov eax, 0x8A626029
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xFC
    mov ebx, 0xBEA0F52F
    mov edx, 0xC0C92472
    mov ebp, 0x34C28506
    mov eax, 0x8A627073
    mov ecx, 0xBEA0F50F
    lodsb
    rcr ax, 1
    call show
    mov eax, 0x3FAF6A4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xFF
    mov ebx, 0xCD3A733B
    mov edx, 0xDC4870EC
    mov ebp, 0xF2953974
    mov eax, 0x3FAF4A15
    mov ecx, 0xCD3A731E
    lodsb
    bt eax, edx
    call show
    mov eax, 0xF4FC6475
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x2
    mov ebx, 0xB5D3F147
    mov edx, 0xEDC7BD66
    mov ebp, 0x412FD532
    mov eax, 0xF4FC242F
    mov ecx, 0xB5D3F10D
    lodsb
    btr dx, ax
    call show
    mov eax, 0xAA48EE9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x5
    mov ebx, 0xC46D6F54
    mov edx, 0x094709E7
    mov ebp, 0x6E2591CF
    mov eax, 0xAA48FE41
    mov ecx, 0xC46D6F1C
    lodsb
    bsr edx, eax
    call show
    mov eax, 0x5F95E8C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x8
    mov ebx, 0xD306ED60
    mov edx, 0x24C65661
    mov ebp, 0x8C9335A1
    mov eax, 0x5F95D81B
    mov ecx, 0xD306ED0B
    lodsb
    ror ah, 4
    call show
    mov eax, 0x14E2E2E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB
    mov ebx, 0xE1A06B6C
    mov edx, 0x4045A2DB
    mov ebp, 0xF542D98B
    mov eax, 0x14E2B23D
    mov ecx, 0xE1A06B1A
    lodsb
    xadd al, dl
    call show
    mov eax, 0xCA2FED0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE
    mov ebx, 0xCA39E979
    mov edx, 0x51C4EF5C
    mov ebp, 0x00166474
    mov eax, 0xCA2F8D57
    mov ecx, 0xCA39E909
    lodsb
    movsx edx, al
    call show
    mov eax, 0x7F7C6733
    call setm
    mov eax, 0x7F7C6733
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x11
    mov ebx, 0xD8D36785
    mov edx, 0x6D443BD6
    mov ebp, 0xA7AF00B6
    mov eax, 0x7F7C6769
    mov ecx, 0xD8D36718
    lodsb
    neg ax
    call show
    mov eax, 0x34C96159
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x14
    mov ebx, 0xE76CE591
    mov edx, 0x88C38850
    mov ebp, 0xD3A5A4C8
    mov eax, 0x34C94103
    mov ecx, 0xE76CE507
    lodsb
    xchg eax, edx
    call show
    mov eax, 0xEA166B7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x17
    mov ebx, 0xD006639E
    mov edx, 0x9A42D4D1
    mov ebp, 0x3A1078E1
    mov eax, 0xEA161B25
    mov ecx, 0xD0066316
    lodsw
    shld edx, eax, 20
    call show
    mov eax, 0x9F62E5A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x1A
    mov ebx, 0xDE9FE1AA
    mov edx, 0xB5C2214B
    mov ebp, 0x41FD140F
    mov eax, 0x9F62F57F
    mov ecx, 0xDE9FE105
    lodsw
    shld dx, ax, 5
    call show
    mov eax, 0x54AFEFCB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x1D
    mov ebx, 0xED395FB6
    mov edx, 0xD1416DC5
    mov ebp, 0xB996907D
    mov eax, 0x54AFCF11
    mov ecx, 0xED395F14
    lodsw
    shrd eax, edx, cl
    call show
    mov eax, 0x09FCE9F1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x20
    mov ebx, 0xFBD2DDC3
    mov edx, 0xECC0BA46
    mov ebp, 0xF22E7432
    mov eax, 0x09FCA92B
    mov ecx, 0xFBD2DD03
    lodsw
    shr eax, cl
    call show
    mov eax, 0xBF49E417
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x23
    mov ebx, 0xE46C5BCF
    mov edx, 0xFE4006C0
    mov ebp, 0x5B25DFD8
    mov eax, 0xBF49844D
    mov ecx, 0xE46C5B12
    lodsw
    rcl eax, 3
    call show
    mov eax, 0x74966E3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x26
    mov ebx, 0xF305D9DC
    mov edx, 0x19BF5341
    mov ebp, 0x879387E1
    mov eax, 0x74965E67
    mov ecx, 0xF305D901
    lodsw
    bts edx, eax
    call show
    mov eax, 0x29E33863
    call setm
    mov eax, 0x29E36863
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x29
    mov ebx, 0x019F57E8
    mov edx, 0x353E9FBB
    mov ebp, 0x287C6F8B
    mov eax, 0x29E33839
    mov ecx, 0x019F5710
    lodsw
    bswap eax
    call show
    mov eax, 0xDF306289
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x2C
    mov ebx, 0xEA38D5F4
    mov edx, 0x46BDEC35
    mov ebp, 0x3508C77D
    mov eax, 0xDF301253
    mov ecx, 0xEA38D51F
    lodsw
    rol al, 1
    call show
    mov eax, 0x947CECAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x2F
    mov ebx, 0xF8D25401
    mov edx, 0x623D38B6
    mov ebp, 0x6CAEB8AE
    mov eax, 0x947CEC75
    mov ecx, 0xF8D2540E
    lodsw
    shr ah, cl
    call show
    mov eax, 0x49C9E6D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x32
    mov ebx, 0x076BD20D
    mov edx, 0x7DBC8530
    mov ebp, 0x4EA214D8
    mov eax, 0x49C9C60F
    mov ecx, 0x076BD21D
    lodsw
    cmpxchg edx, eax
    call show
    mov eax, 0xFF16E0FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x35
    mov ebx, 0xF0055019
    mov edx, 0x8F3BD1AA
    mov ebp, 0x0F13F0E2
    mov eax, 0xFF16A021
    mov ecx, 0xF005500C
    lodsw
    movzx edx, ax
    call show
    mov eax, 0xB4636B21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x38
    mov ebx, 0xFE9ECE26
    mov edx, 0xAABB1E2B
    mov ebp, 0x4AFDB507
    mov eax, 0xB4637B7B
    mov ecx, 0xFE9ECE1B
    lodsw
    test eax, edx
    call show
    mov eax, 0x69B06547
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3B
    mov ebx, 0x0D384C32
    mov edx, 0xC63A6AA5
    mov ebp, 0x64881975
    mov eax, 0x69B0551D
    mov ecx, 0x0D384C0A
    lodsw
    xchg al, ah
    call show
    mov eax, 0x1EFD6F6D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3E
    mov ebx, 0x1BD1CA3E
    mov edx, 0xE1B9B71F
    mov ebp, 0x052CE553
    mov eax, 0x1EFD2F37
    mov ecx, 0x1BD1CA19
    lodsd
    shrd edx, eax, 9
    call show
    mov eax, 0xD44A0993
    call setm
    mov eax, 0xD44A6993
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x41
    mov ebx, 0x046B484B
    mov edx, 0xF33903A0
    mov ebp, 0xD02141D8
    mov eax, 0xD44A0949
    mov ecx, 0x046B4808
    lodsd
    shrd dx, ax, 13
    call show
    mov eax, 0x8996E3B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x44
    mov ebx, 0x1304C657
    mov edx, 0x0EB8501A
    mov ebp, 0x9A9225EE
    mov eax, 0x8996E363
    mov ecx, 0x1304C617
    lodsd
    shl eax, 1
    call show
    mov eax, 0x3EE3EDDF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x47
    mov ebx, 0x219E4463
    mov edx, 0x2A379C94
    mov ebp, 0x1F7DF9BC
    mov eax, 0x3EE3BD05
    mov ecx, 0x219E4406
    lodsd
    sar ax, 3
    call show
    mov eax, 0xF430E805
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x4A
    mov ebx, 0x0A37C270
    mov edx, 0x3BB6E915
    mov ebp, 0xFE075A75
    mov eax, 0xF430985F
    mov ecx, 0x0A37C215
    lodsd
    ror eax, cl
    call show
    mov eax, 0xA97D622B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x4D
    mov ebx, 0x18D1407C
    mov edx, 0x5736358F
    mov ebp, 0xB1AC3257
    mov eax, 0xA97D7271
    mov ecx, 0x18D14004
    lodsd
    btc eax, 5
    call show
    mov eax, 0x5ECA6C51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x50
    mov ebx, 0x276ABE89
    mov edx, 0x72B58210
    mov ebp, 0x79A0F2D8
    mov eax, 0x5ECA4C0B
    mov ecx, 0x276ABE13
    lodsd
    bsf edx, eax
    call show
    mov eax, 0x14176677
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x53
    mov ebx, 0x36043C95
    mov edx, 0x8E34CE8A
    mov ebp, 0x22131AE2
    mov eax, 0x1417262D
    mov ecx, 0x36043C02
    lodsd
    sar al, 3
    call show
    mov eax, 0xC964609D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x56
    mov ebx, 0x1E9DBAA1
    mov edx, 0x9FB41B04
    mov ebp, 0xD7F9BA3C
    mov eax, 0xC9640047
    mov ecx, 0x1E9DBA11
    lodsd
    xadd edx, eax
    call show
    mov eax, 0x7EB0DAC3
    call setm
    mov eax, 0x7EB0EAC3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x59
    mov ebx, 0x2D3738AE
    mov edx, 0xBB336785
    mov ebp, 0x5387E26D
    mov eax, 0x7EB0DA19
    mov ecx, 0x2D373800
    lodsd
    setc al
    call show
    mov eax, 0x33FDE4E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x5C
    mov ebx, 0x3BD0B6BA
    mov edx, 0xD6B2B3FF
    mov ebp, 0x082D0253
    mov eax, 0x33FDB433
    mov ecx, 0x3BD0B60F
    lodsd
    mul eax
    call show
    mov eax, 0xE94AEF0F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x5F
    mov ebx, 0x246A34C6
    mov edx, 0xE8320079
    mov ebp, 0xCD20BBC9
    mov eax, 0xE94A8F55
    mov ecx, 0x246A341E
    lodsd
    not ah
    call show
    mov eax, 0x9E976935
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x62
    mov ebx, 0x00022840
    mov edx, 0x03B14CFA
    mov ebp, 0xAD94DBE6
    mov eax, 0x9E97696F
    mov ecx, 0x3303B20D
    xlatb
    shld eax, edx, 5
    call show
    mov eax, 0x53E4635B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x65
    mov ebx, 0x00022840
    mov edx, 0x1F309974
    mov ebp, 0x12797384
    mov eax, 0x53E44301
    mov ecx, 0x419D301C
    xlatb
    shrd eax, edx, 3
    call show
    mov eax, 0x09316D81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x68
    mov ebx, 0x00022840
    mov edx, 0x3AAFE5EE
    mov ebp, 0x5907B36A
    mov eax, 0x09311D5B
    mov ecx, 0x5036AE0B
    xlatb
    shld edx, eax, cl
    call show
    mov eax, 0xBE7DE7A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6B
    mov ebx, 0x00022840
    mov edx, 0x4C2F326F
    mov ebp, 0x86ADDB5F
    mov eax, 0xBE7DF77D
    mov ecx, 0x38D02C1A
    xlatb
    shl eax, 4
    call show
    mov eax, 0x73CAE1CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6E
    mov ebx, 0x00022840
    mov edx, 0x67AE7EE9
    mov ebp, 0x34A37AC9
    mov eax, 0x73CAD117
    mov ecx, 0x4769AB09
    xlatb
    rcr ax, 1
    call show
    mov eax, 0x2917ABF3
    call setm
    mov eax, 0x2917EBF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x71
    mov ebx, 0x00022840
    mov edx, 0x832DCB6A
    mov ebp, 0x7F1482E2
    mov eax, 0x2917AB29
    mov ecx, 0x56032918
    xlatb
    bt eax, edx
    call show
    mov eax, 0xDE64E619
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x74
    mov ebx, 0x00022840
    mov edx, 0x94AD17E4
    mov ebp, 0xE0F82104
    mov eax, 0xDE648643
    mov ecx, 0x3E9CA707
    xlatb
    btr dx, ax
    call show
    mov eax, 0x93B1603F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x77
    mov ebx, 0x00022840
    mov edx, 0xB02C645E
    mov ebp, 0xDE874516
    mov eax, 0x93B16065
    mov ecx, 0x4D362516
    xlatb
    bsr edx, eax
    call show
    mov eax, 0x48FE6A65
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x7A
    mov ebx, 0x00022840
    mov edx, 0xCBABB0DF
    mov ebp, 0x13319953
    mov eax, 0x48FE3A3F
    mov ecx, 0x5BCFA305
    xlatb
    ror ah, 4
    call show
    mov eax, 0xFE4B648B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x7D
    mov ebx, 0x00022840
    mov edx, 0xDD2AFD59
    mov ebp, 0xBA2235C9
    mov eax, 0xFE4B1451
    mov ecx, 0x44692114
    xlatb
    xadd al, dl
    call show
    mov eax, 0xB397EEB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x80
    mov ebx, 0x00022840
    mov edx, 0xF8AA49D3
    mov ebp, 0xE09571FF
    mov eax, 0xB397EE6B
    mov ecx, 0x53029F03
    xlatb
    movsx edx, al
    call show
    mov eax, 0x68E4E8D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x83
    mov ebx, 0x00022840
    mov edx, 0x14299654
    mov ebp, 0x0978D58C
    mov eax, 0x68E4C80D
    mov ecx, 0x619C1D12
    xlatb
    neg ax
    call show
    mov eax, 0x1E31E2FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x86
    mov ebx, 0x00022840
    mov edx, 0x2FA8E2CE
    mov ebp, 0x6E04399A
    mov eax, 0x1E31A227
    mov ecx, 0x70359B01
    xlatb
    xchg eax, edx
    call show
    mov eax, 0xD37E7D23
    call setm
    mov eax, 0xD37E6D23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x89
    mov ebx, 0x58CF1973
    mov edx, 0x41282F48
    mov ebp, 0x8BB16450
    mov eax, 0xD37E7D79
    mov ecx, 0x58CF1910
    xchg ebx, [esi]
    shld edx, ebx, 20
    call show
    mov eax, 0x88CB6749
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x8C
    mov ebx, 0x67689780
    mov edx, 0x5CA77BC9
    mov ebp, 0xEFA3C0C9
    mov eax, 0x88CB5713
    mov ecx, 0x6768971F
    xchg ebx, [esi]
    shld dx, bx, 5
    call show
    mov eax, 0x3E18616F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x8F
    mov ebx, 0x7602158C
    mov edx, 0x7826C843
    mov ebp, 0x481A24E3
    mov eax, 0x3E183135
    mov ecx, 0x7602150E
    xchg ebx, [esi]
    shrd ebx, edx, cl
    call show
    mov eax, 0xF3656B95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x92
    mov ebx, 0x5E9B9398
    mov edx, 0x89A614BD
    mov ebp, 0xADFE980D
    mov eax, 0xF3650B4F
    mov ecx, 0x5E9B931D
    xchg ebx, [esi]
    shr ebx, cl
    call show
    mov eax, 0xA8B1E5BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x95
    mov ebx, 0x6D3511A5
    mov edx, 0xA525613E
    mov ebp, 0xC584F41E
    mov eax, 0xA8B1E561
    mov ecx, 0x6D35110C
    xchg ebx, [esi]
    rcl ebx, 3
    call show
    mov eax, 0x5DFEEFE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x98
    mov ebx, 0x7BCE8FB1
    mov edx, 0xC0A4ADB8
    mov ebp, 0x26303050
    mov eax, 0x5DFEBF3B
    mov ecx, 0x7BCE8F1B
    xchg ebx, [esi]
    bts edx, ebx
    call show
    mov eax, 0x134BEA07
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9B
    mov ebx, 0x8A680DBE
    mov edx, 0xDC23FA39
    mov ebp, 0x992397B9
    mov eax, 0x134B9A5D
    mov ecx, 0x8A680D0A
    xchg ebx, [esi]
    bswap ebx
    call show
    mov eax, 0xC898642D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x9E
    mov ebx, 0x73018BCA
    mov edx, 0xEDA346B3
    mov ebp, 0xBB99FFE7
    mov eax, 0xC8987477
    mov ecx, 0x73018B19
    xchg ebx, [esi]
    rol bl, 1
    call show
    mov eax, 0x7DE54E53
    call setm
    mov eax, 0x7DE56E53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA1
    mov ebx, 0x819B09D6
    mov edx, 0x0922932D
    mov ebp, 0xFC7E4785
    mov eax, 0x7DE54E09
    mov ecx, 0x819B0908
    xchg ebx, [esi]
    shr bh, cl
    call show
    mov eax, 0x33326879
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA4
    mov ebx, 0x903487E3
    mov edx, 0x24A1DFAE
    mov ebp, 0xA306AF9A
    mov eax, 0x33322823
    mov ecx, 0x90348717
    xchg ebx, [esi]
    cmpxchg edx, ebx
    call show
    mov eax, 0xE87F629F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA7
    mov ebx, 0x78CE05EF
    mov edx, 0x36212C28
    mov ebp, 0x90B10770
    mov eax, 0xE87F0245
    mov ecx, 0x78CE0506
    xchg ebx, [esi]
    movzx edx, bx
    call show
    mov eax, 0x9DCBECC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xAA
    mov ebx, 0x876783FB
    mov edx, 0x51A078A2
    mov ebp, 0x1AAC5F3E
    mov eax, 0x9DCBDC1F
    mov ecx, 0x87678315
    xchg ebx, [esi]
    test ebx, edx
    call show
    mov eax, 0x5318E6EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xAD
    mov ebx, 0x96010208
    mov edx, 0x6D1FC523
    mov ebp, 0xC519B4E3
    mov eax, 0x5318B631
    mov ecx, 0x96010204
    xchg ebx, [esi]
    xchg bl, bh
    call show
    mov eax, 0x0865E111
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB0
    mov ebx, 0xA49A8014
    mov edx, 0x889F119D
    mov ebp, 0xACFF1105
    mov eax, 0x0865914B
    mov ecx, 0xA49A8013
    xchg bl, [esi]
    shrd edx, ebx, 9
    call show
    mov eax, 0xBDB26B37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB3
    mov ebx, 0x8D33FE20
    mov edx, 0x9A1E5E17
    mov ebp, 0x30819517
    mov eax, 0xBDB26B6D
    mov ecx, 0x8D33FE02
    xchg bl, [esi]
    shrd dx, bx, 13
    call show
    mov eax, 0x72FF655D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB6
    mov ebx, 0x9BCD7C2D
    mov edx, 0xB59DAA98
    mov ebp, 0xE9323970
    mov eax, 0x72FF4507
    mov ecx, 0x9BCD7C11
    xchg bl, [esi]
    shl ebx, 1
    call show
    mov eax, 0x284C1F83
    call setm
    mov eax, 0x284C6F83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB9
    mov ebx, 0xAA66FA39
    mov edx, 0xD11CF712
    mov ebp, 0x822AE5BA
    mov eax, 0x284C1F59
    mov ecx, 0xAA66FA00
    xchg bl, [esi]
    sar bx, 3
    call show
    mov eax, 0xDD98E9A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xBC
    mov ebx, 0x93007846
    mov edx, 0xE29C4393
    mov ebp, 0x4E9881EF
    mov eax, 0xDD98F973
    mov ecx, 0x9300780F
    xchg bl, [esi]
    ror ebx, cl
    call show
    mov eax, 0x92E5E3CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xBF
    mov ebx, 0xA199F652
    mov edx, 0xFE1B900D
    mov ebp, 0x337C259D
    mov eax, 0x92E5D315
    mov ecx, 0xA199F61E
    xchg bl, [esi]
    btc ebx, 5
    call show
    mov eax, 0x4832EDF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC2
    mov ebx, 0xB033745E
    mov edx, 0x199ADC87
    mov ebp, 0xF801D9AB
    mov eax, 0x4832AD2F
    mov ecx, 0xB033740D
    xchg bl, [esi]
    bsf edx, ebx
    call show
    mov eax, 0xFD7FE81B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC5
    mov ebx, 0x98CCF26B
    mov edx, 0x2B1A2908
    mov ebp, 0x65B37A70
    mov eax, 0xFD7F8841
    mov ecx, 0x98CCF21C
    xchg bl, [esi]
    sar bl, 3
    call show
    mov eax, 0xB2CC6241
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC8
    mov ebx, 0xA7667077
    mov edx, 0x46997582
    mov ebp, 0x15AA1236
    mov eax, 0xB2CC621B
    mov ecx, 0xA766700B
    xchg bl, [esi]
    xadd edx, ebx
    call show
    mov eax, 0x68196C67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xCB
    mov ebx, 0xB5FFEE83
    mov edx, 0x6218C1FC
    mov ebp, 0xDDE6D2E4
    mov eax, 0x68193C3D
    mov ecx, 0xB5FFEE1A
    xchg bl, [esi]
    setc bl
    call show
    mov eax, 0x1D66668D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xCE
    mov ebx, 0xC4996C90
    mov edx, 0x7D980E7D
    mov ebp, 0xD9FF7A1D
    mov eax, 0x1D661657
    mov ecx, 0xC4996C09
    xchg bl, [esi]
    mul ebx
    call show
    mov eax, 0xD2B2F0B3
    call setm
    mov eax, 0xD2B2E0B3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD1
    mov ebx, 0xAD32EA9C
    mov edx, 0x8F175AF7
    mov ebp, 0x7F801A2F
    mov eax, 0xD2B2F069
    mov ecx, 0xAD32EA18
    xchg bl, [esi]
    not bh
    call show
    mov eax, 0x87FFEAD9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD4
    mov ebx, 0xBBCC68A8
    mov edx, 0xAA96A771
    mov ebp, 0x3C33A271
    mov eax, 0x87FFCA03
    mov ecx, 0xBBCC6807
    xadd [esi], ebx
    shld ebx, edx, 5
    call show
    mov eax, 0x3D4CE4FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD7
    mov ebx, 0xCA65E6B5
    mov edx, 0xC615F3F2
    mov ebp, 0xF729424A
    mov eax, 0x3D4CA425
    mov ecx, 0xCA65E616
    xadd [esi], ebx
    shrd ebx, edx, 3
    call show
    mov eax, 0xF2996F25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xDA
    mov ebx, 0xB2FF64C1
    mov edx, 0xD795406C
    mov ebp, 0x40661BE4
    mov eax, 0xF2997F7F
    mov ecx, 0xB2FF6405
    xadd [esi], ebx
    shld edx, ebx, cl
    call show
    mov eax, 0xA7E6694B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xDD
    mov ebx, 0xC198E2CD
    mov edx, 0xF3148CE6
    mov ebp, 0x667EBB86
    mov eax, 0xA7E65911
    mov ecx, 0xC198E214
    xadd [esi], ebx
    shl ebx, 4
    call show
    mov eax, 0x5D336371
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE0
    mov ebx, 0xD03260DA
    mov edx, 0x0E93D967
    mov ebp, 0x8D0153AB
    mov eax, 0x5D33332B
    mov ecx, 0xD0326003
    xadd [esi], ebx
    rcr bx, 1
    call show
    mov eax, 0x12806D97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE3
    mov ebx, 0xDECBDEE6
    mov edx, 0x2A1325E1
    mov ebp, 0xCC4BD371
    mov eax, 0x12800D4D
    mov ecx, 0xDECBDE12
    xadd [esi], ebx
    bt ebx, edx
    call show
    mov eax, 0xC7CCE7BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE6
    mov ebx, 0xC7655CF3
    mov edx, 0x3B927262
    mov ebp, 0x00A9BB4E
    mov eax, 0xC7CCE767
    mov ecx, 0xC7655C01
    xadd [esi], ebx
    btr dx, bx
    call show
    mov eax, 0x7D19C1E3
    call setm
    mov eax, 0x7D19E1E3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xE9
    mov ebx, 0xD5FEDAFF
    mov edx, 0x5711BEDC
    mov ebp, 0xA8E71B1C
    mov eax, 0x7D19C139
    mov ecx, 0xD5FEDA10
    xadd [esi], ebx
    bsr edx, ebx
    call show
    mov eax, 0x3266EC09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xEC
    mov ebx, 0xE498590B
    mov edx, 0x72910B56
    mov ebp, 0xD6FEC502
    mov eax, 0x32669C53
    mov ecx, 0xE498591F
    xadd [esi], ebx
    ror bh, 4
    call show
    mov eax, 0xE7B3662F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xEF
    mov ebx, 0xCD31D718
    mov edx, 0x841057D7
    mov ebp, 0x2A82A137
    mov eax, 0xE7B37675
    mov ecx, 0xCD31D70E
    xadd [esi], ebx
    xadd bl, dl
    call show
    mov eax, 0x9D006055
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF2
    mov ebx, 0xDBCB5524
    mov edx, 0x9F8FA451
    mov ebp, 0x46CB0571
    mov eax, 0x9D00500F
    mov ecx, 0xDBCB551D
    xadd [esi], ebx
    movsx edx, bl
    call show
    mov eax, 0x524D6A7B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF5
    mov ebx, 0xEA64D330
    mov edx, 0xBB0EF0CB
    mov ebp, 0xB829F94B
    mov eax, 0x524D2A21
    mov ecx, 0xEA64D30C
    xadd [esi], ebx
    neg bx
    call show
    mov eax, 0x079A64A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF8
    mov ebx, 0xF8FE513D
    mov edx, 0xD68E3D4C
    mov ebp, 0xFF64559C
    mov eax, 0x079A047B
    mov ecx, 0xF8FE511B
    xadd [esi], ebx
    xchg ebx, edx
    call show
    mov eax, 0xBCE6EEC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xFB
    mov ebx, 0xE197CF49
    mov edx, 0xE80D89C6
    mov ebp, 0x5D71118E
    mov eax, 0xBCE6DE1D
    mov ecx, 0xE197CF0A
    imul ebx, [esi], 3
    shld edx, ebx, 20
    call show
    mov eax, 0x7233E8ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xFE
    mov ebx, 0xF0314D55
    mov edx, 0x038CD640
    mov ebp, 0x8202F5B8
    mov eax, 0x7233B837
    mov ecx, 0xF0314D19
    imul ebx, [esi], 3
    shld dx, bx, 5
    call show
    mov eax, 0x27809313
    call setm
    mov eax, 0x2780E313
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x1
    mov ebx, 0xFECACB62
    mov edx, 0x1F0C22C1
    mov ebp, 0xD94A5871
    mov eax, 0x27809349
    mov ecx, 0xFECACB08
    imul ebx, [esi], 3
    shrd ebx, edx, cl
    call show
    mov eax, 0xDCCD6D39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4
    mov ebx, 0xE764496E
    mov edx, 0x308B6F3B
    mov ebp, 0x3BA92457
    mov eax, 0xDCCD6D63
    mov ecx, 0xE7644917
    imul ebx, [esi], 3
    shr ebx, cl
    call show
    mov eax, 0x921A675F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7
    mov ebx, 0xF5FDC77A
    mov edx, 0x4C0ABBB5
    mov ebp, 0x67E78025
    mov eax, 0x921A4705
    mov ecx, 0xF5FDC706
    imul ebx, [esi], 3
    rcl ebx, 3
    call show
    mov eax, 0x47676185
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA
    mov ebx, 0x04974587
    mov edx, 0x678A0836
    mov ebp, 0x43F06402
    mov eax, 0x4767215F
    mov ecx, 0x04974515
    imul ebx, [esi], 3
    bts edx, ebx
    call show
    mov eax, 0xFCB3EBAB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD
    mov ebx, 0xED30C393
    mov edx, 0x790954B0
    mov ebp, 0x11833838
    mov eax, 0xFCB3FB71
    mov ecx, 0xED30C304
    imul ebx, [esi], 3
    bswap ebx
    call show
    mov eax, 0xB200E5D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x10
    mov ebx, 0xFBCA41A0
    mov edx, 0x9488A131
    mov ebp, 0x49CA9471
    mov eax, 0xB200D50B
    mov ecx, 0xFBCA4113
    imul ebx, [esi], 3
    rol bl, 1
    call show
    mov eax, 0x674DEFF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x13
    mov ebx, 0x0A63BFAC
    mov edx, 0xB007EDAB
    mov ebp, 0x6D2E105B
    mov eax, 0x674DAF2D
    mov ecx, 0x0A63BF02
    imul ebx, [esi], 3
    shr bh, cl
    call show
    mov eax, 0x1C9AEA1D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x16
    mov ebx, 0x18FD3DB8
    mov edx, 0xCB873A25
    mov ebp, 0x0467B7A5
    mov eax, 0x1C9A8A47
    mov ecx, 0x18FD3D11
    imul ebx, [esi], 3
    cmpxchg edx, ebx
    call show
    mov eax, 0xD1E76443
    call setm
    mov eax, 0xD1E76443
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x19
    mov ebx, 0x0196BBC5
    mov edx, 0xDD0686A6
    mov ebp, 0xD071DF86
    mov eax, 0xD1E76419
    mov ecx, 0x0196BB00
    imul ebx, [esi], 3
    movzx edx, bx
    call show
    mov eax, 0x87346E69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x1C
    mov ebx, 0x103039D1
    mov edx, 0xF885D320
    mov ebp, 0x970407B8
    mov eax, 0x87343E33
    mov ecx, 0x1030390F
    imul ebx, [esi], 3
    test ebx, edx
    call show
    mov eax, 0x3C81688F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x1F
    mov ebx, 0x1EC9B7DD
    mov edx, 0x14051F9A
    mov ebp, 0x2248AF52
    mov eax, 0x3C811855
    mov ecx, 0x1EC9B71E
    imul ebx, [esi], 3
    xchg bl, bh
    call show
    mov eax, 0xF1CDE2B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x22
    mov ebx, 0x076335EA
    mov edx, 0x25846C1B
    mov ebp, 0xF6AEC75F
    mov eax, 0xF1CDF26F
    mov ecx, 0x0763350D
    imul bx, [esi], 5
    shrd edx, ebx, 9
    call show
    mov eax, 0xA71AECDB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x25
    mov ebx, 0x15FCB3F6
    mov edx, 0x4103B895
    mov ebp, 0xB2E67F2D
    mov eax, 0xA71ACC01
    mov ecx, 0x15FCB31C
    imul bx, [esi], 5
    shrd dx, bx, 13
    call show
    mov eax, 0x5C67E701
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x28
    mov ebx, 0x24963202
    mov edx, 0x5C83050F
    mov ebp, 0x78F19503
    mov eax, 0x5C67A75B
    mov ecx, 0x2496320B
    imul bx, [esi], 5
    shl ebx, 1
    call show
    mov eax, 0x11B4E127
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x2B
    mov ebx, 0x332FB00F
    mov edx, 0x78025190
    mov ebp, 0x229B3128
    mov eax, 0x11B4817D
    mov ecx, 0x332FB01A
    imul bx, [esi], 5
    sar bx, 3
    call show
    mov eax, 0xC7016B4D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2E
    mov ebx, 0x1BC92E1B
    mov edx, 0x89819E0A
    mov ebp, 0xDCC87556
    mov eax, 0xC7015B17
    mov ecx, 0x1BC92E09
    imul bx, [esi], 5
    ror ebx, cl
    call show
    mov eax, 0x7C4E3573
    call setm
    mov eax, 0x7C4E6573
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x31
    mov ebx, 0x2A62AC28
    mov edx, 0xA500EA8B
    mov ebp, 0x562C995B
    mov eax, 0x7C4E3529
    mov ecx, 0x2A62AC18
    imul bx, [esi], 5
    btc ebx, 5
    call show
    mov eax, 0x319B6F99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x34
    mov ebx, 0x38FC2A34
    mov edx, 0xC0803705
    mov ebp, 0x096725AD
    mov eax, 0x319B0F43
    mov ecx, 0x38FC2A07
    imul bx, [esi], 5
    bsf edx, ebx
    call show
    mov eax, 0xE6E7E9BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x37
    mov ebx, 0x2195A840
    mov edx, 0xD1FF837F
    mov ebp, 0xC77241FF
    mov eax, 0xE6E7E965
    mov ecx, 0x2195A816
    imul bx, [esi], 5
    sar bl, 3
    call show
    mov eax, 0x9C34E3E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3A
    mov ebx, 0x302F264D
    mov edx, 0xED7ED000
    mov ebp, 0xAC1BE5A8
    mov eax, 0x9C34C33F
    mov ecx, 0x302F2605
    imul bx, [esi], 5
    xadd edx, ebx
    call show
    mov eax, 0x5181EE0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x3D
    mov ebx, 0x3EC8A459
    mov edx, 0x08FE1C7A
    mov ebp, 0x6F493A52
    mov eax, 0x51819E51
    mov ecx, 0x3EC8A414
    imul bx, [esi], 5
    setc bl
    call show
    mov eax, 0x06CE6831
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x40
    mov ebx, 0x4D622265
    mov edx, 0x247D68F4
    mov ebp, 0x4BAC5A54
    mov eax, 0x06CE786B
    mov ecx, 0x4D622203
    imul bx, [esi], 5
    mul ebx
    call show
    mov eax, 0xBC1B6257
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x43
    mov ebx, 0x35FBA072
    mov edx, 0x35FCB575
    mov ebp, 0x89E0F225
    mov eax, 0xBC1B520D
    mov ecx, 0x35FBA012
    imul bx, [esi], 5
    not bh
    call show
    mov eax, 0x71686C7D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x46
    mov ebx, 0x44951E7E
    mov edx, 0x517C01EF
    mov ebp, 0x35FD3203
    mov eax, 0x71682C27
    mov ecx, 0x44951E01
    bsf ebx, [esi]
    shld ebx, edx, 5
    call show
    mov eax, 0x26B506A3
    call setm
    mov eax, 0x26B566A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x49
    mov ebx, 0x532E9C8A
    mov edx, 0x6CFB4E69
    mov ebp, 0x759B9A29
    mov eax, 0x26B50679
    mov ecx, 0x532E9C10
    bsf ebx, [esi]
    shrd ebx, edx, 3
    call show
    mov eax, 0xDC01E0C9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x4C
    mov ebx, 0x3BC81A97
    mov edx, 0x7E7A9AEA
    mov ebp, 0xE7C9FA5E
    mov eax, 0xDC01E013
    mov ecx, 0x3BC81A1F
    bsf ebx, [esi]
    shld edx, ebx, cl
    call show
    mov eax, 0x914EEAEF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x4F
    mov ebx, 0x4A6198A3
    mov edx, 0x99F9E764
    mov ebp, 0xDB2F224C
    mov eax, 0x914EBA35
    mov ecx, 0x4A61980E
    bsf ebx, [esi]
    shl ebx, 4
    call show
    mov eax, 0x469BE515
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x52
    mov ebx, 0x58FB16AF
    mov edx, 0xB57933DE
    mov ebp, 0x1E6083BA
    mov eax, 0x469B954F
    mov ecx, 0x58FB161D
    bsf ebx, [esi]
    rcr bx, 1
    call show
    mov eax, 0xFBE86F3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x55
    mov ebx, 0x419494BC
    mov edx, 0xC6F8805F
    mov ebp, 0xBA7CFB87
    mov eax, 0xFBE86F61
    mov ecx, 0x4194940C
    bsf ebx, [esi]
    bt ebx, edx
    call show
    mov eax, 0xB1356961
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x58
    mov ebx, 0x502E12C8
    mov edx, 0xE277CCD9
    mov ebp, 0xE11B5BA9
    mov eax, 0xB135493B
    mov ecx, 0x502E121B
    bsf ebx, [esi]
    btr dx, bx
    call show
    mov eax, 0x66826387
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x5B
    mov ebx, 0x5EC790D5
    mov edx, 0xFDF7195A
    mov ebp, 0x3845B352
    mov eax, 0x6682235D
    mov ecx, 0x5EC7900A
    bsf ebx, [esi]
    bsr edx, ebx
    call show
    mov eax, 0x1BCEEDAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x5E
    mov ebx, 0x6D610EE1
    mov edx, 0x197665D4
    mov ebp, 0x76AFF34C
    mov eax, 0x1BCEFD77
    mov ecx, 0x6D610E19
    bsf ebx, [esi]
    ror bh, 4
    call show
    mov eax, 0xD11BD7D3
    call setm
    mov eax, 0xD11BE7D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x61
    mov ebx, 0x55FA8CED
    mov edx, 0x2AF5B24E
    mov ebp, 0x84E15B3E
    mov eax, 0xD11BD709
    mov ecx, 0x55FA8C08
    bsf ebx, [esi]
    xadd bl, dl
    call show
    mov eax, 0x8668E1F9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x64
    mov ebx, 0x64940AFA
    mov edx, 0x4674FECF
    mov ebp, 0xE2FCBB03
    mov eax, 0x8668B123
    mov ecx, 0x64940A17
    bsf ebx, [esi]
    movsx edx, bl
    call show
    mov eax, 0x3BB5EC1F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x67
    mov ebx, 0x732D8906
    mov edx, 0x61F44B49
    mov ebp, 0x48980519
    mov eax, 0x3BB58C45
    mov ecx, 0x732D8906
    bsf ebx, [esi]
    neg bx
    call show
    mov eax, 0xF1026645
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6A
    mov ebx, 0x5BC70712
    mov edx, 0x737397C3
    mov ebp, 0xAAC56157
    mov eax, 0xF102661F
    mov ecx, 0x5BC70715
    bsf ebx, [esi]
    xchg ebx, edx
    call show
    mov eax, 0xA64F606B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x6D
    mov ebx, 0x6A60851F
    mov edx, 0x8EF2E444
    mov ebp, 0xCC2FC574
    mov eax, 0xA64F4031
    mov ecx, 0x6A608504
    mov ebx, cr2
    shld edx, ebx, 20
    call show
    mov eax, 0x5B9C6A91
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x70
    mov ebx, 0x78FA032B
    mov edx, 0xAA7230BE
    mov ebp, 0x236619BA
    mov eax, 0x5B9C1A4B
    mov ecx, 0x78FA0313
    mov ebx, cr2
    shld dx, bx, 5
    call show
    mov eax, 0x10E8E4B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x73
    mov ebx, 0x87938137
    mov edx, 0xC5F17D38
    mov ebp, 0x977B7580
    mov eax, 0x10E8F46D
    mov ecx, 0x87938102
    mov ebx, cr2
    shrd ebx, edx, cl
    call show
    mov eax, 0xC635EEDD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x76
    mov ebx, 0x702CFF44
    mov edx, 0xD770C9B9
    mov ebp, 0xB6193199
    mov eax, 0xC635CE07
    mov ecx, 0x702CFF11
    mov ebx, cr2
    shr ebx, cl
    call show
    mov eax, 0x7B82A903
    call setm
    mov eax, 0x7B82E903
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x79
    mov ebx, 0x7EC67D50
    mov edx, 0xF2F01633
    mov ebp, 0x0544D453
    mov eax, 0x7B82A959
    mov ecx, 0x7EC67D00
    mov ebx, cr2
    rcl ebx, 3
    call show
    mov eax, 0x30CFE329
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x7C
    mov ebx, 0x8D5FFB5D
    mov edx, 0x0E6F62B4
    mov ebp, 0xBD907874
    mov eax, 0x30CF8373
    mov ecx, 0x8D5FFB0F
    mov ebx, cr2
    bts edx, ebx
    call show
    mov eax, 0xE61C6D4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x7F
    mov ebx, 0x75F97969
    mov edx, 0x1FEEAF2E
    mov ebp, 0x93E52426
    mov eax, 0xE61C5D15
    mov ecx, 0x75F9791E
    mov ebx, cr2
    bswap ebx
    call show
    mov eax, 0x9B696775
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x82
    mov ebx, 0x8492F775
    mov edx, 0x3B6DFBA8
    mov ebp, 0x1FFBC000
    mov eax, 0x9B69372F
    mov ecx, 0x8492F70D
    mov ebx, cr2
    rol bl, 1
    call show
    mov eax, 0x50B6619B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x85
    mov ebx, 0x932C7582
    mov edx, 0x56ED4829
    mov ebp, 0xC39A6419
    mov eax, 0x50B61141
    mov ecx, 0x932C751C
    mov ebx, cr2
    shr bh, cl
    call show
    mov eax, 0x0602EBC1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x88
    mov ebx, 0xA1C5F38E
    mov edx, 0x726C94A3
    mov ebp, 0xA7C7184F
    mov eax, 0x0602EB1B
    mov ecx, 0xA1C5F30B
    mov ebx, cr2
    cmpxchg edx, ebx
    call show
    mov eax, 0xBB4FE5E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x8B
    mov ebx, 0x8A5F719A
    mov edx, 0x83EBE11D
    mov ebp, 0x3110B47D
    mov eax, 0xBB4FC53D
    mov ecx, 0x8A5F711A
    mov ebx, cr2
    movzx edx, bx
    call show
    mov eax, 0x709CE00D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x8E
    mov ebx, 0x98F8EFA7
    mov edx, 0x9F6B2D9E
    mov ebp, 0xE8644FAA
    mov eax, 0x709CA057
    mov ecx, 0x98F8EF09
    mov ebx, cr2
    test ebx, edx
    call show
    mov eax, 0x25E97A33
    call setm
    mov eax, 0x25E96A33
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x91
    mov ebx, 0xA7926DB3
    mov edx, 0xBAEA7A18
    mov ebp, 0x827B1780
    mov eax, 0x25E97A69
    mov ecx, 0xA7926D18
    mov ebx, cr2
    xchg bl, bh
    call show
    mov eax, 0xDB366459
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x94
    mov ebx, 0x902BEBBF
    mov edx, 0xCC69C692
    mov ebp, 0x4B1DBFE6
    mov eax, 0xDB365403
    mov ecx, 0x902BEB07
    mov eax, [0x22FFE]
    shrd edx, eax, 9
    call show
    mov eax, 0x90836E7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x97
    mov ebx, 0x9EC569CC
    mov edx, 0xE7E91313
    mov ebp, 0x0E4647B3
    mov eax, 0x90832E25
    mov ecx, 0x9EC56916
    mov eax, [0x22FFE]
    shrd dx, ax, 13
    call show
    mov eax, 0x45D068A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x9A
    mov ebx, 0xAD5EE7D8
    mov edx, 0x03685F8D
    mov ebp, 0xE88EEF7D
    mov eax, 0x45D0087F
    mov ecx, 0xAD5EE705
    mov eax, [0x22FFE]
    shl eax, 1
    call show
    mov eax, 0xFB1CE2CB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x9D
    mov ebx, 0x95F865E4
    mov edx, 0x14E7AC07
    mov ebp, 0x6EE4872F
    mov eax, 0xFB1CE211
    mov ecx, 0x95F86514
    mov eax, [0x22FFE]
    sar ax, 3
    call show
    mov eax, 0xB069ECF1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA0
    mov ebx, 0xA491E3F1
    mov edx, 0x3066F888
    mov ebp, 0x14F85F00
    mov eax, 0xB069BC2B
    mov ecx, 0xA491E303
    mov eax, [0x22FFE]
    ror eax, cl
    call show
    mov eax, 0x65B6E717
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA3
    mov ebx, 0xB32B61FD
    mov edx, 0x4BE64502
    mov ebp, 0xD69DF6EA
    mov eax, 0x65B6974D
    mov ecx, 0xB32B6112
    mov eax, [0x22FFE]
    btc eax, 5
    call show
    mov eax, 0x1B03613D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA6
    mov ebx, 0xC1C4E00A
    mov edx, 0x67659183
    mov ebp, 0xDAC79137
    mov eax, 0x1B037167
    mov ecx, 0xC1C4E001
    mov eax, [0x22FFE]
    bsf edx, eax
    call show
    mov eax, 0xD0504B63
    call setm
    mov eax, 0xD0506B63
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA9
    mov ebx, 0xAA5E5E16
    mov edx, 0x78E4DDFD
    mov ebp, 0x7A0E1575
    mov eax, 0xD0504B39
    mov ecx, 0xAA5E5E10
    mov eax, [0x22FFE]
    sar al, 3
    call show
    mov eax, 0x859D6589
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xAC
    mov ebx, 0xB8F7DC22
    mov edx, 0x94642A77
    mov ebp, 0x3D6AF9AB
    mov eax, 0x859D2553
    mov ecx, 0xB8F7DC1F
    mov eax, [0x22FFE]
    xadd edx, eax
    call show
    mov eax, 0x3AE9EFAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xAF
    mov ebx, 0xC7915A2F
    mov edx, 0xAFE376F8
    mov ebp, 0xFD78A580
    mov eax, 0x3AE9FF75
    mov ecx, 0xC7915A0E
    mov eax, [0x22FFE]
    setc al
    call show
    mov eax, 0xF036E9D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB2
    mov ebx, 0xB02AD83B
    mov edx, 0xC162C372
    mov ebp, 0x401C01EE
    mov eax, 0xF036D90F
    mov ecx, 0xB02AD81D
    mov eax, [0x22FFE]
    mul eax
    call show
    mov eax, 0xA583E3FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB5
    mov ebx, 0xBEC45647
    mov edx, 0xDCE20FEC
    mov ebp, 0x1B47E5BC
    mov eax, 0xA583B321
    mov ecx, 0xBEC4560C
    mov eax, [0x22FFE]
    not ah
    call show
    mov eax, 0x5AD0EE21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB8
    mov ebx, 0xCD5DD454
    mov edx, 0xF8615C6D
    mov ebp, 0x978D5A75
    mov eax, 0x5AD08E7B
    mov ecx, 0xCD5DD41B
    imul ebp, [esi], 7
    shld ebp, edx, 5
    call show
    mov eax, 0x101D6847
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xBB
    mov ebx, 0xDBF75260
    mov edx, 0x13E0A8E7
    mov ebp, 0xCBEA3A27
    mov eax, 0x101D681D
    mov ecx, 0xDBF7520A
    imul ebp, [esi], 7
    shrd ebp, edx, 3
    call show
    mov eax, 0xC56A626D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xBE
    mov ebx, 0xC490D06C
    mov edx, 0x255FF561
    mov ebp, 0x01FA9201
    mov eax, 0xC56A4237
    mov ecx, 0xC490D019
    imul ebp, [esi], 7
    shld edx, ebp, cl
    call show
    mov eax, 0x7AB71C93
    call setm
    mov eax, 0x7AB76C93
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC1
    mov ebx, 0xD32A4E79
    mov edx, 0x40DF41E2
    mov ebp, 0xA99D52EA
    mov eax, 0x7AB71C49
    mov ecx, 0xD32A4E08
    imul ebp, [esi], 7
    shl ebp, 4
    call show
    mov eax, 0x3003E6B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC4
    mov ebx, 0xE1C3CC85
    mov edx, 0x5C5E8E5C
    mov ebp, 0xD1C03A3C
    mov eax, 0x3003F663
    mov ecx, 0xE1C3CC17
    imul ebp, [esi], 7
    rcr bp, 1
    call show
    mov eax, 0xE550E0DF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC7
    mov ebx, 0xCA5D4A91
    mov edx, 0x6DDDDAD6
    mov ebp, 0x2F0D9A4E
    mov eax, 0xE550D005
    mov ecx, 0xCA5D4A06
    imul ebp, [esi], 7
    bt ebp, edx
    call show
    mov eax, 0x9A9DEB05
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xCA
    mov ebx, 0xD8F6C89E
    mov edx, 0x895D2757
    mov ebp, 0x426B639B
    mov eax, 0x9A9DAB5F
    mov ecx, 0xD8F6C815
    imul ebp, [esi], 7
    btr dx, bp
    call show
    mov eax, 0x4FEAE52B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xCD
    mov ebx, 0xE79046AA
    mov edx, 0xA4DC73D1
    mov ebp, 0xA87AC381
    mov eax, 0x4FEA8571
    mov ecx, 0xE7904604
    imul ebp, [esi], 7
    bsr edx, ebp
    call show
    mov eax, 0x05376F51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD0
    mov ebx, 0xF629C4B7
    mov edx, 0xC05BC052
    mov ebp, 0xF31E9BE6
    mov eax, 0x05375F0B
    mov ecx, 0xF629C413
    imul ebp, [esi], 7
    movzx edx, bp
    call show
    mov eax, 0xBA846977
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD3
    mov ebx, 0xDEC342C3
    mov edx, 0xD1DB0CCC
    mov ebp, 0x64477BB4
    mov eax, 0xBA84392D
    mov ecx, 0xDEC34202
    imul ebp, [esi], 7
    test ebp, edx
    call show
    mov eax, 0x6FD1639D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xD6
    mov ebx, 0xED5CC0CF
    mov edx, 0xED5A5946
    mov ebp, 0x828DD352
    mov eax, 0x6FD11347
    mov ecx, 0xED5CC011
    les ebx, [0x22820]
    shld edx, ebx, 20
    call show
    mov eax, 0x251DEDC3
    call setm
    mov eax, 0x251DEDC3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD9
    mov ebx, 0xFBF63EDC
    mov edx, 0x08D9A5C7
    mov ebp, 0xDEEBD31F
    mov eax, 0x251DED19
    mov ecx, 0xFBF63E00
    les ebx, [0x22820]
    shld dx, bx, 5
    call show
    mov eax, 0xDA6AE7E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xDC
    mov ebx, 0xE48FBCE8
    mov edx, 0x1A58F241
    mov ebp, 0x3EE57B01
    mov eax, 0xDA6AC733
    mov ecx, 0xE48FBC0F
    les ebx, [0x22820]
    shrd ebx, edx, cl
    call show
    mov eax, 0x8FB7E20F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xDF
    mov ebx, 0xF3293AF4
    mov edx, 0x35D83EBB
    mov ebp, 0x7C9E98FB
    mov eax, 0x8FB7A255
    mov ecx, 0xF3293A1E
    les ebx, [0x22820]
    shr ebx, cl
    call show
    mov eax, 0x45046C35
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE2
    mov ebx, 0x01C2B901
    mov edx, 0x51578B3C
    mov ebp, 0x44C6C534
    mov eax, 0x45047C6F
    mov ecx, 0x01C2B90D
    les ebx, [0x22820]
    rcl ebx, 3
    call show
    mov eax, 0xFA51665B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xE5
    mov ebx, 0xEA5C370D
    mov edx, 0x62D6D7B6
    mov ebp, 0x100D6156
    mov eax, 0xFA515601
    mov ecx, 0xEA5C371C
    les ebx, [0x22820]
    bts edx, ebx
    call show
    mov eax, 0xAF9E6081
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE8
    mov ebx, 0xF8F5B519
    mov edx, 0x7E562430
    mov ebp, 0x576B8598
    mov eax, 0xAF9E305B
    mov ecx, 0xF8F5B50B
    les ebx, [0x22820]
    bswap ebx
    call show
    mov eax, 0x64EB6AA7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xEB
    mov ebx, 0x078F3326
    mov edx, 0x99D570B1
    mov ebp, 0x63643981
    mov eax, 0x64EB0A7D
    mov ecx, 0x078F331A
    les ebx, [0x22820]
    rol bl, 1
    call show
    mov eax, 0x1A37E4CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xEE
    mov ebx, 0x1628B132
    mov edx, 0xB554BD2B
    mov ebp, 0x0C1F55FF
    mov eax, 0x1A37E417
    mov ecx, 0x1628B109
    les ebx, [0x22820]
    shr bh, cl
    call show
    mov eax, 0xCF84BEF3
    call setm
    mov eax, 0xCF84EEF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF1
    mov ebx, 0xFEC22F3F
    mov edx, 0xC6D409AC
    mov ebp, 0x314691CC
    mov eax, 0xCF84BE29
    mov ecx, 0xFEC22F18
    les ebx, [0x22820]
    cmpxchg edx, ebx
    call show
    mov eax, 0x84D1E919
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF4
    mov ebx, 0x0D5BAD4B
    mov edx, 0xE2535626
    mov ebp, 0x898A3452
    mov eax, 0x84D19943
    mov ecx, 0x0D5BAD07
    les ebx, [0x22820]
    movzx edx, bx
    call show
    mov eax, 0x3A1E633F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF7
    mov ebx, 0x1BF52B57
    mov edx, 0xFDD2A2A0
    mov ebp, 0x21EB5868
    mov eax, 0x3A1E7365
    mov ecx, 0x1BF52B16
    les ebx, [0x22820]
    test ebx, edx
    call show
    mov eax, 0xEF6B6D65
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xFA
    mov ebx, 0x048EA964
    mov edx, 0x0F51EF21
    mov ebp, 0xEBE5E401
    mov eax, 0xEF6B4D3F
    mov ecx, 0x048EA905
    les ebx, [0x22820]
    xchg bl, bh
    call show
    mov eax, 0xA4B8678B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xFD
    mov ebx, 0x13282770
    mov edx, 0x2AD13B9B
    mov ebp, 0xB79000FB
    mov eax, 0xA4B82751
    mov ecx, 0x13282714
    mov ebp, dr3
    shrd edx, ebp, 9
    call show
    mov eax, 0x5A0561B1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x0
    mov ebx, 0x21C1A57C
    mov edx, 0x46508815
    mov ebp, 0x7BC4A4CD
    mov eax, 0x5A05016B
    mov ecx, 0x21C1A503
    mov ebp, dr3
    shrd dx, bp, 13
    call show
    mov eax, 0x0F51EBD7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x3
    mov ebx, 0x305B2389
    mov edx, 0x61CFD496
    mov ebp, 0x3F0AF85E
    mov eax, 0x0F51DB0D
    mov ecx, 0x305B2312
    mov ebp, dr3
    shl ebp, 1
    call show
    mov eax, 0xC49EE5FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x6
    mov ebx, 0x18F4A195
    mov edx, 0x734F2110
    mov ebp, 0xDC6A1468
    mov eax, 0xC49EB527
    mov ecx, 0x18F4A101
    mov ebp, dr3
    sar bp, 3
    call show
    mov eax, 0x79EB9023
    call setm
    mov eax, 0x79EBE023
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x9
    mov ebx, 0x278E1FA1
    mov edx, 0x8ECE6D8A
    mov ebp, 0x5E658F82
    mov eax, 0x79EB9079
    mov ecx, 0x278E1F10
    mov ebp, dr3
    ror ebp, cl
    call show
    mov eax, 0x2F386A49
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC
    mov ebx, 0x36279DAE
    mov edx, 0xAA4DBA0B
    mov ebp, 0x191FF7E7
    mov eax, 0x2F386A13
    mov ecx, 0x36279D1F
    mov ebp, dr3
    btc ebp, 5
    call show
    mov eax, 0xE485646F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF
    mov ebx, 0x1EC11BBA
    mov edx, 0xBBCD0685
    mov ebp, 0xFA445FD5
    mov eax, 0xE4854435
    mov ecx, 0x1EC11B0E
    mov ebp, dr3
    bsf edx, ebp
    call show
    mov eax, 0x99D26E95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x12
    mov ebx, 0x2D5A99C6
    mov edx, 0xD74C52FF
    mov ebp, 0xB4888753
    mov eax, 0x99D21E4F
    mov ecx, 0x2D5A991D
    mov ebp, dr3
    cmpxchg edx, ebp
    call show
    mov eax, 0x4F1EE8BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x15
    mov ebx, 0x3BF417D3
    mov edx, 0xF2CB9F80
    mov ebp, 0x74EAEF68
    mov eax, 0x4F1EF861
    mov ecx, 0x3BF4170C
    mov ebp, dr3
    neg bp
    call show
    mov eax, 0x046BE2E1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x18
    mov ebx, 0x4A8D95DF
    mov edx, 0x0E4AEBFA
    mov ebp, 0x4EE6473E
    mov eax, 0x046BD23B
    mov ecx, 0x4A8D951B
    cwde
    shld eax, edx, 5
    call show
    mov eax, 0xB9B8ED07
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x1B
    mov ebx, 0x332713EC
    mov edx, 0x1FCA387B
    mov ebp, 0x8A9FBEEB
    mov eax, 0xB9B8AD5D
    mov ecx, 0x3327130A
    cwde
    shrd eax, edx, 3
    call show
    mov eax, 0x6F05E72D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x1E
    mov ebx, 0x41C091F8
    mov edx, 0x3B4984F5
    mov ebp, 0x2EC516D5
    mov eax, 0x6F058777
    mov ecx, 0x41C09119
    cwde
    shld edx, eax, cl
    call show
    mov eax, 0x24526153
    call setm
    mov eax, 0x24526153
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x21
    mov ebx, 0x505A1004
    mov edx, 0x56C8D16F
    mov ebp, 0x74087157
    mov eax, 0x24526109
    mov ecx, 0x505A1008
    cwde
    shl eax, 4
    call show
    mov eax, 0xD99F6B79
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x24
    mov ebx, 0x38F38E11
    mov edx, 0x68481DF0
    mov ebp, 0xE16CB568
    mov eax, 0xD99F3B23
    mov ecx, 0x38F38E17
    cwde
    rcr ax, 1
    call show
    mov eax, 0x8EEC659F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x27
    mov ebx, 0x478D0C1D
    mov edx, 0x83C76A6A
    mov ebp, 0xC9611982
    mov eax, 0x8EEC1545
    mov ecx, 0x478D0C06
    cwde
    bt eax, edx
    call show
    mov eax, 0x4438EFC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2A
    mov ebx, 0x56268A29
    mov edx, 0x9F46B6E4
    mov ebp, 0x121E65EC
    mov eax, 0x4438EF1F
    mov ecx, 0x56268A15
    cwde
    btr dx, ax
    call show
    mov eax, 0xF985E9EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x2D
    mov ebx, 0x3EC00836
    mov edx, 0xB0C60365
    mov ebp, 0xC745C1DD
    mov eax, 0xF985C931
    mov ecx, 0x3EC00804
    cwde
    bsr edx, eax
    call show
    mov eax, 0xAED2E411
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x30
    mov ebx, 0x4D598642
    mov edx, 0xCC454FDF
    mov ebp, 0xE38B2253
    mov eax, 0xAED2A44B
    mov ecx, 0x4D598613
    cwde
    ror ah, 4
    call show
    mov eax, 0x641F6E37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x33
    mov ebx, 0x5BF3044E
    mov edx, 0xE7C49C59
    mov ebp, 0x3FEC7A79
    mov eax, 0x641F7E6D
    mov ecx, 0x5BF30402
    cwde
    xadd al, dl
    call show
    mov eax, 0x196C685D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x36
    mov ebx, 0x6A8C825B
    mov edx, 0x0343E8DA
    mov ebp, 0x73E0DA06
    mov eax, 0x196C5807
    mov ecx, 0x6A8C8211
    cwde
    movsx edx, al
    call show
    mov eax, 0xCEB93283
    call setm
    mov eax, 0xCEB96283
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x39
    mov ebx, 0x53260067
    mov edx, 0x14C33554
    mov ebp, 0x9D9F32E4
    mov eax, 0xCEB93259
    mov ecx, 0x53260000
    cwde
    neg ax
    call show
    mov eax, 0x84066CA9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x3C
    mov ebx, 0x61BF7E74
    mov edx, 0x304281D5
    mov ebp, 0xE5B972DD
    mov eax, 0x84060C73
    mov ecx, 0x61BF7E0F
    cwde
    xchg eax, edx
    call show
    mov eax, 0x3952E6CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x3F
    mov ebx, 0x7058FC80
    mov edx, 0x4BC1CE4F
    mov ebp, 0x490A1A4F
    mov eax, 0x3952E615
    mov ecx, 0x7058FC1E
    lea ebx, [esi + edi*2 + 5]
    shld edx, ebx, 20
    call show
    mov eax, 0xEE9FE0F5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x42
    mov ebx, 0x58F27A8C
    mov edx, 0x5D411AC9
    mov ebp, 0xB66DBA79
    mov eax, 0xEE9FC02F
    mov ecx, 0x58F27A0D
    lea ebx, [esi + edi*2 + 5]
    shld dx, bx, 5
    call show
    mov eax, 0xA3ECEB1B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x45
    mov ebx, 0x678BF899
    mov edx, 0x78C0674A
    mov ebp, 0xC4676382
    mov eax, 0xA3EC9B41
    mov ecx, 0x678BF81C
    lea ebx, [esi + edi*2 + 5]
    shrd ebx, edx, cl
    call show
    mov eax, 0x59396541
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x48
    mov ebx, 0x762576A5
    mov edx, 0x943FB3C4
    mov ebp, 0x2F1C03E4
    mov eax, 0x5939751B
    mov ecx, 0x7625760B
    lea ebx, [esi + edi*2 + 5]
    shr ebx, cl
    call show
    mov eax, 0x0E866F67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x4B
    mov ebx, 0x84BEF4B1
    mov edx, 0xAFBF003E
    mov ebp, 0x8A38BBD6
    mov eax, 0x0E864F3D
    mov ecx, 0x84BEF41A
    lea ebx, [esi + edi*2 + 5]
    rcl ebx, 3
    call show
    mov eax, 0xC3D3698D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x4E
    mov ebx, 0x6D5872BE
    mov edx, 0xC13E4CBF
    mov ebp, 0xAE8B5B33
    mov eax, 0xC3D32957
    mov ecx, 0x6D587209
    lea ebx, [esi + edi*2 + 5]
    bts edx, ebx
    call show
    mov eax, 0x792003B3
    call setm
    mov eax, 0x792063B3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x51
    mov ebx, 0x7BF1F0CA
    mov edx, 0xDCBD9939
    mov ebp, 0x02D1F379
    mov eax, 0x79200369
    mov ecx, 0x7BF1F018
    lea ebx, [esi + edi*2 + 5]
    bswap ebx
    call show
    mov eax, 0x2E6CEDD9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x54
    mov ebx, 0x8A8B6ED6
    mov edx, 0xF83CE5B3
    mov ebp, 0xA4E7B30F
    mov eax, 0x2E6CDD03
    mov ecx, 0x8A8B6E07
    lea ebx, [esi + edi*2 + 5]
    rol bl, 1
    call show
    mov eax, 0xE3B9E7FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x57
    mov ebx, 0x7324ECE3
    mov edx, 0x09BC3234
    mov ebp, 0x909D5B1C
    mov eax, 0xE3B9B725
    mov ecx, 0x7324EC16
    lea ebx, [esi + edi*2 + 5]
    shr bh, cl
    call show
    mov eax, 0x9906E225
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x5A
    mov ebx, 0x81BE6AEF
    mov edx, 0x253B7EAE
    mov ebp, 0x18B8F8CA
    mov eax, 0x9906927F
    mov ecx, 0x81BE6A05
    lea ebx, [esi + edi*2 + 5]
    cmpxchg edx, ebx
    call show
    mov eax, 0x4E536C4B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x5D
    mov ebx, 0x9057E8FB
    mov edx, 0x40BACB28
    mov ebp, 0xDE0484B0
    mov eax, 0x4E536C11
    mov ecx, 0x9057E814
    lea ebx, [esi + edi*2 + 5]
    movzx edx, bx
    call show
    mov eax, 0x03A06671
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x60
    mov ebx, 0x9EF16708
    mov edx, 0x5C3A17A9
    mov ebp, 0x9D512179
    mov eax, 0x03A0462B
    mov ecx, 0x9EF16703
    lea ebx, [esi + edi*2 + 5]
    test ebx, edx
    call show
    mov eax, 0xB8ED6097
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x63
    mov ebx, 0x878AE514
    mov edx, 0x6DB96423
    mov ebp, 0x3F67C583
    mov eax, 0xB8ED204D
    mov ecx, 0x878AE512
    lea ebx, [esi + edi*2 + 5]
    xchg bl, bh
    call show
    mov eax, 0x6E39EABD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x66
    mov ebx, 0x96246321
    mov edx, 0x8938B0A4
    mov ebp, 0xF81D999C
    mov eax, 0x6E39FA67
    mov ecx, 0x96246301
    pop cx
    rol dx, cl
    call show
    mov eax, 0x2386D4E3
    call setm
    mov eax, 0x2386E4E3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x69
    mov ebx, 0xA4BDE12D
    mov edx, 0xA4B7FD1E
    mov ebp, 0x873B35CE
    mov eax, 0x2386D439
    mov ecx, 0xA4BDE110
    pop cx
    sar dh, cl
    call show
    mov eax, 0xD8D3EF09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x6C
    mov ebx, 0x8D575F39
    mov edx, 0xB6374998
    mov ebp, 0x5584F030
    mov eax, 0xD8D3AF53
    mov ecx, 0x8D575F1F
    pop cx
    shl ecx, cl
    call show
    mov eax, 0x8E20E92F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x6F
    mov ebx, 0x9BF0DD46
    mov edx, 0xD1B69619
    mov ebp, 0x15D05469
    mov eax, 0x8E208975
    mov ecx, 0x9BF0DD0E
    pop cx
    shl ch, cl
    call show
    mov eax, 0x436D6355
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x72
    mov ebx, 0xAA8A5B52
    mov edx, 0xED35E293
    mov ebp, 0xE9E73807
    mov eax, 0x436D630F
    mov ecx, 0xAA8A5B1D
    pop ecx
    rol dx, cl
    call show
    mov eax, 0xF8BA6D7B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x75
    mov ebx, 0x9323D95E
    mov edx, 0xFEB52F0D
    mov ebp, 0x6B99E425
    mov eax, 0xF8BA3D21
    mov ecx, 0x9323D90C
    pop ecx
    sar dh, cl
    call show
    mov eax, 0xAE0767A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x78
    mov ebx, 0xA1BD576B
    mov edx, 0x1A347B8E
    mov ebp, 0x0FBA40CA
    mov eax, 0xAE07177B
    mov ecx, 0xA1BD571B
    pop ecx
    shl ecx, cl
    call show
    mov eax, 0x6353E1C7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x7B
    mov ebx, 0xB056D577
    mov edx, 0x35B3C808
    mov ebp, 0xD30524B0
    mov eax, 0x6353F11D
    mov ecx, 0xB056D50A
    pop ecx
    shl ch, cl
    call show
    mov eax, 0x18A0EBED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x7E
    mov ebx, 0xBEF05383
    mov edx, 0x51331482
    mov ebp, 0xA650986E
    mov eax, 0x18A0CB37
    mov ecx, 0xBEF05319
    mov ecx, [0x22FFE]
    rol dx, cl
    call show
    mov eax, 0xCDEDA613
    call setm
    mov eax, 0xCDEDE613
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x81
    mov ebx, 0xA789D190
    mov edx, 0x62B26103
    mov ebp, 0x6A647783
    mov eax, 0xCDEDA649
    mov ecx, 0xA789D108
    mov ecx, [0x22FFE]
    sar dh, cl
    call show
    mov eax, 0x833AE039
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x84
    mov ebx, 0xB6234F9C
    mov edx, 0x7E31AD7D
    mov ebp, 0x3519CFA5
    mov eax, 0x833A8063
    mov ecx, 0xB6234F17
    mov ecx, [0x22FFE]
    shl ecx, cl
    call show
    mov eax, 0x38876A5F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x87
    mov ebx, 0xC4BCCDA8
    mov edx, 0x99B0F9F7
    mov ebp, 0xFC3B97F7
    mov eax, 0x38875A05
    mov ecx, 0xC4BCCD06
    mov ecx, [0x22FFE]
    shl ch, cl
    call show
    mov eax, 0xEDD46485
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x8A
    mov ebx, 0xAD564BB5
    mov edx, 0xAB304678
    mov ebp, 0x40827F30
    mov eax, 0xEDD4345F
    mov ecx, 0xAD564B15
    mov cx, [0x22FFF]
    rol dx, cl
    call show
    mov eax, 0xA3216EAB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8D
    mov ebx, 0xBBEFC9C1
    mov edx, 0xC6AF92F2
    mov ebp, 0x18CEC76A
    mov eax, 0xA3210E71
    mov ecx, 0xBBEFC904
    mov cx, [0x22FFF]
    sar dh, cl
    call show
    mov eax, 0x586DE8D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x90
    mov ebx, 0xCA8947CE
    mov edx, 0xE22EDF73
    mov ebp, 0x92E4AF1F
    mov eax, 0x586DE80B
    mov ecx, 0xCA894713
    mov cx, [0x22FFF]
    shl ecx, cl
    call show
    mov eax, 0x0DBAE2F7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x93
    mov ebx, 0xD922C5DA
    mov edx, 0xFDAE2BED
    mov ebp, 0xD498072D
    mov eax, 0x0DBAC22D
    mov ecx, 0xD922C502
    mov cx, [0x22FFF]
    shl ch, cl
    call show
    mov eax, 0xC307ED1D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x96
    mov ebx, 0xC1BC43E6
    mov edx, 0x0F2D7867
    mov ebp, 0x02BBDEFB
    mov eax, 0xC3079D47
    mov ecx, 0xC1BC4311
    mov cl, [0x22804]
    rol dx, cl
    call show
    mov eax, 0x78547743
    call setm
    mov eax, 0x78546743
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x99
    mov ebx, 0xD055C1F3
    mov edx, 0x2AACC4E8
    mov ebp, 0xA801B6B0
    mov eax, 0x78547719
    mov ecx, 0xD055C100
    mov cl, [0x22804]
    sar dh, cl
    call show
    mov eax, 0x2DA16169
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x9C
    mov ebx, 0xDEEF3FFF
    mov edx, 0x462C1162
    mov ebp, 0xF34E6E96
    mov eax, 0x2DA15133
    mov ecx, 0xDEEF3F0F
    mov cl, [0x22804]
    shl ecx, cl
    call show
    mov eax, 0xE2EE6B8F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x9F
    mov ebx, 0xC788BE0B
    mov edx, 0x57AB5DDC
    mov ebp, 0x25669584
    mov eax, 0xE2EE2B55
    mov ecx, 0xC788BE1E
    mov cl, [0x22804]
    shl ch, cl
    call show
    mov eax, 0x983B65B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA2
    mov ebx, 0xD6223C18
    mov edx, 0x732AAA5D
    mov ebp, 0x4E1939AD
    mov eax, 0x983B056F
    mov ecx, 0xD6223C0D
    mov ch, [0x22805]
    rol dx, cl
    call show
    mov eax, 0x4D87EFDB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA5
    mov ebx, 0xE4BBBA24
    mov edx, 0x8EA9F6D7
    mov ebp, 0xA93C65FF
    mov eax, 0x4D87DF01
    mov ecx, 0xE4BBBA1C
    mov ch, [0x22805]
    sar dh, cl
    call show
    mov eax, 0x02D4EA01
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA8
    mov ebx, 0xF3553830
    mov edx, 0xAA294351
    mov ebp, 0xF1818231
    mov eax, 0x02D4BA5B
    mov ecx, 0xF355380B
    mov ch, [0x22805]
    shl ecx, cl
    call show
    mov eax, 0xB821E427
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xAB
    mov ebx, 0xDBEEB63D
    mov edx, 0xBBA88FD2
    mov ebp, 0x63CF221A
    mov eax, 0xB821947D
    mov ecx, 0xDBEEB61A
    mov ch, [0x22805]
    shl ch, cl
    call show
    mov eax, 0x6D6E6E4D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xAE
    mov ebx, 0xEA883449
    mov edx, 0xD727DC4C
    mov ebp, 0x87E65A04
    mov eax, 0x6D6E6E17
    mov ecx, 0xEA883409
    imul ecx, [esi], 3
    rol dx, cl
    call show
    mov eax, 0x22BB4873
    call setm
    mov eax, 0x22BB6873
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB1
    mov ebx, 0xF921B256
    mov edx, 0xF2A728CD
    mov ebp, 0xDB9AFA25
    mov eax, 0x22BB4829
    mov ecx, 0xF921B218
    imul ecx, [esi], 3
    sar dh, cl
    call show
    mov eax, 0xD8086299
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB4
    mov ebx, 0xE1BB3062
    mov edx, 0x04267547
    mov ebp, 0x39B312FB
    mov eax, 0xD8082243
    mov ecx, 0xE1BB3007
    imul ecx, [esi], 3
    shl ecx, cl
    call show
    mov eax, 0x8D54ECBF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB7
    mov ebx, 0xF054AE6E
    mov edx, 0x1FA5C1C1
    mov ebp, 0x7D0052D1
    mov eax, 0x8D54FC65
    mov ecx, 0xF054AE16
    imul ecx, [esi], 3
    shl ch, cl
    call show
    mov eax, 0x42A1E6E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xBA
    mov ebx, 0xFEEE2C7B
    mov edx, 0x3B250E42
    mov ebp, 0xBC4FFA9E
    mov eax, 0x42A1D63F
    mov ecx, 0xFEEE2C05
    bsf ecx, [esi]
    rol dx, cl
    call show
    mov eax, 0xF7EEE10B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xBD
    mov ebx, 0xE787AA87
    mov edx, 0x4CA45ABC
    mov ebp, 0x10691B8C
    mov eax, 0xF7EEB151
    mov ecx, 0xE787AA14
    bsf ecx, [esi]
    sar dh, cl
    call show
    mov eax, 0xAD3BEB31
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC0
    mov ebx, 0xF6212893
    mov edx, 0x6823A736
    mov ebp, 0x5B1AA3A2
    mov eax, 0xAD3B8B6B
    mov ecx, 0xF6212803
    bsf ecx, [esi]
    shl ecx, cl
    call show
    mov eax, 0x62886557
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC3
    mov ebx, 0x04BAA6A0
    mov edx, 0x83A2F3B7
    mov ebp, 0x6632C3F7
    mov eax, 0x6288650D
    mov ecx, 0x04BAA612
    bsf ecx, [esi]
    shl ch, cl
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
