; p2i_eafwd: 900 addresses whose base or index the instruction in front writes (easel, linsel, eafwd). The words demanded are a real Intel processor's
; (i5, /dev/kvm).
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
; lv12_a1 (lv12_gena.py 1 s 900): an address whose base or index the instruction in front of it writes
    jmp near lbody
align 8
gn: dq 0
    DESC CODE_BASE, 0xFFFFF, 0x9B, 0xC
    DESC 0, 0xFFFFF, 0x93, 0xC
    DESC 0x48000, 0xFFFF, 0x93, 0x0
gne:
gnd: dw gne - gn - 1
    dd CODE_BASE + gn
lcells:
    dd 0x7D4BE34, 0xCDAACA30, 0xD129A918, 0x20D57497, 0x60BE4472, 0x54CDF362, 0x58D9431F, 0x3E2E7C5
    dd 0x744BF, 0x85377F13, 0xD62547BC, 0x16D35F66, 0xC918685E, 0x72508C39, 0xCB51CDBF, 0x9A29396E
    dd 0x1D0EFDC8, 0xD24C91C6, 0xB832A060, 0x3311F9A5, 0xE3681AC5, 0x562D301, 0x293E4D7F, 0x96C5853F
    dd 0x7A712858, 0x69D8242A, 0xEEEF2BB9, 0xC4A6716A, 0x9E25E7F5, 0x5E192009, 0x734E2025, 0x3BAF689A
    dd 0x6C6CD813, 0xBF37B1D6, 0xB65DB605, 0x8718F787, 0x3D2F2308, 0xE24097B0, 0xB137C394, 0x51F9E53C
    dd 0x43549, 0x63BB3D11, 0x407E0, 0x7DC865C1, 0x69120137, 0xFA4DFAD, 0xDBEADBC3, 0x55470
    dd 0x6C7FF, 0x17A26613, 0x10053DD5, 0xED94777D, 0xC105EF49, 0xE713ED71, 0x48EEB435, 0x99FE4A6
    dd 0xC8029C2E, 0x4CC82, 0x51F0532B, 0xBC9BE454, 0x1E8E8C4A, 0x30C44E4A, 0xCB076E22, 0xA53A0AFB
    dd 0xD275509A, 0xE22EBCFD, 0xFA9B050C, 0xA596A6E5, 0x8D6EB803, 0x3537232B, 0x136AF8D6, 0x39507654
    dd 0x28318533, 0xD6666CE0, 0xC8F912E4, 0xC68EE7F5, 0x92E414D0, 0x4C4F06, 0x44DBCCB9, 0x9E025F49
    dd 0x21C7BBA7, 0xF977D830, 0x56F6066D, 0x1379345F, 0xDC653E0F, 0xBCA5633F, 0x510261C9, 0xB01D0EA6
    dd 0x3022D732, 0x99519576, 0x41BC32F3, 0x7C7104A0, 0xBCACF6A7, 0x628F4A41, 0x13CE7577, 0x9F086FC2
    dd 0xF6FB78B4, 0xD9E21C83, 0xBA1A952D, 0x1FF13B5A, 0x346E89A8, 0x4E1145F1, 0xE168F97, 0x561EEBD6
    dd 0xCF9649F6, 0xE3E9E1A8, 0x20434C4B, 0x43BE6C2D, 0xD05B5367, 0x45AED, 0x8934E815, 0x749B3B09
    dd 0xB134A61D, 0x1F661C01, 0x395757B2, 0xE339841F, 0xDB1A5E78, 0x6D9D14DF, 0x2EDB497D, 0xE8F6DDF6
    dd 0xE9FE381C, 0xB851E77B, 0x5E5587, 0x25D9332F, 0x278B3217, 0x1848C5EE, 0xBC45220B, 0x5945FD0E
    dd 0x6A55D391, 0xB1B35F37, 0x7BB7BC37, 0x7D8EE, 0x273AF6DE, 0x9F4535B3, 0x62D041B7, 0x3623A987
    dd 0x47DC995D, 0x268C7C3, 0xC463C81D, 0x1E606749, 0x6BB191A3, 0xAD884438, 0xA5D1901F, 0x12392273
    dd 0x60F1B0C, 0x327B88DF, 0x8C7DC691, 0x2CBD63BD, 0xF8FB2250, 0x915E694E, 0x4E6817AB
lcend:
ltab:
    dd 0x5E394, 0x4EA98, 0x61C48, 0x4BE5C, 0x65B20, 0x608A0, 0x62890, 0x4D268
    dd 0x41CA4, 0x4701C, 0x41830, 0x5C85C, 0x4486C, 0x7D948, 0x672D0, 0x456B4
    dd 0x5A058, 0x79024, 0x50B00, 0x48834, 0x57194, 0x49FC0, 0x49BF8, 0x4FFF8
    dd 0x441F4, 0x5DD8C, 0x407A8, 0x55908, 0x60BE8, 0x5930C, 0x6BF18, 0x67D54
    dd 0x650F8, 0x72A10, 0x79DB4, 0x400D8, 0x7B174, 0x6B6D4, 0x529DC, 0x7A690
    dd 0x5B0BC, 0x44630, 0x4BDE4, 0x53954, 0x54F04, 0x4D938, 0x4C180, 0x52DF4
    dd 0x625F4, 0x7453C, 0x4FB50, 0x6DAA8, 0x42914, 0x73398, 0x75D94, 0x79654
    dd 0x74280, 0x5CEA8, 0x431E4, 0x5DBB8, 0x73F34, 0x4E134, 0x44E3C, 0x5A54C
    dd 0x502CC, 0x768B4, 0x4AAFC, 0x4BDC8, 0x4975C, 0x50608, 0x4D1D0, 0x51D48
    dd 0x73F38, 0x614A8, 0x7185C, 0x500D4, 0x48E5C, 0x66CB4, 0x47080, 0x69E20
    dd 0x5EFB0, 0x6AAE0, 0x51AB0, 0x721B4, 0x71B7C, 0x5BD4C, 0x69228, 0x4E944
    dd 0x7B500, 0x49DFC, 0x49614, 0x57534, 0x48768, 0x52EF4, 0x54B10, 0x52AFC
    dd 0x509EC, 0x742F0, 0x7B158, 0x68DC0, 0x59364, 0x61658, 0x45E30, 0x44370
    dd 0x68CC0, 0x59DAC, 0x7478C, 0x45544, 0x55BD0, 0x4EE6C, 0x50364, 0x4C7EC
    dd 0x74F28, 0x6F418, 0x49AC4, 0x52D78, 0x48908, 0x53294, 0x4E128, 0x509BC
    dd 0x78980, 0x44DE0, 0x55358, 0x43C34, 0x72C80, 0x45B84, 0x7AEDC, 0x53574
    dd 0x53D2C, 0x7D990, 0x4BD10, 0x4C804, 0x737C4, 0x6B63C, 0x78FC0, 0x5A9F0
    dd 0x499A4, 0x7AB08, 0x4D898, 0x49718, 0x4FFC4, 0x48CD8, 0x49604, 0x49574
    dd 0x6CBB4, 0x5365C, 0x7CE50, 0x4AA10, 0x5723C, 0x79B80, 0x7CED4, 0x5C4A0
    dd 0x6D5D4, 0x6C1B8, 0x61744, 0x4F3B4, 0x42D60, 0x565BC, 0x41B68, 0x5E90C
    dd 0x7A50C, 0x4DF60, 0x51088, 0x4E688, 0x4CDE0, 0x5711C, 0x4EF38, 0x56B4C
    dd 0x741BC, 0x5E37C, 0x78B64, 0x599EC, 0x67708, 0x41910, 0x7E234, 0x66720
    dd 0x53B44, 0x53E3C, 0x7E39C, 0x6CD7C, 0x47AB0, 0x7AE98, 0x6BE80, 0x40818
    dd 0x5464C, 0x49B9C, 0x4EB58, 0x54438, 0x52638, 0x56AC0, 0x50830, 0x42558
    dd 0x4CA88, 0x4E370, 0x4502C, 0x77B00, 0x4A32C, 0x78E84, 0x5B5A4, 0x494CC
    dd 0x5B3F4, 0x76FE0, 0x59BE4, 0x41B2C, 0x74080, 0x70C88, 0x4AE78, 0x5DF30
    dd 0x75ED8, 0x4E770, 0x517C0, 0x4A114, 0x4872C, 0x4D2CC, 0x48B30, 0x4EB4C
    dd 0x7284C, 0x67364, 0x76468, 0x6A354, 0x5BEE0, 0x58C8C, 0x4291C, 0x791F8
    dd 0x5FD24, 0x6B26C, 0x42154, 0x631F8, 0x61F80, 0x4C374, 0x792C4, 0x58D30
    dd 0x6783C, 0x50B6C, 0x48A60, 0x49C70, 0x4A36C, 0x4BB94, 0x4D684, 0x74094
    dd 0x4326C, 0x5D454, 0x43F28, 0x4ACA8, 0x6AA10, 0x7E744, 0x4D798, 0x45B1C
    dd 0x56F4C, 0x46124, 0x5D97C, 0x78734, 0x644A0, 0x6938C, 0x73170, 0x40828
    dd 0x4E3D4, 0x4C928, 0x4AA04, 0x55700, 0x4C954, 0x4D57C, 0x51B50, 0x68BF4
    dd 0x65778, 0x7A760, 0x6E364, 0x5DA24, 0x6C1A4, 0x65420, 0x5BC1C, 0x7EE3C
    dd 0x75FC8, 0x52070, 0x56060, 0x52BFC, 0x5FF44, 0x63498, 0x77B30, 0x6C630
    dd 0x60414, 0x4A494, 0x4893C, 0x484D0, 0x4AA40, 0x57708, 0x4EAF8, 0x407E0
    dd 0x4E740, 0x55304, 0x48568, 0x4E4A0, 0x6C780, 0x4CA00, 0x7871C, 0x51B14
    dd 0x59A90, 0x6CF3C, 0x42DC0, 0x4DF88, 0x6723C, 0x5B2D4, 0x50068, 0x4AE08
    dd 0x50328, 0x519CC, 0x4B884, 0x53AC0, 0x4B710, 0x4BC50, 0x4FB24, 0x6B53C
    dd 0x444A4, 0x460E4, 0x6436C, 0x76BC0, 0x50720, 0x59EAC, 0x6C508, 0x62CD0
    dd 0x73024, 0x480C8, 0x76E14, 0x5C288, 0x50F78, 0x6E34C, 0x46160, 0x75778
    dd 0x5D130, 0x49A1C, 0x52764, 0x4E228, 0x4C404, 0x4D030, 0x52040, 0x55470
    dd 0x74B48, 0x6A8BC, 0x5DCE8, 0x5789C, 0x6F864, 0x7EC6C, 0x762C4, 0x44208
    dd 0x76A9C, 0x668A0, 0x40D6C, 0x4932C, 0x65E04, 0x563C8, 0x65880, 0x6A2B0
    dd 0x744DC, 0x4DDA4, 0x4B498, 0x52C6C, 0x4B090, 0x4D278, 0x4E908, 0x4460C
    dd 0x599E8, 0x715C8, 0x48BCC, 0x4C4F4, 0x72DCC, 0x7131C, 0x4F73C, 0x58C9C
    dd 0x5C7D4, 0x6D784, 0x72F9C, 0x7BCE0, 0x7422C, 0x62778, 0x64470, 0x4334C
    dd 0x7D770, 0x57304, 0x56DE0, 0x52F2C, 0x4B2B0, 0x54E2C, 0x4C944, 0x59258
    dd 0x49D64, 0x68CC8, 0x496DC, 0x6976C, 0x4C648, 0x64928, 0x422B4, 0x44AAC
    dd 0x7E68C, 0x60F58, 0x553F0, 0x62E08, 0x64E04, 0x5A350, 0x7BF78, 0x68A1C
    dd 0x74DEC, 0x483E4, 0x486B0, 0x53C28, 0x4BCDC, 0x53218, 0x56BD4, 0x56A9C
    dd 0x57DB0, 0x6A264, 0x7BCB4, 0x46EC8, 0x7B8D8, 0x7A874, 0x468D4, 0x4FDBC
    dd 0x68AC8, 0x49784, 0x478A0, 0x510D0, 0x4E4D4, 0x4F310, 0x4EFD8, 0x4C360
    dd 0x7037C, 0x48BF4, 0x4D5CC, 0x4FC18, 0x4E858, 0x50F74, 0x5419C, 0x43D0C
    dd 0x67AC0, 0x55B44, 0x72ADC, 0x5D92C, 0x7CAA0, 0x6E4DC, 0x6CDD0, 0x7CBBC
    dd 0x70AA8, 0x4AEC0, 0x6E658, 0x41824, 0x4FB08, 0x453D8, 0x41224, 0x74140
    dd 0x7866C, 0x495F8, 0x4802C, 0x4F094, 0x497D4, 0x4CC54, 0x4D0E8, 0x6BEC0
    dd 0x750F0, 0x79CD4, 0x6B758, 0x70078, 0x60044, 0x7BC30, 0x4B630, 0x54C64
    dd 0x53E8C, 0x4A7EC, 0x7CB70, 0x61558, 0x78194, 0x435F8, 0x54A7C, 0x50CA4
    dd 0x79268, 0x4C14C, 0x4FF24, 0x4DD50, 0x4BEC8, 0x4BBAC, 0x4D4E0, 0x7CF04
    dd 0x7E1F4, 0x74EE0, 0x79664, 0x6DF0C, 0x7E498, 0x57C48, 0x64A74, 0x52F80
    dd 0x65480, 0x6E36C, 0x49924, 0x6A428, 0x61498, 0x446C4, 0x6768C, 0x63188
    dd 0x7D228, 0x4D868, 0x4ECE0, 0x4F7F8, 0x559F8, 0x4BFD8, 0x41B00, 0x719DC
    dd 0x70490, 0x692AC, 0x5CDC8, 0x7AD3C, 0x66410, 0x5434C, 0x63788, 0x7400C
    dd 0x744E8, 0x5ED88, 0x43278, 0x68078, 0x656D0, 0x454D4, 0x58EF0, 0x49B98
    dd 0x4CD34, 0x50144, 0x52CFC, 0x4C820, 0x52C4C, 0x4DF70, 0x4D6AC, 0x6C380
    dd 0x6D084, 0x47FBC, 0x79AE4, 0x6D3B8, 0x6DF50, 0x4D8E0, 0x5D4EC, 0x44F28
    dd 0x68DEC, 0x7AAF8, 0x41320, 0x482A0, 0x68850, 0x7CBB4, 0x54A48, 0x5FE1C
    dd 0x49758, 0x492C0, 0x51870, 0x52EF8, 0x568C4, 0x4D94C, 0x549A8, 0x41304
    dd 0x52F0C, 0x549B4, 0x7C7D4, 0x67DC4, 0x45D3C, 0x70D80, 0x44780, 0x55454
    dd 0x495D4, 0x7C0CC, 0x74730, 0x47128, 0x5FE74, 0x5DD50, 0x504E4, 0x64E30
    dd 0x4D770, 0x4A528, 0x4A900, 0x4A398, 0x4BFFC, 0x4FAE0, 0x70194, 0x4164C
    dd 0x62F94, 0x4C89C, 0x658A0, 0x5E088, 0x4FE34, 0x6FE44, 0x67B4C, 0x47EC8
    dd 0x5EB88, 0x68F24, 0x61BC0, 0x7495C, 0x58D44, 0x53B1C, 0x5B29C, 0x51F70
    dd 0x4D168, 0x4C8E0, 0x4A80C, 0x4A828, 0x514B8, 0x50C58, 0x6879C, 0x40464
    dd 0x6B9B4, 0x71F4C, 0x58BB8, 0x4C1E4, 0x719AC, 0x44F58, 0x6E75C, 0x407C4
    dd 0x5ECC0, 0x4E8C0, 0x7ECB4, 0x5757C, 0x47E60, 0x70954, 0x6EC1C, 0x6F1C4
    dd 0x4C770, 0x4E048, 0x48C84, 0x48E40, 0x4E880, 0x4D3F8, 0x6F7B8, 0x436B0
    dd 0x4D180, 0x741F4, 0x44304, 0x6C8E4, 0x4EC3C, 0x5E628, 0x45C78, 0x710BC
    dd 0x7B2A4, 0x6931C, 0x6A5F0, 0x68470, 0x6D764, 0x4C238, 0x59C24, 0x45DBC
    dd 0x49F0C, 0x4CC48, 0x4EDE0, 0x4ADB0, 0x4E6E4, 0x50198, 0x59CEC, 0x4FE90
    dd 0x7ACE0, 0x4926C, 0x7B918, 0x571EC, 0x4FECC, 0x4157C, 0x71478, 0x76524
    dd 0x531A0, 0x680A0, 0x43EBC, 0x4B5FC, 0x6C834, 0x56D0C, 0x74A8C, 0x60344
    dd 0x507D0, 0x48180, 0x48B84, 0x4D2A0, 0x4D298, 0x48E2C, 0x79238, 0x5D830
    dd 0x45C80, 0x46BFC, 0x682BC, 0x7D45C, 0x4E37C, 0x45B14, 0x4616C, 0x49A44
    dd 0x74214, 0x780A4, 0x71D0C, 0x45D4C, 0x45D4C, 0x6D2C4, 0x7854C, 0x7228C
    dd 0x48008, 0x481B4, 0x52534, 0x4A244, 0x4E904, 0x4EC48, 0x6F628, 0x57C30
    dd 0x4BF80, 0x44328, 0x75F4C, 0x79E90, 0x6C088, 0x595F8, 0x4AB68, 0x4E7C4
    dd 0x517F8, 0x54838, 0x4C3CC, 0x5473C, 0x5ECCC, 0x66A04, 0x53918, 0x467B0
    dd 0x4984C, 0x4F4A0, 0x4908C, 0x4825C, 0x50904, 0x4B2C8, 0x50F84, 0x474C8
    dd 0x53884, 0x6C5B8, 0x61A24, 0x5833C, 0x6CD24, 0x65820, 0x4D554, 0x5B608
    dd 0x6EE4C, 0x59480, 0x501A8, 0x55690, 0x5A278, 0x40400, 0x40834, 0x5B7DC
    dd 0x4D490, 0x4EED4, 0x4EA9C, 0x4E864, 0x4D388, 0x4EB50, 0x7B8D0, 0x5FA7C
    dd 0x58A70, 0x51760, 0x702CC, 0x5A460, 0x5C1F0, 0x5B400, 0x523C4, 0x759F0
    dd 0x7E35C, 0x79A54, 0x77958, 0x73428, 0x77BA0, 0x5365C, 0x7D43C, 0x5DAEC
    dd 0x49A90, 0x4985C, 0x57A00, 0x4DD8C, 0x4CA64, 0x54EE8, 0x784DC, 0x60044
    dd 0x68C68, 0x754D4, 0x4881C, 0x558E8, 0x4CA70, 0x7DAA0, 0x5D578, 0x79CCC
    dd 0x72078, 0x67BE0, 0x4EC6C, 0x6D094, 0x7E934, 0x44444, 0x6D67C, 0x4B98C
    dd 0x4DB28, 0x496FC, 0x50460, 0x480BC, 0x51D9C, 0x53B04, 0x400B0, 0x40C48
    dd 0x4A668, 0x4E11C, 0x4B6A8, 0x7E6E8, 0x48198, 0x40190, 0x49CCC, 0x580A0
    dd 0x63CE4, 0x7C37C, 0x41DB4, 0x44194, 0x7CEB0, 0x6482C, 0x753C0, 0x756B0
    dd 0x4C5F4, 0x485E0, 0x5150C, 0x4DD34, 0x50AD0, 0x4CC20, 0x582B4, 0x507CC
    dd 0x51E64, 0x53BA0, 0x6A094, 0x45F3C, 0x61B48, 0x6C36C, 0x50100, 0x5CE1C
    dd 0x7C62C, 0x7BBA0, 0x44600, 0x68198, 0x58224, 0x71EAC, 0x5E748, 0x425B8
    dd 0x4A854, 0x56CE0, 0x4CE28, 0x4C3A4, 0x4F770, 0x4DF38, 0x6CF60, 0x66BD4
    dd 0x75DFC, 0x6C9B4, 0x7D1C4, 0x45BC8, 0x4D6A4, 0x60098, 0x50268, 0x5CB28
    dd 0x4EE28, 0x571B4, 0x6BB30, 0x4964C, 0x43C84, 0x6C2A0, 0x6DCD4, 0x78EDC
    dd 0x4C1F4, 0x48018, 0x4F094, 0x4DAE8, 0x4C24C, 0x4D014, 0x6DF18, 0x627DC
    dd 0x64A54, 0x7D140, 0x5FC8C, 0x4E800, 0x55C8C, 0x5DD84, 0x40714, 0x51A84
    dd 0x65B10, 0x4F328, 0x6B174, 0x41AE4, 0x70F74, 0x488DC, 0x4C830, 0x46048
    dd 0x4E9DC, 0x4829C, 0x4CD60, 0x4E3B0, 0x4C094, 0x4E5F4, 0x6B024, 0x4D238
    dd 0x6BCE8, 0x4BEF4, 0x6DD58, 0x49B88, 0x4FD00, 0x696CC, 0x74ABC, 0x5CA3C
    dd 0x63F30, 0x77D0C, 0x6A324, 0x640E0
