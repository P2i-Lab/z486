; p2i_ldsh0: a load, then at once a shift, a bit test or another reader of the loaded register, 1,220 pairs, 1 of 3 (oprsh, shvw). The words demanded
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
    mov eax, 0x9E3779B1
    call setm
    mov eax, 0x9E3769B1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x0
    mov ebx, 0x13C43FAC
    mov edx, 0x28953765
    mov ebp, 0x8DF3461D
    mov eax, 0x9E37796B
    mov ecx, 0x13C43F03
    pop bx
    shld ebx, edx, 5
    call show
    mov eax, 0x538463D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x3
    mov ebx, 0x225DBDB9
    mov edx, 0x441483E6
    mov ebp, 0x71D9EE6E
    mov eax, 0x5384530D
    mov ecx, 0x225DBD12
    pop bx
    shrd ebx, edx, 3
    call show
    mov eax, 0x08D16DFD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6
    mov ebx, 0x30F73BC5
    mov edx, 0x5F93D060
    mov ebp, 0x38261638
    mov eax, 0x08D12D27
    mov ecx, 0x30F73B01
    pop bx
    shld edx, ebx, cl
    call show
    mov eax, 0xBE1E6823
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9
    mov ebx, 0x1990B9D1
    mov edx, 0x71131CDA
    mov ebp, 0xA78EB1F2
    mov eax, 0xBE1E0879
    mov ecx, 0x1990B910
    pop bx
    shl ebx, 4
    call show
    mov eax, 0x736AE249
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC
    mov ebx, 0x282A37DE
    mov edx, 0x8C92695B
    mov ebp, 0x5B40D597
    mov eax, 0x736AE213
    mov ecx, 0x282A371F
    pop bx
    rcr bx, 1
    call show
    mov eax, 0x28B7EC6F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF
    mov ebx, 0x36C3B5EA
    mov edx, 0xA811B5D5
    mov ebp, 0x1E740985
    mov eax, 0x28B7BC35
    mov ecx, 0x36C3B50E
    pop bx
    bt ebx, edx
    call show
    mov eax, 0xDE04E695
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x12
    mov ebx, 0x1F5D33F6
    mov edx, 0xB991024F
    mov ebp, 0xC159A563
    mov eax, 0xDE04964F
    mov ecx, 0x1F5D331D
    pop bx
    btr dx, bx
    call show
    mov eax, 0x935160BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x15
    mov ebx, 0x2DF6B203
    mov edx, 0xD5104ED0
    mov ebp, 0xBEA7C2B8
    mov eax, 0x93517061
    mov ecx, 0x2DF6B20C
    pop bx
    bsr edx, ebx
    call show
    mov eax, 0x489E4AE1
    call setm
    mov eax, 0x489E6AE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x18
    mov ebx, 0x3C90300F
    mov edx, 0xF08F9B4A
    mov ebp, 0x740E7AEE
    mov eax, 0x489E4A3B
    mov ecx, 0x3C90301B
    pop bx
    ror bh, 4
    call show
    mov eax, 0xFDEB6507
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x1B
    mov ebx, 0x2529AE1C
    mov edx, 0x020EE7CB
    mov ebp, 0xD8C28B1B
    mov eax, 0xFDEB255D
    mov ecx, 0x2529AE0A
    pop bx
    xadd bl, dl
    call show
    mov eax, 0xB337EF2D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x1E
    mov ebx, 0x33C32C28
    mov edx, 0x1D8E3445
    mov ebp, 0x80F4D305
    mov eax, 0xB337FF77
    mov ecx, 0x33C32C19
    pop bx
    movsx edx, bl
    call show
    mov eax, 0x6884E953
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x21
    mov ebx, 0x425CAA34
    mov edx, 0x390D80BF
    mov ebp, 0x2AD87367
    mov eax, 0x6884D909
    mov ecx, 0x425CAA08
    pop bx
    neg bx
    call show
    mov eax, 0x1DD1E379
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x24
    mov ebx, 0x50F62841
    mov edx, 0x548CCD40
    mov ebp, 0x4D279B38
    mov eax, 0x1DD1B323
    mov ecx, 0x50F62817
    pop bx
    xchg ebx, edx
    call show
    mov eax, 0xD31EED9F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x27
    mov ebx, 0x398FA64D
    mov edx, 0x660C19BA
    mov ebp, 0xEA912BD2
    mov eax, 0xD31E8D45
    mov ecx, 0x398FA606
    pop bp
    shld edx, ebp, 20
    call show
    mov eax, 0x886B67C5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x2A
    mov ebx, 0x48292459
    mov edx, 0x818B6634
    mov ebp, 0xC042439C
    mov eax, 0x886B671F
    mov ecx, 0x48292415
    pop bp
    shld dx, bp, 5
    call show
    mov eax, 0x3DB861EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x2D
    mov ebx, 0x56C2A266
    mov edx, 0x9D0AB2B5
    mov ebp, 0x6B7AE38D
    mov eax, 0x3DB84131
    mov ecx, 0x56C2A204
    pop bp
    shrd ebp, edx, cl
    call show
    mov eax, 0xF3051C11
    call setm
    mov eax, 0xF3056C11
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x30
    mov ebx, 0x3F5C2072
    mov edx, 0xAE89FF2F
    mov ebp, 0xCC593C63
    mov eax, 0xF3051C4B
    mov ecx, 0x3F5C2013
    pop bp
    shr ebp, cl
    call show
    mov eax, 0xA851E637
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x33
    mov ebx, 0x4DF59E7E
    mov edx, 0xCA094BA9
    mov ebp, 0xE5A46849
    mov eax, 0xA851F66D
    mov ecx, 0x4DF59E02
    pop bp
    rcl ebp, 3
    call show
    mov eax, 0x5D9EE05D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x36
    mov ebx, 0x5C8F1C8B
    mov edx, 0xE588982A
    mov ebp, 0x0111CCD6
    mov eax, 0x5D9ED007
    mov ecx, 0x5C8F1C11
    pop bp
    bts edx, ebp
    call show
    mov eax, 0x12EBEA83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x39
    mov ebx, 0x6B289A97
    mov edx, 0x0107E4A4
    mov ebp, 0x79C33014
    mov eax, 0x12EBAA59
    mov ecx, 0x6B289A00
    pop bp
    bswap ebp
    call show
    mov eax, 0xC838E4A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x3C
    mov ebx, 0x53C218A4
    mov edx, 0x12873125
    mov ebp, 0x9BFA9C0D
    mov eax, 0xC8388473
    mov ecx, 0x53C2180F
    pop bp
    xadd edx, ebp
    call show
    mov eax, 0x7D856ECF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3F
    mov ebx, 0x625B96B0
    mov edx, 0x2E067D9F
    mov ebp, 0x1FDEC87F
    mov eax, 0x7D855E15
    mov ecx, 0x625B961E
    pop bp
    mul ebp
    call show
    mov eax, 0x32D268F5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x42
    mov ebx, 0x70F514BC
    mov edx, 0x4985CA19
    mov ebp, 0x42272C49
    mov eax, 0x32D2382F
    mov ecx, 0x70F5140D
    pop bp
    xchg ebp, edx
    call show
    mov eax, 0xE81F631B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x45
    mov ebx, 0x598E92C9
    mov edx, 0x5B05169A
    mov ebp, 0xB19181D2
    mov eax, 0xE81F1341
    mov ecx, 0x598E921C
    pop ebx
    shrd edx, ebx, 9
    call show
    mov eax, 0x9D6BED41
    call setm
    mov eax, 0x9D6BED41
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x48
    mov ebx, 0x682810D5
    mov edx, 0x76846314
    mov ebp, 0xF543FD94
    mov eax, 0x9D6BED1B
    mov ecx, 0x6828100B
    pop ebx
    shrd dx, bx, 13
    call show
    mov eax, 0x52B8E767
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x4B
    mov ebx, 0x76C18EE1
    mov edx, 0x9203AF8E
    mov ebp, 0x24794986
    mov eax, 0x52B8C73D
    mov ecx, 0x76C18E1A
    pop ebx
    shl ebx, 1
    call show
    mov eax, 0x0805E18D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x4E
    mov ebx, 0x855B0CEE
    mov edx, 0xAD82FC0F
    mov ebp, 0x8D5EAD63
    mov eax, 0x0805A157
    mov ecx, 0x855B0C09
    pop ebx
    sar bx, 3
    call show
    mov eax, 0xBD526BB3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x51
    mov ebx, 0x6DF48AFA
    mov edx, 0xBF024889
    mov ebp, 0xD0A6F149
    mov eax, 0xBD527B69
    mov ecx, 0x6DF48A18
    pop ebx
    ror ebx, cl
    call show
    mov eax, 0x729F65D9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x54
    mov ebx, 0x7C8E0906
    mov edx, 0xDA819503
    mov ebp, 0x0E115CDF
    mov eax, 0x729F5503
    mov ecx, 0x7C8E0907
    pop ebx
    btc ebx, 5
    call show
    mov eax, 0x27EC6FFF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x57
    mov ebx, 0x8B278713
    mov edx, 0xF600E184
    mov ebp, 0xACCBA8EC
    mov eax, 0x27EC2F25
    mov ecx, 0x8B278716
    pop ebx
    bsf edx, ebx
    call show
    mov eax, 0xDD396A25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x5A
    mov ebx, 0x73C1051F
    mov edx, 0x07802DFE
    mov ebp, 0xAEF80F3A
    mov eax, 0xDD390A7F
    mov ecx, 0x73C10505
    pop ebx
    sar bl, 3
    call show
    mov eax, 0x9285E44B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x5D
    mov ebx, 0x825A832B
    mov edx, 0x22FF7A78
    mov ebp, 0x10DF6760
    mov eax, 0x9285E411
    mov ecx, 0x825A8314
    pop ebx
    xadd edx, ebx
    call show
    mov eax, 0x47D2BE71
    call setm
    mov eax, 0x47D2EE71
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x60
    mov ebx, 0x90F40138
    mov edx, 0x3E7EC6F9
    mov ebp, 0xD726BF49
    mov eax, 0x47D2BE2B
    mov ecx, 0x90F40103
    pop ebx
    setc bl
    call show
    mov eax, 0xFD1FE897
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x63
    mov ebx, 0x798D7F44
    mov edx, 0x4FFE1373
    mov ebp, 0x8492E7D3
    mov eax, 0xFD1F984D
    mov ecx, 0x798D7F12
    pop ebx
    mul ebx
    call show
    mov eax, 0xB26C62BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x66
    mov ebx, 0x8826FD51
    mov edx, 0x6B7D5FF4
    mov ebp, 0x3A4A8FEC
    mov eax, 0xB26C7267
    mov ecx, 0x8826FD01
    pop ebx
    not bh
    call show
    mov eax, 0x67B96CE3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x69
    mov ebx, 0x96C07B5D
    mov edx, 0x86FCAC6E
    mov ebp, 0xF17937BE
    mov eax, 0x67B94C39
    mov ecx, 0x96C07B10
    pop ebp
    shld ebp, edx, 5
    call show
    mov eax, 0x1D066709
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x6C
    mov ebx, 0xA559F969
    mov edx, 0xA27BF8E8
    mov ebp, 0xB85FDE60
    mov eax, 0x1D062753
    mov ecx, 0xA559F91F
    pop ebp
    shrd ebp, edx, 3
    call show
    mov eax, 0xD253612F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6F
    mov ebx, 0x8DF37776
    mov edx, 0xB3FB4569
    mov ebp, 0x5FA07659
    mov eax, 0xD2530175
    mov ecx, 0x8DF3770E
    pop ebp
    shld edx, ebp, cl
    call show
    mov eax, 0x879FEB55
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x72
    mov ebx, 0x9C8CF582
    mov edx, 0xCF7A91E3
    mov ebp, 0x1B132ED7
    mov eax, 0x879FDB0F
    mov ecx, 0x9C8CF51D
    pop ebp
    shl ebp, 4
    call show
    mov eax, 0x3CECE57B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x75
    mov ebx, 0xAB26738E
    mov edx, 0xEAF9DE5D
    mov ebp, 0x97CAC6F5
    mov eax, 0x3CECB521
    mov ecx, 0xAB26730C
    pop ebp
    rcr bp, 1
    call show
    mov eax, 0xF2398FA1
    call setm
    mov eax, 0xF239EFA1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x78
    mov ebx, 0x93BFF19B
    mov edx, 0xFC792ADE
    mov ebp, 0x61867E3A
    mov eax, 0xF2398F7B
    mov ecx, 0x93BFF11B
    pop ebp
    bt ebp, edx
    call show
    mov eax, 0xA78669C7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x7B
    mov ebx, 0xA2596FA7
    mov edx, 0x17F87758
    mov ebp, 0x05DF0660
    mov eax, 0xA786691D
    mov ecx, 0xA2596F0A
    pop ebp
    btr dx, bp
    call show
    mov eax, 0x5CD363ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x7E
    mov ebx, 0xB0F2EDB3
    mov edx, 0x3377C3D2
    mov ebp, 0xEC21AE5E
    mov eax, 0x5CD34337
    mov ecx, 0xB0F2ED19
    pop ebp
    bsr edx, ebp
    call show
    mov eax, 0x12206E13
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x81
    mov ebx, 0xBF8C6BC0
    mov edx, 0x4EF71053
    mov ebp, 0xADAC75D3
    mov eax, 0x12201E49
    mov ecx, 0xBF8C6B08
    pop ebp
    movzx edx, bp
    call show
    mov eax, 0xC76CE839
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x84
    mov ebx, 0xA825E9CC
    mov edx, 0x60765CCD
    mov ebp, 0x6F4911F5
    mov eax, 0xC76CF863
    mov ecx, 0xA825E917
    pop ebp
    test ebp, edx
    call show
    mov eax, 0x7CB9E25F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x87
    mov ebx, 0xB6BF67D8
    mov edx, 0x7BF5A947
    mov ebp, 0xCA06B587
    mov eax, 0x7CB9D205
    mov ecx, 0xB6BF6706
    pop ax
    shld edx, eax, 20
    call show
    mov eax, 0x3206EC85
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x8A
    mov ebx, 0xC558E5E5
    mov edx, 0x9774F5C8
    mov ebp, 0xF75E4960
    mov eax, 0x3206AC5F
    mov ecx, 0xC558E515
    pop ax
    shld dx, ax, 5
    call show
    mov eax, 0xE753E6AB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x8D
    mov ebx, 0xADF263F1
    mov edx, 0xA8F44242
    mov ebp, 0x4AA1E55A
    mov eax, 0xE7538671
    mov ecx, 0xADF26304
    pop ax
    shrd eax, edx, cl
    call show
    mov eax, 0x9CA060D1
    call setm
    mov eax, 0x9CA060D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x90
    mov ebx, 0xBC8BE1FE
    mov edx, 0xC4738EC3
    mov ebp, 0x202B812F
    mov eax, 0x9CA0600B
    mov ecx, 0xBC8BE113
    pop ax
    shr eax, cl
    call show
    mov eax, 0x51ED6AF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x93
    mov ebx, 0xCB25600A
    mov edx, 0xDFF2DB3D
    mov ebp, 0x9AC85AFD
    mov eax, 0x51ED3A2D
    mov ecx, 0xCB256002
    pop ax
    rcl eax, 3
    call show
    mov eax, 0x073A651D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x96
    mov ebx, 0xD9BEDE16
    mov edx, 0xFB7227B7
    mov ebp, 0xDE84CB0B
    mov eax, 0x073A1547
    mov ecx, 0xD9BEDE11
    pop ax
    bts edx, eax
    call show
    mov eax, 0xBC86EF43
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x99
    mov ebx, 0xC2585C23
    mov edx, 0x0CF17438
    mov ebp, 0x7EDEB360
    mov eax, 0xBC86EF19
    mov ecx, 0xC2585C00
    pop ax
    bswap eax
    call show
    mov eax, 0x71D3E969
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x9C
    mov ebx, 0xD0F1DA2F
    mov edx, 0x2870C0B2
    mov ebp, 0xA1221346
    mov eax, 0x71D3C933
    mov ecx, 0xD0F1DA0F
    pop ax
    rol al, 1
    call show
    mov eax, 0x2720E38F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x9F
    mov ebx, 0xDF8B583B
    mov edx, 0x43F00D2C
    mov ebp, 0xF8ABFBB4
    mov eax, 0x2720A355
    mov ecx, 0xDF8B581E
    pop ax
    shr ah, cl
    call show
    mov eax, 0xDC6D6DB5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA2
    mov ebx, 0xC824D648
    mov edx, 0x556F59AD
    mov ebp, 0x1449ABFD
    mov eax, 0xDC6D7D6F
    mov ecx, 0xC824D60D
    pop ax
    cmpxchg edx, eax
    call show
    mov eax, 0x91BA67DB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA5
    mov ebx, 0xD6BE5454
    mov edx, 0x70EEA627
    mov ebp, 0x4704038F
    mov eax, 0x91BA5701
    mov ecx, 0xD6BE541C
    pop ax
    movzx edx, ax
    call show
    mov eax, 0x47073201
    call setm
    mov eax, 0x47076201
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA8
    mov ebx, 0xE557D260
    mov edx, 0x8C6DF2A1
    mov ebp, 0xA250E061
    mov eax, 0x4707325B
    mov ecx, 0xE557D20B
    pop ax
    test eax, edx
    call show
    mov eax, 0xFC546C27
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xAB
    mov ebx, 0xCDF1506D
    mov edx, 0x9DED3F22
    mov ebp, 0x31A55C4A
    mov eax, 0xFC540C7D
    mov ecx, 0xCDF1501A
    pop ax
    xchg al, ah
    call show
    mov eax, 0xB1A0E64D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xAE
    mov ebx, 0xDC8ACE79
    mov edx, 0xB96C8B9C
    mov ebp, 0x6D2A2834
    mov eax, 0xB1A0E617
    mov ecx, 0xDC8ACE09
    mov ebx, [0x22FFE]
    shrd edx, ebx, 9
    call show
    mov eax, 0x66EDE073
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB1
    mov ebx, 0xEB244C86
    mov edx, 0xD4EBD81D
    mov ebp, 0x8DC98CF5
    mov eax, 0x66EDC029
    mov ecx, 0xEB244C18
    mov ebx, [0x22FFE]
    shrd dx, bx, 13
    call show
    mov eax, 0x1C3AEA99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB4
    mov ebx, 0xF9BDCA92
    mov edx, 0xF06B2497
    mov ebp, 0xE587500B
    mov eax, 0x1C3A9A43
    mov ecx, 0xF9BDCA07
    mov ebx, [0x22FFE]
    shl ebx, 1
    call show
    mov eax, 0xD18764BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB7
    mov ebx, 0xE257489E
    mov edx, 0x01EA7111
    mov ebp, 0x33D03C21
    mov eax, 0xD1877465
    mov ecx, 0xE2574816
    mov ebx, [0x22FFE]
    sar bx, 3
    call show
    mov eax, 0x86D46EE5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xBA
    mov ebx, 0xF0F0C6AB
    mov edx, 0x1D69BD92
    mov ebp, 0x7624884E
    mov eax, 0x86D44E3F
    mov ecx, 0xF0F0C605
    mov ebx, [0x22FFE]
    ror ebx, cl
    call show
    mov eax, 0x3C21690B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xBD
    mov ebx, 0xFF8A44B7
    mov edx, 0x38E90A0C
    mov ebp, 0xC3AB6DBC
    mov eax, 0x3C212951
    mov ecx, 0xFF8A4414
    mov ebx, [0x22FFE]
    btc ebx, 5
    call show
    mov eax, 0xF16E0331
    call setm
    mov eax, 0xF16E6331
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC0
    mov ebx, 0xE823C2C3
    mov edx, 0x4A685686
    mov ebp, 0x194DC1F2
    mov eax, 0xF16E036B
    mov ecx, 0xE823C203
    mov ebx, [0x22FFE]
    bsf edx, ebx
    call show
    mov eax, 0xA6BAED57
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xC3
    mov ebx, 0xF6BD40D0
    mov edx, 0x65E7A307
    mov ebp, 0x50079D87
    mov eax, 0xA6BADD0D
    mov ecx, 0xF6BD4012
    mov ebx, [0x22FFE]
    sar bl, 3
    call show
    mov eax, 0x5C07E77D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC6
    mov ebx, 0x0556BEDC
    mov edx, 0x8166EF81
    mov ebp, 0x595109A1
    mov eax, 0x5C07B727
    mov ecx, 0x0556BE01
    mov ebx, [0x22FFE]
    xadd edx, ebx
    call show
    mov eax, 0x1154E1A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC9
    mov ebx, 0x13F03CE8
    mov edx, 0x9CE63BFB
    mov ebp, 0x02A4AD4B
    mov eax, 0x11549179
    mov ecx, 0x13F03C10
    mov ebx, [0x22FFE]
    setc bl
    call show
    mov eax, 0xC6A16BC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xCC
    mov ebx, 0xFC89BAF5
    mov edx, 0xAE65887C
    mov ebp, 0x3A28D13C
    mov eax, 0xC6A16B13
    mov ecx, 0xFC89BA1F
    mov ebx, [0x22FFE]
    mul ebx
    call show
    mov eax, 0x7BEE65EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xCF
    mov ebx, 0x0B233901
    mov edx, 0xC9E4D4F6
    mov ebp, 0x70CD7CEE
    mov eax, 0x7BEE4535
    mov ecx, 0x0B23390E
    mov ebx, [0x22FFE]
    not bh
    call show
    mov eax, 0x313B6015
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD2
    mov ebx, 0x19BCB70D
    mov edx, 0xE5642170
    mov ebp, 0x28879718
    mov eax, 0x313B204F
    mov ecx, 0x19BCB71D
    mov bx, [0x22FFF]
    shld ebx, edx, 5
    call show
    mov eax, 0xE687EA3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD5
    mov ebx, 0x0256351A
    mov edx, 0xF6E36DF1
    mov ebp, 0xE4D1CF21
    mov eax, 0xE687FA61
    mov ecx, 0x0256350C
    mov bx, [0x22FFF]
    shrd ebx, edx, 3
    call show
    mov eax, 0x9BD4D461
    call setm
    mov eax, 0x9BD4E461
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD8
    mov ebx, 0x10EFB326
    mov edx, 0x1262BA6B
    mov ebp, 0x8B3B6747
    mov eax, 0x9BD4D43B
    mov ecx, 0x10EFB31B
    mov bx, [0x22FFF]
    shld edx, ebx, cl
    call show
    mov eax, 0x5121EE87
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xDB
    mov ebx, 0x1F893133
    mov edx, 0x2DE206EC
    mov ebp, 0x4EA89FB4
    mov eax, 0x5121AE5D
    mov ecx, 0x1F89310A
    mov bx, [0x22FFF]
    shl ebx, 4
    call show
    mov eax, 0x066EE8AD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xDE
    mov ebx, 0x2E22AF3F
    mov edx, 0x49615366
    mov ebp, 0x284C2792
    mov eax, 0x066E8877
    mov ecx, 0x2E22AF19
    mov bx, [0x22FFF]
    rcr bx, 1
    call show
    mov eax, 0xBBBB62D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xE1
    mov ebx, 0x16BC2D4B
    mov edx, 0x5AE09FE0
    mov ebp, 0xAD074F98
    mov eax, 0xBBBB6209
    mov ecx, 0x16BC2D08
    mov bx, [0x22FFF]
    bt ebx, edx
    call show
    mov eax, 0x71086CF9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE4
    mov ebx, 0x2555AB58
    mov edx, 0x765FEC61
    mov ebp, 0x545D97A1
    mov eax, 0x71083C23
    mov ecx, 0x2555AB17
    mov bx, [0x22FFF]
    btr dx, bx
    call show
    mov eax, 0x2655671F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE7
    mov ebx, 0x33EF2964
    mov edx, 0x91DF38DB
    mov ebp, 0x15BA3E7B
    mov eax, 0x26551745
    mov ecx, 0x33EF2906
    mov bx, [0x22FFF]
    bsr edx, ebx
    call show
    mov eax, 0xDBA1E145
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xEA
    mov ebx, 0x1C88A770
    mov edx, 0xA35E8555
    mov ebp, 0xC7295635
    mov eax, 0xDBA1F11F
    mov ecx, 0x1C88A715
    mov bx, [0x22FFF]
    ror bh, 4
    call show
    mov eax, 0x90EEEB6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xED
    mov ebx, 0x2B22257D
    mov edx, 0xBEDDD1D6
    mov ebp, 0xBBCCEE16
    mov eax, 0x90EECB31
    mov ecx, 0x2B222504
    mov bx, [0x22FFF]
    xadd bl, dl
    call show
    mov eax, 0x463BA591
    call setm
    mov eax, 0x463BE591
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF0
    mov ebx, 0x39BBA389
    mov edx, 0xDA5D1E50
    mov ebp, 0x7F800618
    mov eax, 0x463BA54B
    mov ecx, 0x39BBA313
    mov bx, [0x22FFF]
    movsx edx, bl
    call show
    mov eax, 0xFB886FB7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xF3
    mov ebx, 0x22552195
    mov edx, 0xEBDC6ACA
    mov ebp, 0xD9DD5E22
    mov eax, 0xFB887F6D
    mov ecx, 0x22552102
    mov bx, [0x22FFF]
    neg bx
    call show
    mov eax, 0xB0D569DD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF6
    mov ebx, 0x30EE9FA2
    mov edx, 0x075BB74B
    mov ebp, 0x803BC67F
    mov eax, 0xB0D55907
    mov ecx, 0x30EE9F11
    mov bx, [0x22FFF]
    xchg ebx, edx
    call show
    mov eax, 0x66226403
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF9
    mov ebx, 0x3F881DAE
    mov edx, 0x22DB03C5
    mov ebp, 0x59AA29AD
    mov eax, 0x66223459
    mov ecx, 0x3F881D00
    mov ebp, [ds:0x22FFD]
    shld edx, ebp, 20
    call show
    mov eax, 0x1B6F6E29
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xFC
    mov ebx, 0x4E219BBB
    mov edx, 0x3E5A5046
    mov ebp, 0x554E9592
    mov eax, 0x1B6F0E73
    mov ecx, 0x4E219B0F
    mov ebp, [ds:0x22FFD]
    shld dx, bp, 5
    call show
    mov eax, 0xD0BBE84F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xFF
    mov ebx, 0x36BB19C7
    mov edx, 0x4FD99CC0
    mov ebp, 0xE600F188
    mov eax, 0xD0BBE815
    mov ecx, 0x36BB191E
    mov ebp, [ds:0x22FFD]
    shrd ebp, edx, cl
    call show
    mov eax, 0x8608E275
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x2
    mov ebx, 0x455497D3
    mov edx, 0x6B58E93A
    mov ebp, 0xC35C55A6
    mov eax, 0x8608C22F
    mov ecx, 0x4554970D
    mov ebp, [ds:0x22FFD]
    shr ebp, cl
    call show
    mov eax, 0x3B55EC9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x5
    mov ebx, 0x53EE15E0
    mov edx, 0x86D835BB
    mov ebp, 0x68BB897B
    mov eax, 0x3B559C41
    mov ecx, 0x53EE151C
    mov ebp, [ds:0x22FFD]
    rcl ebp, 3
    call show
    mov eax, 0xF0A276C1
    call setm
    mov eax, 0xF0A266C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x8
    mov ebx, 0x3C8793EC
    mov edx, 0x98578235
    mov ebp, 0xCC25E52D
    mov eax, 0xF0A2761B
    mov ecx, 0x3C87930B
    mov ebp, [ds:0x22FFD]
    bts edx, ebp
    call show
    mov eax, 0xA5EF60E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB
    mov ebx, 0x4B2111F8
    mov edx, 0xB3D6CEAF
    mov ebp, 0xEECE411F
    mov eax, 0xA5EF503D
    mov ecx, 0x4B21111A
    mov ebp, [ds:0x22FFD]
    bswap ebp
    call show
    mov eax, 0x5B3C6B0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE
    mov ebx, 0x59BA9005
    mov edx, 0xCF561B30
    mov ebp, 0x0286BB08
    mov eax, 0x5B3C2B57
    mov ecx, 0x59BA9009
    mov ebp, [ds:0x22FFD]
    xadd edx, ebp
    call show
    mov eax, 0x10896533
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x11
    mov ebx, 0x68540E11
    mov edx, 0xEAD567AA
    mov ebp, 0x78DD0B22
    mov eax, 0x10890569
    mov ecx, 0x68540E18
    mov ebp, [ds:0x22FFD]
    mul ebp
    call show
    mov eax, 0xC5D5EF59
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x14
    mov ebx, 0x50ED8C1D
    mov edx, 0xFC54B424
    mov ebp, 0x95385344
    mov eax, 0xC5D5DF03
    mov ecx, 0x50ED8C07
    mov ebp, [ds:0x22FFD]
    xchg ebp, edx
    call show
    mov eax, 0x7B22E97F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x17
    mov ebx, 0x5F870A2A
    mov edx, 0x17D400A5
    mov ebp, 0x24A5B355
    mov eax, 0x7B22B925
    mov ecx, 0x5F870A16
    mov bp, [ds:0x22FFF]
    shrd edx, ebp, 9
    call show
    mov eax, 0x306FE3A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x1A
    mov ebx, 0x6E208836
    mov edx, 0x33534D1F
    mov ebp, 0x5E4F1B93
    mov eax, 0x306F937F
    mov ecx, 0x6E208805
    mov bp, [ds:0x22FFF]
    shrd dx, bp, 13
    call show
    mov eax, 0xE5BC6DCB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x1D
    mov ebx, 0x56BA0642
    mov edx, 0x44D29999
    mov ebp, 0xB3066B89
    mov eax, 0xE5BC6D11
    mov ecx, 0x56BA0614
    mov bp, [ds:0x22FFF]
    shl ebp, 1
    call show
    mov eax, 0x9B0947F1
    call setm
    mov eax, 0x9B0967F1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x20
    mov ebx, 0x6553844F
    mov edx, 0x6051E61A
    mov ebp, 0xFE5AC3BE
    mov eax, 0x9B09472B
    mov ecx, 0x65538403
    mov bp, [ds:0x22FFF]
    sar bp, 3
    call show
    mov eax, 0x50566217
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x23
    mov ebx, 0x73ED025B
    mov edx, 0x7BD13294
    mov ebp, 0x23BB204C
    mov eax, 0x5056224D
    mov ecx, 0x73ED0212
    mov bp, [ds:0x22FFF]
    ror ebp, cl
    call show
    mov eax, 0x05A2EC3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x26
    mov ebx, 0x82868068
    mov edx, 0x97507F15
    mov ebp, 0x87247C55
    mov eax, 0x05A2FC67
    mov ecx, 0x82868001
    mov bp, [ds:0x22FFF]
    btc ebp, 5
    call show
    mov eax, 0xBAEFE663
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x29
    mov ebx, 0x6B1FFE74
    mov edx, 0xA8CFCB8F
    mov ebp, 0xD1F02817
    mov eax, 0xBAEFD639
    mov ecx, 0x6B1FFE10
    mov bp, [ds:0x22FFF]
    bsf edx, ebp
    call show
    mov eax, 0x703CE089
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x2C
    mov ebx, 0x79B97C80
    mov edx, 0xC44F1809
    mov ebp, 0x0985CC09
    mov eax, 0x703CB053
    mov ecx, 0x79B97C1F
    mov bp, [ds:0x22FFF]
    cmpxchg edx, ebp
    call show
    mov eax, 0x2589EAAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2F
    mov ebx, 0x8852FA8D
    mov edx, 0xDFCE648A
    mov ebp, 0xADDB7022
    mov eax, 0x25898A75
    mov ecx, 0x8852FA0E
    mov bp, [ds:0x22FFF]
    neg bp
    call show
    mov eax, 0xDAD664D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x32
    mov ebx, 0x70EC7899
    mov edx, 0xF14DB104
    mov ebp, 0xAA3A1C4C
    mov eax, 0xDAD6640F
    mov ecx, 0x70EC781D
    movzx ebx, word [0x22FFF]
    shld ebx, edx, 5
    call show
    mov eax, 0x90236EFB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x35
    mov ebx, 0x7F85F6A5
    mov edx, 0x0CCCFD7E
    mov ebp, 0xEFA6C85E
    mov eax, 0x90233E21
    mov ecx, 0x7F85F60C
    movzx ebx, word [0x22FFF]
    shrd ebx, edx, 3
    call show
    mov eax, 0x45701921
    call setm
    mov eax, 0x45706921
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x38
    mov ebx, 0x8E1F74B2
    mov edx, 0x284C49FF
    mov ebp, 0xCB6F6D93
    mov eax, 0x4570197B
    mov ecx, 0x8E1F741B
    movzx ebx, word [0x22FFF]
    shld edx, ebx, cl
    call show
    mov eax, 0xFABCE347
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x3B
    mov ebx, 0x76B8F2BE
    mov edx, 0x39CB9679
    mov ebp, 0x8C0401F9
    mov eax, 0xFABCF31D
    mov ecx, 0x76B8F20A
    movzx ebx, word [0x22FFF]
    shl ebx, 4
    call show
    mov eax, 0xB009ED6D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x3E
    mov ebx, 0x855270CA
    mov edx, 0x554AE2F3
    mov ebp, 0x355BBDA7
    mov eax, 0xB009CD37
    mov ecx, 0x85527019
    movzx ebx, word [0x22FFF]
    rcr bx, 1
    call show
    mov eax, 0x6556E793
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x41
    mov ebx, 0x93EBEED7
    mov edx, 0x70CA2F74
    mov ebp, 0xF6BD4944
    mov eax, 0x6556A749
    mov ecx, 0x93EBEE08
    movzx ebx, word [0x22FFF]
    bt ebx, edx
    call show
    mov eax, 0x1AA3E1B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x44
    mov ebx, 0xA2856CE3
    mov edx, 0x8C497BEE
    mov ebp, 0xB826ED5A
    mov eax, 0x1AA38163
    mov ecx, 0xA2856C17
    movzx ebx, word [0x22FFF]
    btr dx, bx
    call show
    mov eax, 0xCFF06BDF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x47
    mov ebx, 0x8B1EEAEF
    mov edx, 0x9DC8C868
    mov ebp, 0x44EEB130
    mov eax, 0xCFF05B05
    mov ecx, 0x8B1EEA06
    movzx ebx, word [0x22FFF]
    bsr edx, ebx
    call show
    mov eax, 0x853D6605
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x4A
    mov ebx, 0x99B868FC
    mov edx, 0xB94814E9
    mov ebp, 0x1C855EF9
    mov eax, 0x853D365F
    mov ecx, 0x99B86815
    movzx ebx, word [0x22FFF]
    ror bh, 4
    call show
    mov eax, 0x3A8A602B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x4D
    mov ebx, 0xA851E708
    mov edx, 0xD4C76163
    mov ebp, 0x92DBF723
    mov eax, 0x3A8A1071
    mov ecx, 0xA851E704
    movzx ebx, word [0x22FFF]
    xadd bl, dl
    call show
    mov eax, 0xEFD6EA51
    call setm
    mov eax, 0xEFD6EA51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x50
    mov ebx, 0x90EB6515
    mov edx, 0xE646ADE4
    mov ebp, 0x7F3D8F44
    mov eax, 0xEFD6EA0B
    mov ecx, 0x90EB6513
    movzx ebx, word [0x22FFF]
    movsx edx, bl
    call show
    mov eax, 0xA523E477
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x53
    mov ebx, 0x9F84E321
    mov edx, 0x01C5FA5E
    mov ebp, 0x3AA72756
    mov eax, 0xA523C42D
    mov ecx, 0x9F84E302
    movzx ebx, word [0x22FFF]
    neg bx
    call show
    mov eax, 0x5A70EE9D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x56
    mov ebx, 0xAE1E612D
    mov edx, 0x1D4546D8
    mov ebp, 0xF46EFFB0
    mov eax, 0x5A709E47
    mov ecx, 0xAE1E6111
    movzx ebx, word [0x22FFF]
    xchg ebx, edx
    call show
    mov eax, 0x0FBD68C3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x59
    mov ebx, 0xBCB7DF3A
    mov edx, 0x38C49359
    mov ebp, 0xB30AA7F9
    mov eax, 0x0FBD7819
    mov ecx, 0xBCB7DF00
    movsx ebx, word [0x22FFF]
    shld edx, ebx, 20
    call show
    mov eax, 0xC50A62E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x5C
    mov ebx, 0xA5515D46
    mov edx, 0x4A43DFD3
    mov ebp, 0x605B0FAF
    mov eax, 0xC50A5233
    mov ecx, 0xA5515D0F
    movsx ebx, word [0x22FFF]
    shld dx, bx, 5
    call show
    mov eax, 0x7A576D0F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x5F
    mov ebx, 0xB3EADB52
    mov edx, 0x65C32C4D
    mov ebp, 0xC9BDF65D
    mov eax, 0x7A572D55
    mov ecx, 0xB3EADB1E
    movsx ebx, word [0x22FFF]
    shrd ebx, edx, cl
    call show
    mov eax, 0x2FA46735
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x62
    mov ebx, 0xC284595F
    mov edx, 0x814278CE
    mov ebp, 0xED205E6A
    mov eax, 0x2FA4076F
    mov ecx, 0xC284590D
    movsx ebx, word [0x22FFF]
    shr ebx, cl
    call show
    mov eax, 0xE4F0E15B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x65
    mov ebx, 0xAB1DD76B
    mov edx, 0x92C1C548
    mov ebp, 0x4FED3630
    mov eax, 0xE4F0E101
    mov ecx, 0xAB1DD71C
    movsx ebx, word [0x22FFF]
    rcl ebx, 3
    call show
    mov eax, 0x9A3DBB81
    call setm
    mov eax, 0x9A3DEB81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x68
    mov ebx, 0xB9B75577
    mov edx, 0xAE4111C2
    mov ebp, 0x238AEEF6
    mov eax, 0x9A3DBB5B
    mov ecx, 0xB9B7550B
    movsx ebx, word [0x22FFF]
    bts edx, ebx
    call show
    mov eax, 0x4F8AE5A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x6B
    mov ebx, 0xC850D384
    mov edx, 0xC9C05E43
    mov ebp, 0x87DA4623
    mov eax, 0x4F8A957D
    mov ecx, 0xC850D31A
    movsx ebx, word [0x22FFF]
    bswap ebx
    call show
    mov eax, 0x04D76FCD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x6E
    mov ebx, 0xD6EA5190
    mov edx, 0xE53FAABD
    mov ebp, 0xD23D3E5D
    mov eax, 0x04D76F17
    mov ecx, 0xD6EA5109
    movsx ebx, word [0x22FFF]
    rol bl, 1
    call show
    mov eax, 0xBA2469F3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x71
    mov ebx, 0xBF83CF9D
    mov edx, 0xF6BEF73E
    mov ebp, 0x05A7866E
    mov eax, 0xBA244929
    mov ecx, 0xBF83CF18
    movsx ebx, word [0x22FFF]
    shr bh, cl
    call show
    mov eax, 0x6F716419
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x74
    mov ebx, 0xCE1D4DA9
    mov edx, 0x123E43B8
    mov ebp, 0xA16C69B0
    mov eax, 0x6F712443
    mov ecx, 0xCE1D4D07
    movsx ebx, word [0x22FFF]
    cmpxchg edx, ebx
    call show
    mov eax, 0x24BDEE3F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x77
    mov ebx, 0xDCB6CBB5
    mov edx, 0x2DBD9032
    mov ebp, 0xF80B358A
    mov eax, 0x24BDFE65
    mov ecx, 0xDCB6CB16
    movsx ebx, word [0x22FFF]
    movzx edx, bx
    call show
    mov eax, 0xDA0AE865
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x7A
    mov ebx, 0xC55049C2
    mov edx, 0x3F3CDCB3
    mov ebp, 0x1F5A91A7
    mov eax, 0xDA0AD83F
    mov ecx, 0xC5504905
    movsx ebx, word [0x22FFF]
    test ebx, edx
    call show
    mov eax, 0x8F57E28B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x7D
    mov ebx, 0xD3E9C7CE
    mov edx, 0x5ABC292D
    mov ebp, 0x5CBE7545
    mov eax, 0x8F57B251
    mov ecx, 0xD3E9C714
    movsx ebx, word [0x22FFF]
    xchg bl, bh
    call show
    mov eax, 0x44A48CB1
    call setm
    mov eax, 0x44A4ECB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x80
    mov ebx, 0xE28345DA
    mov edx, 0x763B75A7
    mov ebp, 0xA627C96B
    mov eax, 0x44A48C6B
    mov ecx, 0xE2834503
    mov ebx, [0x2280E]
    shrd edx, ebx, 9
    call show
    mov eax, 0xF9F166D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x83
    mov ebx, 0xCB1CC3E7
    mov edx, 0x87BAC228
    mov ebp, 0x32EDA530
    mov eax, 0xF9F1660D
    mov ecx, 0xCB1CC312
    mov ebx, [0x2280E]
    shrd dx, bx, 13
    call show
    mov eax, 0xAF3E60FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x86
    mov ebx, 0xD9B641F3
    mov edx, 0xA33A0EA2
    mov ebp, 0x7688010E
    mov eax, 0xAF3E4027
    mov ecx, 0xD9B64101
    mov ebx, [0x2280E]
    shl ebx, 1
    call show
    mov eax, 0x648B6B23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x89
    mov ebx, 0xE84FBFFF
    mov edx, 0xBEB95B1C
    mov ebp, 0x8CC4A4DC
    mov eax, 0x648B1B79
    mov ecx, 0xE84FBF10
    mov ebx, [0x2280E]
    sar bx, 3
    call show
    mov eax, 0x19D7E549
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x8C
    mov ebx, 0xF6E93E0C
    mov edx, 0xDA38A79D
    mov ebp, 0xEF3ECB45
    mov eax, 0x19D7F513
    mov ecx, 0xF6E93E1F
    mov ebx, [0x2280E]
    ror ebx, cl
    call show
    mov eax, 0xCF24EF6F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x8F
    mov ebx, 0xDF82BC18
    mov edx, 0xEBB7F417
    mov ebp, 0x10A67377
    mov eax, 0xCF24CF35
    mov ecx, 0xDF82BC0E
    mov ebx, [0x2280E]
    btc ebx, 5
    call show
    mov eax, 0x8471E995
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x92
    mov ebx, 0xEE1C3A24
    mov edx, 0x07374091
    mov ebp, 0x6A6D93B1
    mov eax, 0x8471A94F
    mov ecx, 0xEE1C3A1D
    mov ebx, [0x2280E]
    bsf edx, ebx
    call show
    mov eax, 0x39BEE3BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x95
    mov ebx, 0xFCB5B831
    mov edx, 0x22B68D12
    mov ebp, 0xC50B3B8A
    mov eax, 0x39BE8361
    mov ecx, 0xFCB5B80C
    mov ebx, [0x2280E]
    sar bl, 3
    call show
    mov eax, 0xEF0B5DE1
    call setm
    mov eax, 0xEF0B6DE1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x98
    mov ebx, 0xE54F363D
    mov edx, 0x3435D98C
    mov ebp, 0x0A446BDC
    mov eax, 0xEF0B5D3B
    mov ecx, 0xE54F361B
    mov ebx, [0x2280E]
    xadd edx, ebx
    call show
    mov eax, 0xA4586807
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x9B
    mov ebx, 0xF3E8B44A
    mov edx, 0x4FB5260D
    mov ebp, 0x57B08C4D
    mov eax, 0xA458385D
    mov ecx, 0xF3E8B40A
    mov ebx, [0x2280E]
    setc bl
    call show
    mov eax, 0x59A5622D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x9E
    mov ebx, 0x02823256
    mov edx, 0x6B347287
    mov ebp, 0x5B27207B
    mov eax, 0x59A51277
    mov ecx, 0x02823219
    mov ebx, [0x2280E]
    mul ebx
    call show
    mov eax, 0x0EF1EC53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA1
    mov ebx, 0x111BB062
    mov edx, 0x86B3BF01
    mov ebp, 0x1FEA5C31
    mov eax, 0x0EF1EC09
    mov ecx, 0x111BB008
    mov ebx, [0x2280E]
    not bh
    call show
    mov eax, 0xC43EE679
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA4
    mov ebx, 0xF9B52E6F
    mov edx, 0x98330B82
    mov ebp, 0x3D8BE816
    mov eax, 0xC43EC623
    mov ecx, 0xF9B52E17
    mov bl, [0x22802]
    shld ebx, edx, 5
    call show
    mov eax, 0x798BE09F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA7
    mov ebx, 0x084EAC7B
    mov edx, 0xB3B257FC
    mov ebp, 0x71C50CE4
    mov eax, 0x798BA045
    mov ecx, 0x084EAC06
    mov bl, [0x22802]
    shrd ebx, edx, 3
    call show
    mov eax, 0x2ED86AC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xAA
    mov ebx, 0x16E82A87
    mov edx, 0xCF31A476
    mov ebp, 0x38305042
    mov eax, 0x2ED87A1F
    mov ecx, 0x16E82A15
    mov bl, [0x22802]
    shld edx, ebx, cl
    call show
    mov eax, 0xE42564EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xAD
    mov ebx, 0xFF81A894
    mov edx, 0xE0B0F0F7
    mov ebp, 0x1BA4FC7F
    mov eax, 0xE4255431
    mov ecx, 0xFF81A804
    mov bl, [0x22802]
    shl ebx, 4
    call show
    mov eax, 0x99722F11
    call setm
    mov eax, 0x99726F11
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB0
    mov ebx, 0x0E1B26A0
    mov edx, 0xFC303D71
    mov ebp, 0x976909B1
    mov eax, 0x99722F4B
    mov ecx, 0x0E1B2613
    mov bl, [0x22802]
    rcr bx, 1
    call show
    mov eax, 0x4EBF6937
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xB3
    mov ebx, 0x1CB4A4AC
    mov edx, 0x17AF89EB
    mov ebp, 0x520BAD9B
    mov eax, 0x4EBF096D
    mov ecx, 0x1CB4A402
    mov bl, [0x22802]
    bt ebx, edx
    call show
    mov eax, 0x040BE35D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB6
    mov ebx, 0x2B4E22B9
    mov edx, 0x332ED66C
    mov ebp, 0x2F45C1E4
    mov eax, 0x040BE307
    mov ecx, 0x2B4E2211
    mov bl, [0x22802]
    btr dx, bx
    call show
    mov eax, 0xB958ED83
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB9
    mov ebx, 0x13E7A0C5
    mov edx, 0x44AE22E6
    mov ebp, 0xAABF1D46
    mov eax, 0xB958BD59
    mov ecx, 0x13E7A000
    mov bl, [0x22802]
    bsr edx, ebx
    call show
    mov eax, 0x6EA5E7A9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xBC
    mov ebx, 0x22811ED2
    mov edx, 0x602D6F67
    mov ebp, 0x4C24897B
    mov eax, 0x6EA59773
    mov ecx, 0x22811E0F
    mov bl, [0x22802]
    ror bh, 4
    call show
    mov eax, 0x23F261CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xBF
    mov ebx, 0x311A9CDE
    mov edx, 0x7BACBBE1
    mov ebp, 0x12E8ED11
    mov eax, 0x23F27115
    mov ecx, 0x311A9C1E
    mov bl, [0x22802]
    xadd bl, dl
    call show
    mov eax, 0xD93F6BF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xC2
    mov ebx, 0x19B41AEA
    mov edx, 0x8D2C085B
    mov ebp, 0xC08B511F
    mov eax, 0xD93F4B2F
    mov ecx, 0x19B41A0D
    mov bl, [0x22802]
    movsx edx, bl
    call show
    mov eax, 0x8E8C661B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC5
    mov ebx, 0x284D98F7
    mov edx, 0xA8AB54DC
    mov ebp, 0xA6C1BEEC
    mov eax, 0x8E8C2641
    mov ecx, 0x284D981C
    mov bl, [0x22802]
    neg bx
    call show
    mov eax, 0x43D90041
    call setm
    mov eax, 0x43D96041
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC8
    mov ebx, 0x36E71703
    mov edx, 0xC42AA156
    mov ebp, 0x753E1742
    mov eax, 0x43D9001B
    mov ecx, 0x36E7170B
    mov bl, [0x22802]
    xchg ebx, edx
    call show
    mov eax, 0xF925EA67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xCB
    mov ebx, 0x1F80950F
    mov edx, 0xD5A9EDD0
    mov ebp, 0xE6A54F68
    mov eax, 0xF925DA3D
    mov ecx, 0x1F80951A
    mov bh, [0x22803]
    shld edx, ebx, 20
    call show
    mov eax, 0xAE72E48D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xCE
    mov ebx, 0x2E1A131C
    mov edx, 0xF1293A51
    mov ebp, 0x8068A791
    mov eax, 0xAE72B457
    mov ecx, 0x2E1A1309
    mov bh, [0x22803]
    shld dx, bx, 5
    call show
    mov eax, 0x63BFEEB3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xD1
    mov ebx, 0x3CB39128
    mov edx, 0x0CA886CB
    mov ebp, 0x5F0C1F9B
    mov eax, 0x63BF8E69
    mov ecx, 0x3CB39118
    mov bh, [0x22803]
    shrd ebx, edx, cl
    call show
    mov eax, 0x190C68D9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD4
    mov ebx, 0x4B4D0F34
    mov edx, 0x2827D345
    mov ebp, 0x524167ED
    mov eax, 0x190C6803
    mov ecx, 0x4B4D0F07
    mov bh, [0x22803]
    shr ebx, cl
    call show
    mov eax, 0xCE5962FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xD7
    mov ebx, 0x33E68D41
    mov edx, 0x39A71FC6
    mov ebp, 0xFDBFCFBE
    mov eax, 0xCE594225
    mov ecx, 0x33E68D16
    mov bh, [0x22803]
    rcl ebx, 3
    call show
    mov eax, 0x83A66D25
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xDA
    mov ebx, 0x42800B4D
    mov edx, 0x55266C40
    mov ebp, 0xC1261668
    mov eax, 0x83A61D7F
    mov ecx, 0x42800B05
    mov bh, [0x22803]
    bts edx, ebx
    call show
    mov eax, 0x38F2E74B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xDD
    mov ebx, 0x51198959
    mov edx, 0x70A5B8BA
    mov ebp, 0x69EB7E12
    mov eax, 0x38F2F711
    mov ecx, 0x51198914
    mov bh, [0x22803]
    bswap ebx
    call show
    mov eax, 0xEE3FD171
    call setm
    mov eax, 0xEE3FE171
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xE0
    mov ebx, 0x39B30766
    mov edx, 0x8225053B
    mov ebp, 0xD78CD617
    mov eax, 0xEE3FD12B
    mov ecx, 0x39B30703
    mov bh, [0x22803]
    rol bl, 1
    call show
    mov eax, 0xA38CEB97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xE3
    mov ebx, 0x484C8572
    mov edx, 0x9DA451B5
    mov ebp, 0xEBC02EE5
    mov eax, 0xA38CAB4D
    mov ecx, 0x484C8512
    mov bh, [0x22803]
    shr bh, cl
    call show
    mov eax, 0x58D9E5BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xE6
    mov ebx, 0x56E6037F
    mov edx, 0xB9239E36
    mov ebp, 0x0E3F86C2
    mov eax, 0x58D98567
    mov ecx, 0x56E60301
    mov bh, [0x22803]
    cmpxchg edx, ebx
    call show
    mov eax, 0x0E266FE3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE9
    mov ebx, 0x657F818B
    mov edx, 0xD4A2EAB0
    mov ebp, 0x6B59DE68
    mov eax, 0x0E265F39
    mov ecx, 0x657F8110
    mov bh, [0x22803]
    movzx edx, bx
    call show
    mov eax, 0xC3736A09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xEC
    mov ebx, 0x4E18FF97
    mov edx, 0xE622372A
    mov ebp, 0x8D6BC59E
    mov eax, 0xC3733A53
    mov ecx, 0x4E18FF1F
    mov bh, [0x22803]
    test ebx, edx
    call show
    mov eax, 0x78C0642F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xEF
    mov ebx, 0x5CB27DA4
    mov edx, 0x01A183AB
    mov ebp, 0x2472698B
    mov eax, 0x78C01475
    mov ecx, 0x5CB27D0E
    mov bh, [0x22803]
    xchg bl, bh
    call show
    mov eax, 0x2E0CEE55
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xF2
    mov ebx, 0x6B4BFBB0
    mov edx, 0x1D20D025
    mov ebp, 0x454715E5
    mov eax, 0x2E0CEE0F
    mov ecx, 0x6B4BFB1D
    lodsb
    shrd edx, eax, 9
    call show
    mov eax, 0xE359E87B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF5
    mov ebx, 0x53E579BC
    mov edx, 0x2EA01C9F
    mov ebp, 0xB0BCB1C7
    mov eax, 0xE359C821
    mov ecx, 0x53E5790C
    lodsb
    shrd dx, ax, 13
    call show
    mov eax, 0x98A6A2A1
    call setm
    mov eax, 0x98A6E2A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF8
    mov ebx, 0x627EF7C9
    mov edx, 0x4A1F6920
    mov ebp, 0xFAD85568
    mov eax, 0x98A6A27B
    mov ecx, 0x627EF71B
    lodsb
    shl eax, 1
    call show
    mov eax, 0x4DF36CC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xFB
    mov ebx, 0x711875D5
    mov edx, 0x659EB59A
    mov ebp, 0x3CEB0912
    mov eax, 0x4DF37C1D
    mov ecx, 0x7118750A
    lodsb
    sar ax, 3
    call show
    mov eax, 0x034066ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xFE
    mov ebx, 0x7FB1F3E1
    mov edx, 0x811E0214
    mov ebp, 0x7CF1A50C
    mov eax, 0x03405637
    mov ecx, 0x7FB1F319
    lodsb
    ror eax, cl
    call show
    mov eax, 0xB88D6113
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x1
    mov ebx, 0x684B71EE
    mov edx, 0x929D4E95
    mov ebp, 0xD0C640FD
    mov eax, 0xB88D3149
    mov ecx, 0x684B7108
    lodsb
    btc eax, 5
    call show
    mov eax, 0x6DDA6B39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x4
    mov ebx, 0x76E4EFFA
    mov edx, 0xAE1C9B0F
    mov ebp, 0x1B3EE4C3
    mov eax, 0x6DDA0B63
    mov ecx, 0x76E4EF17
    lodsb
    bsf edx, eax
    call show
    mov eax, 0x2326E55F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7
    mov ebx, 0x857E6E06
    mov edx, 0xC99BE789
    mov ebp, 0xA6588B59
    mov eax, 0x2326E505
    mov ecx, 0x857E6E06
    lodsb
    sar al, 3
    call show
    mov eax, 0xD873EF85
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xA
    mov ebx, 0x6E17EC13
    mov edx, 0xDB1B340A
    mov ebp, 0xB6645396
    mov eax, 0xD873BF5F
    mov ecx, 0x6E17EC15
    lodsb
    xadd edx, eax
    call show
    mov eax, 0x8DC0E9AB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xD
    mov ebx, 0x7CB16A1F
    mov edx, 0xF69A8084
    mov ebp, 0xF171F3B4
    mov eax, 0x8DC09971
    mov ecx, 0x7CB16A04
    lodsb
    setc al
    call show
    mov eax, 0x430D73D1
    call setm
    mov eax, 0x430D63D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x10
    mov ebx, 0x8B4AE82C
    mov edx, 0x1219CD05
    mov ebp, 0xC8479BFD
    mov eax, 0x430D730B
    mov ecx, 0x8B4AE813
    lodsb
    mul eax
    call show
    mov eax, 0xF85A6DF7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x13
    mov ebx, 0x73E46638
    mov edx, 0x2399197F
    mov ebp, 0x8BBE2BCF
    mov eax, 0xF85A4D2D
    mov ecx, 0x73E46602
    lodsb
    not ah
    call show
    mov eax, 0xADA7681D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x16
    mov ebx, 0x827DE444
    mov edx, 0x3F1865F9
    mov ebp, 0x2FDACC59
    mov eax, 0xADA72847
    mov ecx, 0x827DE411
    lodsw
    shld eax, edx, 5
    call show
    mov eax, 0x62F46243
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x19
    mov ebx, 0x91176251
    mov edx, 0x5A97B27A
    mov ebp, 0xF3E36012
    mov eax, 0x62F40219
    mov ecx, 0x91176200
    lodsw
    shrd eax, edx, 3
    call show
    mov eax, 0x1840EC69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x1C
    mov ebx, 0x9FB0E05D
    mov edx, 0x7616FEF4
    mov ebp, 0x87F03C34
    mov eax, 0x1840DC33
    mov ecx, 0x9FB0E00F
    lodsw
    shld edx, eax, cl
    call show
    mov eax, 0xCD8DE68F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x1F
    mov ebx, 0x884A5E69
    mov edx, 0x87964B6E
    mov ebp, 0x45C7E8E6
    mov eax, 0xCD8DB655
    mov ecx, 0x884A5E1E
    lodsw
    shl eax, 4
    call show
    mov eax, 0x82DAE0B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x22
    mov ebx, 0x96E3DC76
    mov edx, 0xA31597EF
    mov ebp, 0x14394CC3
    mov eax, 0x82DA906F
    mov ecx, 0x96E3DC0D
    lodsw
    rcr ax, 1
    call show
    mov eax, 0x38276ADB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x25
    mov ebx, 0xA57D5A82
    mov edx, 0xBE94E469
    mov ebp, 0x9D5A3059
    mov eax, 0x38276A01
    mov ecx, 0xA57D5A1C
    lodsw
    bt eax, edx
    call show
    mov eax, 0xED744501
    call setm
    mov eax, 0xED746501
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x28
    mov ebx, 0x8E16D88E
    mov edx, 0xD01430E3
    mov ebp, 0x63629D8F
    mov eax, 0xED74455B
    mov ecx, 0x8E16D80B
    lodsw
    btr dx, ax
    call show
    mov eax, 0xA2C16F27
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x2B
    mov ebx, 0x9CB0569B
    mov edx, 0xEB937D64
    mov ebp, 0x3E7149BC
    mov eax, 0xA2C11F7D
    mov ecx, 0x9CB0561A
    lodsw
    bsr edx, eax
    call show
    mov eax, 0x580DE94D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x2E
    mov ebx, 0xAB49D4A7
    mov edx, 0x0712C9DE
    mov ebp, 0xF3442DEA
    mov eax, 0x580DF917
    mov ecx, 0xAB49D409
    lodsw
    ror ah, 4
    call show
    mov eax, 0x0D5AE373
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x31
    mov ebx, 0xB9E352B4
    mov edx, 0x2292165F
    mov ebp, 0xB4B981C7
    mov eax, 0x0D5AD329
    mov ecx, 0xB9E35218
    lodsw
    xadd al, dl
    call show
    mov eax, 0xC2A7ED99
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x34
    mov ebx, 0xA27CD0C0
    mov edx, 0x341162D9
    mov ebp, 0x60DB7D59
    mov eax, 0xC2A7AD43
    mov ecx, 0xA27CD007
    lodsw
    movsx edx, al
    call show
    mov eax, 0x77F4E7BF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x37
    mov ebx, 0xB1164ECC
    mov edx, 0x4F90AF53
    mov ebp, 0xC6E2C973
    mov eax, 0x77F48765
    mov ecx, 0xB1164E16
    lodsw
    neg ax
    call show
    mov eax, 0x2D4161E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x3A
    mov ebx, 0xBFAFCCD9
    mov edx, 0x6B0FFBD4
    mov ebp, 0x92EEAD3C
    mov eax, 0x2D41613F
    mov ecx, 0xBFAFCC05
    lodsw
    xchg eax, edx
    call show
    mov eax, 0xE28E6C0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x3D
    mov ebx, 0xA8494AE5
    mov edx, 0x7C8F484E
    mov ebp, 0x4AC776EE
    mov eax, 0xE28E3C51
    mov ecx, 0xA8494A14
    lodsd
    shld edx, eax, 20
    call show
    mov eax, 0x97DB1631
    call setm
    mov eax, 0x97DB6631
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x40
    mov ebx, 0xB6E2C8F1
    mov edx, 0x980E94C8
    mov ebp, 0x2139DEC0
    mov eax, 0x97DB166B
    mov ecx, 0xB6E2C803
    lodsd
    shld dx, ax, 5
    call show
    mov eax, 0x4D27E057
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x43
    mov ebx, 0xC57C46FE
    mov edx, 0xB38DE149
    mov ebp, 0x885BB6A9
    mov eax, 0x4D27F00D
    mov ecx, 0xC57C4612
    lodsd
    shrd eax, edx, cl
    call show
    mov eax, 0x0274EA7D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x46
    mov ebx, 0xD415C50A
    mov edx, 0xCF0D2DC3
    mov ebp, 0xD6610F77
    mov eax, 0x0274CA27
    mov ecx, 0xD415C501
    lodsd
    shr eax, cl
    call show
    mov eax, 0xB7C1E4A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x49
    mov ebx, 0xBCAF4316
    mov edx, 0xE08C7A3D
    mov ebp, 0x0B6EE7B5
    mov eax, 0xB7C1A479
    mov ecx, 0xBCAF4310
    lodsd
    rcl eax, 3
    call show
    mov eax, 0x6D0E6EC9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x4C
    mov ebx, 0xCB48C123
    mov edx, 0xFC0BC6BE
    mov ebp, 0xA646BFEA
    mov eax, 0x6D0E7E13
    mov ecx, 0xCB48C11F
    lodsd
    bts edx, eax
    call show
    mov eax, 0x225B68EF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x4F
    mov ebx, 0xD9E23F2F
    mov edx, 0x178B1338
    mov ebp, 0xFBB967C0
    mov eax, 0x225B5835
    mov ecx, 0xD9E23F0E
    lodsd
    bswap eax
    call show
    mov eax, 0xD7A86315
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x52
    mov ebx, 0xC27BBD3B
    mov edx, 0x290A5FB2
    mov ebp, 0x15D38E2E
    mov eax, 0xD7A8334F
    mov ecx, 0xC27BBD1D
    lodsd
    rol al, 1
    call show
    mov eax, 0x8CF56D3B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x55
    mov ebx, 0xD1153B48
    mov edx, 0x4489AC33
    mov ebp, 0x5DE03673
    mov eax, 0x8CF50D61
    mov ecx, 0xD1153B0C
    lodsd
    shr ah, cl
    call show
    mov eax, 0x4241E761
    call setm
    mov eax, 0x4241E761
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x58
    mov ebx, 0xDFAEB954
    mov edx, 0x6008F8AD
    mov ebp, 0x9DEF5E35
    mov eax, 0x4241E73B
    mov ecx, 0xDFAEB91B
    lodsd
    cmpxchg edx, eax
    call show
    mov eax, 0xF78EE187
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x5B
    mov ebx, 0xC8483761
    mov edx, 0x7188452E
    mov ebp, 0x3FC6F6E6
    mov eax, 0xF78EC15D
    mov ecx, 0xC848370A
    lodsd
    movzx edx, ax
    call show
    mov eax, 0xACDBEBAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x5E
    mov ebx, 0xD6E1B56D
    mov edx, 0x8D0791A8
    mov ebp, 0x7A3A2EC0
    mov eax, 0xACDB9B77
    mov ecx, 0xD6E1B519
    lodsd
    test eax, edx
    call show
    mov eax, 0x622865D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x61
    mov ebx, 0xE57B3379
    mov edx, 0xA886DE22
    mov ebp, 0x875346AA
    mov eax, 0x62287509
    mov ecx, 0xE57B3308
    lodsd
    xchg al, ah
    call show
    mov eax, 0x17756FF9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x64
    mov ebx, 0x00022840
    mov edx, 0xC4062AA3
    mov ebp, 0xE361FE7F
    mov eax, 0x17754F23
    mov ecx, 0xF414B117
    xlatb
    shrd edx, eax, 9
    call show
    mov eax, 0xCCC26A1F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x67
    mov ebx, 0x00022840
    mov edx, 0xD585771D
    mov ebp, 0x106C058D
    mov eax, 0xCCC22A45
    mov ecx, 0xDCAE2F06
    xlatb
    shrd dx, ax, 13
    call show
    mov eax, 0x820F6445
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x6A
    mov ebx, 0x00022840
    mov edx, 0xF104C397
    mov ebp, 0x6948A9DB
    mov eax, 0x820F041F
    mov ecx, 0xEB47AD15
    xlatb
    shl eax, 1
    call show
    mov eax, 0x375BEE6B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x6D
    mov ebx, 0x00022840
    mov edx, 0x0C841018
    mov ebp, 0xCEBAF5C0
    mov eax, 0x375BDE31
    mov ecx, 0xF9E12B04
    xlatb
    sar ax, 3
    call show
    mov eax, 0xECA8B891
    call setm
    mov eax, 0xECA8E891
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x70
    mov ebx, 0x00022840
    mov edx, 0x1E035C92
    mov ebp, 0x0ED21126
    mov eax, 0xECA8B84B
    mov ecx, 0xE27AA913
    xlatb
    ror eax, cl
    call show
    mov eax, 0xA1F5E2B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x73
    mov ebx, 0x00022840
    mov edx, 0x3982A90C
    mov ebp, 0x50E1B574
    mov eax, 0xA1F5926D
    mov ecx, 0xF1142702
    xlatb
    btc eax, 5
    call show
    mov eax, 0x57426CDD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x76
    mov ebx, 0x00022840
    mov edx, 0x5501F58D
    mov ebp, 0xA8EFC90D
    mov eax, 0x57426C07
    mov ecx, 0xFFADA511
    xlatb
    bsf edx, eax
    call show
    mov eax, 0x0C8F6703
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x79
    mov ebx, 0x00022840
    mov edx, 0x70814207
    mov ebp, 0x02C864DF
    mov eax, 0x0C8F4759
    mov ecx, 0x0E472300
    xlatb
    sar al, 3
    call show
    mov eax, 0xC1DC6129
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x7C
    mov ebx, 0x00022840
    mov edx, 0x82008E88
    mov ebp, 0x373C80C0
    mov eax, 0xC1DC2173
    mov ecx, 0xF6E0A10F
    xlatb
    xadd edx, eax
    call show
    mov eax, 0x7728EB4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x7F
    mov ebx, 0x00022840
    mov edx, 0x9D7FDB02
    mov ebp, 0x7252E4BA
    mov eax, 0x7728FB15
    mov ecx, 0x057A1F1E
    xlatb
    setc al
    call show
    mov eax, 0x2C75E575
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x82
    mov ebx, 0x00022840
    mov edx, 0xB8FF277C
    mov ebp, 0x38664B74
    mov eax, 0x2C75D52F
    mov ecx, 0x14139E0D
    xlatb
    mul eax
    call show
    mov eax, 0xE1C2EF9B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x85
    mov ebx, 0x00022840
    mov edx, 0xCA7E73FD
    mov ebp, 0x1D6FB395
    mov eax, 0xE1C2AF41
    mov ecx, 0xFCAD1C1C
    xlatb
    not ah
    call show
    mov eax, 0x970F89C1
    call setm
    mov eax, 0x970FE9C1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x88
    mov ebx, 0x0B469A1A
    mov edx, 0xE5FDC077
    mov ebp, 0x9C4913DB
    mov eax, 0x970F891B
    mov ecx, 0x0B469A0B
    xchg ebx, [esi]
    shld ebx, edx, 5
    call show
    mov eax, 0x4C5C63E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x8B
    mov ebx, 0x19E01826
    mov edx, 0x017D0CF1
    mov ebp, 0x55BC7BC1
    mov eax, 0x4C5C633D
    mov ecx, 0x19E0181A
    xchg ebx, [esi]
    shrd ebx, edx, 3
    call show
    mov eax, 0x01A96E0D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8E
    mov ebx, 0x28799633
    mov edx, 0x1CFC5972
    mov ebp, 0x29D0A83E
    mov eax, 0x01A93E57
    mov ecx, 0x28799609
    xchg ebx, [esi]
    shld edx, ebx, cl
    call show
    mov eax, 0xB6F66833
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x91
    mov ebx, 0x1113143F
    mov edx, 0x2E7BA5EC
    mov ebp, 0xA7E50C0C
    mov eax, 0xB6F61869
    mov ecx, 0x11131418
    xchg ebx, [esi]
    shl ebx, 4
    call show
    mov eax, 0x6C42E259
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x94
    mov ebx, 0x1FAC924B
    mov edx, 0x49FAF266
    mov ebp, 0x73EE6012
    mov eax, 0x6C42F203
    mov ecx, 0x1FAC9207
    xchg ebx, [esi]
    rcr bx, 1
    call show
    mov eax, 0x218FEC7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x97
    mov ebx, 0x2E461058
    mov edx, 0x657A3EE7
    mov ebp, 0x0FC9DC27
    mov eax, 0x218FCC25
    mov ecx, 0x2E461016
    xchg ebx, [esi]
    bt ebx, edx
    call show
    mov eax, 0xD6DCE6A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x9A
    mov ebx, 0x16DF8E64
    mov edx, 0x76F98B61
    mov ebp, 0xC00328C1
    mov eax, 0xD6DCA67F
    mov ecx, 0x16DF8E05
    xchg ebx, [esi]
    btr dx, bx
    call show
    mov eax, 0x8C29E0CB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x9D
    mov ebx, 0x25790C70
    mov edx, 0x9278D7DB
    mov ebp, 0xA9508CBB
    mov eax, 0x8C298011
    mov ecx, 0x25790C14
    xchg ebx, [esi]
    bsr edx, ebx
    call show
    mov eax, 0x41765AF1
    call setm
    mov eax, 0x41766AF1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xA0
    mov ebx, 0x34128A7D
    mov edx, 0xADF8245C
    mov ebp, 0x7564D08C
    mov eax, 0x41765A2B
    mov ecx, 0x34128A03
    xchg ebx, [esi]
    ror bh, 4
    call show
    mov eax, 0xF6C36517
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xA3
    mov ebx, 0x1CAC0889
    mov edx, 0xBF7770D6
    mov ebp, 0xEA6F3D9E
    mov eax, 0xF6C3354D
    mov ecx, 0x1CAC0812
    xchg ebx, [esi]
    xadd bl, dl
    call show
    mov eax, 0xAC106F3D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA6
    mov ebx, 0x2B458696
    mov edx, 0xDAF6BD57
    mov ebp, 0x875589AB
    mov eax, 0xAC100F67
    mov ecx, 0x2B458601
    xchg ebx, [esi]
    movsx edx, bl
    call show
    mov eax, 0x615CE963
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA9
    mov ebx, 0x39DF04A2
    mov edx, 0xF67609D1
    mov ebp, 0x5883EDC1
    mov eax, 0x615CE939
    mov ecx, 0x39DF0410
    xchg ebx, [esi]
    neg bx
    call show
    mov eax, 0x16A9E389
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xAC
    mov ebx, 0x487882AE
    mov edx, 0x11F5564B
    mov ebp, 0x5ED14127
    mov eax, 0x16A9C353
    mov ecx, 0x4878821F
    xchg ebx, [esi]
    xchg ebx, edx
    call show
    mov eax, 0xCBF6EDAF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xAF
    mov ebx, 0x311200BB
    mov edx, 0x2374A2CC
    mov ebp, 0xFAE49D14
    mov eax, 0xCBF69D75
    mov ecx, 0x3112000E
    xchg bl, [esi]
    shld edx, ebx, 20
    call show
    mov eax, 0x814367D5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xB2
    mov ebx, 0x3FAB7EC7
    mov edx, 0x3EF3EF46
    mov ebp, 0xBEE80912
    mov eax, 0x8143770F
    mov ecx, 0x3FAB7E1D
    xchg bl, [esi]
    shld dx, bx, 5
    call show
    mov eax, 0x369061FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB5
    mov ebx, 0x4E44FCD3
    mov edx, 0x5A733BC0
    mov ebp, 0x78D4AD28
    mov eax, 0x36905121
    mov ecx, 0x4E44FC0C
    xchg bl, [esi]
    shrd ebx, edx, cl
    call show
    mov eax, 0xEBDD2C21
    call setm
    mov eax, 0xEBDD6C21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB8
    mov ebx, 0x36DE7AE0
    mov edx, 0x6BF28841
    mov ebp, 0xDD0356C1
    mov eax, 0xEBDD2C7B
    mov ecx, 0x36DE7A1B
    xchg bl, [esi]
    shr ebx, cl
    call show
    mov eax, 0xA12A6647
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xBB
    mov ebx, 0x4577F8EC
    mov edx, 0x8771D4BB
    mov ebp, 0xE45DFEAB
    mov eax, 0xA12A061D
    mov ecx, 0x4577F80A
    xchg bl, [esi]
    rcl ebx, 3
    call show
    mov eax, 0x5676E06D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xBE
    mov ebx, 0x541176F8
    mov edx, 0xA2F12135
    mov ebp, 0x02679695
    mov eax, 0x5676E037
    mov ecx, 0x54117619
    xchg bl, [esi]
    bts edx, ebx
    call show
    mov eax, 0x0BC3EA93
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xC1
    mov ebx, 0x62AAF505
    mov edx, 0xBE706DB6
    mov ebp, 0x69694F96
    mov eax, 0x0BC3BA49
    mov ecx, 0x62AAF508
    xchg bl, [esi]
    bswap ebx
    call show
    mov eax, 0xC110E4B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC4
    mov ebx, 0x4B447311
    mov edx, 0xCFEFBA30
    mov ebp, 0x8A54E7A8
    mov eax, 0xC1109463
    mov ecx, 0x4B447317
    xchg bl, [esi]
    rol bl, 1
    call show
    mov eax, 0x765D6EDF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC7
    mov ebx, 0x59DDF11D
    mov edx, 0xEB6F06AA
    mov ebp, 0x2F809FC2
    mov eax, 0x765D6E05
    mov ecx, 0x59DDF106
    xchg bl, [esi]
    shr bh, cl
    call show
    mov eax, 0x2BAA6905
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xCA
    mov ebx, 0x68776F2A
    mov edx, 0x06EE532B
    mov ebp, 0x43DD262F
    mov eax, 0x2BAA495F
    mov ecx, 0x68776F15
    xchg bl, [esi]
    cmpxchg edx, ebx
    call show
    mov eax, 0xE0F7632B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xCD
    mov ebx, 0x5110ED36
    mov edx, 0x186D9FA5
    mov ebp, 0xB1E7CE1D
    mov eax, 0xE0F72371
    mov ecx, 0x5110ED04
    xchg bl, [esi]
    movzx edx, bx
    call show
    mov eax, 0x9643FD51
    call setm
    mov eax, 0x9643ED51
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xD0
    mov ebx, 0x5FAA6B43
    mov edx, 0x33ECEC26
    mov ebp, 0xC9E99612
    mov eax, 0x9643FD0B
    mov ecx, 0x5FAA6B13
    xchg bl, [esi]
    test ebx, edx
    call show
    mov eax, 0x4B90E777
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xD3
    mov ebx, 0x6E43E94F
    mov edx, 0x4F6C38A0
    mov ebp, 0x25D33E38
    mov eax, 0x4B90D72D
    mov ecx, 0x6E43E902
    xchg bl, [esi]
    xchg bl, bh
    call show
    mov eax, 0x00DDE19D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD6
    mov ebx, 0x7CDD675B
    mov edx, 0x6AEB851A
    mov ebp, 0x7C00D6C6
    mov eax, 0x00DDB147
    mov ecx, 0x7CDD6711
    xadd [esi], ebx
    shrd edx, ebx, 9
    call show
    mov eax, 0xB62AEBC3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD9
    mov ebx, 0x6576E568
    mov edx, 0x7C6AD19B
    mov ebp, 0xD35C6EAB
    mov eax, 0xB62A8B19
    mov ecx, 0x6576E500
    xadd [esi], ebx
    shrd dx, bx, 13
    call show
    mov eax, 0x6B7765E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xDC
    mov ebx, 0x74106374
    mov edx, 0x97EA1E15
    mov ebp, 0x1F67069D
    mov eax, 0x6B776533
    mov ecx, 0x7410630F
    xadd [esi], ebx
    shl ebx, 1
    call show
    mov eax, 0x20C4600F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xDF
    mov ebx, 0x82A9E180
    mov edx, 0xB3696A8F
    mov ebp, 0xA26DA18F
    mov eax, 0x20C44055
    mov ecx, 0x82A9E11E
    xadd [esi], ebx
    sar bx, 3
    call show
    mov eax, 0xD6116A35
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xE2
    mov ebx, 0x6B435F8D
    mov edx, 0xC4E8B710
    mov ebp, 0xBD5245B8
    mov eax, 0xD6111A6F
    mov ecx, 0x6B435F0D
    xadd [esi], ebx
    ror ebx, cl
    call show
    mov eax, 0x8B5DE45B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE5
    mov ebx, 0x79DCDD99
    mov edx, 0xE068038A
    mov ebp, 0xF28129C2
    mov eax, 0x8B5DF401
    mov ecx, 0x79DCDD1C
    xadd [esi], ebx
    btc ebx, 5
    call show
    mov eax, 0x40AACE81
    call setm
    mov eax, 0x40AAEE81
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE8
    mov ebx, 0x88765BA5
    mov edx, 0xFBE75004
    mov ebp, 0xC8DC9524
    mov eax, 0x40AACE5B
    mov ecx, 0x88765B0B
    xadd [esi], ebx
    bsf edx, ebx
    call show
    mov eax, 0xF5F7E8A7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xEB
    mov ebx, 0x710FD9B2
    mov edx, 0x0D669C85
    mov ebp, 0x84F87115
    mov eax, 0xF5F7A87D
    mov ecx, 0x710FD91A
    xadd [esi], ebx
    sar bl, 3
    call show
    mov eax, 0xAB44E2CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xEE
    mov ebx, 0x7FA957BE
    mov edx, 0x28E5E8FF
    mov ebp, 0xD4EDD573
    mov eax, 0xAB448217
    mov ecx, 0x7FA95709
    xadd [esi], ebx
    xadd edx, ebx
    call show
    mov eax, 0x60916CF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xF1
    mov ebx, 0x8E42D5CB
    mov edx, 0x44653580
    mov ebp, 0xEED38938
    mov eax, 0x60915C29
    mov ecx, 0x8E42D518
    xadd [esi], ebx
    setc bl
    call show
    mov eax, 0x15DE6719
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF4
    mov ebx, 0x9CDC53D7
    mov edx, 0x5FE481FA
    mov ebp, 0x890264CE
    mov eax, 0x15DE3743
    mov ecx, 0x9CDC5307
    xadd [esi], ebx
    mul ebx
    call show
    mov eax, 0xCB2B613F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF7
    mov ebx, 0x8575D1E3
    mov edx, 0x7163CE74
    mov ebp, 0x4E5EC0DC
    mov eax, 0xCB2B1165
    mov ecx, 0x8575D116
    xadd [esi], ebx
    not bh
    call show
    mov eax, 0x8077EB65
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xFA
    mov ebx, 0x940F4FF0
    mov edx, 0x8CE31AF5
    mov ebp, 0x1478A495
    mov eax, 0x8077EB3F
    mov ecx, 0x940F4F05
    imul ebx, [esi], 3
    shld ebx, edx, 5
    call show
    mov eax, 0x35C4E58B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xFD
    mov ebx, 0xA2A8CDFC
    mov edx, 0xA862676F
    mov ebp, 0x976C0877
    mov eax, 0x35C4C551
    mov ecx, 0xA2A8CD14
    imul ebx, [esi], 3
    shrd ebx, edx, 3
    call show
    mov eax, 0xEB119FB1
    call setm
    mov eax, 0xEB11EFB1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x0
    mov ebx, 0x8B424C08
    mov edx, 0xB9E1B3E9
    mov ebp, 0x6053D3B9
    mov eax, 0xEB119F6B
    mov ecx, 0x8B424C03
    imul ebx, [esi], 3
    shld edx, ebx, cl
    call show
    mov eax, 0xA05E69D7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x3
    mov ebx, 0x99DBCA15
    mov edx, 0xD561006A
    mov ebp, 0x3985B3C2
    mov eax, 0xA05E790D
    mov ecx, 0x99DBCA12
    imul ebx, [esi], 3
    shl ebx, 4
    call show
    mov eax, 0x55AB63FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x6
    mov ebx, 0xA8754821
    mov edx, 0xF0E04CE4
    mov ebp, 0xFDDE1BDC
    mov eax, 0x55AB5327
    mov ecx, 0xA8754801
    imul ebx, [esi], 3
    rcr bx, 1
    call show
    mov eax, 0x0AF86E23
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x9
    mov ebx, 0xB70EC62D
    mov edx, 0x0C5F995E
    mov ebp, 0xBDF6E80E
    mov eax, 0x0AF82E79
    mov ecx, 0xB70EC610
    imul ebx, [esi], 3
    bt ebx, edx
    call show
    mov eax, 0xC0456849
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC
    mov ebx, 0x9FA8443A
    mov edx, 0x1DDEE5DF
    mov ebp, 0x5FED4C73
    mov eax, 0xC0450813
    mov ecx, 0x9FA8441F
    imul ebx, [esi], 3
    btr dx, bx
    call show
    mov eax, 0x7591E26F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF
    mov ebx, 0xAE41C246
    mov edx, 0x395E3259
    mov ebp, 0xDBD02029
    mov eax, 0x7591E235
    mov ecx, 0xAE41C20E
    imul ebx, [esi], 3
    bsr edx, ebx
    call show
    mov eax, 0x2ADEEC95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x12
    mov ebx, 0xBCDB4052
    mov edx, 0x54DD7ED3
    mov ebp, 0x9605FCC7
    mov eax, 0x2ADEBC4F
    mov ecx, 0xBCDB401D
    imul ebx, [esi], 3
    ror bh, 4
    call show
    mov eax, 0xE02BE6BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x15
    mov ebx, 0xA574BE5F
    mov edx, 0x665CCB54
    mov ebp, 0x455F28E4
    mov eax, 0xE02B9661
    mov ecx, 0xA574BE0C
    imul ebx, [esi], 3
    xadd bl, dl
    call show
    mov eax, 0x957870E1
    call setm
    mov eax, 0x957860E1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x18
    mov ebx, 0xB40E3C6B
    mov edx, 0x81DC17CE
    mov ebp, 0x21764C8A
    mov eax, 0x9578703B
    mov ecx, 0xB40E3C1B
    imul ebx, [esi], 3
    movsx edx, bl
    call show
    mov eax, 0x4AC56B07
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x1B
    mov ebx, 0xC2A7BA78
    mov edx, 0x9D5B644F
    mov ebp, 0x8862F17F
    mov eax, 0x4AC54B5D
    mov ecx, 0xC2A7BA0A
    imul ebx, [esi], 3
    neg bx
    call show
    mov eax, 0x0012652D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x1E
    mov ebx, 0xD1413884
    mov edx, 0xB8DAB0C9
    mov ebp, 0xD1531DA9
    mov eax, 0x00122577
    mov ecx, 0xD1413819
    imul ebx, [esi], 3
    xchg ebx, edx
    call show
    mov eax, 0xB55EEF53
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x21
    mov ebx, 0xB9DAB690
    mov edx, 0xCA59FD43
    mov ebp, 0x0C8449C3
    mov eax, 0xB55EFF09
    mov ecx, 0xB9DAB608
    imul bx, [esi], 5
    shld edx, ebx, 20
    call show
    mov eax, 0x6AABE979
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x24
    mov ebx, 0xC874349D
    mov edx, 0xE5D949C4
    mov ebp, 0xA2DFEDE4
    mov eax, 0x6AABD923
    mov ecx, 0xC8743417
    imul bx, [esi], 5
    shld dx, bx, 5
    call show
    mov eax, 0x1FF8E39F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x27
    mov ebx, 0xD70DB2A9
    mov edx, 0x0158963E
    mov ebp, 0xC8F50136
    mov eax, 0x1FF8B345
    mov ecx, 0xD70DB206
    imul bx, [esi], 5
    shrd ebx, edx, cl
    call show
    mov eax, 0xD545EDC5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x2A
    mov ebx, 0xBFA730B5
    mov edx, 0x12D7E2B8
    mov ebp, 0x6AE2BD70
    mov eax, 0xD5458D1F
    mov ecx, 0xBFA73015
    imul bx, [esi], 5
    shr ebx, cl
    call show
    mov eax, 0x8A9267EB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x2D
    mov ebx, 0xCE40AEC2
    mov edx, 0x2E572F39
    mov ebp, 0x44D2C929
    mov eax, 0x8A926731
    mov ecx, 0xCE40AE04
    imul bx, [esi], 5
    rcl ebx, 3
    call show
    mov eax, 0x3FDF4211
    call setm
    mov eax, 0x3FDF6211
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x30
    mov ebx, 0xDCDA2CCE
    mov edx, 0x49D67BB3
    mov ebp, 0xE3056EDF
    mov eax, 0x3FDF424B
    mov ecx, 0xDCDA2C13
    imul bx, [esi], 5
    bts edx, ebx
    call show
    mov eax, 0xF52C6C37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x33
    mov ebx, 0xC573AADA
    mov edx, 0x5B55C82D
    mov ebp, 0x305FB6ED
    mov eax, 0xF52C1C6D
    mov ecx, 0xC573AA02
    imul bx, [esi], 5
    bswap ebx
    call show
    mov eax, 0xAA78E65D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x36
    mov ebx, 0xD40D28E7
    mov edx, 0x76D514AE
    mov ebp, 0x7E75DEBA
    mov eax, 0xAA78F607
    mov ecx, 0xD40D2811
    imul bx, [esi], 5
    rol bl, 1
    call show
    mov eax, 0x5FC5E083
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x39
    mov ebx, 0xE2A6A6F3
    mov edx, 0x92546128
    mov ebp, 0xBD637670
    mov eax, 0x5FC5D059
    mov ecx, 0xE2A6A600
    imul bx, [esi], 5
    shr bh, cl
    call show
    mov eax, 0x1512EAA9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x3C
    mov ebx, 0xF1402500
    mov edx, 0xADD3ADA9
    mov ebp, 0xE4528FA9
    mov eax, 0x1512AA73
    mov ecx, 0xF140250F
    imul bx, [esi], 5
    cmpxchg edx, ebx
    call show
    mov eax, 0xCA5FE4CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x3F
    mov ebx, 0xD9D9A30C
    mov edx, 0xBF52FA23
    mov ebp, 0x138627C3
    mov eax, 0xCA5F8415
    mov ecx, 0xD9D9A31E
    imul bx, [esi], 5
    movzx edx, bx
    call show
    mov eax, 0x7FAC6EF5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x42
    mov ebx, 0xE8732118
    mov edx, 0xDAD2469D
    mov ebp, 0x97DF7FED
    mov eax, 0x7FAC5E2F
    mov ecx, 0xE873210D
    imul bx, [esi], 5
    test ebx, edx
    call show
    mov eax, 0x34F9691B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x45
    mov ebx, 0xF70C9F25
    mov edx, 0xF651931E
    mov ebp, 0xC3F5A63E
    mov eax, 0x34F93941
    mov ecx, 0xF70C9F1C
    imul bx, [esi], 5
    xchg bl, bh
    call show
    mov eax, 0xEA461341
    call setm
    mov eax, 0xEA466341
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x48
    mov ebx, 0xDFA61D31
    mov edx, 0x07D0DF98
    mov ebp, 0x35E00E70
    mov eax, 0xEA46131B
    mov ecx, 0xDFA61D0B
    bsf ebx, [esi]
    shrd edx, ebx, 9
    call show
    mov eax, 0x9F92ED67
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x4B
    mov ebx, 0xEE3F9B3D
    mov edx, 0x23502C12
    mov ebp, 0x71AD765A
    mov eax, 0x9F92ED3D
    mov ecx, 0xEE3F9B1A
    bsf ebx, [esi]
    shrd dx, bx, 13
    call show
    mov eax, 0x54DFE78D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4E
    mov ebx, 0xFCD9194A
    mov edx, 0x3ECF7893
    mov ebp, 0xA806DEC7
    mov eax, 0x54DFC757
    mov ecx, 0xFCD91909
    bsf ebx, [esi]
    shl ebx, 1
    call show
    mov eax, 0x0A2CE1B3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x51
    mov ebx, 0x0B729756
    mov edx, 0x5A4EC50D
    mov ebp, 0x015E36E5
    mov eax, 0x0A2CA169
    mov ecx, 0x0B729718
    bsf ebx, [esi]
    sar bx, 3
    call show
    mov eax, 0xBF796BD9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x54
    mov ebx, 0xF40C1562
    mov edx, 0x6BCE1187
    mov ebp, 0x4B756EBB
    mov eax, 0xBF797B03
    mov ecx, 0xF40C1507
    bsf ebx, [esi]
    ror ebx, cl
    call show
    mov eax, 0x74C665FF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x57
    mov ebx, 0x02A5936F
    mov edx, 0x874D5E08
    mov ebp, 0x7663C690
    mov eax, 0x74C65525
    mov ecx, 0x02A59316
    bsf ebx, [esi]
    btc ebx, 5
    call show
    mov eax, 0x2A136025
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x5A
    mov ebx, 0x113F117B
    mov edx, 0xA2CCAA82
    mov ebp, 0x3B2C215E
    mov eax, 0x2A13307F
    mov ecx, 0x113F1105
    bsf ebx, [esi]
    bsf edx, ebx
    call show
    mov eax, 0xDF606A4B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x5D
    mov ebx, 0xF9D88F87
    mov edx, 0xB44BF6FC
    mov ebp, 0x26B885CC
    mov eax, 0xDF600A11
    mov ecx, 0xF9D88F14
    bsf ebx, [esi]
    sar bl, 3
    call show
    mov eax, 0x94ACE471
    call setm
    mov eax, 0x94ACE471
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x60
    mov ebx, 0x08720D94
    mov edx, 0xCFCB437D
    mov ebp, 0x9CDEE9E5
    mov eax, 0x94ACE42B
    mov ecx, 0x08720D03
    bsf ebx, [esi]
    xadd edx, ebx
    call show
    mov eax, 0x49F9EE97
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x63
    mov ebx, 0x170B8BA0
    mov edx, 0xEB4A8FF7
    mov ebp, 0x5EF23537
    mov eax, 0x49F9BE4D
    mov ecx, 0x170B8B12
    bsf ebx, [esi]
    setc bl
    call show
    mov eax, 0xFF46E8BD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x66
    mov ebx, 0xFFA509AD
    mov edx, 0xFCC9DC78
    mov ebp, 0x00E39110
    mov eax, 0xFF469867
    mov ecx, 0xFFA50901
    bsf ebx, [esi]
    mul ebx
    call show
    mov eax, 0xB49362E3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x69
    mov ebx, 0x0E3E87B9
    mov edx, 0x184928F2
    mov ebp, 0xBAADF55A
    mov eax, 0xB4937239
    mov ecx, 0x0E3E8710
    bsf ebx, [esi]
    not bh
    call show
    mov eax, 0x69E06D09
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x6C
    mov ebx, 0x1CD805C5
    mov edx, 0x33C8756C
    mov ebp, 0x753848CC
    mov eax, 0x69E04D53
    mov ecx, 0x1CD8051F
    mov ebx, cr2
    shld ebx, edx, 5
    call show
    mov eax, 0x1F2D672F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x6F
    mov ebx, 0x2B7183D2
    mov edx, 0x4F47C1ED
    mov ebp, 0x345CA4FD
    mov eax, 0x1F2D2775
    mov ecx, 0x2B71830E
    mov ebx, cr2
    shrd ebx, edx, 3
    call show
    mov eax, 0xD47A6155
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x72
    mov ebx, 0x140B01DE
    mov edx, 0x60C70E67
    mov ebp, 0xC071008B
    mov eax, 0xD47A010F
    mov ecx, 0x140B011D
    mov ebx, cr2
    shld edx, ebx, cl
    call show
    mov eax, 0x89C6EB7B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x75
    mov ebx, 0x22A47FEA
    mov edx, 0x7C465AE1
    mov ebp, 0xAB62A491
    mov eax, 0x89C6DB21
    mov ecx, 0x22A47F0C
    mov ebx, cr2
    shl ebx, 4
    call show
    mov eax, 0x3F13B5A1
    call setm
    mov eax, 0x3F13E5A1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x78
    mov ebx, 0x313DFDF7
    mov edx, 0x97C5A762
    mov ebp, 0x0E2E4856
    mov eax, 0x3F13B57B
    mov ecx, 0x313DFD1B
    mov ebx, cr2
    rcr bx, 1
    call show
    mov eax, 0xF460EFC7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x7B
    mov ebx, 0x19D77C03
    mov edx, 0xA944F3DC
    mov ebp, 0xEDB7F3C4
    mov eax, 0xF4608F1D
    mov ecx, 0x19D77C0A
    mov ebx, cr2
    bt ebx, edx
    call show
    mov eax, 0xA9AD69ED
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7E
    mov ebx, 0x2870FA0F
    mov edx, 0xC4C44056
    mov ebp, 0x81DD93E2
    mov eax, 0xA9AD6937
    mov ecx, 0x2870FA19
    mov ebx, cr2
    btr dx, bx
    call show
    mov eax, 0x5EFA6413
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x81
    mov ebx, 0x370A781C
    mov edx, 0xE0438CD7
    mov ebp, 0x69F03C0F
    mov eax, 0x5EFA4449
    mov ecx, 0x370A7808
    mov ebx, cr2
    bsr edx, ebx
    call show
    mov eax, 0x14476E39
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x84
    mov ebx, 0x45A3F628
    mov edx, 0xFBC2D951
    mov ebp, 0x51E4E811
    mov eax, 0x14471E63
    mov ecx, 0x45A3F617
    mov ebx, cr2
    ror bh, 4
    call show
    mov eax, 0xC993E85F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x87
    mov ebx, 0x2E3D7434
    mov edx, 0x0D4225CB
    mov ebp, 0xE7AE8C6B
    mov eax, 0xC993F805
    mov ecx, 0x2E3D7406
    mov ebx, cr2
    xadd bl, dl
    call show
    mov eax, 0x7EE0E285
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8A
    mov ebx, 0x3CD6F241
    mov edx, 0x28C1724C
    mov ebp, 0x423620C4
    mov eax, 0x7EE0D25F
    mov ecx, 0x3CD6F215
    mov ebx, cr2
    movsx edx, bl
    call show
    mov eax, 0x342DECAB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x8D
    mov ebx, 0x4B70704D
    mov edx, 0x4440BEC6
    mov ebp, 0x7F5DDCE6
    mov eax, 0x342DAC71
    mov ecx, 0x4B707004
    mov ebx, cr2
    neg bx
    call show
    mov eax, 0xE97A86D1
    call setm
    mov eax, 0xE97AE6D1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x90
    mov ebx, 0x3409EE5A
    mov edx, 0x55C00B47
    mov ebp, 0xDD73688B
    mov eax, 0xE97A860B
    mov ecx, 0x3409EE13
    mov ebx, cr2
    xchg ebx, edx
    call show
    mov eax, 0x9EC760F7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x93
    mov ebx, 0x42A36C66
    mov edx, 0x713F57C1
    mov ebp, 0xDC640C91
    mov eax, 0x9EC7602D
    mov ecx, 0x42A36C02
    mov eax, [0x22FFE]
    shld edx, eax, 20
    call show
    mov eax, 0x54146B1D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x96
    mov ebx, 0x513CEA72
    mov edx, 0x8CBEA43B
    mov ebp, 0x0528D16F
    mov eax, 0x54143B47
    mov ecx, 0x513CEA11
    mov eax, [0x22FFE]
    shld dx, ax, 5
    call show
    mov eax, 0x09616543
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x99
    mov ebx, 0x5FD6687F
    mov edx, 0xA83DF0BC
    mov ebp, 0x56B77D3C
    mov eax, 0x09611519
    mov ecx, 0x5FD66800
    mov eax, [0x22FFE]
    shrd eax, edx, cl
    call show
    mov eax, 0xBEADEF69
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x9C
    mov ebx, 0x486FE68B
    mov edx, 0xB9BD3D36
    mov ebp, 0xF6C209E2
    mov eax, 0xBEADEF33
    mov ecx, 0x486FE60F
    mov eax, [0x22FFE]
    shr eax, cl
    call show
    mov eax, 0x73FAE98F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x9F
    mov ebx, 0x57096497
    mov edx, 0xD53C89B0
    mov ebp, 0x24F3AD18
    mov eax, 0x73FAC955
    mov ecx, 0x5709641E
    mov eax, [0x22FFE]
    rcl eax, 3
    call show
    mov eax, 0x2947E3B5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xA2
    mov ebx, 0x65A2E2A4
    mov edx, 0xF0BBD631
    mov ebp, 0x4CE54111
    mov eax, 0x2947A36F
    mov ecx, 0x65A2E20D
    mov eax, [0x22FFE]
    bts edx, eax
    call show
    mov eax, 0xDE946DDB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA5
    mov ebx, 0x4E3C60B0
    mov edx, 0x023B22AB
    mov ebp, 0x90A81D6B
    mov eax, 0xDE947D01
    mov ecx, 0x4E3C601C
    mov eax, [0x22FFE]
    bswap eax
    call show
    mov eax, 0x93E15801
    call setm
    mov eax, 0x93E16801
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA8
    mov ebx, 0x5CD5DEBC
    mov edx, 0x1DBA6F25
    mov ebp, 0xCF3486BD
    mov eax, 0x93E1585B
    mov ecx, 0x5CD5DE0B
    mov eax, [0x22FFE]
    rol al, 1
    call show
    mov eax, 0x492E6227
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xAB
    mov ebx, 0x6B6F5CC9
    mov edx, 0x3939BBA6
    mov ebp, 0x22416EEE
    mov eax, 0x492E327D
    mov ecx, 0x6B6F5C1A
    mov eax, [0x22FFE]
    shr ah, cl
    call show
    mov eax, 0xFE7B6C4D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xAE
    mov ebx, 0x5408DAD5
    mov edx, 0x4AB90820
    mov ebp, 0xAA73D698
    mov eax, 0xFE7B0C17
    mov ecx, 0x5408DA09
    mov eax, [0x22FFE]
    cmpxchg edx, eax
    call show
    mov eax, 0xB3C7E673
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xB1
    mov ebx, 0x62A258E2
    mov edx, 0x663854A1
    mov ebp, 0xD165BE91
    mov eax, 0xB3C7E629
    mov ecx, 0x62A25818
    mov eax, [0x22FFE]
    movzx edx, ax
    call show
    mov eax, 0x6914E099
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB4
    mov ebx, 0x713BD6EE
    mov edx, 0x81B7A11B
    mov ebp, 0x182F1677
    mov eax, 0x6914C043
    mov ecx, 0x713BD607
    mov eax, [0x22FFE]
    test eax, edx
    call show
    mov eax, 0x1E61EABF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB7
    mov ebx, 0x7FD554FA
    mov edx, 0x9D36ED95
    mov ebp, 0x61B4CE45
    mov eax, 0x1E619A65
    mov ecx, 0x7FD55416
    mov eax, [0x22FFE]
    xchg al, ah
    call show
    mov eax, 0xD3AE64E5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xBA
    mov ebx, 0x686ED307
    mov edx, 0xAEB63A16
    mov ebp, 0xBBC0A7E2
    mov eax, 0xD3AE743F
    mov ecx, 0x686ED305
    imul ebp, [esi], 7
    shrd edx, ebp, 9
    call show
    mov eax, 0x88FB6F0B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xBD
    mov ebx, 0x77085113
    mov edx, 0xCA358690
    mov ebp, 0xFFF31E18
    mov eax, 0x88FB4F51
    mov ecx, 0x77085114
    imul ebp, [esi], 7
    shrd dx, bp, 13
    call show
    mov eax, 0x3E482931
    call setm
    mov eax, 0x3E486931
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xC0
    mov ebx, 0x85A1CF1F
    mov edx, 0xE5B4D30A
    mov ebp, 0xBBE9E62E
    mov eax, 0x3E48296B
    mov ecx, 0x85A1CF03
    imul ebp, [esi], 7
    shl ebp, 1
    call show
    mov eax, 0xF3956357
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xC3
    mov ebx, 0x6E3B4D2C
    mov edx, 0xF7341F8B
    mov ebp, 0x9DAE4E7B
    mov eax, 0xF395030D
    mov ecx, 0x6E3B4D12
    imul ebp, [esi], 7
    sar bp, 3
    call show
    mov eax, 0xA8E1ED7D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC6
    mov ebx, 0x7CD4CB38
    mov edx, 0x12B36C05
    mov ebp, 0xD4351645
    mov eax, 0xA8E1DD27
    mov ecx, 0x7CD4CB01
    imul ebp, [esi], 7
    ror ebp, cl
    call show
    mov eax, 0x5E2EE7A3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xC9
    mov ebx, 0x8B6E4944
    mov edx, 0x2E32B87F
    mov ebp, 0xD540FEE7
    mov eax, 0x5E2EB779
    mov ecx, 0x8B6E4910
    imul ebp, [esi], 7
    btc ebp, 5
    call show
    mov eax, 0x137BE1C9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xCC
    mov ebx, 0x9A07C751
    mov edx, 0x49B20500
    mov ebp, 0x897C5698
    mov eax, 0x137B9113
    mov ecx, 0x9A07C71F
    imul ebp, [esi], 7
    bsf edx, ebp
    call show
    mov eax, 0xC8C86BEF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xCF
    mov ebx, 0x82A1455D
    mov edx, 0x5B31517A
    mov ebp, 0x4A692EB2
    mov eax, 0xC8C86B35
    mov ecx, 0x82A1450E
    imul ebp, [esi], 7
    cmpxchg edx, ebp
    call show
    mov eax, 0x7E156615
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xD2
    mov ebx, 0x913AC369
    mov edx, 0x76B09DF4
    mov ebp, 0xEF2F857C
    mov eax, 0x7E15464F
    mov ecx, 0x913AC31D
    imul ebp, [esi], 7
    neg bp
    call show
    mov eax, 0x3362603B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xD5
    mov ebx, 0x9FD44176
    mov edx, 0x922FEA75
    mov ebp, 0xACB6614D
    mov eax, 0x33622061
    mov ecx, 0x9FD4410C
    les ebx, [0x22820]
    shld ebx, edx, 5
    call show
    mov eax, 0xE8AEFA61
    call setm
    mov eax, 0xE8AEEA61
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xD8
    mov ebx, 0x886DBF82
    mov edx, 0xA3AF36EF
    mov ebp, 0x60C345E3
    mov eax, 0xE8AEFA3B
    mov ecx, 0x886DBF1B
    les ebx, [0x22820]
    shrd ebx, edx, 3
    call show
    mov eax, 0x9DFBE487
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xDB
    mov ebx, 0x97073D8F
    mov edx, 0xBF2E8370
    mov ebp, 0x0AFCE908
    mov eax, 0x9DFBD45D
    mov ecx, 0x97073D0A
    les ebx, [0x22820]
    shld edx, ebx, cl
    call show
    mov eax, 0x5348EEAD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xDE
    mov ebx, 0xA5A0BB9B
    mov edx, 0xDAADCFEA
    mov ebp, 0xF6E81536
    mov eax, 0x5348AE77
    mov ecx, 0xA5A0BB19
    les ebx, [0x22820]
    shl ebx, 4
    call show
    mov eax, 0x0895E8D3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xE1
    mov ebx, 0xB43A39A7
    mov edx, 0xF62D1C64
    mov ebp, 0xBCAFB174
    mov eax, 0x08958809
    mov ecx, 0xB43A3908
    les ebx, [0x22820]
    rcr bx, 1
    call show
    mov eax, 0xBDE262F9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE4
    mov ebx, 0x9CD3B7B4
    mov edx, 0x07AC68E5
    mov ebp, 0x2131D54D
    mov eax, 0xBDE26223
    mov ecx, 0x9CD3B717
    les ebx, [0x22820]
    bt ebx, edx
    call show
    mov eax, 0x732F6D1F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xE7
    mov ebx, 0xAB6D35C0
    mov edx, 0x232BB55F
    mov ebp, 0xD84208DF
    mov eax, 0x732F3D45
    mov ecx, 0xAB6D3506
    les ebx, [0x22820]
    btr dx, bx
    call show
    mov eax, 0x287C6745
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xEA
    mov ebx, 0xBA06B3CC
    mov edx, 0x3EAB01D9
    mov ebp, 0x927AA489
    mov eax, 0x287C171F
    mov ecx, 0xBA06B315
    les ebx, [0x22820]
    bsr edx, ebx
    call show
    mov eax, 0xDDC8E16B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xED
    mov ebx, 0xA2A031D9
    mov edx, 0x502A4E5A
    mov ebp, 0x7F68C0B2
    mov eax, 0xDDC8F131
    mov ecx, 0xA2A03104
    les ebx, [0x22820]
    ror bh, 4
    call show
    mov eax, 0x9315CB91
    call setm
    mov eax, 0x9315EB91
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xF0
    mov ebx, 0xB139AFE5
    mov edx, 0x6BA99AD4
    mov ebp, 0x222C6474
    mov eax, 0x9315CB4B
    mov ecx, 0xB139AF13
    les ebx, [0x22820]
    xadd bl, dl
    call show
    mov eax, 0x4862E5B7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xF3
    mov ebx, 0xBFD32DF1
    mov edx, 0x8728E74E
    mov ebp, 0xF7B18846
    mov eax, 0x4862A56D
    mov ecx, 0xBFD32D02
    les ebx, [0x22820]
    movsx edx, bl
    call show
    mov eax, 0xFDAF6FDD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xF6
    mov ebx, 0xA86CABFE
    mov edx, 0x98A833CF
    mov ebp, 0x55C3D423
    mov eax, 0xFDAF7F07
    mov ecx, 0xA86CAB11
    les ebx, [0x22820]
    neg bx
    call show
    mov eax, 0xB2FC6A03
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xF9
    mov ebx, 0xB7062A0A
    mov edx, 0xB4278049
    mov ebp, 0x05FA7009
    mov eax, 0xB2FC5A59
    mov ecx, 0xB7062A00
    les ebx, [0x22820]
    xchg ebx, edx
    call show
    mov eax, 0x68496429
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xFC
    mov ebx, 0xC59FA817
    mov edx, 0xCFA6CCCA
    mov ebp, 0xADD69C3E
    mov eax, 0x68493473
    mov ecx, 0xC59FA80F
    mov ebp, dr3
    shld edx, ebp, 20
    call show
    mov eax, 0x1D966E4F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xFF
    mov ebx, 0xD4392623
    mov edx, 0xEB261944
    mov ebp, 0xC9AF286C
    mov eax, 0x1D960E15
    mov ecx, 0xD439261E
    mov ebp, dr3
    shld dx, bp, 5
    call show
    mov eax, 0xD2E2E875
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x2
    mov ebx, 0xBCD2A42F
    mov edx, 0xFCA565BE
    mov ebp, 0x6E304C5A
    mov eax, 0xD2E2E82F
    mov ecx, 0xBCD2A40D
    mov ebp, dr3
    shrd ebp, edx, cl
    call show
    mov eax, 0x882FE29B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x5
    mov ebx, 0xCB6C223C
    mov edx, 0x1824B23F
    mov ebp, 0x4343E0A7
    mov eax, 0x882FC241
    mov ecx, 0xCB6C221C
    mov ebp, dr3
    shr ebp, cl
    call show
    mov eax, 0x3D7C9CC1
    call setm
    mov eax, 0x3D7CECC1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x8
    mov ebx, 0xDA05A048
    mov edx, 0x33A3FEB9
    mov ebp, 0xE7793C89
    mov eax, 0x3D7C9C1B
    mov ecx, 0xDA05A00B
    mov ebp, dr3
    rcl ebp, 3
    call show
    mov eax, 0xF2C966E7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB
    mov ebx, 0xC29F1E54
    mov edx, 0x45234B33
    mov ebp, 0x305668B3
    mov eax, 0xF2C9763D
    mov ecx, 0xC29F1E1A
    mov ebp, dr3
    bts edx, ebp
    call show
    mov eax, 0xA816610D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xE
    mov ebx, 0xD1389C61
    mov edx, 0x60A297B4
    mov ebp, 0x792ECD6C
    mov eax, 0xA8165157
    mov ecx, 0xD1389C09
    mov ebp, dr3
    bswap ebp
    call show
    mov eax, 0x5D636B33
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x11
    mov ebx, 0xDFD21A6D
    mov edx, 0x7C21E42E
    mov ebp, 0x82B1315E
    mov eax, 0x5D632B69
    mov ecx, 0xDFD21A18
    mov ebp, dr3
    xadd edx, ebp
    call show
    mov eax, 0x12B06559
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x14
    mov ebx, 0xEE6B9879
    mov edx, 0x97A130A8
    mov ebp, 0xFCDB9D20
    mov eax, 0x12B00503
    mov ecx, 0xEE6B9807
    mov ebp, dr3
    mul ebp
    call show
    mov eax, 0xC7FCEF7F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x17
    mov ebx, 0xD7051686
    mov edx, 0xA9207D29
    mov ebp, 0x10F9C9F9
    mov eax, 0xC7FCDF25
    mov ecx, 0xD7051616
    mov ebp, dr3
    xchg ebp, edx
    call show
    mov eax, 0x7D49E9A5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x1A
    mov ebx, 0xE59E9492
    mov edx, 0xC49FC9A3
    mov ebp, 0x98D72D37
    mov eax, 0x7D49B97F
    mov ecx, 0xE59E9405
    cwde
    shrd edx, eax, 9
    call show
    mov eax, 0x3296E3CB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x1D
    mov ebx, 0xF438129E
    mov edx, 0xE01F161D
    mov ebp, 0xC6AE8155
    mov eax, 0x32969311
    mov ecx, 0xF4381214
    cwde
    shrd dx, ax, 13
    call show
    mov eax, 0xE7E36DF1
    call setm
    mov eax, 0xE7E36DF1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x20
    mov ebx, 0xDCD190AB
    mov edx, 0xF19E629E
    mov ebp, 0x3B32FD5A
    mov eax, 0xE7E36D2B
    mov ecx, 0xDCD19003
    cwde
    shl eax, 1
    call show
    mov eax, 0x9D306817
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x23
    mov ebx, 0xEB6B0EB7
    mov edx, 0x0D1DAF18
    mov ebp, 0x765B46A0
    mov eax, 0x9D30484D
    mov ecx, 0xEB6B0E12
    cwde
    sar ax, 3
    call show
    mov eax, 0x527D623D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x26
    mov ebx, 0xFA048CC4
    mov edx, 0x289CFB99
    mov ebp, 0xA879AEF9
    mov eax, 0x527D2267
    mov ecx, 0xFA048C01
    cwde
    ror eax, cl
    call show
    mov eax, 0x07C9EC63
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x29
    mov ebx, 0x089E0AD0
    mov edx, 0x441C4813
    mov ebp, 0x0F57F6B3
    mov eax, 0x07C9FC39
    mov ecx, 0x089E0A10
    cwde
    btc eax, 5
    call show
    mov eax, 0xBD16E689
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x2C
    mov ebx, 0xF13788DC
    mov edx, 0x559B948D
    mov ebp, 0x4C215E55
    mov eax, 0xBD16D653
    mov ecx, 0xF137881F
    cwde
    bsf edx, eax
    call show
    mov eax, 0x7263E0AF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x2F
    mov ebx, 0xFFD106E9
    mov edx, 0x711AE10E
    mov ebp, 0x8DB2B646
    mov eax, 0x7263B075
    mov ecx, 0xFFD1060E
    cwde
    sar al, 3
    call show
    mov eax, 0x27B0EAD5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x32
    mov ebx, 0x0E6A84F5
    mov edx, 0x8C9A2D88
    mov ebp, 0x29DA0E20
    mov eax, 0x27B08A0F
    mov ecx, 0x0E6A841D
    cwde
    xadd edx, eax
    call show
    mov eax, 0xDCFD64FB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x35
    mov ebx, 0xF7040301
    mov edx, 0x9E197A02
    mov ebp, 0x2BF967FA
    mov eax, 0xDCFD6421
    mov ecx, 0xF704030C
    cwde
    setc al
    call show
    mov eax, 0x924A3F21
    call setm
    mov eax, 0x924A6F21
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x38
    mov ebx, 0x059D810E
    mov edx, 0xB998C683
    mov ebp, 0x97D7BE2F
    mov eax, 0x924A3F7B
    mov ecx, 0x059D811B
    cwde
    mul eax
    call show
    mov eax, 0x47976947
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x3B
    mov ebx, 0x1436FF1A
    mov edx, 0xD51812FD
    mov ebp, 0x53A1E65D
    mov eax, 0x4797191D
    mov ecx, 0x1436FF0A
    cwde
    not ah
    call show
    mov eax, 0xFCE3E36D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x3E
    mov ebx, 0xFCD07D26
    mov edx, 0xE6975F77
    mov ebp, 0x00338E4B
    mov eax, 0xFCE3F337
    mov ecx, 0xFCD07D19
    lea ebx, [esi + edi*2 + 5]
    shld ebx, edx, 5
    call show
    mov eax, 0xB230ED93
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x41
    mov ebx, 0x0B69FB33
    mov edx, 0x0216ABF8
    mov ebp, 0xB95936A0
    mov eax, 0xB230CD49
    mov ecx, 0x0B69FB08
    lea ebx, [esi + edi*2 + 5]
    shrd ebx, edx, 3
    call show
    mov eax, 0x677DE7B9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x44
    mov ebx, 0x1A03793F
    mov edx, 0x1D95F872
    mov ebp, 0x7D7EDE86
    mov eax, 0x677DA763
    mov ecx, 0x1A037917
    lea ebx, [esi + edi*2 + 5]
    shld edx, ebx, cl
    call show
    mov eax, 0x1CCAE1DF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x47
    mov ebx, 0x289CF74B
    mov edx, 0x391544EC
    mov ebp, 0x34567694
    mov eax, 0x1CCA8105
    mov ecx, 0x289CF706
    lea ebx, [esi + edi*2 + 5]
    shl ebx, 4
    call show
    mov eax, 0xD2176C05
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x4A
    mov ebx, 0x11367558
    mov edx, 0x4A94916D
    mov ebp, 0xC321295D
    mov eax, 0xD2175C5F
    mov ecx, 0x11367515
    lea ebx, [esi + edi*2 + 5]
    rcr bx, 1
    call show
    mov eax, 0x8764662B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x4D
    mov ebx, 0x1FCFF364
    mov edx, 0x6613DDE7
    mov ebp, 0x98ABC54F
    mov eax, 0x87643671
    mov ecx, 0x1FCFF304
    lea ebx, [esi + edi*2 + 5]
    bt ebx, edx
    call show
    mov eax, 0x3CB11051
    call setm
    mov eax, 0x3CB16051
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x50
    mov ebx, 0x2E697171
    mov edx, 0x81932A68
    mov ebp, 0x12D86120
    mov eax, 0x3CB1100B
    mov ecx, 0x2E697113
    lea ebx, [esi + edi*2 + 5]
    btr dx, bx
    call show
    mov eax, 0xF1FDEA77
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x53
    mov ebx, 0x1702EF7D
    mov edx, 0x931276E2
    mov ebp, 0xE6FF050A
    mov eax, 0xF1FDEA2D
    mov ecx, 0x1702EF02
    lea ebx, [esi + edi*2 + 5]
    bsr edx, ebx
    call show
    mov eax, 0xA74AE49D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x56
    mov ebx, 0x259C6D89
    mov edx, 0xAE91C35C
    mov ebp, 0x82D6A914
    mov eax, 0xA74AC447
    mov ecx, 0x259C6D11
    lea ebx, [esi + edi*2 + 5]
    ror bh, 4
    call show
    mov eax, 0x5C97EEC3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x59
    mov ebx, 0x3435EB96
    mov edx, 0xCA110FDD
    mov ebp, 0x68A27555
    mov eax, 0x5C979E19
    mov ecx, 0x3435EB00
    lea ebx, [esi + edi*2 + 5]
    xadd bl, dl
    call show
    mov eax, 0x11E468E9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x5C
    mov ebx, 0x42CF69A2
    mov edx, 0xE5905C57
    mov ebp, 0x532B114B
    mov eax, 0x11E47833
    mov ecx, 0x42CF690F
    lea ebx, [esi + edi*2 + 5]
    movsx edx, bl
    call show
    mov eax, 0xC731630F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x5F
    mov ebx, 0x2B68E7AE
    mov edx, 0xF70FA8D1
    mov ebp, 0xEC59B4A1
    mov eax, 0xC7315355
    mov ecx, 0x2B68E71E
    lea ebx, [esi + edi*2 + 5]
    neg bx
    call show
    mov eax, 0x7C7E6D35
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x62
    mov ebx, 0x3A0265BB
    mov edx, 0x128EF552
    mov ebp, 0x467C488E
    mov eax, 0x7C7E2D6F
    mov ecx, 0x3A02650D
    lea ebx, [esi + edi*2 + 5]
    xchg ebx, edx
    call show
    mov eax, 0x31CB675B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x65
    mov ebx, 0x489BE3C7
    mov edx, 0x2E0E41CC
    mov ebp, 0x7950E49C
    mov eax, 0x31CB0701
    mov ecx, 0x489BE31C
    pop cx
    shr dl, cl
    call show
    mov eax, 0xE717E181
    call setm
    mov eax, 0xE717E181
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x68
    mov ebx, 0x313561D3
    mov edx, 0x3F8D8E46
    mov ebp, 0xD6228052
    mov eax, 0xE717E15B
    mov ecx, 0x3135610B
    pop cx
    shrd ebx, edx, cl
    call show
    mov eax, 0x9C64EBA7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x6B
    mov ebx, 0x3FCEDFE0
    mov edx, 0x5B0CDAC7
    mov ebp, 0xA3AA6447
    mov eax, 0x9C64BB7D
    mov ecx, 0x3FCEDF1A
    pop cx
    rcr bl, cl
    call show
    mov eax, 0x51B1E5CD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x6E
    mov ebx, 0x4E685DEC
    mov edx, 0x768C2741
    mov ebp, 0x1FD9C821
    mov eax, 0x51B19517
    mov ecx, 0x4E685D09
    pop cx
    shld ecx, edx, cl
    call show
    mov eax, 0x06FE6FF3
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x71
    mov ebx, 0x5D01DBF9
    mov edx, 0x920B73C2
    mov ebp, 0x5BFFB40A
    mov eax, 0x06FE6F29
    mov ecx, 0x5D01DB18
    pop ecx
    shr dl, cl
    call show
    mov eax, 0xBC4B6A19
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x74
    mov ebx, 0x459B5A05
    mov edx, 0xA38AC03C
    mov ebp, 0xF9D0101C
    mov eax, 0xBC4B4A43
    mov ecx, 0x459B5A07
    pop ecx
    shrd ebx, edx, cl
    call show
    mov eax, 0x7198643F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x77
    mov ebx, 0x5434D811
    mov edx, 0xBF0A0CB6
    mov ebp, 0x25ACFC2E
    mov eax, 0x71982465
    mov ecx, 0x5434D816
    pop ecx
    rcr bl, cl
    call show
    mov eax, 0x26E4EE65
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x7A
    mov ebx, 0x62CE561E
    mov edx, 0xDA895937
    mov ebp, 0x442AA87B
    mov eax, 0x26E4FE3F
    mov ecx, 0x62CE5605
    pop ecx
    shld ecx, edx, cl
    call show
    mov eax, 0xDC31E88B
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x7D
    mov ebx, 0x4B67D42A
    mov edx, 0xEC08A5B1
    mov ebp, 0x97560CA1
    mov eax, 0xDC31D851
    mov ecx, 0x4B67D414
    mov ecx, [0x22FFE]
    shr dl, cl
    call show
    mov eax, 0x917EB2B1
    call setm
    mov eax, 0x917EE2B1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x80
    mov ebx, 0x5A015236
    mov edx, 0x0787F22B
    mov ebp, 0xCB7FE087
    mov eax, 0x917EB26B
    mov ecx, 0x5A015203
    mov ecx, [0x22FFE]
    shrd ebx, edx, cl
    call show
    mov eax, 0x46CBECD7
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x83
    mov ebx, 0x689AD043
    mov edx, 0x23073EAC
    mov ebp, 0x2E515C94
    mov eax, 0x46CB8C0D
    mov ecx, 0x689AD012
    mov ecx, [0x22FFE]
    rcr bl, cl
    call show
    mov eax, 0xFC1866FD
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x86
    mov ebx, 0x51344E4F
    mov edx, 0x34868B26
    mov ebp, 0xAD2C28B2
    mov eax, 0xFC186627
    mov ecx, 0x51344E01
    mov ecx, [0x22FFE]
    shld ecx, edx, cl
    call show
    mov eax, 0xB1656123
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x89
    mov ebx, 0x5FCDCC5B
    mov edx, 0x5005D7A0
    mov ebp, 0xEEA88D78
    mov eax, 0xB1654179
    mov ecx, 0x5FCDCC10
    mov cx, [0x22FFF]
    shr dl, cl
    call show
    mov eax, 0x66B26B49
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0x8C
    mov ebx, 0x6E674A68
    mov edx, 0x6B852421
    mov ebp, 0x08D55121
    mov eax, 0x66B21B13
    mov ecx, 0x6E674A1F
    mov cx, [0x22FFF]
    shrd ebx, edx, cl
    call show
    mov eax, 0x1BFEE56F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0x8F
    mov ebx, 0x7D00C874
    mov edx, 0x8704709B
    mov ebp, 0x66FE3D1B
    mov eax, 0x1BFEF535
    mov ecx, 0x7D00C80E
    mov cx, [0x22FFF]
    rcr bl, cl
    call show
    mov eax, 0xD14BEF95
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0x92
    mov ebx, 0x659A4680
    mov edx, 0x9883BD15
    mov ebp, 0xB4D18915
    mov eax, 0xD14BCF4F
    mov ecx, 0x659A461D
    mov cx, [0x22FFF]
    shld ecx, edx, cl
    call show
    mov eax, 0x8698E9BB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0x95
    mov ebx, 0x7433C48D
    mov edx, 0xB4030996
    mov ebp, 0xF2AB6D36
    mov eax, 0x8698A961
    mov ecx, 0x7433C40C
    mov cl, [0x22804]
    shr dl, cl
    call show
    mov eax, 0x3BE583E1
    call setm
    mov eax, 0x3BE5E3E1
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0x98
    mov ebx, 0x82CD4299
    mov edx, 0xCF825610
    mov ebp, 0xB928C178
    mov eax, 0x3BE5833B
    mov ecx, 0x82CD421B
    mov cl, [0x22804]
    shrd ebx, edx, cl
    call show
    mov eax, 0xF1326E07
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0x9B
    mov ebx, 0x6B66C0A6
    mov edx, 0xE101A291
    mov ebp, 0x9A549EA1
    mov eax, 0xF1325E5D
    mov ecx, 0x6B66C00A
    mov cl, [0x22804]
    rcr bl, cl
    call show
    mov eax, 0xA67F682D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0x9E
    mov ebx, 0x7A003EB2
    mov edx, 0xFC80EF0B
    mov ebp, 0xDC7F069F
    mov eax, 0xA67F3877
    mov ecx, 0x7A003E19
    mov cl, [0x22804]
    shld ecx, edx, cl
    call show
    mov eax, 0x5BCC6253
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xA1
    mov ebx, 0x8899BCBE
    mov edx, 0x18003B85
    mov ebp, 0xD355AEED
    mov eax, 0x5BCC1209
    mov ecx, 0x8899BC08
    mov ch, [0x22805]
    shr dl, cl
    call show
    mov eax, 0x1118EC79
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xA4
    mov ebx, 0x97333ACB
    mov edx, 0x337F8806
    mov ebp, 0x862BD6B2
    mov eax, 0x1118EC23
    mov ecx, 0x97333A17
    mov ch, [0x22805]
    shrd ebx, edx, cl
    call show
    mov eax, 0xC665E69F
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xA7
    mov ebx, 0x7FCCB8D7
    mov edx, 0x44FED480
    mov ebp, 0xB9A97E48
    mov eax, 0xC665C645
    mov ecx, 0x7FCCB806
    mov ch, [0x22805]
    rcr bl, cl
    call show
    mov eax, 0x7BB2E0C5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xAA
    mov ebx, 0x8E6636E3
    mov edx, 0x607E20FA
    mov ebp, 0xF5D49626
    mov eax, 0x7BB2A01F
    mov ecx, 0x8E663615
    mov ch, [0x22805]
    shld ecx, edx, cl
    call show
    mov eax, 0x30FF6AEB
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xAD
    mov ebx, 0x9CFFB4F0
    mov edx, 0x7BFD6D7B
    mov ebp, 0xAC00CE1B
    mov eax, 0x30FF7A31
    mov ecx, 0x9CFFB404
    imul ecx, [esi], 3
    shr dl, cl
    call show
    mov eax, 0xE64C5511
    call setm
    mov eax, 0xE64C6511
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22813
    mov edi, 0xB0
    mov ebx, 0x859932FC
    mov edx, 0x8D7CB9F5
    mov ebp, 0x63D567ED
    mov eax, 0xE64C554B
    mov ecx, 0x85993213
    imul ecx, [esi], 3
    shrd ebx, edx, cl
    call show
    mov eax, 0x9B996F37
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22816
    mov edi, 0xB3
    mov ebx, 0x9432B108
    mov edx, 0xA8FC066F
    mov ebp, 0x0FAB9E3F
    mov eax, 0x9B992F6D
    mov ecx, 0x9432B102
    imul ecx, [esi], 3
    rcr bl, cl
    call show
    mov eax, 0x50E6695D
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22812
    mov edi, 0xB6
    mov ebx, 0xA2CC2F15
    mov edx, 0xC47B52F0
    mov ebp, 0xF22A2648
    mov eax, 0x50E60907
    mov ecx, 0xA2CC2F11
    imul ecx, [esi], 3
    shld ecx, edx, cl
    call show
    mov eax, 0x0632E383
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22815
    mov edi, 0xB9
    mov ebx, 0xB165AD21
    mov edx, 0xDFFA9F6A
    mov ebp, 0xB7574EA2
    mov eax, 0x0632E359
    mov ecx, 0xB165AD00
    bsf ecx, [esi]
    shr dl, cl
    call show
    mov eax, 0xBB7FEDA9
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22811
    mov edi, 0xBC
    mov ebx, 0x99FF2B2E
    mov edx, 0xF179EBEB
    mov ebp, 0x22809687
    mov eax, 0xBB7FBD73
    mov ecx, 0x99FF2B0F
    bsf ecx, [esi]
    shrd ebx, edx, cl
    call show
    mov eax, 0x70CCE7CF
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22814
    mov edi, 0xBF
    mov ebx, 0xA898A93A
    mov edx, 0x0CF93865
    mov ebp, 0xD8543EF5
    mov eax, 0x70CC9715
    mov ecx, 0xA898A91E
    bsf ecx, [esi]
    rcr bl, cl
    call show
    mov eax, 0x261961F5
    mov cr2, eax
    call setm
    push eax
    push eax
    mov esi, 0x22810
    mov edi, 0xC2
    mov ebx, 0xB7322746
    mov edx, 0x287884DF
    mov ebp, 0x912B56B3
    mov eax, 0x2619712F
    mov ecx, 0xB732270D
    bsf ecx, [esi]
    shld ecx, edx, cl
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