ltend:
lbody:
    lgdt [cs:gnd]
    mov ax, 0x18
    mov fs, ax
    cld
    mov esi, CODE_BASE + ltab
    mov ecx, (ltend - ltab) / 4
lf: mov edi, [esi]
    add esi, 4
    lea eax, [edi + 0xA5000000]
    mov [edi], eax
    add eax, 4
    mov [edi + 4], eax
    dec ecx
    jnz lf
    mov esi, CODE_BASE + lcells
    mov edi, 0x3A000
    mov ecx, (lcend - lcells) / 4
    rep movsd
    fninit
    mov dword [0x39F80], 2
lagain:
%assign CASE 0
    BEGIN
    mov eax, 0x2F1CA00
    ror eax, 7
    movsx eax, word [eax]
    out DATA_PORT, eax
    mov eax, 0x4EA40
    mov al, byte [0x3A000]
    inc dword [eax + 100]
    dec dword [eax + 100]
    mov eax, [eax + 100]
    out DATA_PORT, eax
    mov ebx, 0x3BAB6C39
    mov eax, 0xF3C64AF7
    mov bl, ah
    movsx eax, word [ebx - 0x3BA55002]
    out DATA_PORT, eax
    mov ebp, 0x52F80
    rol bp, 5
    fld dword [ebp - 0x131A7]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x677F6CBD
    mov ebx, 0xE1FAB9D9
    xadd ecx, ebx
    inc dword [nosplit ebx * 2 + 0x310781A9]
    dec dword [nosplit ebx * 2 + 0x310781A9]
    mov eax, [nosplit ebx * 2 + 0x310781A9]
    out DATA_PORT, eax
    mov eax, 0xD707107E
    stc
    adc ah, 0xF
    inc dword [eax * 4 - 0x5C167958]
    dec dword [eax * 4 - 0x5C167958]
    mov eax, [eax * 4 - 0x5C167958]
    out DATA_PORT, eax
    clc
    mov ecx, 0xAD38167D
    rcl ecx, 1
    mov eax, [ecx * 8 + 0x2C84C0C1]
    out DATA_PORT, eax
    mov esi, 0x214BD41C
    mov ecx, 0xDEB8FC4C
    stc
    rcr ch, 1
    mov eax, [ecx + esi]
    out DATA_PORT, eax
    mov ebp, 0x11B15EEE
    mov edx, 0xEE52BDB6
    inc dx
    mov eax, [ebp + edx * 1]
    out DATA_PORT, eax
    mov ecx, 0xD6C0B4AD
    mov edx, 0x4A5012DC
    neg dh
    lea eax, [ecx + edx * 4]
    out DATA_PORT, eax
    mov ebp, 0x685C5A70
    mov ebx, 0xCBD3F5E0
    mov eax, 0xF9BDDEA5
    mov bh, ah
    mov eax, [ebp + ebx * 2]
    out DATA_PORT, eax
    mov edi, 0x1EF17F8B
    mov eax, 0x843FDDA7
    mov ax, word [0x3A004]
    mov eax, [eax + edi * 4]
    out DATA_PORT, eax
    mov eax, 0x3E2F7468
    mov ecx, 0xB0EFBE87
    xor ecx, 0x409A8A79
    mov eax, [eax + ecx * 4 + 12]
    out DATA_PORT, eax
    mov esi, 0x35588456
    mov eax, 0x994940E
    stc
    adc al, 0x32
    inc dword [esi + eax * 8 + 0x7E0AB2ED]
    dec dword [esi + eax * 8 + 0x7E0AB2ED]
    mov eax, [esi + eax * 8 + 0x7E0AB2ED]
    out DATA_PORT, eax
    mov eax, 0x73D045DE
    mov ebx, 0x41286
    mov edx, 0x56CEF8EC
    mov bh, dl
    inc dword [eax + ebx * 1 - 0x73CEBF93]
    dec dword [eax + ebx * 1 - 0x73CEBF93]
    mov eax, [eax + ebx * 1 - 0x73CEBF93]
    out DATA_PORT, eax
    mov eax, 0x7D2186D3
    mov ecx, 0x89C80C4D
    stc
    rcl ch, 1
    fld dword [ecx + eax * 2 + 0x7BF92FC1]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x72707
    dec al
    fld dword [eax + eax * 2 - 0xFD4BA]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x15E90820
    mov eax, 0x1D43D1FF
    neg al
    movsx eax, word [ebx + eax * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0x7B9B1458
    rol bx, 5
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0xE4078106
    rol ebx, 3
    fld dword [fs:bx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edi, 0x6A692756
    mov di, word [0x3A009]
    mov eax, [fs:di + 0xC7EC]
    out DATA_PORT, eax
    mov ebx, 0x2F201F5F
    dec bl
    inc dword [fs:bx + 100]
    dec dword [fs:bx + 100]
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0x4C93121D
    mov eax, 0xA7FB09DA
    lea ebp, [eax + 4]
    mov eax, [fs:bp + di]
    out DATA_PORT, eax
    mov edi, 0x692E16CD
    mov ebx, 0xBC57DA0D
    mov eax, 0xE83B3AB3
    imul ebx, eax
    movsx eax, word [fs:bx + di + 20]
    out DATA_PORT, eax
    mov eax, 0xCEA33A9B
    mov ebx, 0x6E1FB6AF
    imul eax, ebx
    push dword [eax]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x50829
    xor bh, byte [0x3A00E]
    fld dword [ebx + 100]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0xEBA1A9D4
    dec eax
    movzx eax, byte [eax + 0x14625DD5]
    out DATA_PORT, eax
    mov edx, 0x7ABBB
    mov ebx, edx
    mov eax, [ebx - 0x252B3]
    out DATA_PORT, eax
    mov esi, 0x53F49
    add si, word [0x3A011]
    movsx eax, word [nosplit esi * 2 - 0x5EF31]
    out DATA_PORT, eax
    mov eax, 0xA04D31FB
    bswap eax
    mov eax, [eax * 4 + 0x13405C8D]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xEC9F6FBF
    les ecx, [0x39F10]
    movsx eax, word [ecx * 8 - 0x64F4BEDD]
    out DATA_PORT, eax
    mov ebp, 0x2044B
    mov edx, 0x47A0C
    dec dh
    mov eax, [edx + ebp]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0x64FBE7E1
    mov eax, 0x9B0A6817
    inc ah
    mov eax, [edx + eax * 1]
    out DATA_PORT, eax
    mov edi, 0xFFF33E0B
    mov edx, 0x4AC02
    mov dh, 0xFB
    fld dword [edi + edx * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x816ED72C
    mov ecx, 0xBF4CC645
    shr ch, 1
    movsx eax, word [ebx + ecx * 2]
    out DATA_PORT, eax
    mov esi, 0x3FFFAC0F
    mov edx, 0x5669E
    mov ecx, 0x7E0750EA
    xchg dh, ch
    movsx eax, word [edx + esi * 4]
    out DATA_PORT, eax
    mov ebx, 0xFFF1264C
    mov eax, 0xFFFA5D39
    neg eax
    mov eax, [ebx + eax * 4 + 12]
    out DATA_PORT, eax
    mov ebx, 0x2624BE5
    mov eax, 0x67BE9998
    mov ecx, 0xBBDC55A3
    xadd eax, ecx
    lea eax, [ebx + ecx * 8 - 0x405061D1]
    out DATA_PORT, eax
    mov edi, 0x8648D289
    mov ecx, 0x5EE8AEE0
    not ecx
    mov eax, [edi + ecx * 1 - 0x275AF9CA]
    out DATA_PORT, eax
    mov eax, 0x2B6C5763
    mov ebp, 0x4DBA4321
    xor ebp, 0x4DBD3DCB
    push dword [ebp + eax * 2 - 0x56D88720]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x714699BD
    shl ah, 1
    mov eax, [eax + eax * 2 - 0x53CCE77B]
    out DATA_PORT, eax
    mov ebx, 0xFFD3882C
    mov ecx, 0xC1170600
    bswap ecx
    mov eax, [ebx + ecx * 8 - 4]
    out DATA_PORT, eax
    mov edx, 0x583F3DE7
    mov ebx, 0x5463852F
    xadd edx, ebx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov esi, 0x7F316488
    add si, word [0x3A016]
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov edi, 0x3B4E5BEC
    mov ecx, 0x1B3C137B
    xadd di, cx
    mov eax, [fs:di + 0x5F9F]
    out DATA_PORT, eax
    mov ebx, 0xE2732BD5
    mov bh, byte [0x3A01B]
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov esi, 0x17A901F9
    mov ebp, 0xA9053F86
    inc ebp
    mov eax, [fs:bp + si]
    out DATA_PORT, eax
    mov ebp, 0x1D3E4849
    mov esi, 0x4A137DD4
    add esi, [0x3A01C]
    mov eax, [fs:si + bp + 20]
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0x625DE
    rol bl, 3
    mov eax, [ebx]
    out DATA_PORT, eax
    mov ebx, [0x3A020]
    mov eax, [ebx + 127]
    out DATA_PORT, eax
    mov esi, 0x65CAA
    push word 0x1F21
    pop si
    movsx eax, word [esi - 0x123D1]
    out DATA_PORT, eax
    mov ebx, 0x128137EA
    neg bl
    push dword [ebx - 0x127A5C6E]
    pop eax
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xAA0CB6F5
    les edx, [0x39F10]
    lea eax, [nosplit edx * 2 - 0x541544D6]
    out DATA_PORT, eax
    mov edx, 0xDC14F827
    xor dh, byte [0x3A027]
    mov eax, [edx * 4 - 0x704AC104]
    out DATA_PORT, eax
    mov edx, 0xD257BDDA
    xor edx, 0x1ACCD409
    inc dword [edx * 8 - 0x44D3F104]
    dec dword [edx * 8 - 0x44D3F104]
    mov eax, [edx * 8 - 0x44D3F104]
    out DATA_PORT, eax
    mov esi, 0x144A2
    mov ebp, 0x6F903
    mov eax, 0x856558B2
    add bp, ax
    movsx eax, word [ebp + esi]
    out DATA_PORT, eax
    mov ecx, 0x951FC98F
    mov eax, 0x6AE70FF2
    shl ah, 3
    mov eax, [ecx + eax * 1]
    out DATA_PORT, eax
    mov esi, 0x593A8D00
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xE9B2D06A
    les edx, [0x39F10]
    mov eax, [esi + edx * 4]
    out DATA_PORT, eax
    mov eax, 0x3DB8F02
    mov ecx, 0x4E9F19F5
    imul edi, ecx, byte 13
    mov eax, [eax + edi * 2]
    out DATA_PORT, eax
    mov ebp, 0x1F85E516
    mov edx, 0x81EE476C
    shl dl, 3
    mov eax, [edx + ebp * 4]
    out DATA_PORT, eax
    mov ebp, 0x92859D30
    mov esi, 0x1B604336
    stc
    adc si, word [0x3A029]
    mov eax, [ebp + esi * 4 + 12]
    out DATA_PORT, eax
    mov edi, 0x99E6086F
    mov ebx, 0xE48E1B4D
    dec bl
    mov eax, [edi + ebx * 8 + 0x41ADFE67]
    out DATA_PORT, eax
    mov esi, 0x40CADF71
    mov ebx, 0x72F57
    mov bl, 0xD9
    push dword [esi + ebx * 1 - 0x40CDC10E]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x73D87FD7
    mov ebp, 0x9A4F17B7
    mov dword [0x39F00], 0x7D03F
    xchg ebp, [0x39F00]
    mov eax, [ebp + edx * 2 + 0x184CD55F]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x6F1CD
    inc ch
    lea eax, [ecx + ecx * 2 - 0xFD598]
    out DATA_PORT, eax
    mov edi, 0x116AE798
    mov edx, 0x1DD39048
    ror dl, 1
    fld dword [edi + edx * 8 - 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    push dword 0xDDF42AFE
    pop ebx
    movsx eax, word [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x4FB93D69
    add bl, byte [0x3A02D]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x87D9579F
    mov di, word [0x3A031]
    movsx eax, word [fs:di + 0xFEF4]
    out DATA_PORT, eax
    mov ebx, 0x559142A7
    stc
    rcl bh, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov esi, 0x63FF3430
    mov ebx, 0x33961D41
    ror bl, 1
    push dword [fs:bx + si]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x5CC65E9E
    mov ebx, 0x88BB3EE3
    mov ecx, 0x3DDD9859
    xchg bl, ch
    push dword [fs:bx + di + 20]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x73F70
    ror dl, 1
    mov eax, [edx]
    out DATA_PORT, eax
    mov eax, 0x64096
    mov ebx, 0x9031D495
    xadd ax, bx
    inc dword [eax - 128]
    dec dword [eax - 128]
    mov eax, [eax - 128]
    out DATA_PORT, eax
    mov ebx, 0x9D892A6D
    movzx bx, byte [0x3A037]
    mov eax, [ebx + 0x627E17EA]
    out DATA_PORT, eax
    mov edx, 0x92F233A4
    mov eax, 0x4CCBE4BF
    add dh, al
    mov eax, [edx + 0x6D120E33]
    out DATA_PORT, eax
    mov edx, 0xB0F92F03
    shl dl, 3
    movzx eax, byte [nosplit edx * 2 - 0x61EDCFD1]
    out DATA_PORT, eax
    mov edi, 0x382A1BD3
    mov dword [0x39F00], 0xEF13E695
    xchg edi, [0x39F00]
    mov eax, [edi * 4 + 0x43B6D261]
    out DATA_PORT, eax
    mov eax, 0x6F42BFF6
    ror al, 1
    movsx eax, word [eax * 8 - 0x7A118B58]
    out DATA_PORT, eax
    mov edx, 0x6B55D088
    mov eax, 0x720B6F49
    mov esi, 0x22A55E4F
    xadd esi, eax
    mov eax, [esi + edx]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0x465F
    mov ecx, 0x55784
    add cx, word [0x3A039]
    mov eax, [edi + ecx * 1]
    out DATA_PORT, eax
    mov ebx, 0x3007181A
    mov ecx, 0xF3FF1B4D
    not cx
    mov eax, [ebx + ecx * 4]
    out DATA_PORT, eax
    mov edi, 0xC9DC1E52
    mov ebp, 0x9B145735
    mov ebx, 0xB2867E2F
    mov bp, bx
    mov eax, [edi + ebp * 2]
    out DATA_PORT, eax
    mov esi, 0x20DB
    mov edx, 0x69E94
    shr dl, 1
    push dword [edx + esi * 4]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xFFF05950
    mov edi, 0xFFFA4F77
    not edi
    inc dword [ecx + edi * 4 + 12]
    dec dword [ecx + edi * 4 + 12]
    mov eax, [ecx + edi * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0x203626C3
    mov edi, 0x3CF17EBF
    mov dword [0x39F00], 0x575B3DB1
    xchg edi, [0x39F00]
    movzx eax, byte [eax + edi * 8 + 0x24F5A901]
    out DATA_PORT, eax
    mov ecx, 0xFA73B971
    mov ebx, 0x13B1C583
    imul ebp, ebx, byte 13
    mov eax, [ecx + ebp * 1 + 0x58BD113]
    out DATA_PORT, eax
    mov ebp, 0x319AC940
    mov ecx, 0x6BEF4BF8
    bswap ecx
    lea eax, [ecx + ebp * 2 - 0x5B7C98A7]
    out DATA_PORT, eax
    mov eax, 0x30EA6ED
    not ax
    movsx eax, word [eax + eax * 2 - 0x9235636]
    out DATA_PORT, eax
    mov edx, 0xFFC645C1
    mov edi, 0x7C981
    mov di, 0xCB08
    push dword [edx + edi * 8 - 4]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x5267167A
    mov eax, 0x6D6BBC9C
    add bl, al
    push dword [fs:bx]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x18C03188
    mov si, 0xF535
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov ebx, 0xE5BA4030
    lea esi, [ebx + 4]
    mov eax, [fs:si + 0xC736]
    out DATA_PORT, eax
    mov ebx, 0x2AD55D92
    stc
    rcr bh, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov esi, 0x64440A91
    mov ebx, 0x65964581
    stc
    adc bh, 0x7A
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov edi, 0x67A254B4
    mov ebx, 0x4223561A
    stc
    rcl bl, 1
    movzx eax, byte [fs:bx + di + 20]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x5F7EE
    neg ch
    fld dword [ecx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0x75070
    mov dh, 0x43
    push dword [edx - 128]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x6503A
    mov ebx, 0xCF019ED9
    xchg ch, bh
    inc dword [ecx + 0x1131E]
    dec dword [ecx + 0x1131E]
    mov eax, [ecx + 0x1131E]
    out DATA_PORT, eax
    mov ecx, 0xA960B700
    mov byte [0x39F20], 0xFC
    xchg cl, [0x39F20]
    push dword [ecx + 0x56A5D5C4]
    pop eax
    out DATA_PORT, eax
    mov eax, 0xECA5205F
    stc
    adc al, 0x15
    mov eax, [nosplit eax * 2 + 0x26BB527B]
    out DATA_PORT, eax
    mov ecx, 0xFC0AFBB1
    stc
    rcr cl, 1
    mov eax, [ecx * 4 + 0xFDA26F8]
    out DATA_PORT, eax
    mov eax, 0x75E46
    add al, byte [0x3A03F]
    mov eax, [eax * 8 - 0x3698CF]
    out DATA_PORT, eax
    mov ecx, 0xFFFC43AA
    mov edx, 0x71A4A
    movsx dx, byte [0x3A040]
    mov eax, [edx + ecx]
    out DATA_PORT, eax
    mov ebx, 0x75E48C25
    mov edx, 0x8A22739B
    cmp al, al
    setnz dh
    mov eax, [ebx + edx * 1]
    out DATA_PORT, eax
    mov esi, 0xB6D35694
    mov eax, 0x3A044
    mov ecx, [eax]
    mov eax, [esi + ecx * 4]
    out DATA_PORT, eax
    mov esi, 0xFFFC1A69
    mov edi, 0x596935B
    mov ecx, 0xE2AB5B00
    shrd edi, ecx, 8
    fld dword [esi + edi * 2]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x16F9241B
    mov ecx, 0xA41FC4A8
    add cl, byte [0x3A04A]
    mov eax, [ecx + ebx * 4]
    out DATA_PORT, eax
    mov esi, 0xFFF33BC5
    mov eax, 0x48873
    cmp al, al
    setnz al
    push dword [esi + eax * 4 + 12]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x833DDAC5
    mov ebx, 0x443FB052
    ror bh, 1
    inc dword [ecx + ebx * 8 + 0x5ACC5117]
    dec dword [ecx + ebx * 8 + 0x5ACC5117]
    mov eax, [ecx + ebx * 8 + 0x5ACC5117]
    out DATA_PORT, eax
    mov eax, 0xDEA3BC24
    mov ebx, 0xE32A9E7B
    add bx, word [0x3A04D]
    push dword [eax + ebx * 1 + 0x3E3696CC]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x7CC251AA
    mov ebx, 0xC05F09CF
    ror ebx, 7
    mov eax, [ebx + edi * 2 + 0x66FF6685]
    out DATA_PORT, eax
    BEGIN
    mov ebp, 0xC8A30EB5
    ror ebp, 7
    fld dword [ebp + ebp * 2 - 0x42AC832C]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0xFFDA2114
    mov ebx, 0x5CCE0
    push word 0x9A61
    pop bx
    mov eax, [esi + ebx * 8 - 4]
    out DATA_PORT, eax
    mov esi, [0x3A050]
    movsx eax, word [fs:si]
    out DATA_PORT, eax
    mov ebx, 0x9CE5307A
    mov bh, 0xAD
    mov eax, [fs:bx]
    out DATA_PORT, eax
    clc
    mov edi, 0xE8DFA6E0
    rcl edi, 1
    mov eax, [fs:di + 0xBB48]
    out DATA_PORT, eax
    mov esi, 0x76954DCE
    not si
    mov eax, [fs:si + 100]
    out DATA_PORT, eax
    mov esi, 0xA29A4D48
    mov ebx, 0x577D566E
    mov edx, 0x8DCC1817
    imul bx, dx
    fld dword [fs:bx + si]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0x878337E8
    mov esi, 0x2C4051C2
    dec esi
    mov eax, [fs:si + bp + 20]
    out DATA_PORT, eax
    mov ecx, 0x78980
    xor cl, byte [0x3A054]
    push dword [ecx]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x4CCE9
    stc
    adc ah, 0x80
    mov eax, [eax - 8]
    out DATA_PORT, eax
    mov esi, 0x590030AE
    mov eax, 0xC17FB354
    shld esi, eax, 4
    mov eax, [esi + 0x7002486C]
    out DATA_PORT, eax
    mov ecx, 0x495CF
    not ch
    movzx eax, byte [ecx - 0x2E9A]
    out DATA_PORT, eax
    mov eax, 0xEB4FEAE
    stc
    rcr ah, 1
    movzx eax, byte [nosplit eax * 2 - 0x1D62D2DC]
    out DATA_PORT, eax
    mov ebx, 0x9ADC7683
    mov dword [0x39F00], 0xD4881F67
    xchg ebx, [0x39F00]
    mov eax, [ebx * 4 - 0x521C2218]
    out DATA_PORT, eax
    mov ebx, 0xD4E3319E
    shr bx, 4
    push dword [ebx * 8 + 0x58EF9615]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0xFFFF0FFC
    mov ecx, 0x6D878
    add ch, byte [0x3A059]
    movzx eax, byte [ecx + ebx]
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0xAF2A2C28
    mov edx, 0x50DB1104
    mov ecx, edx
    mov eax, [ebx + ecx * 1]
    out DATA_PORT, eax
    mov edx, 0xFFF22A40
    mov esi, 0x2B5EA
    rol esi, 1
    inc dword [edx + esi * 4]
    dec dword [edx + esi * 4]
    mov eax, [edx + esi * 4]
    out DATA_PORT, eax
    mov ebx, 0x9469FCDC
    mov edx, 0x35CD901A
    mov eax, 0x9036B7D0
    add dh, al
    movzx eax, byte [ebx + edx * 2]
    out DATA_PORT, eax
    mov ebx, 0x7062669
    mov ecx, 0xE3EC24E0
    mov eax, 0xDF183CD5
    imul cx, ax
    lea eax, [ecx + ebx * 4]
    out DATA_PORT, eax
    mov ecx, 0xF2BB35A0
    mov edx, 0xC353BD86
    cmp al, al
    setnz dh
    mov eax, [ecx + edx * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0x9DDE60C0
    mov edx, 0xA7EECE16
    stc
    rcr dh, 1
    mov eax, [eax + edx * 8 + 0x22B11CCE]
    out DATA_PORT, eax
    mov esi, 0x6FB3CB24
    mov edx, 0x5686E719
    rol dh, 3
    mov eax, [esi + edx * 1 + 0x39CD8586]
    out DATA_PORT, eax
    mov ebx, 0x248F9D3B
    mov edx, 0xA23A732C
    cmp al, al
    setz dh
    mov eax, [edx + ebx * 2 + 0x14AC6E4F]
    out DATA_PORT, eax
    mov ecx, 0x4F8B9
    add cl, 0x7E
    push dword [ecx + ecx * 2 - 0xA4EFF]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x5592BDCC
    mov ebx, 0xB54E9DE3
    add bl, byte [0x3A05E]
    movzx eax, byte [edi + ebx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0x17122E99
    mov bh, byte [0x3A060]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0xBC99E8E7
    neg ebx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, [0x3A064]
    fld dword [fs:bx + 0x5B9A]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x86DE418E
    rol esi, 3
    mov eax, [fs:si + 100]
    out DATA_PORT, eax
    mov ebp, 0x312A1504
    mov esi, 0x340A31B4
    movzx si, byte [0x3A06A]
    push dword [fs:si + bp + 20]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x49575
    mov ebp, 0x23208545
    xchg ebp, ebx
    mov eax, [ebp]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x6CBF1
    mov ebx, 0x47B61C52
    mov cl, bl
    lea eax, [ecx + 100]
    out DATA_PORT, eax
    mov edx, 0x4A245F3C
    shr dl, 1
    push dword [edx - 0x4A1F28C0]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x55D37ED
    mov ecx, 0xA058ED00
    shrd edx, ecx, 8
    lea eax, [edx + 0x2711B]
    out DATA_PORT, eax
    mov eax, 0x3ECDE79C
    mov ebx, eax
    movzx eax, byte [nosplit ebx * 2 - 0x7D972528]
    out DATA_PORT, eax
    mov eax, 0x77DC9
    mov byte [0x39F20], 0x93
    xchg ah, [0x39F20]
    inc dword [eax * 4 - 0x18DCE6]
    dec dword [eax * 4 - 0x18DCE6]
    mov eax, [eax * 4 - 0x18DCE6]
    out DATA_PORT, eax
    mov eax, 0xE4F5C738
    shl al, 1
    movsx eax, word [eax * 8 - 0x27A6A000]
    out DATA_PORT, eax
    mov eax, 0x34EEFA8
    mov edx, 0xFCB84E2C
    mov dh, 0xDF
    mov eax, [edx + eax]
    out DATA_PORT, eax
    mov edx, 0xDCED8F2C
    mov ecx, 0x2318358C
    neg cl
    mov eax, [edx + ecx * 1]
    out DATA_PORT, eax
    mov edx, 0xFFF14234
    mov ecx, 0x2B274
    rol ecx, 1
    lea eax, [edx + ecx * 4]
    out DATA_PORT, eax
    mov ecx, 0x9B10753C
    mov esi, 0xB27B4AB2
    mov eax, 0xCC1ADB8C
    add si, ax
    movsx eax, word [ecx + esi * 2]
    out DATA_PORT, eax
    mov edi, 0x2E0BBE7F
    mov ebx, 0x47D72448
    mov edx, 0x695099F9
    xadd bh, dl
    push dword [ebx + edi * 4]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x6D006F24
    mov edx, 0x64C12121
    mov ecx, edx
    mov eax, [eax + ecx * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x8B7D31EE
    mov edi, 0x5A96A
    stc
    rcr di, 1
    mov eax, [ebp + edi * 8 + 0x745855CA]
    out DATA_PORT, eax
    mov esi, 0xFB1CA10C
    mov edx, 0x68AEEF3
    mov eax, 0x13C0F300
    shrd edx, eax, 8
    mov eax, [esi + edx * 1 + 0x4E239C2]
    out DATA_PORT, eax
    mov ebp, 0xF1BBD7DF
    mov eax, 0xD0515C56
    mov ebx, 0x7844082D
    imul eax, ebx
    inc dword [eax + ebp * 2 + 0x1C84808C]
    dec dword [eax + ebp * 2 + 0x1C84808C]
    mov eax, [eax + ebp * 2 + 0x1C84808C]
    out DATA_PORT, eax
    mov ebx, 0x1DE5DD18
    shr bl, 1
    mov eax, [ebx + ebx * 2 - 0x59ABAE17]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x9D40A763
    mov eax, 0xB3A72049
    not eax
    fld dword [ecx + eax * 8 - 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0xDF75F3A5
    imul ebx, ecx, byte 13
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x9CDB0230
    mov ebx, 0xE4889088
    xchg di, bx
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebp, 0xA6C7455F
    mov eax, [fs:bp + 0x212A]
    out DATA_PORT, eax
    mov eax, 0xA4FD4D7F
    mov edi, 0xB21BBEE1
    xadd eax, edi
    fld dword [fs:di + 100]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0xB4AD5853
    mov esi, 0x3B8F6736
    not si
    mov eax, [fs:si + bp]
    out DATA_PORT, eax
    mov ebx, 0xD80537DF
    push dword 0xB243747
    pop esi
    mov eax, [fs:si + bx + 20]
    out DATA_PORT, eax
    mov edx, 0x56B48
    lea eax, [edx + 4]
    mov eax, [eax]
    out DATA_PORT, eax
    mov eax, 0x741B2
    shr al, 1
    inc dword [eax + 100]
    dec dword [eax + 100]
    mov eax, [eax + 100]
    out DATA_PORT, eax
    mov edi, 0x6CE2D
    movzx di, byte [0x3A06C]
    mov eax, [edi - 0x1CEE]
    out DATA_PORT, eax
    mov ebx, 0x557DBF69
    cmp al, al
    setz bh
    mov eax, [ebx - 0x55757605]
    out DATA_PORT, eax
    push dword 0xC13F69D0
    pop ebp
    mov eax, [nosplit ebp * 2 + 0x7D86C64C]
    out DATA_PORT, eax
    mov eax, 0x99249375
    rol ah, 3
    mov eax, [eax * 4 - 0x648BFACC]
    out DATA_PORT, eax
    mov edx, 0x46368
    sub edx, byte 5
    mov eax, [edx * 8 - 0x1F0208]
    out DATA_PORT, eax
    mov ebp, 0x4805FC51
    mov eax, 0xF2F1DC
    ror eax, 7
    mov eax, [eax + ebp]
    out DATA_PORT, eax
    mov eax, 0x19572914
    mov ebx, 0xE6AF3E0B
    inc bl
    mov eax, [eax + ebx * 1]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0xECE2CCD8
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xC4C89B9B
    les ebp, [0x39F10]
    push dword [edx + ebp * 4]
    pop eax
    out DATA_PORT, eax
    mov edx, 0xED6EBBFD
    mov ecx, 0xA5A090C4
    ror ecx, 7
    mov eax, [edx + ecx * 2]
    out DATA_PORT, eax
    mov ecx, 0x2F6418A0
    mov edi, 0x42777EE2
    not di
    mov eax, [edi + ecx * 4]
    out DATA_PORT, eax
    mov ebp, 0xFFEB428B
    mov ecx, 0xCB49E5EB
    mov dword [0x39F00], 0x6E2BA
    xchg ecx, [0x39F00]
    lea eax, [ebp + ecx * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0xC183F200
    mov eax, 0x63979
    mov edx, 0x1C15DB09
    mov al, dl
    mov eax, [ecx + eax * 8 + 0x3E4EC068]
    out DATA_PORT, eax
    mov ebx, 0xE959D229
    mov edx, 0xFA3EC2B5
    mov ecx, 0x4DE1DD09
    add dh, cl
    mov eax, [ebx + edx * 1 + 0x1C6F10BA]
    out DATA_PORT, eax
    mov esi, 0x231A8F66
    mov ecx, 0x5C2CA
    mov ebx, 0xEA9F4778
    mov ch, bh
    fld dword [ecx + esi * 2 - 0x4633A815]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0x772874B5
    movsx dx, byte [0x3A070]
    push dword [edx + edx * 2 - 0x6576F7C7]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xFFCDF928
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x6E9A5
    les edx, [0x39F10]
    mov eax, [ecx + edx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0x16B91BDA
    stc
    adc bl, 0xC2
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x5335AD19
    ror ebx, 7
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0xAD071F26
    xor edi, [0x3A074]
    movsx eax, word [fs:di + 0x850A]
    out DATA_PORT, eax
    mov ebp, 0xB06209B0
    mov eax, 0x3BF5A5D5
    xchg bp, ax
    inc dword [fs:bp + 100]
    dec dword [fs:bp + 100]
    mov eax, [fs:bp + 100]
    out DATA_PORT, eax
    mov esi, 0xCB24862
    mov ebx, 0xE2B35D61
    not bh
    movzx eax, byte [fs:bx + si]
    out DATA_PORT, eax
    mov esi, 0xF1B05511
    push dword 0xBE73330E
    pop ebx
    fld dword [fs:bx + si + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x42545
    mov ecx, 0xAE6F5A9F
    mov al, ch
    movzx eax, byte [eax]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x4CAEF
    mov eax, 0x14D10597
    add cl, al
    movzx eax, byte [ecx + 4]
    out DATA_PORT, eax
    mov ecx, 0xF569202C
    mov ebx, 0x69186975
    imul cx, bx
    movsx eax, word [ecx + 0xA9B2355]
    out DATA_PORT, eax
    mov edx, 0x5AD69
    mov dx, 0x521C
    mov eax, [edx - 0x101F0]
    out DATA_PORT, eax
    mov edx, 0x3D79C0EA
    xor dh, byte [0x3A07B]
    mov eax, [nosplit edx * 2 - 0x7AEBECD4]
    out DATA_PORT, eax
    mov edx, 0x26EDA22E
    shl dx, 1
    mov eax, [edx * 4 + 0x644F91BC]
    out DATA_PORT, eax
    mov eax, 0x98724477
    not al
    mov eax, [eax * 8 + 0x3C756A45]
    out DATA_PORT, eax
    mov esi, 0xFFFFB456
    mov ebx, 0x6FB4E
    cmp al, al
    setz bh
    movsx eax, word [ebx + esi]
    out DATA_PORT, eax
    mov esi, 0xFFFE9464
    mov edx, 0x6802B
    movsx dx, byte [0x3A07D]
    mov eax, [esi + edx * 1]
    out DATA_PORT, eax
    mov edi, 0xFFF27C58
    mov ecx, 0x422E7
    mov edx, 0x3FB09ECD
    mov ch, dl
    movsx eax, word [edi + ecx * 4]
    out DATA_PORT, eax
    mov ebp, 0x5199B248
    mov edx, 0x5736DE8A
    mov ebx, 0x2D195ECC
    mov dl, bl
    mov eax, [ebp + edx * 2]
    out DATA_PORT, eax
    mov ecx, 0x14666CC8
    mov edx, 0xAE6BE8C8
    dec dl
    mov eax, [edx + ecx * 4]
    out DATA_PORT, eax
    mov edi, 0xC64E0203
    mov ecx, 0xE6D7D48
    stc
    adc ch, 0x8
    mov eax, [edi + ecx * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0x4376C207
    mov esi, 0x9399EAC8
    add esi, [0x3A080]
    fld dword [eax + esi * 8 - 0x43A5985D]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x961C7E2B
    mov eax, 0xBC003CDE
    neg ah
    movsx eax, word [ecx + eax * 1 - 0x5216367E]
    out DATA_PORT, eax
    mov ecx, 0x63623AB5
    mov ebx, 0x9DAFB721
    cmp al, al
    setnz bl
    mov eax, [ebx + ecx * 2 - 0x646F7DF2]
    out DATA_PORT, eax
    mov eax, 0xC84F2E4D
    mov edx, 0xA8560654
    add al, dl
    mov eax, [eax + eax * 2 - 0x58E7ACB2]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x3654DAAD
    mov edx, 0x393691D6
    mov ecx, 0x9AD0C809
    imul dx, cx
    fld dword [eax + edx * 8 - 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x40F88CEE
    rol esi, 3
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov ebx, 0xEAD2310D
    mov edx, 0xC74A8C85
    imul bx, dx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x9FF66EB4
    mov edx, 0x241004EF
    imul edi, edx
    movzx eax, byte [fs:di + 0xF709]
    out DATA_PORT, eax
    mov edi, 0xC0150364
    rol edi, 1
    mov eax, [fs:di + 100]
    out DATA_PORT, eax
    mov esi, 0x332D1C10
    mov ebp, 0xA3F99B5F
    rol ebp, 1
    movsx eax, word [fs:bp + si]
    out DATA_PORT, eax
    mov ebx, 0x83B73DB7
    mov edi, 0x52911B92
    add di, word [0x3A084]
    movzx eax, byte [fs:di + bx + 20]
    out DATA_PORT, eax
    mov ecx, 0x4EB9F
    shr cl, 1
    movsx eax, word [ecx]
    out DATA_PORT, eax
    mov ecx, 0x7283F
    mov edx, 0xC1053C3D
    xchg edx, ecx
    movzx eax, byte [edx + 16]
    out DATA_PORT, eax
    mov eax, 0x77DB584
    mov edi, eax
    mov eax, [edi - 0x7774220]
    out DATA_PORT, eax
    mov ecx, 0x12B3ADB
    shl cl, 1
    movsx eax, word [ecx - 0x123D64E]
    out DATA_PORT, eax
    mov esi, 0x5635300D
    mov ebx, 0x22F0DC7
    shrd esi, ebx, 8
    mov eax, [nosplit esi * 2 + 0x715A38F4]
    out DATA_PORT, eax
    mov edx, 0x4723FF30
    cmp al, al
    setnz dl
    mov eax, [edx * 4 - 0x1C8A3D20]
    out DATA_PORT, eax
    mov ebx, 0xE37337BD
    mov edx, ebx
    mov eax, [edx * 8 - 0x1B943159]
    out DATA_PORT, eax
    mov eax, 0x4C752917
    mov edx, 0xB38FEE3C
    movzx dx, byte [0x3A088]
    mov eax, [edx + eax]
    out DATA_PORT, eax
    mov eax, 0x5A86
    mov ebx, 0x73774BB
    mov ecx, 0x22DFBB00
    shrd ebx, ecx, 8
    movsx eax, word [eax + ebx * 1]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xFFED7A88
    mov ecx, 0x6BC98
    mov edx, 0x3AA620A7
    mov cx, dx
    fld dword [eax + ecx * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0xFFFBF184
    mov ecx, 0x59E57
    mov ebx, 0xDDEF6074
    mov cx, bx
    inc dword [esi + ecx * 2]
    dec dword [esi + ecx * 2]
    mov eax, [esi + ecx * 2]
    out DATA_PORT, eax
    mov eax, 0x1863B3CA
    mov edx, 0x9E755234
    sub edx, byte 5
    mov eax, [edx + eax * 4]
    out DATA_PORT, eax
    mov ecx, 0xFCAB51EC
    mov ebx, 0x80D6B812
    cmp al, al
    setnz bl
    fld dword [ecx + ebx * 4 + 12]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0x736BECE5
    mov eax, 0x6CEBA2DE
    xor eax, [0x3A08C]
    mov eax, [edx + eax * 8 + 0x2CFF87D3]
    out DATA_PORT, eax
    mov edi, 0xDC1E072A
    mov ebx, 0x45AF2DE8
    rol ebx, 1
    movsx eax, word [edi + ebx * 1 - 0x67779F86]
    out DATA_PORT, eax
    mov esi, 0x52731BD6
    mov edx, 0xA1E84B66
    shr dl, 1
    mov eax, [edx + esi * 2 - 0x46C6F018]
    out DATA_PORT, eax
    mov eax, 0x42E55676
    mov ecx, 0xB8370EBD
    add ax, cx
    mov eax, [eax + eax * 2 + 0x37555D97]
    out DATA_PORT, eax
    mov ebp, 0xFFCCDD90
    mov edx, 0x733566B
    mov ecx, 0x14B36B00
    shrd edx, ecx, 8
    fld dword [ebp + edx * 8 - 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0xE85D6E86
    mov edx, 0xD7F38B6F
    xchg bx, dx
    movzx eax, byte [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x31370A5A
    mov ebp, 0x293C3255
    xadd ebx, ebp
    movsx eax, word [fs:bp + 6]
    out DATA_PORT, eax
    mov ebp, 0xF497311B
    mov edx, 0x9E8E5AB5
    xchg bp, dx
    inc dword [fs:bp + 0xC1BE]
    dec dword [fs:bp + 0xC1BE]
    mov eax, [fs:bp + 0xC1BE]
    out DATA_PORT, eax
    mov ecx, 0x3A090
    mov ebx, [ecx]
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0x6EE53240
    mov ecx, 0x42EF0956
    mov ebx, 0x29215E5B
    xchg ebx, ecx
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov edi, 0x84E0085A
    mov ebp, 0x954292A1
    xor ebp, 0xF5A8DCB9
    mov eax, [fs:bp + di + 20]
    out DATA_PORT, eax
    mov edx, 0x7AB4D
    mov dx, word [0x3A095]
    lea eax, [edx]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x431EB
    lea ebx, [eax + 4]
    mov eax, [ebx + 127]
    out DATA_PORT, eax
    mov edx, 0x354303AE
    mov eax, 0xD8AFC0AF
    imul dx, ax
    mov eax, [edx - 0x353D2F9E]
    out DATA_PORT, eax
    mov edx, 0xDAD945B
    lea eax, [edx - 0xDA95533]
    out DATA_PORT, eax
    mov ecx, 0x7C9CE
    mov eax, 0xED630F90
    xadd ch, al
    push dword [nosplit ecx * 2 - 0xA06F4]
    pop eax
    out DATA_PORT, eax
    clc
    mov eax, 0x80030928
    rcl eax, 1
    inc dword [eax * 4 - 0x119F30]
    dec dword [eax * 4 - 0x119F30]
    mov eax, [eax * 4 - 0x119F30]
    out DATA_PORT, eax
    mov esi, 0x2DB0BE2E
    stc
    adc si, word [0x3A098]
    mov eax, [esi * 8 - 0x6D7C26D2]
    out DATA_PORT, eax
    mov ebp, 0x978999F
    mov ebx, 0xF68C5EF9
    mov ecx, 0x8181673D
    mov bh, cl
    mov eax, [ebx + ebp]
    out DATA_PORT, eax
    mov ecx, 0xEB6C3A5D
    mov eax, 0x9820C08D
    mov ebx, 0x19298D14
    shrd eax, ebx, 8
    mov eax, [ecx + eax * 1]
    out DATA_PORT, eax
    mov edi, 0xFFE7B9F4
    mov edx, 0x79256
    not dh
    mov eax, [edi + edx * 4]
    out DATA_PORT, eax
    mov edi, 0xFFF9230C
    mov edx, 0x59F0A
    mov eax, 0x55192D02
    add dl, al
    mov eax, [edi + edx * 2]
    out DATA_PORT, eax
    mov ecx, 0x324B
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x51051
    les esi, [0x39F10]
    mov eax, [esi + ecx * 4]
    out DATA_PORT, eax
    mov edi, 0x58CB94FB
    mov esi, 0x69CE67E4
    rol si, 5
    mov eax, [edi + esi * 4 + 12]
    out DATA_PORT, eax
    mov edx, 0xDDF852C7
    mov ecx, 0x71FE1E0A
    shl ecx, 2
    mov eax, [edx + ecx * 8 - 0x1DB5CF67]
    out DATA_PORT, eax
    mov ecx, 0x98266E31
    mov edi, 0x21FBCE82
    mov ebx, 0x21260DAA
    add di, bx
    mov eax, [ecx + edi * 1 + 0x45E44931]
    out DATA_PORT, eax
    mov eax, 0xC16EC492
    mov esi, 0xAF442D2F
    xor esi, 0xAF42F617
    lea eax, [esi + eax * 2 + 0x7D22CD14]
    out DATA_PORT, eax
    mov ebx, 0xD98C933
    mov edx, 0x7694C181
    add bh, dl
    mov eax, [ebx + ebx * 2 - 0x28C4D671]
    out DATA_PORT, eax
    BEGIN
    mov esi, 0xFFD883E8
    mov edi, 0x51B70
    mov ebx, 0x58CF708E
    add di, bx
    push dword [esi + edi * 8 - 4]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0xDCDA4927
    lea esi, [ebx + 4]
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov edx, 0x6C5FDBD9
    imul esi, edx, byte 13
    fld dword [fs:si]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x3D1E3944
    dec bh
    mov eax, [fs:bx + 0x9EBF]
    out DATA_PORT, eax
    mov edx, 0xE78548F1
    mov ebx, edx
    push dword [fs:bx + 100]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x79A91E91
    mov ebx, 0x776136C8
    mov ecx, 0x343AED61
    mov bl, ch
    push dword [fs:bx + di]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x82FD34D0
    mov ebx, 0x2E356637
    stc
    rcl bl, 1
    fld dword [fs:bx + di + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0xFFF9740A
    neg ebp
    mov eax, [ebp]
    out DATA_PORT, eax
    mov edx, 0x6571A
    sub edx, byte 5
    mov eax, [edx + 100]
    out DATA_PORT, eax
    mov eax, 0x57414B40
    shl ax, 1
    movsx eax, word [eax - 0x5739EF20]
    out DATA_PORT, eax
    mov eax, 0x2F58682D
    mov dword [0x39F00], 0xB863A166
    xchg eax, [0x39F00]
    fld dword [eax + 0x47A34201]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x40E6E
    shl bl, 3
    fld dword [nosplit ebx * 2 - 0x242BC]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x286756E4
    xor esi, 0x868EDCDF
    mov eax, [esi * 4 + 0x446098B8]
    out DATA_PORT, eax
    mov esi, 0x771FEF8D
    mov dword [0x39F00], 0x62C96
    xchg esi, [0x39F00]
    mov eax, [esi * 8 - 0x2B1090]
    out DATA_PORT, eax
    mov eax, 0xA7B01F0C
    mov ecx, 0xA7AA62EE
    not ecx
    mov eax, [ecx + eax]
    out DATA_PORT, eax
    mov ebx, 0x8E68AF55
    mov ebp, 0x719F59AE
    add bp, word [0x3A09C]
    mov eax, [ebx + ebp * 1]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x19446198
    mov edi, 0x39B0FEB2
    mov edx, 0x384AC0DA
    xadd di, dx
    mov eax, [ecx + edi * 4]
    out DATA_PORT, eax
    mov eax, 0xB3E41F66
    mov ecx, 0x2610F085
    shl ch, 3
    mov eax, [eax + ecx * 2]
    out DATA_PORT, eax
    mov ebp, 0x100DC63E
    mov edx, 0xBFCE47D6
    ror dl, 1
    mov eax, [edx + ebp * 4]
    out DATA_PORT, eax
    mov ebp, 0xFFF4A450
    mov edx, 0x4120E
    mov eax, 0xC523AE6C
    imul dx, ax
    movsx eax, word [ebp + edx * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x98541687
    mov eax, 0x68E4D930
    lea eax, [ebp + eax * 8 + 0x208B1F3E]
    out DATA_PORT, eax
    mov ebp, 0xCD461507
    mov eax, [0x3A0A0]
    lea eax, [ebp + eax * 1 + 0x32BBEA48]
    out DATA_PORT, eax
    mov edi, 0x160FCC
    mov edx, 0x29161A05
    mov byte [0x39F20], 0x96
    xchg dh, [0x39F20]
    mov eax, [edx + edi * 2 - 0x293B3A6C]
    out DATA_PORT, eax
    mov ecx, 0xBF9AD2AC
    add ecx, [0x3A0A4]
    fld dword [ecx + ecx * 2 - 0x69FB6907]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0xC253DBA2
    mov ebx, 0x47B64507
    stc
    rcl bl, 1
    lea eax, [esi + ebx * 8 - 4]
    out DATA_PORT, eax
    mov eax, 0x19D75195
    imul ebp, eax, byte 13
    fld dword [fs:bp + 6]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x2570097E
    ror bl, 1
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x51253473
    mov ecx, 0xEC3DE110
    mov bl, cl
    fld dword [fs:bx + 0xD0C2]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x4B64B82B
    mov ebx, 0xC0BD71B2
    xadd ebx, eax
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov esi, 0x78D01428
    mov ebx, 0x369E1DE3
    not bh
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov esi, 0x3DB32651
    mov ebx, 0x575A2293
    shl bh, 1
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov ebx, 0x3A0A8
    mov eax, [ebx]
    mov eax, [eax]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x4E7E4
    add cl, byte [0x3A0AD]
    movzx eax, byte [ecx - 8]
    out DATA_PORT, eax
    mov eax, 0x9DC5E8EF
    mov dword [0x39F00], 0xD17A544E
    xchg eax, [0x39F00]
    inc dword [eax + 0x2E8AFEB6]
    dec dword [eax + 0x2E8AFEB6]
    mov eax, [eax + 0x2E8AFEB6]
    out DATA_PORT, eax
    mov eax, 0xBD488CA9
    inc eax
    movzx eax, byte [eax + 0x42BBF8C1]
    out DATA_PORT, eax
    mov eax, 0x73214
    mov byte [0x39F20], 0x9E
    xchg al, [0x39F20]
    inc dword [nosplit eax * 2 - 0x9809C]
    dec dword [nosplit eax * 2 - 0x9809C]
    mov eax, [nosplit eax * 2 - 0x9809C]
    out DATA_PORT, eax
    mov eax, 0x7DBA85E8
    dec eax
    fld dword [eax * 4 + 0x91CAFE4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x59A81
    cmp al, al
    setz ah
    mov eax, [eax * 8 - 0x234208]
    out DATA_PORT, eax
    mov edx, 0x31215
    mov esi, 0xFFFB8AF8
    not esi
    mov eax, [esi + edx]
    out DATA_PORT, eax
    mov ebp, 0x4B8EF7B6
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xB476235E
    les edi, [0x39F10]
    push dword [ebp + edi * 1]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x9EFE3FC
    mov ecx, 0x427A925A
    not ecx
    fld dword [edx + ecx * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0xA1DD91E0
    mov eax, 0x2F149E12
    add al, 0x9C
    lea eax, [ebx + eax * 2]
    out DATA_PORT, eax
    mov esi, 0x111E4D1F
    mov ebx, 0xBB8ACE45
    xor bh, byte [0x3A0B0]
    mov eax, [ebx + esi * 4]
    out DATA_PORT, eax
    mov edx, 0x6D43E9C4
    mov eax, 0x12581EB7
    rol eax, 1
    mov eax, [edx + eax * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x8E340B65
    mov ecx, 0x229679D5
    inc ecx
    push dword [ebp + ecx * 8 + 0x5D1E9827]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x45763E2E
    mov ecx, 0xCB886B5D
    rol ecx, 3
    fld dword [edi + ecx * 1 + 0x5E4C19B8]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0x3B91D222
    mov ecx, 0x93DE7E4B
    inc cx
    mov eax, [ecx + edx * 2 - 0xAFD2226]
    out DATA_PORT, eax
    mov ebp, 0x4DEAA329
    shr bp, 4
    lea eax, [ebp + ebp * 2 + 0x16468F74]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xD0470514
    mov ebx, 0x25F764C3
    stc
    sbb bh, byte [0x3A0B6]
    inc dword [eax + ebx * 8 - 4]
    dec dword [eax + ebx * 8 - 4]
    mov eax, [eax + ebx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0xA3D933CE
    rol bh, 3
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x8440022B
    push word 0x3887
    pop bx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebp, 0xEEFA5088
    inc bp
    fld dword [fs:bp + 0x6A38]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    clc
    mov ebp, 0xDD7C9B57
    rcl ebp, 1
    movzx eax, byte [fs:bp + 100]
    out DATA_PORT, eax
    mov ebp, 0xFC204C68
    mov esi, 0x230F6644
    push word 0xEFE9
    pop si
    mov eax, [fs:si + bp]
    out DATA_PORT, eax
    mov ebx, 0x6FBD12C4
    mov edi, 0xD2801A13
    shl edi, 2
    push dword [fs:di + bx + 20]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x6B53D
    dec al
    inc dword [eax]
    dec dword [eax]
    mov eax, [eax]
    out DATA_PORT, eax
    mov ebx, 0x48897
    ror bh, 1
    inc dword [ebx + 16]
    dec dword [ebx + 16]
    mov eax, [ebx + 16]
    out DATA_PORT, eax
    mov edx, 0xA8B271A7
    mov eax, 0xA8BC0EA
    mov dx, ax
    lea eax, [edx + 0x57519FFA]
    out DATA_PORT, eax
    mov eax, 0x594AE
    mov byte [0x39F20], 0x45
    xchg ah, [0x39F20]
    movzx eax, byte [eax + 0xFDBE]
    out DATA_PORT, eax
    mov ecx, 0xF3266B38
    mov cl, byte [0x3A0BA]
    mov eax, [nosplit ecx * 2 + 0x19BA93EC]
    out DATA_PORT, eax
    mov edi, 0xAA160E5E
    bswap edi
    mov eax, [edi * 4 - 0x78335388]
    out DATA_PORT, eax
    mov eax, 0x706C99E3
    rol ah, 3
    mov eax, [eax * 8 + 0x7C9F3794]
    out DATA_PORT, eax
    mov eax, 0xECADA0D8
    mov ecx, 0x13592430
    mov edx, 0xE794CDCD
    xadd ecx, edx
    movzx eax, byte [edx + eax]
    out DATA_PORT, eax
    mov ebx, 0xC11EB453
    mov eax, 0x3EE7F17D
    shr ah, 1
    mov eax, [ebx + eax * 1]
    out DATA_PORT, eax
    BEGIN
    mov ebp, 0xB94078FA
    mov ecx, 0xD1B1AD30
    mov cl, 0xCB
    push dword [ebp + ecx * 4]
    pop eax
    out DATA_PORT, eax
    mov ebp, 0xFFFB4F5C
    mov ecx, 0x49835
    stc
    adc cl, 0x80
    mov eax, [ebp + ecx * 2]
    out DATA_PORT, eax
    mov ecx, 0x16E93AE2
    mov eax, 0xA462828C
    inc eax
    mov eax, [eax + ecx * 4]
    out DATA_PORT, eax
    mov ecx, 0xCA0A125E
    mov ebx, 0xD7EECA1
    shl bl, 3
    inc dword [ecx + ebx * 4 + 12]
    dec dword [ecx + ebx * 4 + 12]
    mov eax, [ecx + ebx * 4 + 12]
    out DATA_PORT, eax
    mov ebx, 0xF6ED269B
    mov ecx, 0x7A89C
    mov edx, 0x53C71022
    add cl, dl
    mov eax, [ebx + ecx * 8 + 0x8DAA2ED]
    out DATA_PORT, eax
    mov ebp, 0xFEFA2204
    mov edx, 0x16E3D639
    stc
    adc dl, 0x2D
    movsx eax, word [ebp + edx * 1 - 0x15D7151F]
    out DATA_PORT, eax
    mov edx, 0xE6C23F06
    mov eax, 0x61731
    not ah
    mov eax, [eax + edx * 2 + 0x3278FB23]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x4D2C6AE0
    les ebx, [0x39F10]
    lea eax, [ebx + ebx * 2 + 0x188216D8]
    out DATA_PORT, eax
    mov ecx, 0xFFCAAF84
    mov eax, 0x78C36
    rol ah, 3
    inc dword [ecx + eax * 8 - 4]
    dec dword [ecx + eax * 8 - 4]
    mov eax, [ecx + eax * 8 - 4]
    out DATA_PORT, eax
    mov edi, 0x786B32DB
    mov dword [0x39F00], 0x43E21A1E
    xchg edi, [0x39F00]
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebp, 0x83D04EC2
    stc
    rcr bp, 1
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov esi, 0xA3A49935
    rol esi, 1
    inc dword [fs:si + 0x2FBD]
    dec dword [fs:si + 0x2FBD]
    mov eax, [fs:si + 0x2FBD]
    out DATA_PORT, eax
    mov ecx, 0x48A43A3
    mov ebp, 0xD70BEC19
    xadd ecx, ebp
    movsx eax, word [fs:bp + 100]
    out DATA_PORT, eax
    mov edi, 0x28B61C7A
    clc
    mov ebx, 0xFA4119DB
    rcl ebx, 1
    movsx eax, word [fs:bx + di]
    out DATA_PORT, eax
    mov esi, 0x603C48B0
    mov ecx, 0x7156577F
    mov ebx, ecx
    fld dword [fs:bx + si + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x3A0BC
    mov eax, [ebx]
    mov eax, [eax]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x76364
    mov edx, 0x17A79CE1
    imul cx, dx
    movsx eax, word [ecx + 100]
    out DATA_PORT, eax
    mov edx, 0x3A0C0
    mov eax, [edx]
    movsx eax, word [eax - 0x1F43]
    out DATA_PORT, eax
    mov edi, 0xC0AA78FB
    mov ebx, 0x39ADA54F
    xchg di, bx
    mov eax, [edi + 0x3F5B379B]
    out DATA_PORT, eax
    mov ecx, 0xABC119A5
    mov edx, 0x68A692DF
    imul cx, dx
    mov eax, [nosplit ecx * 2 - 0x577D68D8]
    out DATA_PORT, eax
    mov eax, 0x5B546
    mov ebx, 0x47683F61
    mov ax, bx
    movsx eax, word [eax * 4 - 0xE0520]
    out DATA_PORT, eax
    mov edi, 0x17A5A87A
    xor edi, [0x3A0C4]
    mov eax, [edi * 8 - 0x3686DA]
    out DATA_PORT, eax
    mov eax, 0x135E4
    mov ebx, 0x62CB8
    stc
    adc bl, 0x29
    mov eax, [ebx + eax]
    out DATA_PORT, eax
    mov edi, 0x81814FE3
    mov eax, 0x7E82F227
    fld dword [edi + eax * 1]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x8A04CA68
    mov eax, 0x5D80A85B
    mov ecx, 0xED5BCEB2
    add al, cl
    mov eax, [esi + eax * 4]
    out DATA_PORT, eax
    mov esi, 0x83B7B72
    mov ebx, 0x7BE5BB98
    shl bh, 1
    mov eax, [esi + ebx * 2]
    out DATA_PORT, eax
    mov esi, 0x1A647B61
    mov ebp, 0x8677223E
    xor ebp, [0x3A0C8]
    push dword [ebp + esi * 4]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x88B8851C
    mov edx, 0x1DD30302
    stc
    rcr dl, 1
    mov eax, [esi + edx * 4 + 12]
    out DATA_PORT, eax
    mov edx, 0xEA57778F
    mov ecx, 0xFE41F89B
    mov ebx, 0x1C4DA31
    xadd ebx, ecx
    mov eax, [edx + ebx * 8 + 0x15785016]
    out DATA_PORT, eax
    mov esi, 0x7F3D512E
    mov ecx, 0xF43C27F6
    movsx cx, byte [0x3A0CD]
    push dword [esi + ecx * 1 - 0x7373EDDA]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x44B14EB
    mov edx, 0x591B5942
    mov ecx, 0x21828C0B
    xchg dh, ch
    movzx eax, byte [edx + edi * 2 - 0x61AB5D96]
    out DATA_PORT, eax
    mov edi, 0x5AC27
    inc edi
    movsx eax, word [edi + edi * 2 - 0xA61C8]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0xABBAF709
    mov eax, 0x4A89504B
    mov ecx, 0x2B2B2651
    imul ax, cx
    mov eax, [edx + eax * 8 - 4]
    out DATA_PORT, eax
    mov ebp, 0x16415DA0
    inc ebp
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov edi, 0x7D7A1A4C
    rol edi, 1
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebp, 0xDA0541A1
    sub ebp, byte 5
    push dword [fs:bp + 0x6AD3]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x135DB302
    mov ebx, 0xDAD8E908
    shld esi, ebx, 4
    mov eax, [fs:si + 100]
    out DATA_PORT, eax
    mov ebx, 0xD56C1A27
    mov edi, 0x74360AF0
    mov ecx, 0x64DA2D64
    xadd di, cx
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov edi, 0xE8363279
    mov ebx, 0x18E0C984
    not ebx
    mov eax, [fs:bx + di + 20]
    out DATA_PORT, eax
    mov ecx, 0x4FD0C
    add ch, byte [0x3A0D0]
    movzx eax, byte [ecx]
    out DATA_PORT, eax
    mov edx, 0xAD7AF57B
    mov dword [0x39F00], 0x59987
    xchg edx, [0x39F00]
    mov eax, [edx + 100]
    out DATA_PORT, eax
    mov ebx, 0x13EBFCEE
    mov edx, 0x9296D963
    shld ebx, edx, 4
    mov eax, [ebx - 0x3EB8B921]
    out DATA_PORT, eax
    mov eax, 0xFB36738
    mov edx, 0x8C5183EA
    xadd ax, dx
    mov eax, [eax - 0xFAF5F56]
    out DATA_PORT, eax
    mov ebx, 0xB1AAAB71
    not bh
    mov eax, [nosplit ebx * 2 - 0x634FE3EE]
    out DATA_PORT, eax
    mov eax, 0xCF582999
    mov edx, eax
    mov eax, [edx * 4 - 0x3D597898]
    out DATA_PORT, eax
    mov edx, 0x2840C2CF
    cmp al, al
    setz dh
    movzx eax, byte [edx * 8 - 0x41F8FB5C]
    out DATA_PORT, eax
    mov esi, 0xD7E25C1
    mov ecx, 0xF286E40A
    add cx, word [0x3A0D4]
    lea eax, [ecx + esi]
    out DATA_PORT, eax
    mov eax, 0x9F521A27
    mov ecx, 0x7572B360
    bswap ecx
    mov eax, [eax + ecx * 1]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0xFFF4DA4C
    mov ebx, 0x284579B1
    xor ebx, 0x284142D3
    mov eax, [edx + ebx * 4]
    out DATA_PORT, eax
    mov esi, 0x24386B8E
    mov ecx, 0x6DE7D6FB
    mov ch, byte [0x3A0D8]
    mov eax, [esi + ecx * 2]
    out DATA_PORT, eax
    mov ebp, 0x22297695
    mov edx, 0x776155EA
    stc
    sbb dl, byte [0x3A0DE]
    lea eax, [edx + ebp * 4]
    out DATA_PORT, eax
    mov eax, 0x964F7D80
    mov ecx, 0x5A6EACD5
    stc
    sbb ch, byte [0x3A0E1]
    mov eax, [eax + ecx * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0x91D257A0
    mov edx, 0x8BC17A63
    mov eax, 0xFF6B12C7
    add dx, ax
    push dword [ecx + edx * 8 + 0x1028813C]
    pop eax
    out DATA_PORT, eax
    mov esi, 0xC6E67A02
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x4D3344C0
    les ebx, [0x39F10]
    mov eax, [esi + ebx * 1 - 0x1413974A]
    out DATA_PORT, eax
    mov esi, 0xDDE2E038
    mov edx, 0xC1894BA4
    rol dx, 5
    mov eax, [edx + esi * 2 - 0x7D48F089]
    out DATA_PORT, eax
    mov ecx, 0xDE3F2A92
    imul ebp, ecx, byte 13
    inc dword [ebp + ebp * 2 + 0x2464B70E]
    dec dword [ebp + ebp * 2 + 0x2464B70E]
    mov eax, [ebp + ebp * 2 + 0x2464B70E]
    out DATA_PORT, eax
    mov edi, 0xFFE17364
    mov ebx, [0x3A0E4]
    mov eax, [edi + ebx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0xDFC81806
    stc
    adc bh, 0xDA
    push dword [fs:bx]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0xFADE50E8
    mov edx, 0x8FCA9CFB
    add bx, dx
    movzx eax, byte [fs:bx]
    out DATA_PORT, eax
    mov ecx, 0xD0B94D8F
    lea ebp, [ecx + 4]
    mov eax, [fs:bp + 0x619C]
    out DATA_PORT, eax
    mov ebx, 0x2902644D
    ror bh, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov esi, 0x6CD30749
    mov ebx, 0x5DE23AE5
    neg bh
    fld dword [fs:bx + si]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0xAFA60D9C
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xE1CB3B97
    les esi, [0x39F10]
    mov eax, [fs:si + bp + 20]
    out DATA_PORT, eax
    mov ecx, 0xA2088787
    xor ecx, 0xA20D15DF
    mov eax, [ecx]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x49D07
    sub ecx, byte 5
    lea eax, [ecx + 100]
    out DATA_PORT, eax
    mov eax, 0x48AF3707
    xor ah, byte [0x3A0EA]
    inc dword [eax - 0x48A93A3F]
    dec dword [eax - 0x48A93A3F]
    mov eax, [eax - 0x48A93A3F]
    out DATA_PORT, eax
    mov eax, 0x48565
    push word 0x58
    pop ax
    movzx eax, byte [eax + 0x9686]
    out DATA_PORT, eax
    mov eax, 0xAC3FF794
    mov ebx, 0x58DF5E43
    xchg al, bh
    mov eax, [nosplit eax * 2 - 0x5879574D]
    out DATA_PORT, eax
    mov eax, 0x2790C3F8
    mov edx, 0xAE1E8B29
    xadd ax, dx
    mov eax, [eax * 4 + 0x61C389C4]
    out DATA_PORT, eax
    mov edx, 0x49D559C8
    shl dh, 1
    fld dword [edx * 8 - 0x4EA74D18]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edi, 0xDEBAB765
    mov eax, 0x2149954F
    neg ah
    movsx eax, word [eax + edi]
    out DATA_PORT, eax
    mov esi, 0xC3D2E766
    mov ebx, 0x3C31DF46
    add bh, 0x84
    lea eax, [esi + ebx * 1]
    out DATA_PORT, eax
    mov eax, 0x7CF45078
    mov ebx, 0x20C4E585
    inc dword [eax + ebx * 4]
    dec dword [eax + ebx * 4]
    mov eax, [eax + ebx * 4]
    out DATA_PORT, eax
    mov eax, 0x64FDBA8B
    mov ebx, 0x19B0854D
    rol ebx, 3
    fld dword [eax + ebx * 2]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x9CE
    mov esi, 0x51DAA
    push word 0x2CB9
    pop si
    mov eax, [esi + ecx * 4]
    out DATA_PORT, eax
    mov ebp, 0x6B392DA0
    mov eax, 0xA5334016
    inc ax
    mov eax, [ebp + eax * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x68F1209E
    mov eax, 0x515BF59
    dec eax
    push dword [ebp + eax * 8 + 0x6E6732A6]
    pop eax
    out DATA_PORT, eax
    mov ebp, 0xF7C4DD2B
    mov eax, 0x64EDE
    inc ah
    push dword [ebp + eax * 1 + 0x83A7649]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x7FB79F29
    mov ebx, 0x283A4FF0
    mov ecx, 0x62A888D3
    mov bl, cl
    mov eax, [ebx + edi * 2 - 0x27A1CEAD]
    out DATA_PORT, eax
    mov ebx, 0x2CC0F624
    xor ebx, 0x6B1EB2C1
    fld dword [ebx + ebx * 2 + 0x286BBB6D]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    BEGIN
    mov esi, 0xFFCA4B50
    mov ecx, 0x7D02A
    shl cx, 1
    mov eax, [esi + ecx * 8 - 4]
    out DATA_PORT, eax
    mov esi, 0x104F3E68
    shr si, 4
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov ebx, 0x2E9B6B11
    shr bx, 4
    push dword [fs:bx]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x941DB425
    mov edx, 0x924C7A63
    imul esi, edx
    mov eax, [fs:si + 0x6FDB]
    out DATA_PORT, eax
    mov ebx, 0xB41C3C7B
    dec bl
    inc dword [fs:bx + 100]
    dec dword [fs:bx + 100]
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0x1B2B1637
    mov ebx, 0xECF42DA5
    mov bx, word [0x3A0ED]
    inc dword [fs:bx + di]
    dec dword [fs:bx + di]
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov ebx, 0x7C595B45
    mov edi, 0xBCBF6914
    mov edx, 0xB36B276A
    add di, dx
    movzx eax, byte [fs:di + bx + 20]
    out DATA_PORT, eax
    mov ebp, 0x56A9E
    inc dword [ebp]
    dec dword [ebp]
    mov eax, [ebp]
    out DATA_PORT, eax
    mov eax, 0x57E19
    shl al, 1
    mov eax, [eax - 128]
    out DATA_PORT, eax
    mov edx, 0x222ACFE0
    lea edi, [edx + 4]
    mov eax, [edi - 0x22242D80]
    out DATA_PORT, eax
    mov edx, 0xB20FA97B
    shl dh, 1
    mov eax, [edx + 0x4DF86A3A]
    out DATA_PORT, eax
    mov edx, 0x31B51D6F
    mov ecx, 0x2A58894D
    xadd dx, cx
    mov eax, [nosplit edx * 2 - 0x6366DEAF]
    out DATA_PORT, eax
    mov eax, 0x85AD12DB
    mov ax, 0xE651
    mov eax, [eax * 4 - 0x16AFE06A]
    out DATA_PORT, eax
    mov edi, 0xAA3276F2
    dec edi
    mov eax, [edi * 8 - 0x518C0F14]
    out DATA_PORT, eax
    mov ebx, 0x719D1BF4
    mov ecx, 0x7198B320
    neg ecx
    fld dword [ecx + ebx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edi, 0xCBA0D1B2
    mov eax, 0x34642C09
    inc ax
    mov eax, [edi + eax * 1]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0xFFF19D64
    mov ecx, 0x50CFD
    mov eax, 0xCE0E2E5C
    xadd cx, ax
    movzx eax, byte [edi + ecx * 4]
    out DATA_PORT, eax
    mov ebp, 0x35E05760
    mov ecx, 0x65122031
    stc
    sbb cl, byte [0x3A0F3]
    push dword [ebp + ecx * 2]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x3FFFD17D
    mov eax, 0x532B0
    dec eax
    mov eax, [eax + esi * 4]
    out DATA_PORT, eax
    mov edx, 0xFFEF12A8
    mov ebx, 0x57F87
    mov edi, 0xA85F0FC1
    xadd ebx, edi
    movzx eax, byte [edx + edi * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x159C18A9
    mov ebx, 0xEA411AD7
    stc
    rcr bx, 1
    push dword [ebp + ebx * 8 - 0x67A39F2D]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x4ED32D3F
    mov eax, 0xD7A1E830
    mov ecx, 0xC8B6A8B7
    mov ah, cl
    mov eax, [esi + eax * 1 - 0x266FF15F]
    out DATA_PORT, eax
    mov esi, 0xA82141C0
    mov edx, 0x3CB9F22
    stc
    adc dl, 0x4A
    mov eax, [edx + esi * 2 - 0x54093314]
    out DATA_PORT, eax
    mov eax, [0x3A0F4]
    fld dword [eax + eax * 2 + 0x6DB7D882]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0xFFCE8263
    mov edx, 0x78224
    shl dh, 3
    movzx eax, byte [ecx + edx * 8 - 4]
    out DATA_PORT, eax
    mov esi, 0xF04B0BFB
    sub esi, byte 5
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov ebx, 0x575A97D3
    mov ecx, 0x370A2895
    imul ebx, ecx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0xDC587425
    mov dword [0x39F00], 0x1AAE5EAE
    xchg ebx, [0x39F00]
    fld dword [fs:bx + 0x1D6C]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x600267F5
    mov edi, eax
    movsx eax, word [fs:di + 100]
    out DATA_PORT, eax
    mov ebp, 0xC5DD2704
    mov ebx, 0x37406870
    mov esi, ebx
    mov eax, [fs:si + bp]
    out DATA_PORT, eax
    mov esi, 0x4ED13CCF
    mov ebp, 0x53CE37F6
    mov bp, 0x84B9
    movsx eax, word [fs:bp + si + 20]
    out DATA_PORT, eax
    mov ebx, 0x43D09
    lea ebp, [ebx + 4]
    lea eax, [ebp]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x67B42
    mov esi, 0xF1CF6D15
    xadd eax, esi
    movsx eax, word [esi - 128]
    out DATA_PORT, eax
    mov ecx, 0xE4FAB4A2
    mov ebx, 0xE883D589
    add cx, bx
    mov eax, [ecx + 0x1B0AD119]
    out DATA_PORT, eax
    mov ecx, 0xB0BA97E1
    add cx, word [0x3A0F8]
    mov eax, [ecx + 0x4F4D24DB]
    out DATA_PORT, eax
    mov edx, 0x4BE5BBF
    mov ebx, 0x2CD7BF00
    shrd edx, ebx, 8
    mov eax, [nosplit edx * 2 - 0x3A38A]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x7BDE5954
    les edx, [0x39F10]
    mov eax, [edx * 4 + 0x108E6551]
    out DATA_PORT, eax
    mov edx, 0x5D534
    mov dx, word [0x3A0FD]
    push dword [edx * 8 - 0x22EB74]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x3C5813FA
    mov ebx, 0xC3AEB9D7
    dec ebx
    mov eax, [ebx + edx]
    out DATA_PORT, eax
    mov edx, 0x5541CC22
    mov ecx, 0xAAC53217
    movsx cx, byte [0x3A100]
    inc dword [edx + ecx * 1]
    dec dword [edx + ecx * 1]
    mov eax, [edx + ecx * 1]
    out DATA_PORT, eax
    mov ecx, 0xC5568318
    push dword 0x8EAC21E4
    pop ebx
    mov eax, [ecx + ebx * 4]
    out DATA_PORT, eax
    mov edi, 0xA55F4C9E
    mov esi, 0xD6A95888
    rol esi, 1
    mov eax, [edi + esi * 2]
    out DATA_PORT, eax
    mov esi, 0x9411
    mov eax, 0x70004961
    mov edx, 0x539BB4C4
    shld eax, edx, 4
    inc dword [eax + esi * 4]
    dec dword [eax + esi * 4]
    mov eax, [eax + esi * 4]
    out DATA_PORT, eax
    mov eax, 0xC0A0BC74
    mov edx, 0xFD8D7E9
    dec dh
    mov eax, [eax + edx * 4 + 12]
    out DATA_PORT, eax
    mov ebx, 0x62B06D36
    mov edx, 0x5F5EE
    shr dx, 4
    lea eax, [ebx + edx * 8 - 0x62D3ED1D]
    out DATA_PORT, eax
    mov esi, 0xFC79DCE5
    mov ebx, 0x304C1ED3
    cmp al, al
    setz bh
    mov eax, [esi + ebx * 1 - 0x2CC18ADD]
    out DATA_PORT, eax
    mov ebx, 0xEEEDA167
    mov edx, 0xB4AE9B93
    mov ecx, 0xBFD01E27
    add ecx, edx
    mov eax, [ecx + ebx * 2 - 0x5255EA62]
    out DATA_PORT, eax
    mov ecx, 0x4F1F4
    stc
    adc cl, 0x59
    mov eax, [ecx + ecx * 2 - 0x792A9]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x9B171A11
    mov ecx, 0xAC9E0DC6
    shl cl, 1
    mov eax, [eax + ecx * 8 - 4]
    out DATA_PORT, eax
    mov ebp, 0x6AFCEA0A
    not ebp
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov ebx, 0xB66706BF
    movsx bx, byte [0x3A106]
    push dword [fs:bx]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x4DB4543D
    rol si, 5
    push dword [fs:si + 0xE8ED]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x7A722E72
    ror bh, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0x42D046F1
    mov ebx, 0x1F4C4966
    mov bh, byte [0x3A109]
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov esi, 0x13731797
    mov ebx, 0xFE1739DA
    xor bl, byte [0x3A10C]
    fld dword [fs:bx + si + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0x65F60
    shl bp, 1
    movzx eax, byte [ebp]
    out DATA_PORT, eax
    mov edx, 0x7AF72
    neg dh
    mov eax, [edx - 128]
    out DATA_PORT, eax
    mov ebx, 0x8D69D45E
    xor ebx, [0x3A110]
    lea eax, [ebx + 0x3077]
    out DATA_PORT, eax
    mov edx, 0x4EA4C
    mov eax, 0xCA4A174D
    xchg dh, ah
    mov eax, [edx + 0x2A00C]
    out DATA_PORT, eax
    mov ebx, 0x12BC8A49
    cmp al, al
    setnz bl
    mov eax, [nosplit ebx * 2 - 0x25721387]
    out DATA_PORT, eax
    mov ebx, 0x77627
    neg bl
    mov eax, [ebx * 4 - 0x17DB1E]
    out DATA_PORT, eax
    mov edx, 0xE3B9BED5
    mov dl, byte [0x3A115]
    movsx eax, word [edx * 8 - 0x1DC634E8]
    out DATA_PORT, eax
    mov ebp, 0xA2DEB45E
    mov ebx, 0x5D26A7D3
    cmp al, al
    setz bh
    movzx eax, byte [ebx + ebp]
    out DATA_PORT, eax
    mov edx, 0x2E0CD362
    mov ecx, 0xD1F89A1C
    mov ebx, 0x57A9DEE6
    add cx, bx
    mov eax, [edx + ecx * 1]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x348A43D8
    mov edi, 0xF96F5F56
    rol edi, 1
    mov eax, [ecx + edi * 4]
    out DATA_PORT, eax
    mov ebp, 0xF0C62670
    mov eax, 0x79F70BE
    mov edx, 0x91DC40F1
    xchg ah, dh
    lea eax, [ebp + eax * 2]
    out DATA_PORT, eax
    mov ecx, 0xB8DEC55
    mov edx, 0xD1D01AF3
    mov byte [0x39F20], 0x1E
    xchg dl, [0x39F20]
    push dword [edx + ecx * 4]
    pop eax
    out DATA_PORT, eax
    mov esi, 0xA65DCF20
    mov ebx, 0x966AEE8B
    not bh
    push dword [esi + ebx * 4 + 12]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x58AEC5BF
    mov edx, 0xC5577B28
    stc
    rcl dl, 1
    fld dword [ecx + edx * 8 + 0x7C9CE14F]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0xCBB65F75
    mov eax, 0x744B7636
    mov ecx, 0x36B35B82
    mov al, ch
    fld dword [ebp + eax * 1 - 0x3FFD9FD8]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x1A8A6B10
    mov ebx, 0xF0A6658
    lea edx, [ebx + 4]
    movsx eax, word [edx + ecx * 2 - 0x4419F200]
    out DATA_PORT, eax
    mov ebx, 0xC03FF6FF
    ror bh, 1
    movzx eax, byte [ebx + ebx * 2 - 0x40B96759]
    out DATA_PORT, eax
    mov ebx, 0x5CA0FD4C
    mov ebp, 0x346CCE47
    push word 0xD2A4
    pop bp
    mov eax, [ebx + ebp * 8 - 4]
    out DATA_PORT, eax
    push dword 0x100F414E
    pop ebx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x6F651525
    xor bh, byte [0x3A11A]
    fld dword [fs:bx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x163323BA
    les ebx, [0x39F10]
    movzx eax, byte [fs:bx + 0x3997]
    out DATA_PORT, eax
    mov esi, 0x810FD5F1
    mov dword [0x39F00], 0x97FD3E65
    xchg esi, [0x39F00]
    mov eax, [fs:si + 100]
    out DATA_PORT, eax
    mov esi, 0x156E0E72
    mov ebx, 0x2DE85A3D
    shr bh, 1
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov ebp, 0x2D643FC6
    mov edi, 0x7C8E2A1
    rol edi, 3
    fld dword [fs:di + bp + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x7CF06
    mov edx, 0x54E4FE00
    add ah, dl
    mov eax, [eax]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0x71E0C
    not di
    mov eax, [edi + 4]
    out DATA_PORT, eax
    mov ecx, 0x9689144F
    mov eax, 0xEEC5FBA3
    imul ecx, eax
    fld dword [ecx - 0x52F5146D]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x2151AF7D
    cmp al, al
    setnz cl
    push dword [ecx - 0x214A1899]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x772D8161
    mov dword [0x39F00], 0x99D2A346
    xchg ecx, [0x39F00]
    movsx eax, word [nosplit ecx * 2 - 0x339E6780]
    out DATA_PORT, eax
    mov eax, 0xC5FF0102
    mov edx, 0xB40E1E68
    mov ah, dh
    mov eax, [eax * 4 - 0x17F4936F]
    out DATA_PORT, eax
    mov ecx, 0x64541
    mov eax, 0xA94003B9
    mov cl, ah
    push dword [ecx * 8 - 0x2CABD0]
    pop eax
    out DATA_PORT, eax
    mov ebp, 0x13ACA449
    mov eax, 0xEC59022C
    mov byte [0x39F20], 0xA6
    xchg ah, [0x39F20]
    mov eax, [eax + ebp]
    out DATA_PORT, eax
    mov eax, 0x862710B8
    mov ebx, 0x79DEAAC9
    mov ecx, 0x69698474
    add bh, cl
    mov eax, [eax + ebx * 1]
    out DATA_PORT, eax
    mov ebp, 0xFFE81A7C
    mov esi, 0x74E58
    mov si, 0x8E81
    mov eax, [ebp + esi * 4]
    out DATA_PORT, eax
    mov ebx, 0xFFF80D5E
    mov esi, 0x78416
    mov eax, 0xDA22E6F1
    xadd si, ax
    mov eax, [ebx + esi * 2]
    out DATA_PORT, eax
    mov esi, 0x3456FC4A
    mov ebx, 0x2EA84FFC
    stc
    rcr bx, 1
    mov eax, [ebx + esi * 4]
    out DATA_PORT, eax
    mov ebp, 0x7051C44
    mov edx, 0x3E4061E5
    mov eax, 0xA986F60E
    xchg dl, ah
    inc dword [ebp + edx * 4 + 12]
    dec dword [ebp + edx * 4 + 12]
    mov eax, [ebp + edx * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0xF5714F3
    mov ebx, 0x6F33523F
    add bh, byte [0x3A11F]
    movsx eax, word [eax + ebx * 8 + 0x7712A5AD]
    out DATA_PORT, eax
    mov edx, 0xD3263F54
    mov ebx, 0x5B8EE
    inc bx
    mov eax, [edx + ebx * 1 + 0x2CD84E81]
    out DATA_PORT, eax
    mov esi, 0x4133662A
    mov eax, 0xA0852838
    push word 0x5793
    pop ax
    lea eax, [eax + esi * 2 - 0x22E5AD5A]
    out DATA_PORT, eax
    mov edx, 0x7E2ABA42
    add dh, byte [0x3A122]
    mov eax, [edx + edx * 2 - 0x7A7A903E]
    out DATA_PORT, eax
    BEGIN
    mov esi, 0xBFF1AFEC
    mov ecx, 0x2802C4A9
    shl cl, 3
    push dword [esi + ecx * 8 - 4]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xA80A5868
    mov ebx, 0xC1525DDF
    xadd ecx, ebx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov esi, [0x3A124]
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov esi, 0x52F15AC8
    inc si
    mov eax, [fs:si + 0x1D30]
    out DATA_PORT, eax
    mov ebx, 0xFC1B2196
    mov ecx, 0x1678D960
    xchg bh, ch
    push dword [fs:bx + 100]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x64B726D8
    mov edi, 0xB30961D8
    mov edx, 0x59FFB729
    add di, dx
    inc dword [fs:di + bx]
    dec dword [fs:di + bx]
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov eax, 0x41B06
    shr al, 1
    push dword [eax]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xFFF8E632
    not ecx
    movsx eax, word [ecx + 16]
    out DATA_PORT, eax
    mov eax, 0x27CAF3B4
    shl ax, 1
    movsx eax, word [eax - 0x27C3E2D8]
    out DATA_PORT, eax
    mov eax, 0x55961
    xor al, byte [0x3A12B]
    mov eax, [eax + 0x13903]
    out DATA_PORT, eax
    mov edx, 0xF10CD8CE
    xor dh, byte [0x3A12C]
    movsx eax, word [nosplit edx * 2 + 0x1DED722C]
    out DATA_PORT, eax
    mov eax, 0x52D7EE8C
    stc
    adc ah, 0x83
    movsx eax, word [eax * 4 - 0x4B561CF2]
    out DATA_PORT, eax
    mov ecx, 0x58C85
    add cl, 0x61
    lea eax, [ecx * 8 - 0x260320]
    out DATA_PORT, eax
    mov edi, 0xFFFF6D8F
    mov eax, 0x505BD
    add ah, byte [0x3A130]
    mov eax, [eax + edi]
    out DATA_PORT, eax
    mov eax, 0xFFB9E882
    mov esi, [0x3A134]
    push dword [eax + esi * 1]
    pop eax
    out DATA_PORT, eax
    mov eax, 0xFFF11780
    mov edi, 0x5DB1C
    push word 0x8A23
    pop di
    fld dword [eax + edi * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xC6FE673C
    mov edx, 0x1C8449FE
    push word 0x6ED6
    pop dx
    mov eax, [eax + edx * 2]
    out DATA_PORT, eax
    mov ebp, 0x1C2F
    mov edx, 0x57C7A
    mov ebx, 0xBB9CCD40
    mov dl, bh
    movzx eax, byte [edx + ebp * 4]
    out DATA_PORT, eax
    mov edx, 0x85306148
    mov eax, 0x5EB44FA2
    rol ax, 5
    mov eax, [edx + eax * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0x29949FB8
    mov eax, 0xB8A28F9A
    add ah, 0xD
    fld dword [ecx + eax * 8 + 0x115CFBF0]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0xC8E9B750
    mov ebx, 0x70F93
    mov edx, 0x9DAB0779
    mov bx, dx
    mov eax, [esi + ebx * 1 + 0x37159807]
    out DATA_PORT, eax
    mov edi, 0x5D68BBD5
    mov eax, 0x44B33
    shl ax, 1
    mov eax, [eax + edi * 2 + 0x452E46C4]
    out DATA_PORT, eax
    mov edx, 0x3502E827
    mov eax, 0xF727F919
    imul edx, eax
    mov eax, [edx + edx * 2 - 0x11417D]
    out DATA_PORT, eax
    mov ecx, 0xFFDDFFD4
    mov ebx, 0x4A779
    stc
    rcr bh, 1
    lea eax, [ecx + ebx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0xB893807E
    add ebx, [0x3A138]
    movzx eax, byte [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x7D9A3044
    rol bh, 3
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x3BF19400
    mov ecx, 0xA5E30C91
    shld edi, ecx, 4
    mov eax, [fs:di + 0x6CF2]
    out DATA_PORT, eax
    mov ebx, 0xFF8247A3
    mov byte [0x39F20], 0xBC
    xchg bl, [0x39F20]
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov ebx, 0xE7C80E4B
    mov edi, 0x86436D8
    mov di, word [0x3A13E]
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov esi, 0xA89F5BB8
    mov ebx, 0x38F303A6
    inc bx
    push dword [fs:bx + si + 20]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x4D6D7
    shl bl, 1
    inc dword [ebx]
    dec dword [ebx]
    mov eax, [ebx]
    out DATA_PORT, eax
    mov ecx, 0x6C428
    mov eax, 0x2AE07CD9
    xadd cl, al
    push dword [ecx - 128]
    pop eax
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x1B7C7994
    add ecx, [0x3A140]
    movsx eax, word [ecx - 0x3D3D64B5]
    out DATA_PORT, eax
    mov edi, 0xDFF5FDB5
    stc
    adc di, word [0x3A145]
    lea eax, [edi + 0x200F0A30]
    out DATA_PORT, eax
    mov edx, 0x5C93CFB6
    mov eax, 0x7B1C90C5
    imul edx, eax
    fld dword [nosplit edx * 2 - 0x18F2D338]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x90D1912F
    inc ecx
    mov eax, [ecx * 4 - 0x433F7108]
    out DATA_PORT, eax
    mov ecx, 0x477E7
    rol cl, 3
    inc dword [ecx * 8 - 0x1CDAA8]
    dec dword [ecx * 8 - 0x1CDAA8]
    mov eax, [ecx * 8 - 0x1CDAA8]
    out DATA_PORT, eax
    mov ebx, 0xA90ED273
    mov eax, 0x3A148
    mov edx, [eax]
    mov eax, [edx + ebx]
    out DATA_PORT, eax
    mov ebp, 0x9A84DEDC
    mov ecx, 0xC07B0832
    ror ecx, 7
    fld dword [ebp + ecx * 1]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0xFFF36051
    clc
    mov esi, 0x80021DDB
    rcl esi, 1
    movzx eax, byte [edx + esi * 4]
    out DATA_PORT, eax
    mov ecx, 0x4C7E7AA6
    mov ebx, 0xD9C409B7
    stc
    sbb bl, byte [0x3A14F]
    mov eax, [ecx + ebx * 2]
    out DATA_PORT, eax
    mov edi, 0x2F296885
    mov ebp, 0x43623ADB
    mov bp, 0x8E7
    movsx eax, word [ebp + edi * 4]
    out DATA_PORT, eax
    mov edi, 0xFFEC0B8C
    mov ecx, 0x66DE2
    cmp al, al
    setz ch
    movzx eax, byte [edi + ecx * 4 + 12]
    out DATA_PORT, eax
    mov edx, 0x56B89CF8
    mov ecx, 0x7ED4E
    cmp al, al
    setz ch
    mov eax, [edx + ecx * 8 - 0x56EC24C5]
    out DATA_PORT, eax
    mov edi, 0xD5C06489
    mov edx, 0x3A150
    mov ecx, [edx]
    mov eax, [edi + ecx * 1 + 0x4DE0E5B8]
    out DATA_PORT, eax
    mov ebx, 0xC5F1C3B
    mov edx, [0x3A154]
    mov eax, [edx + ebx * 2 + 0x2AA42FFF]
    out DATA_PORT, eax
    mov eax, 0x41CDF9A1
    mov ecx, 0x4D266CC8
    xadd ax, cx
    mov eax, [eax + eax * 2 + 0x3A9D170D]
    out DATA_PORT, eax
    mov edx, 0x53CE77B
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xFF5922D5
    les eax, [0x39F10]
    mov eax, [edx + eax * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0xFF971758
    inc edi
    movsx eax, word [fs:di]
    out DATA_PORT, eax
    mov ebx, 0xBD681213
    stc
    sbb bl, byte [0x3A15B]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0xB52F5EE3
    inc ebx
    inc dword [fs:bx + 0x398E]
    dec dword [fs:bx + 0x398E]
    mov eax, [fs:bx + 0x398E]
    out DATA_PORT, eax
    mov esi, 0xECF35D2E
    stc
    rcr si, 1
    push dword [fs:si + 100]
    pop eax
    out DATA_PORT, eax
    mov esi, 0x696D525C
    mov ebx, 0xCC6854B3
    rol bx, 5
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov ebx, 0x2DC91AE3
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x5E4C3E55
    les edi, [0x39F10]
    inc dword [fs:di + bx + 20]
    dec dword [fs:di + bx + 20]
    mov eax, [fs:di + bx + 20]
    out DATA_PORT, eax
    mov ecx, 0x8002A4D4
    rol ecx, 1
    push dword [ecx]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x48CE0
    mov dx, 0x12F4
    mov eax, [edx + 16]
    out DATA_PORT, eax
    mov ebx, 0xC02D0449
    shl bh, 3
    mov eax, [ebx + 0x3FD80EC3]
    out DATA_PORT, eax
    mov eax, 0xE8AB3347
    inc eax
    mov eax, [eax + 0x175A166D]
    out DATA_PORT, eax
    mov edx, 0xC6379CE3
    mov ecx, 0x6FF8752D
    xchg dl, ch
    inc dword [nosplit edx * 2 + 0x73988EEA]
    dec dword [nosplit edx * 2 + 0x73988EEA]
    mov eax, [nosplit edx * 2 + 0x73988EEA]
    out DATA_PORT, eax
    mov ebx, 0xA4FA775
    mov dword [0x39F00], 0x7EED2
    xchg ebx, [0x39F00]
    mov eax, [ebx * 4 - 0x193D84]
    out DATA_PORT, eax
    mov edx, 0xB39FE553
    mov eax, 0x3C0363FE
    add dh, al
    push dword [edx * 8 + 0x630542A4]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x9690D008
    mov eax, 0x69768D5D
    stc
    adc ax, word [0x3A15E]
    mov eax, [eax + ecx]
    out DATA_PORT, eax
    mov ecx, 0xA1C44774
    mov ebx, 0x5E404E0C
    cmp al, al
    setnz bh
    mov eax, [ecx + ebx * 1]
    out DATA_PORT, eax
    mov edx, 0x321AE3A0
    mov ecx, 0x337A9C5A
    ror cl, 1
    movzx eax, byte [edx + ecx * 4]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0xFFF7C0D0
    mov eax, 0x66AC1
    shl al, 1
    fld dword [ecx + eax * 2]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0x33EDD7BB
    mov eax, 0x3050341E
    mov ebx, 0xADBA61E1
    mov ax, bx
    inc dword [eax + edx * 4]
    dec dword [eax + edx * 4]
    mov eax, [eax + edx * 4]
    out DATA_PORT, eax
    mov edi, 0x3F7BEA5C
    mov eax, 0x3A160
    mov edx, [eax]
    mov eax, [edi + edx * 4 + 12]
    out DATA_PORT, eax
    mov edi, 0x31B1016D
    mov esi, 0x274A1E
    xor esi, 0x3BEEA9FF
    push dword [edi + esi * 8 - 0xFFBAF4D]
    pop eax
    out DATA_PORT, eax
    mov eax, 0xD3604DAE
    mov ebx, 0xB1E80FEC
    shl bx, 1
    mov eax, [eax + ebx * 1 + 0x7ABD90EE]
    out DATA_PORT, eax
    mov eax, 0xD1AA487F
    mov ecx, 0x793C9
    ror cl, 1
    lea eax, [ecx + eax * 2 + 0x5CA9B86E]
    out DATA_PORT, eax
    push dword 0xFA697C6A
    pop esi
    mov eax, [esi + esi * 2 + 0x10C88FA6]
    out DATA_PORT, eax
    mov ebx, 0x14BE9884
    mov edx, 0x9D68A521
    add dx, word [0x3A165]
    inc dword [ebx + edx * 8 - 4]
    dec dword [ebx + edx * 8 - 4]
    mov eax, [ebx + edx * 8 - 4]
    out DATA_PORT, eax
    mov ebx, 0x4AE42D70
    mov bh, 0x57
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebp, 0x5BBB1025
    mov ebx, 0x1E4214FF
    add bp, bx
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov edi, 0x4C31E586
    rol edi, 3
    mov eax, [fs:di + 0xFCD1]
    out DATA_PORT, eax
    mov ebx, 0xC68723E3
    mov edx, 0x230E3444
    mov bl, dh
    fld dword [fs:bx + 100]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x6B30D09
    mov eax, 0x3A168
    mov ebx, [eax]
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov esi, 0xC8740269
    mov ebx, 0x54DC1BC3
    rol bx, 5
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov eax, 0x76995
    cmp al, al
    setz ah
    mov eax, [eax]
    out DATA_PORT, eax
    mov ebx, 0x3000416C
    mov edx, 0xE074A2B5
    shld ebx, edx, 4
    mov eax, [ebx - 128]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x52D5A
    rol ah, 3
    mov eax, [eax + 0xC63A]
    out DATA_PORT, eax
    mov ecx, 0xA87DD2BA
    movzx cx, byte [0x3A16F]
    mov eax, [ecx + 0x5787C820]
    out DATA_PORT, eax
    mov ebp, 0x70AC4
    push word 0xC5D2
    pop bp
    mov eax, [nosplit ebp * 2 - 0x93302]
    out DATA_PORT, eax
    mov ecx, 0xF39FAE5
    shl cl, 3
    mov eax, [ecx * 4 - 0x3CE20818]
    out DATA_PORT, eax
    mov ecx, 0xAE69CEE
    mov ebx, 0xE2BBA2B1
    add cx, bx
    mov eax, [ecx * 8 - 0x572CFEC4]
    out DATA_PORT, eax
    mov ecx, 0x24917C26
    mov ebx, 0xDB75821A
    lea eax, [ebx + 4]
    push dword [eax + ecx]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0xFAB4
    mov edx, 0xBCA9763C
    xor edx, [0x3A170]
    mov eax, [ebx + edx * 1]
    out DATA_PORT, eax
    mov edx, 0x8936208C
    mov eax, 0x7B244D4E
    add eax, [0x3A174]
    fld dword [edx + eax * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edi, 0xFFF82524
    mov ecx, 0x6E334
    mov byte [0x39F20], 0x32
    xchg cl, [0x39F20]
    mov eax, [edi + ecx * 2]
    out DATA_PORT, eax
    mov ecx, 0x3FFFD509
    mov ebx, 0x73B1B
    cmp al, al
    setz bl
    mov eax, [ebx + ecx * 4]
    out DATA_PORT, eax
    mov esi, 0xAF8D72E0
    mov ecx, 0x941E4535
    rol ch, 3
    mov eax, [esi + ecx * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0x172B9CA4
    mov edx, 0xD887FAE
    rol dl, 3
    mov eax, [eax + edx * 8 + 0x7C97B110]
    out DATA_PORT, eax
    mov ecx, 0xADD48FF0
    mov ebx, 0xE360B5F0
    xor bl, byte [0x3A179]
    push dword [ecx + ebx * 1 + 0x6ED047D1]
    pop eax
    out DATA_PORT, eax
    mov eax, 0xC490CA33
    mov edx, 0xCFCF87C7
    lea ecx, [edx + 4]
    mov eax, [ecx + eax * 2 - 0x58EBE112]
    out DATA_PORT, eax
    mov eax, 0x8CA9160B
    mov ecx, 0xBF25692D
    mov ah, ch
    lea eax, [eax + eax * 2 + 0x5A09777B]
    out DATA_PORT, eax
    mov edi, 0xFFD04F74
    mov ecx, 0x69A60
    shl cl, 3
    mov eax, [edi + ecx * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    push dword 0xC4C75168
    pop edi
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebx, 0x5810489C
    shl bl, 3
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x59343A9C
    mov eax, 0x2E0541AE
    mov di, ax
    mov eax, [fs:di + 0xE661]
    out DATA_PORT, eax
    mov ebx, 0x8DB3D839
    neg ebx
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0x66F84EE5
    mov ebx, 0xFF9158D4
    mov eax, 0x83E637ED
    add bh, al
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov esi, 0x54B35E17
    mov ebx, 0xC9512E46
    shl bl, 3
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov edx, 0xA768C1DF
    mov ebp, 0x589DC5C0
    xadd ebp, edx
    inc dword [ebp]
    dec dword [ebp]
    mov eax, [ebp]
    out DATA_PORT, eax
    mov ebx, 0xD0004040
    mov eax, 0x6198FF2
    shld ebx, eax, 4
    mov eax, [ebx + 100]
    out DATA_PORT, eax
    mov eax, 0x3A17C
    mov edx, [eax]
    mov eax, [edx + 0x60FE49F2]
    out DATA_PORT, eax
    mov ecx, 0xECE26E57
    mov edx, 0xE2509B98
    xadd edx, ecx
    mov eax, [edx + 0x30D4155D]
    out DATA_PORT, eax
    mov ebx, 0xA24ECE1E
    mov edx, 0xAD48BF3B
    add bx, dx
    lea eax, [nosplit ebx * 2 - 0x44978EFA]
    out DATA_PORT, eax
    mov edx, 0x805DA1F
    mov ebx, 0x50335B5B
    mov dx, bx
    mov eax, [edx * 4 - 0x2010AB88]
    out DATA_PORT, eax
    mov esi, 0x41950
    stc
    rcr si, 1
    mov eax, [esi * 8 - 0x1D4B94]
    out DATA_PORT, eax
    mov edi, 0xFFFE93AC
    mov edx, 0x544AC
    not dh
    movsx eax, word [edx + edi]
    out DATA_PORT, eax
    mov edx, 0xAA6A7503
    mov ecx, 0x559C7282
    add cl, 0xD7
    fld dword [edx + ecx * 1]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0x241624F7
    mov edx, 0x3A180
    mov edi, [edx]
    movsx eax, word [ebp + edi * 4]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xA736432A
    mov ebx, 0xAC67D4B9
    mov byte [0x39F20], 0xCB
    xchg bl, [0x39F20]
    mov eax, [eax + ebx * 2]
    out DATA_PORT, eax
    mov esi, 0x3FFF829E
    mov ebx, 0x6454B
    mov eax, 0xCB24999
    xadd bh, al
    movzx eax, byte [ebx + esi * 4]
    out DATA_PORT, eax
    mov edi, 0xDECE88CC
    mov ecx, 0x484E0BF7
    rol ch, 3
    mov eax, [edi + ecx * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0x5E8F768B
    mov ebx, 0xFEE5B4C4
    xor ebx, [0x3A184]
    mov eax, [ebp + ebx * 8 + 0x6938BCB9]
    out DATA_PORT, eax
    mov edi, 0xA596F35A
    mov edx, 0x45548
    lea ebp, [edx + 4]
    mov eax, [edi + ebp * 1 + 0x5A6935BA]
    out DATA_PORT, eax
    mov ebp, 0xC2381217
    mov ecx, 0xC1125F1
    mov edx, 0xC04B51DA
    xchg ch, dh
    mov eax, [ecx + ebp * 2 + 0x6F859335]
    out DATA_PORT, eax
    mov edx, 0xC65513F0
    shl dl, 3
    movzx eax, byte [edx + edx * 2 - 0x52F84E64]
    out DATA_PORT, eax
    mov edi, 0x2F324860
    mov ecx, [0x3A188]
    push dword [edi + ecx * 8 - 4]
    pop eax
    out DATA_PORT, eax
    mov edx, 0xD14731F7
    mov ebx, 0x4092157C
    xadd ebx, edx
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0x8E8B604F
    sub edi, byte 5
    push dword [fs:di]
    pop eax
    out DATA_PORT, eax
    mov ebp, 0xB1B0B181
    mov eax, 0x1F07ACFA
    shld ebp, eax, 4
    push dword [fs:bp + 0xF473]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xB3290DDD
    mov ebx, ecx
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0xF4C955C7
    mov ebp, 0x3D332257
    rol ebp, 3
    movsx eax, word [fs:bp + di]
    out DATA_PORT, eax
    mov esi, 0xCEE1536B
    mov ebx, 0xD359005D
    add bl, byte [0x3A18F]
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov eax, 0x6F7B9
    mov ecx, 0x7314EC3F
    xchg ecx, eax
    mov eax, [ecx]
    out DATA_PORT, eax
    mov eax, 0x41B26
    shl ax, 1
    fld dword [eax + 100]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0x900F4427
    mov eax, 0xB5C7045C
    xadd eax, ebx
    mov eax, [eax - 0x45D17703]
    out DATA_PORT, eax
    mov edx, 0x908F3A8A
    mov eax, 0xFB12F260
    add dx, ax
    inc dword [edx + 0x6F78150A]
    dec dword [edx + 0x6F78150A]
    mov eax, [edx + 0x6F78150A]
    out DATA_PORT, eax
    mov ebx, 0xBE6AB9AD
    mov edx, 0x3A02C7A9
    imul ebx, edx
    fld dword [nosplit ebx * 2 + 0x5FBC269A]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x644FD
    push word 0x6250
    pop ax
    mov eax, [eax * 4 - 0x12C05C]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xD9782B9C
    les eax, [0x39F10]
    mov eax, [eax * 8 + 0x34438F5C]
    out DATA_PORT, eax
    mov edx, 0x3DA9D53
    mov ecx, 0xFC2B29D5
    shl ch, 3
    lea eax, [ecx + edx]
    out DATA_PORT, eax
    mov ebp, 0xD6B87BBB
    mov eax, 0x294BF0BD
    shl ah, 1
    movzx eax, byte [ebp + eax * 1]
    out DATA_PORT, eax
    mov eax, 0xFFE95698
    mov ebx, 0x70BC0
    mov bx, word [0x3A191]
    mov eax, [eax + ebx * 4]
    out DATA_PORT, eax
    mov edx, 0x9059DB9A
    mov ebx, 0xB7D6EB74
    add bl, byte [0x3A196]
    mov eax, [edx + ebx * 2]
    out DATA_PORT, eax
    mov edx, 0x2300
    mov ebx, 0xF1EF7788
    add ebx, [0x3A198]
    mov eax, [ebx + edx * 4]
    out DATA_PORT, eax
    mov edi, 0x8A798114
    mov esi, 0xDD638960
    mov eax, 0x6104BFD4
    xadd si, ax
    mov eax, [edi + esi * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0x3DB33044
    mov ebx, 0x1F367FAF
    xor bl, byte [0x3A19F]
    movzx eax, byte [ecx + ebx * 8 - 0x3760AB9C]
    out DATA_PORT, eax
    mov ebp, 0xEA300FC0
    mov esi, 0xE8F8F1B3
    inc esi
    mov eax, [ebp + esi * 1 + 0x2CDDD5F0]
    out DATA_PORT, eax
    mov eax, 0x9B109DA5
    mov ebp, 0x59DD7
    movzx bp, byte [0x3A1A3]
    mov eax, [ebp + eax * 2 - 0x362179DF]
    out DATA_PORT, eax
    mov ebx, 0x5CF55
    mov bx, word [0x3A1A6]
    mov eax, [ebx + ebx * 2 - 0xC0F94]
    out DATA_PORT, eax
    mov esi, 0x971E06A0
    mov ecx, 0xAD1CCACA
    stc
    adc cl, 0x19
    push dword [esi + ecx * 8 - 4]
    pop eax
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0x9BBD1FC2
    mov edx, 0xE34BE90D
    mov bl, dl
    movzx eax, byte [fs:bx]
    out DATA_PORT, eax
    mov esi, [0x3A1A8]
    mov eax, [fs:si]
    out DATA_PORT, eax
    mov eax, 0x5ECA55DD
    mov edi, 0x9116FFB6
    xadd edi, eax
    movzx eax, byte [fs:di + 0x1850]
    out DATA_PORT, eax
    mov ebp, 0x49176EE3
    add bp, word [0x3A1AD]
    mov eax, [fs:bp + 100]
    out DATA_PORT, eax
    mov edi, 0x3471B66
    mov ebp, 0xB8DE94B8
    mov ebx, 0x18F3E502
    shld ebp, ebx, 4
    fld dword [fs:bp + di]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0xB53422E
    mov esi, 0xDB1EA7EA
    rol esi, 3
    inc dword [fs:si + bx + 20]
    dec dword [fs:si + bx + 20]
    mov eax, [fs:si + bx + 20]
    out DATA_PORT, eax
    mov ebx, 0x59CDD
    stc
    rcr bl, 1
    inc dword [ebx]
    dec dword [ebx]
    mov eax, [ebx]
    out DATA_PORT, eax
    mov ecx, 0x4FE7C
    lea esi, [ecx + 4]
    mov eax, [esi + 16]
    out DATA_PORT, eax
    mov ecx, 0x7EDD353B
    rol ch, 3
    mov eax, [ecx - 0x7ED5FC5B]
    out DATA_PORT, eax
    mov ecx, 0x7A9DE
    rol ch, 3
    mov eax, [ecx - 0x2BB72]
    out DATA_PORT, eax
    mov ecx, 0x842A589F
    mov esi, 0x7BDCA2ED
    xadd esi, ecx
    mov eax, [nosplit esi * 2 - 0x63E00]
    out DATA_PORT, eax
    mov edx, 0x781C4
    stc
    sbb dh, byte [0x3A1B0]
    mov eax, [edx * 4 - 0x16F524]
    out DATA_PORT, eax
    mov ecx, 0xC86E90
    stc
    adc cl, 0x14
    push dword [ecx * 8 - 0x63E765C]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x3BD105D6
    mov edx, 0xC4330FA5
    inc dx
    movzx eax, byte [edx + edi]
    out DATA_PORT, eax
    mov eax, 0xA67A31D0
    mov edi, 0xB319C55
    rol edi, 3
    mov eax, [eax + edi * 1]
    out DATA_PORT, eax
    mov edi, 0x62755390
    mov ecx, 0x589B7B9B
    neg ecx
    mov eax, [edi + ecx * 4]
    out DATA_PORT, eax
    BEGIN
    mov ebp, 0x2AAADF3
    mov edx, 0xFEADBED7
    not dh
    movsx eax, word [ebp + edx * 2]
    out DATA_PORT, eax
    mov eax, 0x9F0
    mov edx, 0x6EBE2
    shl dh, 3
    mov eax, [edx + eax * 4]
    out DATA_PORT, eax
    mov esi, 0xFFE507FD
    mov ebx, 0x7EAAD
    mov ecx, 0xC3B1E8E3
    xadd bh, cl
    push dword [esi + ebx * 4 + 12]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x17269876
    mov eax, 0x6939CE41
    mov ebx, 0xD7AEA369
    add ax, bx
    mov eax, [edx + eax * 8 - 0x60ED6FC7]
    out DATA_PORT, eax
    mov ebp, 0x75FE85D5
    mov eax, 0x767F7
    shr ah, 1
    mov eax, [ebp + eax * 1 - 0x75FEF198]
    out DATA_PORT, eax
    mov esi, 0x7797F89A
    mov ecx, 0x9EDA50FC
    movsx eax, word [ecx + esi * 2 + 0x71FB2ADC]
    out DATA_PORT, eax
    mov eax, 0x8C501C75
    rol eax, 3
    mov eax, [eax + eax * 2 - 0x277B6076]
    out DATA_PORT, eax
    mov ecx, 0xB19F0022
    mov eax, 0x357CF8ED
    mov edi, 0xD44FE778
    add edi, eax
    mov eax, [ecx + edi * 8 - 4]
    out DATA_PORT, eax
    mov ebp, 0xDDF66C37
    mov ecx, 0xE7981B94
    xadd bp, cx
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov ebx, 0x8C874383
    cmp al, al
    setz bh
    movsx eax, word [fs:bx]
    out DATA_PORT, eax
    mov esi, 0xE0371E4E
    push word 0xEF6B
    pop si
    movzx eax, byte [fs:si + 0x1C19]
    out DATA_PORT, eax
    mov ebp, 0xB90AADC2
    neg ebp
    movsx eax, word [fs:bp + 100]
    out DATA_PORT, eax
    mov esi, 0x3D9351F5
    mov ebp, 0x26900A6D
    shr bp, 4
    mov eax, [fs:bp + si]
    out DATA_PORT, eax
    mov ebx, 0x5B5A0B2C
    mov esi, 0x689602EE
    inc si
    fld dword [fs:si + bx + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x3C91D
    rol eax, 1
    lea eax, [eax]
    out DATA_PORT, eax
    mov ebx, 0x5D8C4
    shl bl, 3
    mov eax, [ebx + 16]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x276326EC
    not cx
    mov eax, [ecx - 0x275F7C93]
    out DATA_PORT, eax
    mov eax, 0x6A75F505
    add al, 0xB2
    mov eax, [eax - 0x6A7189BB]
    out DATA_PORT, eax
    mov eax, 0x6A836
    cmp al, al
    setz al
    mov eax, [nosplit eax * 2 - 0x6CD44]
    out DATA_PORT, eax
    mov edx, [0x3A1B4]
    mov eax, [edx * 4 - 0x99758]
    out DATA_PORT, eax
    mov edx, 0x4000823D
    rol edx, 3
    mov eax, [edx * 8 - 0x1BABD2]
    out DATA_PORT, eax
    mov esi, 0x8327BFAD
    mov ebx, 0x7CDC2537
    mov ecx, 0x2C295351
    imul bx, cx
    mov eax, [ebx + esi]
    out DATA_PORT, eax
    mov ebx, 0x36C6EB89
    mov eax, 0xC93D3AE3
    stc
    rcl ah, 1
    inc dword [ebx + eax * 1]
    dec dword [ebx + eax * 1]
    mov eax, [ebx + eax * 1]
    out DATA_PORT, eax
    mov ecx, 0xFFF45C12
    mov eax, 0x40F89
    lea edx, [eax + 4]
    mov eax, [ecx + edx * 4]
    out DATA_PORT, eax
    mov ebp, 0x4131B92E
    mov edx, 0x6AC473FF
    mov eax, 0xED85FF5F
    shrd edx, eax, 8
    mov eax, [ebp + edx * 2]
    out DATA_PORT, eax
    mov eax, 0x9C7C
    mov ebx, 0x577EB
    mov edx, 0xC3F0931C
    imul bx, dx
    push dword [ebx + eax * 4]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xFFF2AF13
    mov edi, 0xC00146DF
    shl edi, 2
    mov eax, [ecx + edi * 4 + 12]
    out DATA_PORT, eax
    mov esi, 0x206687E9
    mov ecx, 0x8A80FA4B
    not ecx
    mov eax, [esi + ecx * 8 + 0x33A5A7C3]
    out DATA_PORT, eax
    mov ebx, 0x4201220D
    mov edx, 0x9D1ED76A
    mov ecx, 0x331621AA
    add dx, cx
    mov eax, [ebx + edx * 1 + 0x20E4422B]
    out DATA_PORT, eax
    mov ecx, 0x315B4F94
    mov eax, 0x2F1E07DC
    stc
    sbb ah, byte [0x3A1B9]
    mov eax, [eax + ecx * 2 + 0x6E3214C0]
    out DATA_PORT, eax
    mov ecx, 0x310A12A6
    not cl
    mov eax, [ecx + ecx * 2 + 0x6CE94E41]
    out DATA_PORT, eax
    mov ebx, 0x5731B10
    mov eax, 0xFF528010
    neg al
    mov eax, [ebx + eax * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0x9C6B4778
    movzx di, byte [0x3A1BC]
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov edi, 0xF0AF0F3C
    xor edi, 0xD4470E89
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebx, 0x6663238B
    cmp al, al
    setnz bl
    mov eax, [fs:bx + 0x8237]
    out DATA_PORT, eax
    mov ebx, 0x8A5D6015
    mov dword [0x39F00], 0x47B421E1
    xchg ebx, [0x39F00]
    push dword [fs:bx + 100]
    pop eax
    out DATA_PORT, eax
    mov ebx, 0x21495297
    mov esi, 0xA7CBB070
    xor esi, [0x3A1C0]
    fld dword [fs:si + bx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x70484928
    mov esi, 0x5AAD070E
    add si, word [0x3A1C4]
    inc dword [fs:si + bx + 20]
    dec dword [fs:si + bx + 20]
    mov eax, [fs:si + bx + 20]
    out DATA_PORT, eax
    mov edx, 0x60829
    mov ecx, 0xCAD4F605
    xchg dh, ch
    mov eax, [edx]
    out DATA_PORT, eax
    mov ebx, 0x57C2D
    inc ebx
    movzx eax, byte [ebx + 4]
    out DATA_PORT, eax
    mov ebx, 0x62F15
    shl bl, 3
    mov eax, [ebx - 0x17026]
    out DATA_PORT, eax
    push dword 0x7679FE3C
    pop ebx
    mov eax, [ebx - 0x7675BB14]
    out DATA_PORT, eax
    mov ecx, 0x7487CA5F
    ror cl, 1
    mov eax, [nosplit ecx * 2 + 0x16F7C9EF]
    out DATA_PORT, eax
    mov ecx, 0x7D99093D
    mov cl, byte [0x3A1C8]
    mov eax, [ecx * 4 + 0x9A377C8]
    out DATA_PORT, eax
    mov edx, 0x51FDA
    dec dl
    mov eax, [edx * 8 - 0x223E40]
    out DATA_PORT, eax
    mov edx, 0x195BF
    mov ebx, 0x41D89
    movzx bx, byte [0x3A1CE]
    mov eax, [ebx + edx]
    out DATA_PORT, eax
    mov eax, 0xFFFE8CDD
    stc
    mov edi, 0x80030F45
    rcl edi, 1
    movsx eax, word [eax + edi * 1]
    out DATA_PORT, eax
    mov edi, 0xD40EC7F4
    mov eax, 0xAFD87F4
    mov eax, [edi + eax * 4]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0xFFF83B42
    mov edx, 0x66E41
    add dl, byte [0x3A1D2]
    mov eax, [eax + edx * 2]
    out DATA_PORT, eax
    mov esi, 0x384A
    mov edx, 0x42311
    add dh, 0x44
    mov eax, [edx + esi * 4]
    out DATA_PORT, eax
    mov ecx, 0x1D2E942C
    mov eax, 0xB8B58BE4
    inc eax
    movzx eax, byte [ecx + eax * 4 + 12]
    out DATA_PORT, eax
    mov eax, 0x52780FFD
    mov ecx, 0x62D354DC
    shl ch, 3
    mov eax, [eax + ecx * 8 - 0x690FCFA0]
    out DATA_PORT, eax
    mov edx, 0xA3512C3B
    mov ebx, 0x7E3D8
    stc
    rcr bl, 1
    mov eax, [edx + ebx * 1 + 0x5CACDCA5]
    out DATA_PORT, eax
    mov esi, 0xB7A96F42
    stc
    mov ecx, 0x80024FB1
    rcl ecx, 1
    mov eax, [ecx + esi * 2 - 0x6F5113E2]
    out DATA_PORT, eax
    mov ebx, 0x1F1477EB
    lea eax, [ebx + ebx * 2 - 0x5D382EA9]
    out DATA_PORT, eax
    mov esi, 0x9EDAA154
    mov ebx, 0x4C251B91
    mov eax, 0x2C9138CC
    xchg bx, ax
    movsx eax, word [esi + ebx * 8 - 4]
    out DATA_PORT, eax
    mov eax, 0xB223184C
    mov edi, eax
    movzx eax, byte [fs:di]
    out DATA_PORT, eax
    mov ebx, 0x1054480F
    mov eax, 0x38542C94
    add bx, ax
    movzx eax, byte [fs:bx]
    out DATA_PORT, eax
    mov eax, 0xDB5C6A09
    mov ebx, 0x6528F7EF
    xchg ebx, eax
    mov eax, [fs:bx + 0xA685]
    out DATA_PORT, eax
    mov ebx, 0xC300FD1D
    ror ebx, 7
    movzx eax, byte [fs:bx + 100]
    out DATA_PORT, eax
    mov ebx, 0x9498341D
    mov edi, 0x3F5654E8
    inc di
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov ebx, 0xC3D1DD7
    mov edx, 0x3A1D4
    mov esi, [edx]
    fld dword [fs:si + bx + 20]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x56284
    mov ebx, 0x4E151E0F
    mov ah, bl
    mov eax, [eax]
    out DATA_PORT, eax
    mov eax, 0x4749A
    shl al, 3
    mov eax, [eax - 8]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0x573332DA
    stc
    adc dx, word [0x3A1DA]
    mov eax, [edx - 0x572E2932]
    out DATA_PORT, eax
    mov eax, 0x4DEB2B15
    mov dword [0x39F00], 0x9D4CEED
    xchg eax, [0x39F00]
    push dword [eax - 0x9CE0935]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x459B1464
    not cx
    mov eax, [nosplit ecx * 2 + 0x74CE42EE]
    out DATA_PORT, eax
    mov ebp, 0x7DAC5
    mov eax, [ebp * 4 - 0x19E7D8]
    out DATA_PORT, eax
    mov eax, 0x3309C6E7
    shl ah, 1
    mov eax, [eax * 8 + 0x67BA65EC]
    out DATA_PORT, eax
    mov edi, 0xC6715876
    mov ecx, 0x8C92A70F
    mov eax, 0x8CB37DA5
    imul ecx, eax
    mov eax, [ecx + edi]
    out DATA_PORT, eax
    mov edi, 0xFFFE0CC9
    mov ecx, 0x6E58E
    mov edx, 0x457FC8FE
    xchg ch, dh
    mov eax, [edi + ecx * 1]
    out DATA_PORT, eax
    mov ebp, 0x478A24B8
    mov eax, 0x6E1E722A
    shl ax, 1
    inc dword [ebp + eax * 4]
    dec dword [ebp + eax * 4]
    mov eax, [ebp + eax * 4]
    out DATA_PORT, eax
    mov edx, 0xD904F2D9
    mov ebp, 0x13804350
    mov eax, 0xEBCEBA6B
    xadd bp, ax
    push dword [edx + ebp * 2]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x15C77E66
    mov edx, 0x351CF35D
    rol edx, 3
    mov eax, [edx + eax * 4]
    out DATA_PORT, eax
    mov ebx, 0xFFE59B6A
    mov ecx, 0x7D997
    add cl, byte [0x3A1DC]
    mov eax, [ebx + ecx * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0xEF07AC8B
    mov ebx, 0xD9896883
    ror bh, 1
    mov eax, [ecx + ebx * 8 + 0x44B405EE]
    out DATA_PORT, eax
    mov eax, 0x4E8CB585
    mov edx, 0x79FF862A
    stc
    rcl dl, 1
    inc dword [eax + edx * 1 + 0x3779669E]
    dec dword [eax + edx * 1 + 0x3779669E]
    mov eax, [eax + edx * 1 + 0x3779669E]
    out DATA_PORT, eax
    mov ebx, 0x2AEC5DAB
    mov esi, 0xAC48E2D8
    mov edx, 0xBB308381
    xchg si, dx
    mov eax, [esi + ebx * 2 - 0x21D3AD7]
    out DATA_PORT, eax
    mov ecx, 0x9694A48B
    xor ch, byte [0x3A1E2]
    mov eax, [ecx + ecx * 2 + 0x3C46F893]
    out DATA_PORT, eax
    mov edx, 0x649689D0
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0xB36DE5C2
    les edi, [0x39F10]
    mov eax, [edx + edi * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    mov eax, 0x600E5491
    mov ebx, 0x9B118545
    xadd eax, ebx
    push dword [fs:bx]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x66D6CD73
    imul ebx, edx, byte 13
    inc dword [fs:bx]
    dec dword [fs:bx]
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov esi, 0x3C28362E
    rol si, 5
    mov eax, [fs:si + 0xA4D8]
    out DATA_PORT, eax
    mov ebp, 0xCB731F2F
    mov bp, 0x6803
    mov eax, [fs:bp + 100]
    out DATA_PORT, eax
    mov esi, 0x65A65310
    mov ebx, 0x18FD035E
    movzx bx, byte [0x3A1E4]
    mov eax, [fs:bx + si]
    out DATA_PORT, eax
    mov esi, 0x73EB3FDF
    mov eax, 0xE0F82B5A
    lea ebp, [eax + 4]
    movsx eax, word [fs:bp + si + 20]
    out DATA_PORT, eax
    mov edx, 0x59ED57
    xor edx, [0x3A1E8]
    fld dword [edx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x5BFF4
    mov eax, 0x13FBFA86
    mov cx, ax
    fld dword [ecx - 8]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    push dword 0xE3B2C5F3
    pop ebp
    inc dword [ebp + 0x1C52C47D]
    dec dword [ebp + 0x1C52C47D]
    mov eax, [ebp + 0x1C52C47D]
    out DATA_PORT, eax
    mov edx, 0x6AA6C
    cmp al, al
    setnz dl
    mov eax, [edx - 0x192A0]
    out DATA_PORT, eax
    mov ecx, 0x8DC735FA
    stc
    rcr cl, 1
    mov eax, [nosplit ecx * 2 - 0x1B87692E]
    out DATA_PORT, eax
    mov ecx, 0x302A0A5B
    shl ch, 1
    mov eax, [ecx * 4 + 0x3F5D52F4]
    out DATA_PORT, eax
    mov edx, 0xFF66EFCF
    shl dh, 3
    mov eax, [edx * 8 + 0x4D1FB79]
    out DATA_PORT, eax
    mov ebp, 0xFFFEF4CF
    mov ecx, 0x6BF0E
    mov ebx, 0x62137D31
    mov cl, bl
    fld dword [ecx + ebp]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0xE2C18A74
    mov ebx, 0x1D4332A6
    stc
    rcr bx, 1
    mov eax, [edx + ebx * 1]
    out DATA_PORT, eax
    mov esi, 0x223DAF10
    mov ebx, 0x37723143
    mov ecx, 0xA2923975
    xadd bx, cx
    movsx eax, word [esi + ebx * 4]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0xDE633770
    mov ecx, 0x90D2AAF6
    shr ch, 1
    mov eax, [edx + ecx * 2]
    out DATA_PORT, eax
    mov esi, 0xDA0F
    mov ebx, 0x419CA
    mov eax, 0x5402321B
    xchg bx, ax
    movsx eax, word [ebx + esi * 4]
    out DATA_PORT, eax
    mov ecx, 0x9D4379E8
    mov ebx, 0x18B0C027
    movsx bx, byte [0x3A1EE]
    movsx eax, word [ecx + ebx * 4 + 12]
    out DATA_PORT, eax
    mov edi, 0x19FE01D0
    mov edx, 0xA47BDB88
    movzx dx, byte [0x3A1F1]
    lea eax, [edi + edx * 8 - 0x3DCECF38]
    out DATA_PORT, eax
    mov esi, 0xB2F68E22
    mov eax, 0x636C8
    shl ax, 1
    lea eax, [esi + eax * 1 + 0x4D0A7FEE]
    out DATA_PORT, eax
    mov ecx, 0x776B51D7
    mov edx, 0x281DFF5B
    mov ebx, 0x8425B54
    shrd edx, ebx, 8
    mov eax, [edx + ecx * 2 - 0x42F98B50]
    out DATA_PORT, eax
    mov edx, 0x713B9B49
    shl edx, 2
    movsx eax, word [edx + edx * 2 - 0x4EC37330]
    out DATA_PORT, eax
    mov ecx, 0xDAE8BA0
    mov edi, 0x1E4AE9EF
    sub edi, byte 5
    lea eax, [ecx + edi * 8 - 4]
    out DATA_PORT, eax
    mov ecx, 0xB54F9F95
    imul ebx, ecx, byte 13
    fld dword [fs:bx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov eax, 0x7E176456
    imul edi, eax, byte 13
    inc dword [fs:di]
    dec dword [fs:di]
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebx, 0x5AB342A9
    mov edx, 0xD8D264F5
    mov bx, dx
    fld dword [fs:bx + 0x950B]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebx, 0x6F985D51
    shr bl, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov ebx, 0x65F75F13
    mov esi, 0x10D029DC
    mov si, 0xEB52
    mov eax, [fs:si + bx]
    out DATA_PORT, eax
    mov edi, 0x84630387
    mov ebx, 0x51AD164F
    mov ecx, 0xE6F654CB
    mov bh, cl
    inc dword [fs:bx + di + 20]
    dec dword [fs:bx + di + 20]
    mov eax, [fs:bx + di + 20]
    out DATA_PORT, eax
    mov edx, 0x77DA2
    mov ecx, 0xAAD2630E
    imul dx, cx
    fld dword [edx]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x534F8
    movsx si, byte [0x3A1F5]
    mov eax, [esi + 127]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x9C0435C3
    mov dword [0x39F00], 0x4069A0FA
    xchg ecx, [0x39F00]
    mov eax, [ecx - 0x40631492]
    out DATA_PORT, eax
    mov ecx, 0x4FB0E
    ror cl, 1
    movsx eax, word [ecx + 0x259CD]
    out DATA_PORT, eax
    mov edx, 0xA7CEF270
    mov eax, 0x77C4257C
    mov dl, al
    mov eax, [nosplit edx * 2 - 0x4F995CDC]
    out DATA_PORT, eax
    mov esi, 0x28675A6D
    xor esi, 0xA9BBE091
    mov eax, [esi * 4 - 0x76D9308]
    out DATA_PORT, eax
    mov eax, 0x4E6AD
    shr ah, 1
    mov eax, [eax * 8 - 0x1ED2F7]
    out DATA_PORT, eax
    mov eax, 0x3D6D5
    mov ebx, 0x43CB1
    shr bx, 4
    mov eax, [ebx + eax]
    out DATA_PORT, eax
    mov eax, 0x43C0B36D
    mov ebx, 0x3A1F8
    mov ecx, [ebx]
    inc dword [eax + ecx * 1]
    dec dword [eax + ecx * 1]
    mov eax, [eax + ecx * 1]
    out DATA_PORT, eax
    mov edx, 0x8B3274D5
    mov eax, 0xDD3549FC
    stc
    rcr al, 1
    mov eax, [edx + eax * 4]
    out DATA_PORT, eax
    mov edi, 0x4B7D4F43
    mov ecx, 0xDA44E844
    mov cl, 0x9C
    mov eax, [edi + ecx * 2]
    out DATA_PORT, eax
    mov ebx, 0xDD71CC
    mov edx, 0x7E485A58
    rol edx, 1
    fld dword [edx + ebx * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0x29E40B78
    mov ebx, 0xB588EDBC
    mov edx, 0xAFE0383A
    mov bx, dx
    mov eax, [esi + ebx * 4 + 12]
    out DATA_PORT, eax
    mov edx, 0x79B631A9
    push dword 0x34D8659B
    pop ecx
    mov eax, [edx + ecx * 8 - 0x20728DED]
    out DATA_PORT, eax
    mov ecx, 0xD7AB4527
    mov edx, 0x7AD5E
    mov ebx, 0x962471F3
    mov dh, bh
    mov eax, [ecx + edx * 1 + 0x285532AF]
    out DATA_PORT, eax
    mov ebp, 0x574B69BD
    mov ebx, 0x61FF7
    mov ecx, 0x315398F7
    xchg bh, ch
    fld dword [ebx + ebp * 2 + 0x5166D7D3]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x41ACAE4B
    mov ebx, 0xF23F48D8
    add cl, bl
    mov eax, [ecx + ecx * 2 + 0x3B00CC13]
    out DATA_PORT, eax
    mov ecx, 0x9DE140F8
    mov edx, 0xC446F27
    shr dl, 1
    mov eax, [ecx + edx * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    mov edi, 0xC61045F5
    mov dword [0x39F00], 0xCBBE5B2B
    xchg edi, [0x39F00]
    push dword [fs:di]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0x921916FD
    mov ebx, 0x4BE43B13
    xchg ebx, ecx
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov esi, 0xDE59ED0B
    neg esi
    push dword [fs:si + 0x716B]
    pop eax
    out DATA_PORT, eax
    mov edi, 0xE78D5A43
    movzx di, byte [0x3A1FF]
    inc dword [fs:di + 100]
    dec dword [fs:di + 100]
    mov eax, [fs:di + 100]
    out DATA_PORT, eax
    mov edi, 0x97155433
    mov ebx, 0x69CE493C
    mov bl, byte [0x3A203]
    inc dword [fs:bx + di]
    dec dword [fs:bx + di]
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov esi, 0x10613820
    mov ebx, 0xFEAB6BD1
    add bh, 0x17
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov edi, 0x49C67
    movzx di, byte [0x3A207]
    mov eax, [edi]
    out DATA_PORT, eax
    mov ecx, 0x40B89
    mov byte [0x39F20], 0xC9
    xchg cl, [0x39F20]
    mov eax, [ecx + 127]
    out DATA_PORT, eax
    mov edx, 0x5012CC7F
    mov ecx, 0xF3208A4D
    add ecx, edx
    mov eax, [ecx - 0x432EB064]
    out DATA_PORT, eax
    mov ecx, 0xE60460E4
    mov edx, 0xC8285834
    add cl, dl
    lea eax, [ecx + 0x1A008104]
    out DATA_PORT, eax
    mov ebx, 0x54C9AC93
    shr bl, 1
    movsx eax, word [nosplit ebx * 2 + 0x56715E19]
    out DATA_PORT, eax
    mov ecx, 0xC578BDB5
    ror cl, 1
    mov eax, [ecx * 4 - 0x15DB1080]
    out DATA_PORT, eax
    mov ebx, 0x4E66D
    xor bh, byte [0x3A20B]
    push dword [ebx * 8 - 0x2069D0]
    pop eax
    out DATA_PORT, eax
    mov esi, 0xFFFC28A4
    mov ebp, [0x3A20C]
    lea eax, [ebp + esi]
    out DATA_PORT, eax
    mov esi, 0x54F3614B
    mov edx, 0xAB11FFE3
    mov eax, 0x19623B9E
    add dx, ax
    fld dword [esi + edx * 1]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0xD4F40B44
    mov eax, 0xAC45D41
    mov ebx, 0x39B6E116
    xadd al, bl
    mov eax, [ecx + eax * 4]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0x23FF6C9C
    mov eax, 0xEE03CD24
    shl ah, 3
    mov eax, [ecx + eax * 2]
    out DATA_PORT, eax
    mov eax, 0x2D218347
    mov ebx, 0x4B81B662
    inc bl
    fld dword [ebx + eax * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0xF3F4E3A4
    mov ebx, 0x43039C81
    stc
    rcr bh, 1
    movzx eax, byte [ecx + ebx * 4 + 12]
    out DATA_PORT, eax
    mov esi, 0x280A84DE
    mov edi, 0xF0874A65
    mov ebx, 0x92E36513
    shrd edi, ebx, 8
    mov eax, [esi + edi * 8 + 0x38758266]
    out DATA_PORT, eax
    mov ebx, 0xE2B3BCA7
    mov eax, 0x6F29626B
    stc
    sbb ah, byte [0x3A212]
    fld dword [ebx + eax * 1 - 0x51D5155F]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0xD50ADE65
    mov ebp, 0x73552183
    add ebp, [0x3A214]
    mov eax, [ebp + ecx * 2 + 0x4356342C]
    out DATA_PORT, eax
    mov edx, 0x48768
    inc dl
    inc dword [edx + edx * 2 - 0x6427B]
    dec dword [edx + edx * 2 - 0x6427B]
    mov eax, [edx + edx * 2 - 0x6427B]
    out DATA_PORT, eax
    mov esi, 0xFFC9874C
    mov ebx, 0xF0007B9E
    mov edx, 0xDF5D6D14
    shld ebx, edx, 4
    push dword [esi + ebx * 8 - 4]
    pop eax
    out DATA_PORT, eax
    mov ebp, 0xAE565220
    push word 0x45F1
    pop bp
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov ebx, 0xF4740AE1
    shr bh, 1
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0x94ED45F6
    mov byte [0x39F20], 0x1F
    xchg bh, [0x39F20]
    mov eax, [fs:bx + 0x7516]
    out DATA_PORT, eax
    mov ebx, 0xDFA82E69
    shl bx, 1
    mov eax, [fs:bx + 100]
    out DATA_PORT, eax
    mov edi, 0xC712444A
    mov ebx, 0x14F84688
    dec bl
    inc dword [fs:bx + di]
    dec dword [fs:bx + di]
    mov eax, [fs:bx + di]
    out DATA_PORT, eax
    mov esi, 0x89DC0A57
    mov ebx, [0x3A218]
    mov eax, [fs:bx + si + 20]
    out DATA_PORT, eax
    mov ebx, 0x525F0
    mov ecx, 0x814882B5
    xchg bx, cx
    mov eax, [ebx]
    out DATA_PORT, eax
    mov eax, 0xFFFAF82A
    not eax
    inc dword [eax - 8]
    dec dword [eax - 8]
    mov eax, [eax - 8]
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0xC5096351
    stc
    rcr bx, 1
    movzx eax, byte [ebx + 0x3AFB6CBF]
    out DATA_PORT, eax
    mov edx, 0xB402CB2F
    mov ecx, 0xA68E47B5
    mov dh, cl
    push dword [edx + 0x4C028671]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x3430448
    bswap eax
    mov eax, [nosplit eax * 2 + 0x6FFE1A8E]
    out DATA_PORT, eax
    mov ecx, 0x53862
    shr cl, 1
    mov eax, [ecx * 4 - 0x108188]
    out DATA_PORT, eax
    mov esi, 0xED7ED8C1
    mov dword [0x39F00], 0xD1720468
    xchg esi, [0x39F00]
    mov eax, [esi * 8 + 0x7475F808]
    out DATA_PORT, eax
    mov ebp, 0xF536B445
    mov edx, 0xD4AC65A0
    add edx, [0x3A21C]
    fld dword [edx + ebp]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov esi, 0xFFFE00A3
    mov eax, 0x73E83
    movzx ax, byte [0x3A220]
    movsx eax, word [esi + eax * 1]
    out DATA_PORT, eax
    mov ebx, 0x39E6CA14
    mov ecx, 0x7187C136
    mov cl, byte [0x3A227]
    fld dword [ebx + ecx * 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov edx, 0xCBF19E98
    mov eax, 0x9A0B13CA
    mov ecx, 0x62A818CF
    xchg ecx, eax
    inc dword [edx + ecx * 2]
    dec dword [edx + ecx * 2]
    mov eax, [edx + ecx * 2]
    out DATA_PORT, eax
    mov edx, 0x5240
    mov ecx, 0x672A3
    mov edi, 0xC01A11F7
    xadd ecx, edi
    mov eax, [edi + edx * 4]
    out DATA_PORT, eax
    mov esi, 0x44773215
    mov edx, 0x8887A2D8
    imul edi, edx, byte 13
    mov eax, [esi + edi * 4 + 12]
    out DATA_PORT, eax
    mov esi, 0x74C5F75D
    mov edi, 0x67967
    mov ecx, 0xA26B8E64
    xchg di, cx
    mov eax, [esi + edi * 8 - 0x74F3E8E5]
    out DATA_PORT, eax
    mov edx, 0xE10BCE99
    mov eax, 0x6AC73F0A
    inc ah
    mov eax, [edx + eax * 1 - 0x4BCD8C7F]
    out DATA_PORT, eax
    mov ebp, 0xCCE9F998
    mov ecx, 0x2B72EC28
    sub ecx, byte 5
    mov eax, [ecx + ebp * 2 + 0x3AC03F59]
    out DATA_PORT, eax
    mov ebx, 0x3A228
    mov ecx, [ebx]
    mov eax, [ecx + ecx * 2 - 0x4D25710C]
    out DATA_PORT, eax
    mov eax, 0x51F59A7C
    mov edx, 0x35C1D169
    dec dl
    fld dword [eax + edx * 8 - 4]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    BEGIN
    mov ebp, 0xBB709427
    rol ebp, 1
    mov eax, [fs:bp + 6]
    out DATA_PORT, eax
    mov ebx, 0xF39213E1
    not bh
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov ebx, 0xD5EFAF17
    neg ebx
    movzx eax, byte [fs:bx + 0xFD41]
    out DATA_PORT, eax
    mov ebx, 0x462A4383
    shr bl, 1
    movsx eax, word [fs:bx + 100]
    out DATA_PORT, eax
    mov ebp, 0x49235217
    mov esi, 0x76255CF5
    mov edx, 0x3CF1F544
    shrd esi, edx, 8
    mov eax, [fs:si + bp]
    out DATA_PORT, eax
    mov esi, 0xFA9649EA
    mov ebp, 0x4A63ADF1
    add ebp, [0x3A22C]
    inc dword [fs:bp + si + 20]
    dec dword [fs:bp + si + 20]
    mov eax, [fs:bp + si + 20]
    out DATA_PORT, eax
    mov edx, 0x63161
    neg dh
    movsx eax, word [edx]
    out DATA_PORT, eax
    mov ebp, 0x8003362A
    rol ebp, 1
    mov eax, [ebp - 128]
    out DATA_PORT, eax
    mov ecx, 0xEE3385CB
    xor ecx, 0xEE36B587
    movzx eax, byte [ecx + 0x22DB0]
    out DATA_PORT, eax
    mov ebx, 0x3CDD800
    ror ebx, 7
    mov eax, [ebx - 0xD1FC]
    out DATA_PORT, eax
    mov edx, 0x6DF53958
    stc
    rcl dh, 1
    push dword [nosplit edx * 2 + 0x241CEB14]
    pop eax
    out DATA_PORT, eax
    mov eax, 0xB18B16AA
    shl ah, 3
    push dword [eax * 4 + 0x39D59921]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x6E42C
    mov ecx, 0xF65499D5
    xchg ecx, eax
    mov eax, [ecx * 8 - 0x324ABC]
    out DATA_PORT, eax
    mov ecx, 0xE117209B
    mov ebx, 0x1EEEDF7F
    stc
    rcl bl, 1
    mov eax, [ebx + ecx]
    out DATA_PORT, eax
    mov edx, 0xFFFFC3AA
    mov eax, 0x5C2BF
    neg ah
    movzx eax, byte [edx + eax * 1]
    out DATA_PORT, eax
    mov edx, 0x6CC1D4B5
    mov ebx, 0x64D0929D
    mov eax, 0x3A1FA8FD
    mov bh, al
    mov eax, [edx + ebx * 4]
    out DATA_PORT, eax
    BEGIN
    mov ecx, 0xD9D324E
    push dword 0xF933DDED
    pop esi
    mov eax, [ecx + esi * 2]
    out DATA_PORT, eax
    mov ecx, 0x2514F805
    mov ebp, [0x3A230]
    lea eax, [ebp + ecx * 4]
    out DATA_PORT, eax
    mov ebx, 0xFFECE8B8
    mov ecx, 0x7B8D8419
    mov edx, 0x8478F082
    add edx, ecx
    movzx eax, byte [ebx + edx * 4 + 12]
    out DATA_PORT, eax
    mov ecx, 0x4ABFF861
    mov ebp, 0x6CB9C
    add bp, word [0x3A234]
    mov eax, [ecx + ebp * 8 - 0x4AEBE0B5]
    out DATA_PORT, eax
    mov esi, 0x4C461F24
    mov eax, [0x3A238]
    mov eax, [esi + eax * 1 + 0xDEC8D41]
    out DATA_PORT, eax
    mov edx, 0xEA747994
    mov eax, 0x18704E11
    mov al, byte [0x3A23D]
    mov eax, [eax + edx * 2 + 0x12AD8156]
    out DATA_PORT, eax
    mov ecx, 0x655912BD
    mov edx, 0x4CF79584
    mov ch, dl
    inc dword [ecx + ecx * 2 - 0x3005B163]
    dec dword [ecx + ecx * 2 - 0x3005B163]
    mov eax, [ecx + ecx * 2 - 0x3005B163]
    out DATA_PORT, eax
    mov esi, 0xFFC930D1
    mov ebp, 0x713E9
    push word 0xCBC2
    pop bp
    mov eax, [esi + ebp * 8 - 4]
    out DATA_PORT, eax
    mov edx, 0x5EB10513
    imul ebx, edx, byte 13
    mov eax, [fs:bx]
    out DATA_PORT, eax
    mov edi, 0xE95D7E
    movsx di, byte [0x3A241]
    inc dword [fs:di]
    dec dword [fs:di]
    mov eax, [fs:di]
    out DATA_PORT, eax
    mov ebx, 0xAF7F1B9E
    mov bx, word [0x3A244]
    push dword [fs:bx + 0xE7B5]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x5D4D5A86
    mov ebx, edx
    movzx eax, byte [fs:bx + 100]
    out DATA_PORT, eax
    mov ebx, 0x3B5E1CEE
    mov eax, 0x1355255E
    mov edi, 0x857842D7
    xadd eax, edi
    inc dword [fs:di + bx]
    dec dword [fs:di + bx]
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov esi, 0x809D4840
    mov ebp, 0xC007CB9D
    bswap ebp
    movsx eax, word [fs:bp + si + 20]
    out DATA_PORT, eax
    mov edi, 0x36F8C00
    ror edi, 7
    fld dword [edi]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ecx, 0x6C145
    mov edx, 0x5BC869F
    imul cx, dx
    mov eax, [ecx + 4]
    out DATA_PORT, eax
    BEGIN
    mov edx, 0x117015D3
    dec dl
    push dword [edx - 0x1169CB7E]
    pop eax
    out DATA_PORT, eax
    mov ecx, 0xEF173F4B
    mov eax, 0x588BB19D
    xchg eax, ecx
    mov eax, [eax + 0x10F091F5]
    out DATA_PORT, eax
    mov word [0x39F14], 0x10
    mov dword [0x39F10], 0x280F7E1F
    les ebp, [0x39F10]
    mov eax, [nosplit ebp * 2 - 0x5018FFB2]
    out DATA_PORT, eax
    mov ecx, 0x7A7F4EA0
    mov edx, 0xDEA39C15
    xchg edx, ecx
    push dword [edx * 4 + 0x1607AD80]
    pop eax
    out DATA_PORT, eax
    mov edx, 0x7EAD0
    stc
    rcr dh, 1
    mov eax, [edx * 8 - 0x3A51F4]
    out DATA_PORT, eax
    mov ebx, 0x98B10518
    mov esi, 0x6754D86E
    inc esi
    lea eax, [esi + ebx]
    out DATA_PORT, eax
    mov edi, 0xF0894E98
    mov ecx, 0xF7A717C
    ror ch, 1
    movsx eax, word [edi + ecx * 1]
    out DATA_PORT, eax
    mov ebx, 0x6275BF04
    mov eax, 0x589C2920
    neg eax
    mov eax, [ebx + eax * 4]
    out DATA_PORT, eax
    mov eax, 0x46982822
    mov edx, 0x5CB70977
    mov ecx, 0xF23E19A8
    mov dh, ch
    movzx eax, byte [eax + edx * 2]
    out DATA_PORT, eax
    mov edx, 0x39DC8628
    mov eax, 0x1892DA76
    neg al
    inc dword [eax + edx * 4]
    dec dword [eax + edx * 4]
    mov eax, [eax + edx * 4]
    out DATA_PORT, eax
    mov edi, 0xFFEF5668
    mov eax, 0x52AC0
    neg ah
    mov eax, [edi + eax * 4 + 12]
    out DATA_PORT, eax
    mov ebp, 0xA1C95447
    mov edi, 0x2D14B1D1
    mov edx, 0x598118C9
    mov di, dx
    inc dword [ebp + edi * 8 - 0xA65FFA9]
    dec dword [ebp + edi * 8 - 0xA65FFA9]
    mov eax, [ebp + edi * 8 - 0xA65FFA9]
    out DATA_PORT, eax
    mov esi, 0x2E5172CE
    mov edx, 0x551FF7AC
    mov ecx, edx
    mov eax, [esi + ecx * 1 + 0x7C95A4FC]
    out DATA_PORT, eax
    mov edx, 0xB9BA452
    mov eax, 0x89DA5857
    mov ax, 0xC006
    mov eax, [eax + edx * 2 + 0x5EF28032]
    out DATA_PORT, eax
    mov edx, 0x6025C
    mov ebx, 0xCE6D47A3
    xchg ebx, edx
    mov eax, [ebx + ebx * 2 - 0xD3EE4]
    out DATA_PORT, eax
    mov edi, 0xB3A41D16
    mov esi, 0x7673F799
    neg esi
    mov eax, [edi + esi * 8 - 4]
    out DATA_PORT, eax
    BEGIN
    mov ebp, 0xE0759626
    not ebp
    fld dword [fs:bp + 6]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0xD52F3C07
    add ebp, [0x3A248]
    fld dword [fs:bp + 6]
    fstp dword [ss:0x39F40]
    mov eax, [ss:0x39F40]
    out DATA_PORT, eax
    mov ebp, 0x48261A3
    stc
    rcr bp, 1
    mov eax, [fs:bp + 0x9C90]
    out DATA_PORT, eax
    mov esi, 0x2B1A7E1
    ror esi, 7
    movzx eax, byte [fs:si + 100]
    out DATA_PORT, eax
    mov ebx, 0xC31937FB
    mov edi, 0x51D1F767
    neg edi
    mov eax, [fs:di + bx]
    out DATA_PORT, eax
    mov edi, 0x73E90429
    mov ebx, 0x648F61FC
    add bl, byte [0x3A24C]
    movzx eax, byte [fs:bx + di + 20]
    out DATA_PORT, eax
    mov edx, 0x64C87
    mov dx, 0xB025
    mov eax, [edx]
    out DATA_PORT, eax
    mov ebx, 0x4D2D0
    stc
    adc bl, 0x59
    mov eax, [ebx + 16]
    out DATA_PORT, eax
    mov ebx, 0x3A250
    mov edx, [ebx]
    movsx eax, word [edx + 0x70B9A98]
    out DATA_PORT, eax
    mov eax, 0x530CF
    not ax
    mov eax, [eax - 0x1103C]
    out DATA_PORT, eax
    mov edx, 0x398D500
    ror edx, 7
    mov eax, [nosplit edx * 2 - 0x785FC]
    out DATA_PORT, eax
    mov ebx, 0x2A8B7103
    mov bl, 0xD2
    mov eax, [ebx * 4 + 0x55D6D440]
    out DATA_PORT, eax
    mov eax, 0x4128752A
    mov ecx, 0xCFFEB9CC
    xadd ax, cx
    inc dword [eax * 8 - 0x93C7AB0]
    dec dword [eax * 8 - 0x93C7AB0]
    mov eax, [eax * 8 - 0x93C7AB0]
    out DATA_PORT, eax
    mov edx, 0x165B06A4
    mov ebx, 0xE9AB9029
    inc bl
    inc dword [ebx + edx]
    dec dword [ebx + edx]
    mov eax, [ebx + edx]
    out DATA_PORT, eax
    mov edx, 0x61C6AB0B
    mov ecx, 0x9E40D4B1
    mov ebx, 0x4CF6A39F
    mov ch, bl
    mov eax, [edx + ecx * 1]
    out DATA_PORT, eax
    mov ebp, 0x73065D80
    mov ebx, 0x633FDBC1
    stc
    sbb bl, byte [0x3A257]
    lea eax, [ebp + ebx * 4]
    out DATA_PORT, eax
    BEGIN
    mov ebx, 0x4AFC310
    mov ecx, 0x7DAB3EA2
    mov cl, 0x11
    push dword [ebx + ecx * 2]
    pop eax
    out DATA_PORT, eax
    mov edi, 0x2DC8
    mov ecx, 0x6C5EE
    dec cl
    push dword [ecx + edi * 4]
    pop eax
    out DATA_PORT, eax
    mov eax, 0x10A00644
    mov ecx, 0x35B1B09E
    xor ecx, [0x3A258]
    mov eax, [eax + ecx * 4 + 12]
    out DATA_PORT, eax
    mov edi, 0x2E1A52FE
    mov esi, 0x519C9249
    mov eax, 0xEF2FE658
    xchg si, ax
    movsx eax, word [edi + esi * 8 + 0x4504BB22]
    out DATA_PORT, eax
    dec dword [0x39F80]
    jnz near lagain

    mov al, 1
    out STATUS_PORT, al
    hlt
