; P2i Lab: LEA with 16-bit addressing, and 32-bit addressing into a 16-bit register.
; gen_p2i_lea.py seed 20261208, 309 cases. The expected values come from the model of
; gen_p2i_lea.py, which lea_ref.sh checks against a real x86 CPU for every form a 64-bit CPU can
; run. SIB index 100 with a scale other than 1 (undefined) is left out.
; Status port E0: 01 every case matches; F1 the first case that differs, after the value read
; and the case number (from 1) on port E4.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4

start:
    cli
    mov eax, 0x00008000
    mov ecx, 0x582585A7
    mov edx, 0x6BDF2003
    mov ebx, 0x0B00F9F0
    mov esp, 0xF1E6467F
    mov ebp, 0xFFFF0000
    mov esi, 0x8419DFA9
    mov edi, 0xFFFFFFFF
    ; case 1: lea dx, [edi+edx*4+disp32]
    mov edi, 0x00000000
    mov edx, 0x7FC62487
    db 0x67, 0x8D, 0x94, 0x97, 0xA6, 0x86, 0x58, 0x0D
    cmp edx, 0x7FC618C2
    je ok1
    mov eax, edx
    mov dx, 1
    jmp fail
ok1:
    ; case 2: lea sp, [si+disp16]
    mov esi, 0x9610D365
    db 0x8D, 0xA4, 0x05, 0x60
    cmp esp, 0xF1E6336A
    je ok2
    mov eax, esp
    mov dx, 2
    jmp fail
ok2:
    ; case 3: lea dx, [bp+si]
    mov ebp, 0x7FFFFFFF
    mov esi, 0x02C470DF
    db 0x8D, 0x12
    cmp edx, 0x7FC670DE
    je ok3
    mov eax, edx
    mov dx, 3
    jmp fail
ok3:
    ; case 4: lea di, [bx+31]
    mov ebx, 0x00008000
    db 0x8D, 0x7F, 0x1F
    cmp edi, 0x0000801F
    je ok4
    mov eax, edi
    mov dx, 4
    jmp fail
ok4:
    ; case 5: lea di, [esp+esi*8+10]
    mov esp, 0xAC309F88
    mov esi, 0x3A5790A3
    db 0x67, 0x8D, 0x7C, 0xF4, 0x0A
    cmp edi, 0x000024AA
    je ok5
    mov eax, edi
    mov dx, 5
    jmp fail
ok5:
    ; case 6: lea cx, [esp+ebx*2-26]
    mov esp, 0x47342561
    mov ebx, 0x331FD4D3
    db 0x67, 0x8D, 0x4C, 0x5C, 0xE6
    cmp ecx, 0x5825CEED
    je ok6
    mov eax, ecx
    mov dx, 6
    jmp fail
ok6:
    ; case 7: lea bx, [esp+ebp*4-79]
    mov esp, 0x610F7250
    mov ebp, 0x67F2FCFA
    db 0x67, 0x8D, 0x5C, 0xAC, 0xB1
    cmp ebx, 0x331F65E9
    je ok7
    mov eax, ebx
    mov dx, 7
    jmp fail
ok7:
    ; case 8: lea dx, [ecx+esi*2-86]
    mov ecx, 0x80000000
    mov esi, 0xD3C93383
    db 0x67, 0x8D, 0x54, 0x71, 0xAA
    cmp edx, 0x7FC666B0
    je ok8
    mov eax, edx
    mov dx, 8
    jmp fail
ok8:
    ; case 9: lea dx, [bp+si+disp16]
    mov ebp, 0xDC465BF4
    mov esi, 0xB001CE38
    db 0x8D, 0x92, 0xF6, 0x61
    cmp edx, 0x7FC68C22
    je ok9
    mov eax, edx
    mov dx, 9
    jmp fail
ok9:
    ; case 10: lea di, [bx+disp16]
    mov ebx, 0xED7576C7
    db 0x8D, 0xBF, 0xE1, 0x12
    cmp edi, 0x000089A8
    je ok10
    mov eax, edi
    mov dx, 10
    jmp fail
ok10:
    ; case 11: lea esp, [si+disp16]
    mov esi, 0xC66301CE
    db 0x66, 0x8D, 0xA4, 0x4B, 0x3D
    cmp esp, 0x00003F19
    je ok11
    mov eax, esp
    mov dx, 11
    jmp fail
ok11:
    ; case 12: lea bx, [edi+esi*2]
    mov edi, 0xD8D49356
    mov esi, 0x360CF19E
    db 0x67, 0x8D, 0x1C, 0x77
    cmp ebx, 0xED757692
    je ok12
    mov eax, ebx
    mov dx, 12
    jmp fail
ok12:
    ; case 13: lea ax, [ecx+esi*1]
    mov ecx, 0x8E3CE0E7
    mov esi, 0xFB0703F7
    db 0x67, 0x8D, 0x04, 0x31
    cmp eax, 0x0000E4DE
    je ok13
    mov dx, 13
    jmp fail
ok13:
    ; case 14: lea dx, [bp+si+102]
    mov ebp, 0x0A3AE8FA
    mov esi, 0xCC8B8787
    db 0x8D, 0x52, 0x66
    cmp edx, 0x7FC670E7
    je ok14
    mov eax, edx
    mov dx, 14
    jmp fail
ok14:
    ; case 15: lea ax, [edx+disp32]
    mov edx, 0x00000000
    db 0x67, 0x8D, 0x82, 0xF2, 0xED, 0xEB, 0x0C
    cmp eax, 0x0000EDF2
    je ok15
    mov dx, 15
    jmp fail
ok15:
    ; case 16: lea edx, [bp+si]
    mov ebp, 0x92B7F1A3
    mov esi, 0x8C0631BD
    db 0x66, 0x8D, 0x12
    cmp edx, 0x00002360
    je ok16
    mov eax, edx
    mov dx, 16
    jmp fail
ok16:
    ; case 17: lea ax, [ebx*2+disp32]
    mov ebx, 0xAE9B1837
    db 0x67, 0x8D, 0x04, 0x5D, 0x4A, 0x90, 0xD2, 0x14
    cmp eax, 0x0000C0B8
    je ok17
    mov dx, 17
    jmp fail
ok17:
    ; case 18: lea cx, [esp+edx*4+disp32]
    mov esp, 0x255A1A1C
    mov edx, 0x4480FD84
    db 0x67, 0x8D, 0x8C, 0x94, 0xE8, 0x53, 0xBE, 0xCA
    cmp ecx, 0x8E3C6414
    je ok18
    mov eax, ecx
    mov dx, 18
    jmp fail
ok18:
    ; case 19: lea bx, [ecx+eax*2+7]
    mov ecx, 0x00000001
    mov eax, 0xFFFFFFFF
    db 0x67, 0x8D, 0x5C, 0x41, 0x07
    cmp ebx, 0xAE9B0006
    je ok19
    mov eax, ebx
    mov dx, 19
    jmp fail
ok19:
    ; case 20: lea ax, [ebx+eax*2+disp32]
    mov ebx, 0x00007FFF
    mov eax, 0x38641227
    db 0x67, 0x8D, 0x84, 0x43, 0x28, 0xDF, 0x0B, 0x70
    cmp eax, 0x38648375
    je ok20
    mov dx, 20
    jmp fail
ok20:
    ; case 21: lea cx, [esi+eax*8]
    mov esi, 0xAE0CDF65
    mov eax, 0x23AD5AF7
    db 0x67, 0x8D, 0x0C, 0xC6
    cmp ecx, 0x0000B71D
    je ok21
    mov eax, ecx
    mov dx, 21
    jmp fail
ok21:
    ; case 22: lea bx, [bp+di+39]
    mov ebp, 0x80000000
    mov edi, 0x0000FFFF
    db 0x8D, 0x5B, 0x27
    cmp ebx, 0x00000026
    je ok22
    mov eax, ebx
    mov dx, 22
    jmp fail
ok22:
    ; case 23: lea cx, [eax+edi*8+61]
    mov eax, 0x00008000
    mov edi, 0x80000000
    db 0x67, 0x8D, 0x4C, 0xF8, 0x3D
    cmp ecx, 0x0000803D
    je ok23
    mov eax, ecx
    mov dx, 23
    jmp fail
ok23:
    ; case 24: lea bp, [ebx+eax*2-20]
    mov ebx, 0x02539154
    mov eax, 0xC5F204CD
    db 0x67, 0x8D, 0x6C, 0x43, 0xEC
    cmp ebp, 0x80009ADA
    je ok24
    mov eax, ebp
    mov dx, 24
    jmp fail
ok24:
    ; case 25: lea ax, [bx+si+74]
    mov ebx, 0x50FD578F
    mov esi, 0x7FFFFFFF
    db 0x8D, 0x40, 0x4A
    cmp eax, 0xC5F257D8
    je ok25
    mov dx, 25
    jmp fail
ok25:
    ; case 26: lea ebx, [bp+di+26]
    mov ebp, 0x6E92A576
    mov edi, 0x69BF2CE2
    db 0x66, 0x8D, 0x5B, 0x1A
    cmp ebx, 0x0000D272
    je ok26
    mov eax, ebx
    mov dx, 26
    jmp fail
ok26:
    ; case 27: lea eax, [bx+si]
    mov ebx, 0x55F60EC9
    mov esi, 0x70392115
    db 0x66, 0x8D, 0x00
    cmp eax, 0x00002FDE
    je ok27
    mov dx, 27
    jmp fail
ok27:
    ; case 28: lea cx, [ecx+edx*4]
    mov ecx, 0xD9FA961F
    mov edx, 0xBB5657DD
    db 0x67, 0x8D, 0x0C, 0x91
    cmp ecx, 0xD9FAF593
    je ok28
    mov eax, ecx
    mov dx, 28
    jmp fail
ok28:
    ; case 29: lea dx, [ebp+disp32]
    mov ebp, 0x00010000
    db 0x67, 0x8D, 0x95, 0x68, 0x45, 0x98, 0x0D
    cmp edx, 0xBB564568
    je ok29
    mov eax, edx
    mov dx, 29
    jmp fail
ok29:
    ; case 30: lea di, [ebx+ecx*8-92]
    mov ebx, 0x0000FFFF
    mov ecx, 0xF4782B4C
    db 0x67, 0x8D, 0x7C, 0xCB, 0xA4
    cmp edi, 0x69BF5A03
    je ok30
    mov eax, edi
    mov dx, 30
    jmp fail
ok30:
    ; case 31: lea eax, [bx+si+disp16]
    mov ebx, 0x126EF9C2
    mov esi, 0x244AE2EF
    db 0x66, 0x8D, 0x80, 0x6E, 0x0E
    cmp eax, 0x0000EB1F
    je ok31
    mov dx, 31
    jmp fail
ok31:
    ; case 32: lea edi, [bx]
    mov ebx, 0x4E46889F
    db 0x66, 0x8D, 0x3F
    cmp edi, 0x0000889F
    je ok32
    mov eax, edi
    mov dx, 32
    jmp fail
ok32:
    ; case 33: lea sp, [esp+ecx*1+disp32]
    mov esp, 0x7BCFE81B
    mov ecx, 0x00010000
    db 0x67, 0x8D, 0xA4, 0x0C, 0xF6, 0x6B, 0x1A, 0x28
    cmp esp, 0x7BCF5411
    je ok33
    mov eax, esp
    mov dx, 33
    jmp fail
ok33:
    ; case 34: lea bp, [edx+eax*1]
    mov edx, 0xE6C96FA7
    mov eax, 0xD2B1E006
    db 0x67, 0x8D, 0x2C, 0x02
    cmp ebp, 0x00014FAD
    je ok34
    mov eax, ebp
    mov dx, 34
    jmp fail
ok34:
    ; case 35: lea di, [esi+none*1]
    mov esi, 0xA308825B
    db 0x67, 0x8D, 0x3C, 0x26
    cmp edi, 0x0000825B
    je ok35
    mov eax, edi
    mov dx, 35
    jmp fail
ok35:
    ; case 36: lea bp, [edi-104]
    mov edi, 0xE266CFCA
    db 0x67, 0x8D, 0x6F, 0x98
    cmp ebp, 0x0001CF62
    je ok36
    mov eax, ebp
    mov dx, 36
    jmp fail
ok36:
    ; case 37: lea di, [eax+ecx*4]
    mov eax, 0xDBA865F5
    mov ecx, 0x22CEC623
    db 0x67, 0x8D, 0x3C, 0x88
    cmp edi, 0xE2667E81
    je ok37
    mov eax, edi
    mov dx, 37
    jmp fail
ok37:
    ; case 38: lea sp, [edi+disp32]
    mov edi, 0x4BA88E95
    db 0x67, 0x8D, 0xA7, 0x0A, 0x0B, 0xD7, 0xF8
    cmp esp, 0x7BCF999F
    je ok38
    mov eax, esp
    mov dx, 38
    jmp fail
ok38:
    ; case 39: lea bx, [ebp+96]
    mov ebp, 0x00010000
    db 0x67, 0x8D, 0x5D, 0x60
    cmp ebx, 0x4E460060
    je ok39
    mov eax, ebx
    mov dx, 39
    jmp fail
ok39:
    ; case 40: lea dx, [edx]
    mov edx, 0x88AB611B
    db 0x67, 0x8D, 0x12
    cmp edx, 0x88AB611B
    je ok40
    mov eax, edx
    mov dx, 40
    jmp fail
ok40:
    ; case 41: lea di, [ecx+disp32]
    mov ecx, 0x00000001
    db 0x67, 0x8D, 0xB9, 0x5D, 0xD2, 0x85, 0x57
    cmp edi, 0x4BA8D25E
    je ok41
    mov eax, edi
    mov dx, 41
    jmp fail
ok41:
    ; case 42: lea di, [edx+eax*2+disp32]
    mov edx, 0x00000001
    mov eax, 0xF028A700
    db 0x67, 0x8D, 0xBC, 0x42, 0x98, 0xD9, 0xD9, 0x0F
    cmp edi, 0x4BA82799
    je ok42
    mov eax, edi
    mov dx, 42
    jmp fail
ok42:
    ; case 43: lea esp, [si]
    mov esi, 0x1C248A3E
    db 0x66, 0x8D, 0x24
    cmp esp, 0x00008A3E
    je ok43
    mov eax, esp
    mov dx, 43
    jmp fail
ok43:
    ; case 44: lea edx, [bp+si+disp16]
    mov ebp, 0xB8018225
    mov esi, 0x16CDF715
    db 0x66, 0x8D, 0x92, 0xB3, 0x8E
    cmp edx, 0x000007ED
    je ok44
    mov eax, edx
    mov dx, 44
    jmp fail
ok44:
    ; case 45: lea di, [edx+ebp*8+disp32]
    mov edx, 0xD69407D0
    mov ebp, 0x7FFFFFFF
    db 0x67, 0x8D, 0xBC, 0xEA, 0x19, 0x6C, 0xFE, 0x6F
    cmp edi, 0x4BA873E1
    je ok45
    mov eax, edi
    mov dx, 45
    jmp fail
ok45:
    ; case 46: lea ecx, [bx+di-116]
    mov ebx, 0x74FF24EF
    mov edi, 0x93CD378F
    db 0x66, 0x8D, 0x49, 0x8C
    cmp ecx, 0x00005C0A
    je ok46
    mov eax, ecx
    mov dx, 46
    jmp fail
ok46:
    ; case 47: lea ebp, [di]
    mov edi, 0x00007FFF
    db 0x66, 0x8D, 0x2D
    cmp ebp, 0x00007FFF
    je ok47
    mov eax, ebp
    mov dx, 47
    jmp fail
ok47:
    ; case 48: lea esp, [si+118]
    mov esi, 0x8902EAAA
    db 0x66, 0x8D, 0x64, 0x76
    cmp esp, 0x0000EB20
    je ok48
    mov eax, esp
    mov dx, 48
    jmp fail
ok48:
    ; case 49: lea dx, [edx+esi*2]
    mov edx, 0x00000000
    mov esi, 0x00008000
    db 0x67, 0x8D, 0x14, 0x72
    cmp edx, 0x00000000
    je ok49
    mov eax, edx
    mov dx, 49
    jmp fail
ok49:
    ; case 50: lea di, [esp+ebp*8]
    mov esp, 0x00010000
    mov ebp, 0x08249B83
    db 0x67, 0x8D, 0x3C, 0xEC
    cmp edi, 0x0000DC18
    je ok50
    mov eax, edi
    mov dx, 50
    jmp fail
ok50:
    ; case 51: lea cx, [bx+di]
    mov ebx, 0xAD9397BB
    mov edi, 0xB985F40A
    db 0x8D, 0x09
    cmp ecx, 0x00008BC5
    je ok51
    mov eax, ecx
    mov dx, 51
    jmp fail
ok51:
    ; case 52: lea bx, [bp+di+disp16]
    mov ebp, 0xA24E14D0
    mov edi, 0x448F2B7C
    db 0x8D, 0x9B, 0x86, 0x7D
    cmp ebx, 0xAD93BDD2
    je ok52
    mov eax, ebx
    mov dx, 52
    jmp fail
ok52:
    ; case 53: lea cx, [bx+di+87]
    mov ebx, 0x03E2701E
    mov edi, 0xF7959273
    db 0x8D, 0x49, 0x57
    cmp ecx, 0x000002E8
    je ok53
    mov eax, ecx
    mov dx, 53
    jmp fail
ok53:
    ; case 54: lea ecx, [bx+di]
    mov ebx, 0x7FFFFFFF
    mov edi, 0x8E5A189B
    db 0x66, 0x8D, 0x09
    cmp ecx, 0x0000189A
    je ok54
    mov eax, ecx
    mov dx, 54
    jmp fail
ok54:
    ; case 55: lea edi, [bx]
    mov ebx, 0xF0CC5F4B
    db 0x66, 0x8D, 0x3F
    cmp edi, 0x00005F4B
    je ok55
    mov eax, edi
    mov dx, 55
    jmp fail
ok55:
    ; case 56: lea ax, [eax+edi*4]
    mov eax, 0x64A53607
    mov edi, 0x00010000
    db 0x67, 0x8D, 0x04, 0xB8
    cmp eax, 0x64A53607
    je ok56
    mov dx, 56
    jmp fail
ok56:
    ; case 57: lea bp, [di+114]
    mov edi, 0xFFFF0000
    db 0x8D, 0x6D, 0x72
    cmp ebp, 0xA24E0072
    je ok57
    mov eax, ebp
    mov dx, 57
    jmp fail
ok57:
    ; case 58: lea si, [ecx+ecx*4+disp32]
    mov ecx, 0xFFFF0000
    db 0x67, 0x8D, 0xB4, 0x89, 0xFD, 0x9B, 0x96, 0x5A
    cmp esi, 0x00009BFD
    je ok58
    mov eax, esi
    mov dx, 58
    jmp fail
ok58:
    ; case 59: lea cx, [edx+110]
    mov edx, 0x98BB0F4C
    db 0x67, 0x8D, 0x4A, 0x6E
    cmp ecx, 0xFFFF0FBA
    je ok59
    mov eax, ecx
    mov dx, 59
    jmp fail
ok59:
    ; case 60: lea dx, [esi+ebx*8+60]
    mov esi, 0x394E9FD8
    mov ebx, 0x604F5D0D
    db 0x67, 0x8D, 0x54, 0xDE, 0x3C
    cmp edx, 0x98BB887C
    je ok60
    mov eax, edx
    mov dx, 60
    jmp fail
ok60:
    ; case 61: lea si, [bp-105]
    mov ebp, 0xE712CB18
    db 0x8D, 0x76, 0x97
    cmp esi, 0x394ECAAF
    je ok61
    mov eax, esi
    mov dx, 61
    jmp fail
ok61:
    ; case 62: lea bp, [ebx+ebx*8]
    mov ebx, 0xD7F76B65
    db 0x67, 0x8D, 0x2C, 0xDB
    cmp ebp, 0xE712C68D
    je ok62
    mov eax, ebp
    mov dx, 62
    jmp fail
ok62:
    ; case 63: lea si, [bp+disp16]
    mov ebp, 0xCFA8BFEC
    db 0x8D, 0xB6, 0xB4, 0x25
    cmp esi, 0x394EE5A0
    je ok63
    mov eax, esi
    mov dx, 63
    jmp fail
ok63:
    ; case 64: lea ebx, [bp+di]
    mov ebp, 0x0999970F
    mov edi, 0xB66C833D
    db 0x66, 0x8D, 0x1B
    cmp ebx, 0x00001A4C
    je ok64
    mov eax, ebx
    mov dx, 64
    jmp fail
ok64:
    ; case 65: lea bp, [ecx+ecx*1-122]
    mov ecx, 0x5CD79110
    db 0x67, 0x8D, 0x6C, 0x09, 0x86
    cmp ebp, 0x099921A6
    je ok65
    mov eax, ebp
    mov dx, 65
    jmp fail
ok65:
    ; case 66: lea sp, [eax*2+disp32]
    mov eax, 0xFFFFFFFF
    db 0x67, 0x8D, 0x24, 0x45, 0x16, 0xD3, 0x61, 0xEC
    cmp esp, 0x0001D314
    je ok66
    mov eax, esp
    mov dx, 66
    jmp fail
ok66:
    ; case 67: lea ax, [edi+ebx*1+disp32]
    mov edi, 0xC8B104B4
    mov ebx, 0xFFFFFFFF
    db 0x67, 0x8D, 0x84, 0x1F, 0x6B, 0xF6, 0xB0, 0x03
    cmp eax, 0xFFFFFB1E
    je ok67
    mov dx, 67
    jmp fail
ok67:
    ; case 68: lea ax, [edx+edx*1-13]
    mov edx, 0x53FF4773
    db 0x67, 0x8D, 0x44, 0x12, 0xF3
    cmp eax, 0xFFFF8ED9
    je ok68
    mov dx, 68
    jmp fail
ok68:
    ; case 69: lea ecx, [bx+di-106]
    mov ebx, 0x00010000
    mov edi, 0x3CDDCD93
    db 0x66, 0x8D, 0x49, 0x96
    cmp ecx, 0x0000CD29
    je ok69
    mov eax, ecx
    mov dx, 69
    jmp fail
ok69:
    ; case 70: lea esi, [bp+disp16]
    mov ebp, 0x29F71203
    db 0x66, 0x8D, 0xB6, 0x4D, 0xF6
    cmp esi, 0x00000850
    je ok70
    mov eax, esi
    mov dx, 70
    jmp fail
ok70:
    ; case 71: lea eax, [bx+si-103]
    mov ebx, 0x00010000
    mov esi, 0x9126FE6A
    db 0x66, 0x8D, 0x40, 0x99
    cmp eax, 0x0000FE03
    je ok71
    mov dx, 71
    jmp fail
ok71:
    ; case 72: lea ebp, [di-87]
    mov edi, 0x00000001
    db 0x66, 0x8D, 0x6D, 0xA9
    cmp ebp, 0x0000FFAA
    je ok72
    mov eax, ebp
    mov dx, 72
    jmp fail
ok72:
    ; case 73: lea di, [eax*1+disp32]
    mov eax, 0x9C833834
    db 0x67, 0x8D, 0x3C, 0x05, 0xC0, 0x14, 0x12, 0xB1
    cmp edi, 0x00004CF4
    je ok73
    mov eax, edi
    mov dx, 73
    jmp fail
ok73:
    ; case 74: lea bp, [ebp+ebx*1-20]
    mov ebp, 0x7B0E2BAF
    mov ebx, 0x546F3B46
    db 0x67, 0x8D, 0x6C, 0x1D, 0xEC
    cmp ebp, 0x7B0E66E1
    je ok74
    mov eax, ebp
    mov dx, 74
    jmp fail
ok74:
    ; case 75: lea ebx, [bp+di]
    mov ebp, 0x98381266
    mov edi, 0x08B43ABF
    db 0x66, 0x8D, 0x1B
    cmp ebx, 0x00004D25
    je ok75
    mov eax, ebx
    mov dx, 75
    jmp fail
ok75:
    ; case 76: lea bx, [eax+esi*1+disp32]
    mov eax, 0xC182ED15
    mov esi, 0xFFFFFFFF
    db 0x67, 0x8D, 0x9C, 0x30, 0xCA, 0x99, 0x86, 0x00
    cmp ebx, 0x000086DE
    je ok76
    mov eax, ebx
    mov dx, 76
    jmp fail
ok76:
    ; case 77: lea esp, [si]
    mov esi, 0x3DE1FA5A
    db 0x66, 0x8D, 0x24
    cmp esp, 0x0000FA5A
    je ok77
    mov eax, esp
    mov dx, 77
    jmp fail
ok77:
    ; case 78: lea sp, [ecx+eax*1]
    mov ecx, 0xC4107294
    mov eax, 0x8429C321
    db 0x67, 0x8D, 0x24, 0x01
    cmp esp, 0x000035B5
    je ok78
    mov eax, esp
    mov dx, 78
    jmp fail
ok78:
    ; case 79: lea ax, [edx+esi*1+82]
    mov edx, 0x90489578
    mov esi, 0xC922E257
    db 0x67, 0x8D, 0x44, 0x32, 0x52
    cmp eax, 0x84297821
    je ok79
    mov dx, 79
    jmp fail
ok79:
    ; case 80: lea si, [edi]
    mov edi, 0x7FFFFFFF
    db 0x67, 0x8D, 0x37
    cmp esi, 0xC922FFFF
    je ok80
    mov eax, esi
    mov dx, 80
    jmp fail
ok80:
    ; case 81: lea si, [none*1+disp32]
    db 0x67, 0x8D, 0x34, 0x25, 0xCA, 0x9A, 0x0B, 0x18
    cmp esi, 0xC9229ACA
    je ok81
    mov eax, esi
    mov dx, 81
    jmp fail
ok81:
    ; case 82: lea si, [bp+disp16]
    mov ebp, 0xC309505A
    db 0x8D, 0xB6, 0xEF, 0x0B
    cmp esi, 0xC9225C49
    je ok82
    mov eax, esi
    mov dx, 82
    jmp fail
ok82:
    ; case 83: lea bx, [bp+di+65]
    mov ebp, 0x015FED7B
    mov edi, 0x00008000
    db 0x8D, 0x5B, 0x41
    cmp ebx, 0x00006DBC
    je ok83
    mov eax, ebx
    mov dx, 83
    jmp fail
ok83:
    ; case 84: lea dx, [ecx+ebx*1+23]
    mov ecx, 0xFFFF0000
    mov ebx, 0xB38F805D
    db 0x67, 0x8D, 0x54, 0x19, 0x17
    cmp edx, 0x90488074
    je ok84
    mov eax, edx
    mov dx, 84
    jmp fail
ok84:
    ; case 85: lea edi, [bx+35]
    mov ebx, 0x00010000
    db 0x66, 0x8D, 0x7F, 0x23
    cmp edi, 0x00000023
    je ok85
    mov eax, edi
    mov dx, 85
    jmp fail
ok85:
    ; case 86: lea si, [ebx+eax*1]
    mov ebx, 0x4EACB88A
    mov eax, 0x00000001
    db 0x67, 0x8D, 0x34, 0x03
    cmp esi, 0xC922B88B
    je ok86
    mov eax, esi
    mov dx, 86
    jmp fail
ok86:
    ; case 87: lea di, [esp+ebx*1+disp32]
    mov esp, 0x65261AA4
    mov ebx, 0x7950DDF2
    db 0x67, 0x8D, 0xBC, 0x1C, 0xAF, 0x92, 0x71, 0xC3
    cmp edi, 0x00008B45
    je ok87
    mov eax, edi
    mov dx, 87
    jmp fail
ok87:
    ; case 88: lea sp, [esi+ebx*8+disp32]
    mov esi, 0xFD8077F5
    mov ebx, 0xFF9895AD
    db 0x67, 0x8D, 0xA4, 0xDE, 0xEA, 0x10, 0x91, 0x29
    cmp esp, 0x65263647
    je ok88
    mov eax, esp
    mov dx, 88
    jmp fail
ok88:
    ; case 89: lea ebp, [di-22]
    mov edi, 0x80000000
    db 0x66, 0x8D, 0x6D, 0xEA
    cmp ebp, 0x0000FFEA
    je ok89
    mov eax, ebp
    mov dx, 89
    jmp fail
ok89:
    ; case 90: lea di, [esp+esi*4+disp32]
    mov esp, 0xF8575189
    mov esi, 0x80000000
    db 0x67, 0x8D, 0xBC, 0xB4, 0xF6, 0xAD, 0xE8, 0xCE
    cmp edi, 0x8000FF7F
    je ok90
    mov eax, edi
    mov dx, 90
    jmp fail
ok90:
    ; case 91: lea si, [edi+ebp*4+disp32]
    mov edi, 0xE19E954D
    mov ebp, 0x8E4F8F98
    db 0x67, 0x8D, 0xB4, 0xAF, 0xB1, 0xCE, 0xB7, 0x65
    cmp esi, 0x8000A25E
    je ok91
    mov eax, esi
    mov dx, 91
    jmp fail
ok91:
    ; case 92: lea ax, [bx+si+disp16]
    mov ebx, 0x3EC4B844
    mov esi, 0x774ED5F1
    db 0x8D, 0x80, 0x64, 0x76
    cmp eax, 0x00000499
    je ok92
    mov dx, 92
    jmp fail
ok92:
    ; case 93: lea cx, [ebp+ebp*2+disp32]
    mov ebp, 0xDEEE6639
    db 0x67, 0x8D, 0x8C, 0x6D, 0x37, 0x1B, 0x1F, 0x54
    cmp ecx, 0xFFFF4DE2
    je ok93
    mov eax, ecx
    mov dx, 93
    jmp fail
ok93:
    ; case 94: lea bp, [edx+ecx*4-83]
    mov edx, 0xC282A687
    mov ecx, 0x7DA02854
    db 0x67, 0x8D, 0x6C, 0x8A, 0xAD
    cmp ebp, 0xDEEE4784
    je ok94
    mov eax, ebp
    mov dx, 94
    jmp fail
ok94:
    ; case 95: lea esi, [bp-24]
    mov ebp, 0x43C42FCE
    db 0x66, 0x8D, 0x76, 0xE8
    cmp esi, 0x00002FB6
    je ok95
    mov eax, esi
    mov dx, 95
    jmp fail
ok95:
    ; case 96: lea ebx, [bp+di-109]
    mov ebp, 0x00000000
    mov edi, 0x00007FFF
    db 0x66, 0x8D, 0x5B, 0x93
    cmp ebx, 0x00007F92
    je ok96
    mov eax, ebx
    mov dx, 96
    jmp fail
ok96:
    ; case 97: lea eax, [bx+si]
    mov ebx, 0x7891964F
    mov esi, 0x936FB8E3
    db 0x66, 0x8D, 0x00
    cmp eax, 0x00004F32
    je ok97
    mov dx, 97
    jmp fail
ok97:
    ; case 98: lea dx, [esi+eax*8+disp32]
    mov esi, 0xFCBE3669
    mov eax, 0x00000001
    db 0x67, 0x8D, 0x94, 0xC6, 0x4E, 0x89, 0x7D, 0xBA
    cmp edx, 0xC282BFBF
    je ok98
    mov eax, edx
    mov dx, 98
    jmp fail
ok98:
    ; case 99: lea bx, [bp+di]
    mov ebp, 0xB957701D
    mov edi, 0x112AA1B9
    db 0x8D, 0x1B
    cmp ebx, 0x789111D6
    je ok99
    mov eax, ebx
    mov dx, 99
    jmp fail
ok99:
    ; case 100: lea sp, [si+disp16]
    mov esi, 0x00010000
    db 0x8D, 0xA4, 0x84, 0xAD
    cmp esp, 0xF857AD84
    je ok100
    mov eax, esp
    mov dx, 100
    jmp fail
ok100:
    ; case 101: lea sp, [edx+ebp*4+disp32]
    mov edx, 0xBE880B30
    mov ebp, 0x00008000
    db 0x67, 0x8D, 0xA4, 0xAA, 0xE8, 0x6F, 0x7C, 0x62
    cmp esp, 0xF8577B18
    je ok101
    mov eax, esp
    mov dx, 101
    jmp fail
ok101:
    ; case 102: lea cx, [ebx+disp32]
    mov ebx, 0xB568F3D1
    db 0x67, 0x8D, 0x8B, 0x40, 0xF2, 0xD5, 0x23
    cmp ecx, 0x7DA0E611
    je ok102
    mov eax, ecx
    mov dx, 102
    jmp fail
ok102:
    ; case 103: lea esi, [bp+disp16]
    mov ebp, 0xCB6723E1
    db 0x66, 0x8D, 0xB6, 0xF1, 0xEB
    cmp esi, 0x00000FD2
    je ok103
    mov eax, esi
    mov dx, 103
    jmp fail
ok103:
    ; case 104: lea eax, [bx+si+disp16]
    mov ebx, 0x38A132D7
    mov esi, 0xD9C55F78
    db 0x66, 0x8D, 0x80, 0xAA, 0x2E
    cmp eax, 0x0000C0F9
    je ok104
    mov dx, 104
    jmp fail
ok104:
    ; case 105: lea si, [ebx+esi*8-87]
    mov ebx, 0x2372F2A8
    mov esi, 0x0652B96A
    db 0x67, 0x8D, 0x74, 0xF3, 0xA9
    cmp esi, 0x0652BDA1
    je ok105
    mov eax, esi
    mov dx, 105
    jmp fail
ok105:
    ; case 106: lea esi, [bp+42]
    mov ebp, 0x9D4FE4B0
    db 0x66, 0x8D, 0x76, 0x2A
    cmp esi, 0x0000E4DA
    je ok106
    mov eax, esi
    mov dx, 106
    jmp fail
ok106:
    ; case 107: lea sp, [edi+edx*8]
    mov edi, 0xF1490438
    mov edx, 0xC808D60F
    db 0x67, 0x8D, 0x24, 0xD7
    cmp esp, 0xF857B4B0
    je ok107
    mov eax, esp
    mov dx, 107
    jmp fail
ok107:
    ; case 108: lea cx, [bx+di+disp16]
    mov ebx, 0xE5B17FC9
    mov edi, 0xD200D075
    db 0x8D, 0x89, 0x22, 0xD6
    cmp ecx, 0x7DA02660
    je ok108
    mov eax, ecx
    mov dx, 108
    jmp fail
ok108:
    ; case 109: lea bp, [di+57]
    mov edi, 0xC6ED7667
    db 0x8D, 0x6D, 0x39
    cmp ebp, 0x9D4F76A0
    je ok109
    mov eax, ebp
    mov dx, 109
    jmp fail
ok109:
    ; case 110: lea eax, [bx+si]
    mov ebx, 0x80000000
    mov esi, 0x7FFFFFFF
    db 0x66, 0x8D, 0x00
    cmp eax, 0x0000FFFF
    je ok110
    mov dx, 110
    jmp fail
ok110:
    ; case 111: lea ecx, [bx+di+disp16]
    mov ebx, 0x1D1A8319
    mov edi, 0xBDF965CF
    db 0x66, 0x8D, 0x89, 0xA5, 0xDE
    cmp ecx, 0x0000C78D
    je ok111
    mov eax, ecx
    mov dx, 111
    jmp fail
ok111:
    ; case 112: lea bx, [bp+di+disp16]
    mov ebp, 0x185BD3D6
    mov edi, 0x00000000
    db 0x8D, 0x9B, 0x01, 0x15
    cmp ebx, 0x1D1AE8D7
    je ok112
    mov eax, ebx
    mov dx, 112
    jmp fail
ok112:
    ; case 113: lea di, [bx]
    mov ebx, 0x7FFFFFFF
    db 0x8D, 0x3F
    cmp edi, 0x0000FFFF
    je ok113
    mov eax, edi
    mov dx, 113
    jmp fail
ok113:
    ; case 114: lea edx, [bp+si+43]
    mov ebp, 0x80000000
    mov esi, 0xD15D3CB4
    db 0x66, 0x8D, 0x52, 0x2B
    cmp edx, 0x00003CDF
    je ok114
    mov eax, edx
    mov dx, 114
    jmp fail
ok114:
    ; case 115: lea di, [bx-109]
    mov ebx, 0x6E9B671D
    db 0x8D, 0x7F, 0x93
    cmp edi, 0x000066B0
    je ok115
    mov eax, edi
    mov dx, 115
    jmp fail
ok115:
    ; case 116: lea bx, [bp+di+5]
    mov ebp, 0xFFFFFFFF
    mov edi, 0x00008000
    db 0x8D, 0x5B, 0x05
    cmp ebx, 0x6E9B8004
    je ok116
    mov eax, ebx
    mov dx, 116
    jmp fail
ok116:
    ; case 117: lea dx, [ebx-13]
    mov ebx, 0xBA753538
    db 0x67, 0x8D, 0x53, 0xF3
    cmp edx, 0x0000352B
    je ok117
    mov eax, edx
    mov dx, 117
    jmp fail
ok117:
    ; case 118: lea esp, [si]
    mov esi, 0xF7C8B583
    db 0x66, 0x8D, 0x24
    cmp esp, 0x0000B583
    je ok118
    mov eax, esp
    mov dx, 118
    jmp fail
ok118:
    ; case 119: lea dx, [bp+si-104]
    mov ebp, 0x3C954728
    mov esi, 0x539BA9F2
    db 0x8D, 0x52, 0x98
    cmp edx, 0x0000F0B2
    je ok119
    mov eax, edx
    mov dx, 119
    jmp fail
ok119:
    ; case 120: lea si, [eax+disp32]
    mov eax, 0x00008000
    db 0x67, 0x8D, 0xB0, 0x7D, 0x74, 0x1F, 0xD8
    cmp esi, 0x539BF47D
    je ok120
    mov eax, esi
    mov dx, 120
    jmp fail
ok120:
    ; case 121: lea sp, [si-65]
    mov esi, 0x8B14F6DD
    db 0x8D, 0x64, 0xBF
    cmp esp, 0x0000F69C
    je ok121
    mov eax, esp
    mov dx, 121
    jmp fail
ok121:
    ; case 122: lea bp, [di]
    mov edi, 0x2401470E
    db 0x8D, 0x2D
    cmp ebp, 0x3C95470E
    je ok122
    mov eax, ebp
    mov dx, 122
    jmp fail
ok122:
    ; case 123: lea eax, [bx+si+disp16]
    mov ebx, 0x00007FFF
    mov esi, 0x02DF6FCF
    db 0x66, 0x8D, 0x80, 0x3E, 0x2B
    cmp eax, 0x00001B0C
    je ok123
    mov dx, 123
    jmp fail
ok123:
    ; case 124: lea dx, [ecx+edx*8]
    mov ecx, 0x82A1826F
    mov edx, 0x66857C09
    db 0x67, 0x8D, 0x14, 0xD1
    cmp edx, 0x668562B7
    je ok124
    mov eax, edx
    mov dx, 124
    jmp fail
ok124:
    ; case 125: lea sp, [ebx+edi*2]
    mov ebx, 0x6E8A4CD7
    mov edi, 0x4A5432B1
    db 0x67, 0x8D, 0x24, 0x7B
    cmp esp, 0x0000B239
    je ok125
    mov eax, esp
    mov dx, 125
    jmp fail
ok125:
    ; case 126: lea bx, [ebx+eax*2]
    mov ebx, 0xFFFFFFFF
    mov eax, 0x90D7D265
    db 0x67, 0x8D, 0x1C, 0x43
    cmp ebx, 0xFFFFA4C9
    je ok126
    mov eax, ebx
    mov dx, 126
    jmp fail
ok126:
    ; case 127: lea si, [ecx+ebp*8+disp32]
    mov ecx, 0x3635AF53
    mov ebp, 0x02DF3DA6
    db 0x67, 0x8D, 0xB4, 0xE9, 0x35, 0x16, 0x68, 0xE6
    cmp esi, 0x02DFB2B8
    je ok127
    mov eax, esi
    mov dx, 127
    jmp fail
ok127:
    ; case 128: lea cx, [edx+ebp*2]
    mov edx, 0x8A2A0747
    mov ebp, 0xBC7C3009
    db 0x67, 0x8D, 0x0C, 0x6A
    cmp ecx, 0x36356759
    je ok128
    mov eax, ecx
    mov dx, 128
    jmp fail
ok128:
    ; case 129: lea ecx, [bx+di]
    mov ebx, 0x535A2273
    mov edi, 0xFFFF0000
    db 0x66, 0x8D, 0x09
    cmp ecx, 0x00002273
    je ok129
    mov eax, ecx
    mov dx, 129
    jmp fail
ok129:
    ; case 130: lea bx, [edx+edx*8]
    mov edx, 0xAD12265C
    db 0x67, 0x8D, 0x1C, 0xD2
    cmp ebx, 0x535A593C
    je ok130
    mov eax, ebx
    mov dx, 130
    jmp fail
ok130:
    ; case 131: lea cx, [esi+esi*1]
    mov esi, 0x155D8DA4
    db 0x67, 0x8D, 0x0C, 0x36
    cmp ecx, 0x00001B48
    je ok131
    mov eax, ecx
    mov dx, 131
    jmp fail
ok131:
    ; case 132: lea esp, [si+disp16]
    mov esi, 0x439087BC
    db 0x66, 0x8D, 0xA4, 0x70, 0x3F
    cmp esp, 0x0000C72C
    je ok132
    mov eax, esp
    mov dx, 132
    jmp fail
ok132:
    ; case 133: lea bp, [di+disp16]
    mov edi, 0x00000001
    db 0x8D, 0xAD, 0xC2, 0xC4
    cmp ebp, 0xBC7CC4C3
    je ok133
    mov eax, ebp
    mov dx, 133
    jmp fail
ok133:
    ; case 134: lea cx, [ebx+none*1+disp32]
    mov ebx, 0xFFFF0000
    db 0x67, 0x8D, 0x8C, 0x23, 0xF8, 0x64, 0xEA, 0xE2
    cmp ecx, 0x000064F8
    je ok134
    mov eax, ecx
    mov dx, 134
    jmp fail
ok134:
    ; case 135: lea esp, [si+disp16]
    mov esi, 0xB927C352
    db 0x66, 0x8D, 0xA4, 0x2E, 0x35
    cmp esp, 0x0000F880
    je ok135
    mov eax, esp
    mov dx, 135
    jmp fail
ok135:
    ; case 136: lea eax, [bx+si+61]
    mov ebx, 0x7FFFFFFF
    mov esi, 0x439E7C36
    db 0x66, 0x8D, 0x40, 0x3D
    cmp eax, 0x00007C72
    je ok136
    mov dx, 136
    jmp fail
ok136:
    ; case 137: lea sp, [edi+ebx*4]
    mov edi, 0xC5E4A8BE
    mov ebx, 0x0CD150DE
    db 0x67, 0x8D, 0x24, 0x9F
    cmp esp, 0x0000EC36
    je ok137
    mov eax, esp
    mov dx, 137
    jmp fail
ok137:
    ; case 138: lea esi, [disp16]
    db 0x66, 0x8D, 0x36, 0x45, 0xA7
    cmp esi, 0x0000A745
    je ok138
    mov eax, esi
    mov dx, 138
    jmp fail
ok138:
    ; case 139: lea dx, [ecx+eax*1+disp32]
    mov ecx, 0x00000000
    mov eax, 0xA747B096
    db 0x67, 0x8D, 0x94, 0x01, 0x08, 0x9C, 0xCA, 0xDF
    cmp edx, 0xAD124C9E
    je ok139
    mov eax, edx
    mov dx, 139
    jmp fail
ok139:
    ; case 140: lea cx, [esp+ebx*4-116]
    mov esp, 0x40B170C5
    mov ebx, 0xD1869AC4
    db 0x67, 0x8D, 0x4C, 0x9C, 0x8C
    cmp ecx, 0x0000DB61
    je ok140
    mov eax, ecx
    mov dx, 140
    jmp fail
ok140:
    ; case 141: lea edx, [bp+si-22]
    mov ebp, 0x7FFFFFFF
    mov esi, 0x13A36605
    db 0x66, 0x8D, 0x52, 0xEA
    cmp edx, 0x000065EE
    je ok141
    mov eax, edx
    mov dx, 141
    jmp fail
ok141:
    ; case 142: lea dx, [ecx+edi*1]
    mov ecx, 0x00007FFF
    mov edi, 0x4D71636D
    db 0x67, 0x8D, 0x14, 0x39
    cmp edx, 0x0000E36C
    je ok142
    mov eax, edx
    mov dx, 142
    jmp fail
ok142:
    ; case 143: lea cx, [bx+di+disp16]
    mov ebx, 0xA31FA74C
    mov edi, 0x13097E6D
    db 0x8D, 0x89, 0xB9, 0x76
    cmp ecx, 0x00009C72
    je ok143
    mov eax, ecx
    mov dx, 143
    jmp fail
ok143:
    ; case 144: lea ax, [bx+si-58]
    mov ebx, 0x9075BEE5
    mov esi, 0x0000FFFF
    db 0x8D, 0x40, 0xC6
    cmp eax, 0xA747BEAA
    je ok144
    mov dx, 144
    jmp fail
ok144:
    ; case 145: lea sp, [disp32]
    db 0x67, 0x8D, 0x25, 0x26, 0x96, 0xBD, 0x7E
    cmp esp, 0x40B19626
    je ok145
    mov eax, esp
    mov dx, 145
    jmp fail
ok145:
    ; case 146: lea sp, [edi+ebp*4+43]
    mov edi, 0xBAC8209F
    mov ebp, 0x00007FFF
    db 0x67, 0x8D, 0x64, 0xAF, 0x2B
    cmp esp, 0x40B120C6
    je ok146
    mov eax, esp
    mov dx, 146
    jmp fail
ok146:
    ; case 147: lea bp, [esp+edi*1+disp32]
    mov esp, 0x4B8EBA7F
    mov edi, 0xFFFF0000
    db 0x67, 0x8D, 0xAC, 0x3C, 0x61, 0x12, 0x21, 0x70
    cmp ebp, 0x0000CCE0
    je ok147
    mov eax, ebp
    mov dx, 147
    jmp fail
ok147:
    ; case 148: lea di, [ebp+edx*4+72]
    mov ebp, 0x00007FFF
    mov edx, 0x0A3E08CB
    db 0x67, 0x8D, 0x7C, 0x95, 0x48
    cmp edi, 0xFFFFA373
    je ok148
    mov eax, edi
    mov dx, 148
    jmp fail
ok148:
    ; case 149: lea dx, [bp+si]
    mov ebp, 0x69A94EB9
    mov esi, 0x1B4E1F24
    db 0x8D, 0x12
    cmp edx, 0x0A3E6DDD
    je ok149
    mov eax, edx
    mov dx, 149
    jmp fail
ok149:
    ; case 150: lea dx, [edx+ebx*1]
    mov edx, 0xFFFF0000
    mov ebx, 0xDDB51A83
    db 0x67, 0x8D, 0x14, 0x1A
    cmp edx, 0xFFFF1A83
    je ok150
    mov eax, edx
    mov dx, 150
    jmp fail
ok150:
    ; case 151: lea esp, [si+24]
    mov esi, 0x00010000
    db 0x66, 0x8D, 0x64, 0x18
    cmp esp, 0x00000018
    je ok151
    mov eax, esp
    mov dx, 151
    jmp fail
ok151:
    ; case 152: lea bx, [edx+ecx*1+disp32]
    mov edx, 0x40D85E61
    mov ecx, 0x3E3418A6
    db 0x67, 0x8D, 0x9C, 0x0A, 0xB4, 0xA8, 0xC4, 0x2E
    cmp ebx, 0xDDB51FBB
    je ok152
    mov eax, ebx
    mov dx, 152
    jmp fail
ok152:
    ; case 153: lea bp, [esi+eax*4+disp32]
    mov esi, 0x8F481504
    mov eax, 0x7B4C1A31
    db 0x67, 0x8D, 0xAC, 0x86, 0xC6, 0xE6, 0x06, 0xE1
    cmp ebp, 0x69A9648E
    je ok153
    mov eax, ebp
    mov dx, 153
    jmp fail
ok153:
    ; case 154: lea di, [bx+disp16]
    mov ebx, 0x5B54C1AE
    db 0x8D, 0xBF, 0x79, 0xDE
    cmp edi, 0xFFFFA027
    je ok154
    mov eax, edi
    mov dx, 154
    jmp fail
ok154:
    ; case 155: lea ax, [ebx+edi*8+disp32]
    mov ebx, 0xF711C2C7
    mov edi, 0x5D91799E
    db 0x67, 0x8D, 0x84, 0xFB, 0xC6, 0x40, 0xB1, 0x15
    cmp eax, 0x7B4CD07D
    je ok155
    mov dx, 155
    jmp fail
ok155:
    ; case 156: lea sp, [si]
    mov esi, 0xA4800458
    db 0x8D, 0x24
    cmp esp, 0x00000458
    je ok156
    mov eax, esp
    mov dx, 156
    jmp fail
ok156:
    ; case 157: lea bp, [di+58]
    mov edi, 0x00010000
    db 0x8D, 0x6D, 0x3A
    cmp ebp, 0x69A9003A
    je ok157
    mov eax, ebp
    mov dx, 157
    jmp fail
ok157:
    ; case 158: lea ecx, [bx+di+62]
    mov ebx, 0x80000000
    mov edi, 0xE621E5B4
    db 0x66, 0x8D, 0x49, 0x3E
    cmp ecx, 0x0000E5F2
    je ok158
    mov eax, ecx
    mov dx, 158
    jmp fail
ok158:
    ; case 159: lea ebx, [bp+di+disp16]
    mov ebp, 0xA065CFC3
    mov edi, 0x00010000
    db 0x66, 0x8D, 0x9B, 0x24, 0x07
    cmp ebx, 0x0000D6E7
    je ok159
    mov eax, ebx
    mov dx, 159
    jmp fail
ok159:
    ; case 160: lea cx, [ebp+edx*8-85]
    mov ebp, 0x7113F438
    mov edx, 0xDE926646
    db 0x67, 0x8D, 0x4C, 0xD5, 0xAB
    cmp ecx, 0x00002613
    je ok160
    mov eax, ecx
    mov dx, 160
    jmp fail
ok160:
    ; case 161: lea edx, [bp+si+disp16]
    mov ebp, 0xF05B585B
    mov esi, 0x01EC92E7
    db 0x66, 0x8D, 0x92, 0x75, 0x60
    cmp edx, 0x00004BB7
    je ok161
    mov eax, edx
    mov dx, 161
    jmp fail
ok161:
    ; case 162: lea edi, [bx+disp16]
    mov ebx, 0xDB6BFCC8
    db 0x66, 0x8D, 0xBF, 0x7B, 0x67
    cmp edi, 0x00006443
    je ok162
    mov eax, edi
    mov dx, 162
    jmp fail
ok162:
    ; case 163: lea bp, [esi+eax*2]
    mov esi, 0x13E42D62
    mov eax, 0x00000001
    db 0x67, 0x8D, 0x2C, 0x46
    cmp ebp, 0xF05B2D64
    je ok163
    mov eax, ebp
    mov dx, 163
    jmp fail
ok163:
    ; case 164: lea dx, [esi+ebp*1+disp32]
    mov esi, 0xEC3564EB
    mov ebp, 0xB86BF8C7
    db 0x67, 0x8D, 0x94, 0x2E, 0xF2, 0x32, 0xA4, 0x80
    cmp edx, 0x000090A4
    je ok164
    mov eax, edx
    mov dx, 164
    jmp fail
ok164:
    ; case 165: lea ax, [bx+si]
    mov ebx, 0x00010000
    mov esi, 0x00007FFF
    db 0x8D, 0x00
    cmp eax, 0x00007FFF
    je ok165
    mov dx, 165
    jmp fail
ok165:
    ; case 166: lea si, [ebx+ecx*1-109]
    mov ebx, 0x00000000
    mov ecx, 0x1DC1F282
    db 0x67, 0x8D, 0x74, 0x0B, 0x93
    cmp esi, 0x0000F215
    je ok166
    mov eax, esi
    mov dx, 166
    jmp fail
ok166:
    ; case 167: lea bp, [ebp+edx*2+disp32]
    mov ebp, 0x0D2BF1EB
    mov edx, 0xCC6FD016
    db 0x67, 0x8D, 0xAC, 0x55, 0x73, 0x51, 0xFD, 0x18
    cmp ebp, 0x0D2BE38A
    je ok167
    mov eax, ebp
    mov dx, 167
    jmp fail
ok167:
    ; case 168: lea edx, [bp+si+116]
    mov ebp, 0xFFFFFFFF
    mov esi, 0x83424972
    db 0x66, 0x8D, 0x52, 0x74
    cmp edx, 0x000049E5
    je ok168
    mov eax, edx
    mov dx, 168
    jmp fail
ok168:
    ; case 169: lea ebx, [bp+di+disp16]
    mov ebp, 0x00000001
    mov edi, 0x2BC72AD7
    db 0x66, 0x8D, 0x9B, 0xD8, 0xAE
    cmp ebx, 0x0000D9B0
    je ok169
    mov eax, ebx
    mov dx, 169
    jmp fail
ok169:
    ; case 170: lea bp, [eax+ebp*8+disp32]
    mov eax, 0xFFFF0000
    mov ebp, 0x463D9207
    db 0x67, 0x8D, 0xAC, 0xE8, 0xDC, 0x34, 0x3C, 0x4D
    cmp ebp, 0x463DC514
    je ok170
    mov eax, ebp
    mov dx, 170
    jmp fail
ok170:
    ; case 171: lea sp, [esp+edi*2+disp32]
    mov esp, 0x6AB2883B
    mov edi, 0x00008000
    db 0x67, 0x8D, 0xA4, 0x7C, 0x75, 0x93, 0x85, 0x90
    cmp esp, 0x6AB21BB0
    je ok171
    mov eax, esp
    mov dx, 171
    jmp fail
ok171:
    ; case 172: lea edi, [bx]
    mov ebx, 0xCFA314C2
    db 0x66, 0x8D, 0x3F
    cmp edi, 0x000014C2
    je ok172
    mov eax, edi
    mov dx, 172
    jmp fail
ok172:
    ; case 173: lea di, [esi+ebp*1+92]
    mov esi, 0xB447CAAE
    mov ebp, 0x419A0F70
    db 0x67, 0x8D, 0x7C, 0x2E, 0x5C
    cmp edi, 0x0000DA7A
    je ok173
    mov eax, edi
    mov dx, 173
    jmp fail
ok173:
    ; case 174: lea di, [ebx+ecx*4+disp32]
    mov ebx, 0x0E0FA31E
    mov ecx, 0xADBA9289
    db 0x67, 0x8D, 0xBC, 0x8B, 0x49, 0x19, 0xFE, 0xB8
    cmp edi, 0x0000068B
    je ok174
    mov eax, edi
    mov dx, 174
    jmp fail
ok174:
    ; case 175: lea ecx, [bx+di+disp16]
    mov ebx, 0xE51780CB
    mov edi, 0x71E488B1
    db 0x66, 0x8D, 0x89, 0xC9, 0x27
    cmp ecx, 0x00003145
    je ok175
    mov eax, ecx
    mov dx, 175
    jmp fail
ok175:
    ; case 176: lea bx, [edx+ebp*8+95]
    mov edx, 0xFFFF0000
    mov ebp, 0x00000001
    db 0x67, 0x8D, 0x5C, 0xEA, 0x5F
    cmp ebx, 0xE5170067
    je ok176
    mov eax, ebx
    mov dx, 176
    jmp fail
ok176:
    ; case 177: lea dx, [ecx+edi*8-114]
    mov ecx, 0xE9AB119C
    mov edi, 0x2DB5AAAC
    db 0x67, 0x8D, 0x54, 0xF9, 0x8E
    cmp edx, 0xFFFF668A
    je ok177
    mov eax, edx
    mov dx, 177
    jmp fail
ok177:
    ; case 178: lea si, [ebp+ebp*1+68]
    mov ebp, 0x0AB3AE6B
    db 0x67, 0x8D, 0x74, 0x2D, 0x44
    cmp esi, 0xB4475D1A
    je ok178
    mov eax, esi
    mov dx, 178
    jmp fail
ok178:
    ; case 179: lea ax, [bx+si+disp16]
    mov ebx, 0xA4ED1845
    mov esi, 0x786C52F8
    db 0x8D, 0x80, 0xC0, 0x99
    cmp eax, 0xFFFF04FD
    je ok179
    mov dx, 179
    jmp fail
ok179:
    ; case 180: lea di, [bx]
    mov ebx, 0x55AC6ADE
    db 0x8D, 0x3F
    cmp edi, 0x2DB56ADE
    je ok180
    mov eax, edi
    mov dx, 180
    jmp fail
ok180:
    ; case 181: lea sp, [esp+ebx*1-28]
    mov esp, 0xEAB9BC1A
    mov ebx, 0xFFFFFFFF
    db 0x67, 0x8D, 0x64, 0x1C, 0xE4
    cmp esp, 0xEAB9BBFD
    je ok181
    mov eax, esp
    mov dx, 181
    jmp fail
ok181:
    ; case 182: lea bp, [esi+ebp*4+disp32]
    mov esi, 0x547AC4D4
    mov ebp, 0xF8746E53
    db 0x67, 0x8D, 0xAC, 0xAE, 0x46, 0x97, 0x46, 0xDD
    cmp ebp, 0xF8741566
    je ok182
    mov eax, ebp
    mov dx, 182
    jmp fail
ok182:
    ; case 183: lea di, [bx]
    mov ebx, 0x7FFFFFFF
    db 0x8D, 0x3F
    cmp edi, 0x2DB5FFFF
    je ok183
    mov eax, edi
    mov dx, 183
    jmp fail
ok183:
    ; case 184: lea sp, [si]
    mov esi, 0xB07007B1
    db 0x8D, 0x24
    cmp esp, 0xEAB907B1
    je ok184
    mov eax, esp
    mov dx, 184
    jmp fail
ok184:
    ; case 185: lea di, [bx-74]
    mov ebx, 0x0000FFFF
    db 0x8D, 0x7F, 0xB6
    cmp edi, 0x2DB5FFB5
    je ok185
    mov eax, edi
    mov dx, 185
    jmp fail
ok185:
    ; case 186: lea ax, [ecx+ecx*4]
    mov ecx, 0x00000000
    db 0x67, 0x8D, 0x04, 0x89
    cmp eax, 0xFFFF0000
    je ok186
    mov dx, 186
    jmp fail
ok186:
    ; case 187: lea ax, [eax+ebx*4-43]
    mov eax, 0x00008000
    mov ebx, 0xD3DB2473
    db 0x67, 0x8D, 0x44, 0x98, 0xD5
    cmp eax, 0x000011A1
    je ok187
    mov dx, 187
    jmp fail
ok187:
    ; case 188: lea bp, [di]
    mov edi, 0x290F33B3
    db 0x8D, 0x2D
    cmp ebp, 0xF87433B3
    je ok188
    mov eax, ebp
    mov dx, 188
    jmp fail
ok188:
    ; case 189: lea di, [bx+disp16]
    mov ebx, 0x00000000
    db 0x8D, 0xBF, 0x71, 0x58
    cmp edi, 0x290F5871
    je ok189
    mov eax, edi
    mov dx, 189
    jmp fail
ok189:
    ; case 190: lea esi, [disp16]
    db 0x66, 0x8D, 0x36, 0x98, 0x6E
    cmp esi, 0x00006E98
    je ok190
    mov eax, esi
    mov dx, 190
    jmp fail
ok190:
    ; case 191: lea bp, [ebp+edi*4+115]
    mov ebp, 0x51D09302
    mov edi, 0xD7EA9039
    db 0x67, 0x8D, 0x6C, 0xBD, 0x73
    cmp ebp, 0x51D0D459
    je ok191
    mov eax, ebp
    mov dx, 191
    jmp fail
ok191:
    ; case 192: lea bp, [edi+edi*2]
    mov edi, 0xC6F8EB78
    db 0x67, 0x8D, 0x2C, 0x7F
    cmp ebp, 0x51D0C268
    je ok192
    mov eax, ebp
    mov dx, 192
    jmp fail
ok192:
    ; case 193: lea di, [esp+ecx*1-78]
    mov esp, 0x49C94116
    mov ecx, 0x80000000
    db 0x67, 0x8D, 0x7C, 0x0C, 0xB2
    cmp edi, 0xC6F840C8
    je ok193
    mov eax, edi
    mov dx, 193
    jmp fail
ok193:
    ; case 194: lea cx, [ecx]
    mov ecx, 0x9BCC2DFE
    db 0x67, 0x8D, 0x09
    cmp ecx, 0x9BCC2DFE
    je ok194
    mov eax, ecx
    mov dx, 194
    jmp fail
ok194:
    ; case 195: lea dx, [bp+si+disp16]
    mov ebp, 0x50F4CABD
    mov esi, 0x53A4E81C
    db 0x8D, 0x92, 0x9A, 0xD4
    cmp edx, 0xFFFF8773
    je ok195
    mov eax, edx
    mov dx, 195
    jmp fail
ok195:
    ; case 196: lea di, [esp+ebx*2+disp32]
    mov esp, 0x00000000
    mov ebx, 0xCBCF01F1
    db 0x67, 0x8D, 0xBC, 0x5C, 0xDE, 0xD4, 0xA4, 0x1A
    cmp edi, 0xC6F8D8C0
    je ok196
    mov eax, edi
    mov dx, 196
    jmp fail
ok196:
    ; case 197: lea di, [esp+esi*4]
    mov esp, 0x7FFFFFFF
    mov esi, 0x723261C7
    db 0x67, 0x8D, 0x3C, 0xB4
    cmp edi, 0xC6F8871B
    je ok197
    mov eax, edi
    mov dx, 197
    jmp fail
ok197:
    ; case 198: lea si, [bp+9]
    mov ebp, 0x3E2BB67F
    db 0x8D, 0x76, 0x09
    cmp esi, 0x7232B688
    je ok198
    mov eax, esi
    mov dx, 198
    jmp fail
ok198:
    ; case 199: lea sp, [si-112]
    mov esi, 0xFF075CB2
    db 0x8D, 0x64, 0x90
    cmp esp, 0x7FFF5C42
    je ok199
    mov eax, esp
    mov dx, 199
    jmp fail
ok199:
    ; case 200: lea edi, [bx+disp16]
    mov ebx, 0xFFFF0000
    db 0x66, 0x8D, 0xBF, 0xA5, 0x29
    cmp edi, 0x000029A5
    je ok200
    mov eax, edi
    mov dx, 200
    jmp fail
ok200:
    ; case 201: lea edi, [bx+disp16]
    mov ebx, 0x5DA84C73
    db 0x66, 0x8D, 0xBF, 0xCA, 0xAE
    cmp edi, 0x0000FB3D
    je ok201
    mov eax, edi
    mov dx, 201
    jmp fail
ok201:
    ; case 202: lea si, [eax+eax*4]
    mov eax, 0x590C339D
    db 0x67, 0x8D, 0x34, 0x80
    cmp esi, 0xFF070211
    je ok202
    mov eax, esi
    mov dx, 202
    jmp fail
ok202:
    ; case 203: lea dx, [ecx+edi*8]
    mov ecx, 0xFFFFFFFF
    mov edi, 0xC664F03B
    db 0x67, 0x8D, 0x14, 0xF9
    cmp edx, 0xFFFF81D7
    je ok203
    mov eax, edx
    mov dx, 203
    jmp fail
ok203:
    ; case 204: lea bp, [di+disp16]
    mov edi, 0x49A84953
    db 0x8D, 0xAD, 0x20, 0xFB
    cmp ebp, 0x3E2B4473
    je ok204
    mov eax, ebp
    mov dx, 204
    jmp fail
ok204:
    ; case 205: lea cx, [eax+ebx*1-27]
    mov eax, 0x80000000
    mov ebx, 0xF604D71E
    db 0x67, 0x8D, 0x4C, 0x18, 0xE5
    cmp ecx, 0xFFFFD703
    je ok205
    mov eax, ecx
    mov dx, 205
    jmp fail
ok205:
    ; case 206: lea sp, [si-69]
    mov esi, 0x9B58DA3F
    db 0x8D, 0x64, 0xBB
    cmp esp, 0x7FFFD9FA
    je ok206
    mov eax, esp
    mov dx, 206
    jmp fail
ok206:
    ; case 207: lea bp, [di]
    mov edi, 0xE9F71EB1
    db 0x8D, 0x2D
    cmp ebp, 0x3E2B1EB1
    je ok207
    mov eax, ebp
    mov dx, 207
    jmp fail
ok207:
    ; case 208: lea si, [bp+disp16]
    mov ebp, 0x7FFFFFFF
    db 0x8D, 0xB6, 0x1D, 0xBB
    cmp esi, 0x9B58BB1C
    je ok208
    mov eax, esi
    mov dx, 208
    jmp fail
ok208:
    ; case 209: lea cx, [ebp+edi*8+disp32]
    mov ebp, 0x3F3212C9
    mov edi, 0x00000001
    db 0x67, 0x8D, 0x8C, 0xFD, 0xA0, 0x18, 0xE1, 0x15
    cmp ecx, 0xFFFF2B71
    je ok209
    mov eax, ecx
    mov dx, 209
    jmp fail
ok209:
    ; case 210: lea cx, [bx+di]
    mov ebx, 0xDCC01270
    mov edi, 0xFFFF0000
    db 0x8D, 0x09
    cmp ecx, 0xFFFF1270
    je ok210
    mov eax, ecx
    mov dx, 210
    jmp fail
ok210:
    ; case 211: lea cx, [bx+di+disp16]
    mov ebx, 0x9DC03E11
    mov edi, 0xF0C2D57A
    db 0x8D, 0x89, 0x22, 0x68
    cmp ecx, 0xFFFF7BAD
    je ok211
    mov eax, ecx
    mov dx, 211
    jmp fail
ok211:
    ; case 212: lea di, [ecx+ecx*2-66]
    mov ecx, 0xFFFFFFFF
    db 0x67, 0x8D, 0x7C, 0x49, 0xBE
    cmp edi, 0xF0C2FFBB
    je ok212
    mov eax, edi
    mov dx, 212
    jmp fail
ok212:
    ; case 213: lea esp, [si+58]
    mov esi, 0x7563E26C
    db 0x66, 0x8D, 0x64, 0x3A
    cmp esp, 0x0000E2A6
    je ok213
    mov eax, esp
    mov dx, 213
    jmp fail
ok213:
    ; case 214: lea cx, [bx+di+54]
    mov ebx, 0xA430F0A6
    mov edi, 0x00008000
    db 0x8D, 0x49, 0x36
    cmp ecx, 0xFFFF70DC
    je ok214
    mov eax, ecx
    mov dx, 214
    jmp fail
ok214:
    ; case 215: lea bp, [ebx+edx*1+disp32]
    mov ebx, 0xAE1ADAE1
    mov edx, 0xC7E57DCE
    db 0x67, 0x8D, 0xAC, 0x13, 0x8C, 0x12, 0x9C, 0xA9
    cmp ebp, 0x3F326B3B
    je ok215
    mov eax, ebp
    mov dx, 215
    jmp fail
ok215:
    ; case 216: lea ax, [bx+si+disp16]
    mov ebx, 0x80000000
    mov esi, 0xE630D062
    db 0x8D, 0x80, 0xD3, 0xC1
    cmp eax, 0x80009235
    je ok216
    mov dx, 216
    jmp fail
ok216:
    ; case 217: lea ax, [bx+si-90]
    mov ebx, 0x00007FFF
    mov esi, 0x00008000
    db 0x8D, 0x40, 0xA6
    cmp eax, 0x8000FFA5
    je ok217
    mov dx, 217
    jmp fail
ok217:
    ; case 218: lea bx, [bp+di]
    mov ebp, 0x8385B1A6
    mov edi, 0x7602F7C7
    db 0x8D, 0x1B
    cmp ebx, 0x0000A96D
    je ok218
    mov eax, ebx
    mov dx, 218
    jmp fail
ok218:
    ; case 219: lea ebp, [di+disp16]
    mov edi, 0xFFFF0000
    db 0x66, 0x8D, 0xAD, 0x5D, 0x79
    cmp ebp, 0x0000795D
    je ok219
    mov eax, ebp
    mov dx, 219
    jmp fail
ok219:
    ; case 220: lea ebx, [bp+di+disp16]
    mov ebp, 0x2A9177EF
    mov edi, 0xC9A73160
    db 0x66, 0x8D, 0x9B, 0x01, 0x7D
    cmp ebx, 0x00002650
    je ok220
    mov eax, ebx
    mov dx, 220
    jmp fail
ok220:
    ; case 221: lea ax, [ebx+edx*4+disp32]
    mov ebx, 0x7F040FDE
    mov edx, 0xFFFFFFFF
    db 0x67, 0x8D, 0x84, 0x93, 0xC1, 0x22, 0xF5, 0x25
    cmp eax, 0x8000329B
    je ok221
    mov dx, 221
    jmp fail
ok221:
    ; case 222: lea bx, [ecx+eax*1+92]
    mov ecx, 0x86A34E47
    mov eax, 0x00010000
    db 0x67, 0x8D, 0x5C, 0x01, 0x5C
    cmp ebx, 0x7F044EA3
    je ok222
    mov eax, ebx
    mov dx, 222
    jmp fail
ok222:
    ; case 223: lea si, [ebx+edx*4+15]
    mov ebx, 0x00000000
    mov edx, 0x7FFFFFFF
    db 0x67, 0x8D, 0x74, 0x93, 0x0F
    cmp esi, 0x0000000B
    je ok223
    mov eax, esi
    mov dx, 223
    jmp fail
ok223:
    ; case 224: lea bp, [esi]
    mov esi, 0xE5E2D282
    db 0x67, 0x8D, 0x2E
    cmp ebp, 0x2A91D282
    je ok224
    mov eax, ebp
    mov dx, 224
    jmp fail
ok224:
    ; case 225: lea dx, [bp+si]
    mov ebp, 0x00007FFF
    mov esi, 0x83ADC0EC
    db 0x8D, 0x12
    cmp edx, 0x7FFF40EB
    je ok225
    mov eax, edx
    mov dx, 225
    jmp fail
ok225:
    ; case 226: lea edi, [bx-95]
    mov ebx, 0x551D2EAA
    db 0x66, 0x8D, 0x7F, 0xA1
    cmp edi, 0x00002E4B
    je ok226
    mov eax, edi
    mov dx, 226
    jmp fail
ok226:
    ; case 227: lea ax, [bx+si]
    mov ebx, 0x4462B82A
    mov esi, 0xD593ED3C
    db 0x8D, 0x00
    cmp eax, 0x0001A566
    je ok227
    mov dx, 227
    jmp fail
ok227:
    ; case 228: lea sp, [edx+none*1]
    mov edx, 0x1E5042B8
    db 0x67, 0x8D, 0x24, 0x22
    cmp esp, 0x000042B8
    je ok228
    mov eax, esp
    mov dx, 228
    jmp fail
ok228:
    ; case 229: lea bx, [edi+edi*8]
    mov edi, 0x23D058CF
    db 0x67, 0x8D, 0x1C, 0xFF
    cmp ebx, 0x44621F47
    je ok229
    mov eax, ebx
    mov dx, 229
    jmp fail
ok229:
    ; case 230: lea ebx, [bp+di-56]
    mov ebp, 0x8DEC0E0D
    mov edi, 0xFFFFFFFF
    db 0x66, 0x8D, 0x5B, 0xC8
    cmp ebx, 0x00000DD4
    je ok230
    mov eax, ebx
    mov dx, 230
    jmp fail
ok230:
    ; case 231: lea dx, [bp+si+20]
    mov ebp, 0x96EE9369
    mov esi, 0x9E22BCD1
    db 0x8D, 0x52, 0x14
    cmp edx, 0x1E50504E
    je ok231
    mov eax, edx
    mov dx, 231
    jmp fail
ok231:
    ; case 232: lea dx, [ebp+ebx*4-3]
    mov ebp, 0x977B5C66
    mov ebx, 0x7FFFFFFF
    db 0x67, 0x8D, 0x54, 0x9D, 0xFD
    cmp edx, 0x1E505C5F
    je ok232
    mov eax, edx
    mov dx, 232
    jmp fail
ok232:
    ; case 233: lea si, [disp16]
    db 0x8D, 0x36, 0x52, 0xA0
    cmp esi, 0x9E22A052
    je ok233
    mov eax, esi
    mov dx, 233
    jmp fail
ok233:
    ; case 234: lea di, [ebx+edx*2]
    mov ebx, 0x7FFFFFFF
    mov edx, 0xBF54FC73
    db 0x67, 0x8D, 0x3C, 0x53
    cmp edi, 0xFFFFF8E5
    je ok234
    mov eax, edi
    mov dx, 234
    jmp fail
ok234:
    ; case 235: lea si, [edx+ebx*2+disp32]
    mov edx, 0xFFFFFFFF
    mov ebx, 0xFFFFFFFF
    db 0x67, 0x8D, 0xB4, 0x5A, 0xE0, 0xAF, 0x3D, 0x8E
    cmp esi, 0x9E22AFDD
    je ok235
    mov eax, esi
    mov dx, 235
    jmp fail
ok235:
    ; case 236: lea si, [esi+eax*2+69]
    mov esi, 0x00008000
    mov eax, 0x3C0C2258
    db 0x67, 0x8D, 0x74, 0x46, 0x45
    cmp esi, 0x0000C4F5
    je ok236
    mov eax, esi
    mov dx, 236
    jmp fail
ok236:
    ; case 237: lea ax, [edi+ebx*2+disp32]
    mov edi, 0x7FFFFFFF
    mov ebx, 0x39D58127
    db 0x67, 0x8D, 0x84, 0x5F, 0x89, 0x08, 0x9C, 0x2E
    cmp eax, 0x3C0C0AD6
    je ok237
    mov dx, 237
    jmp fail
ok237:
    ; case 238: lea si, [ebp+edi*1+disp32]
    mov ebp, 0x10E0AD74
    mov edi, 0x430D35ED
    db 0x67, 0x8D, 0xB4, 0x3D, 0x0D, 0xC4, 0x4D, 0x4D
    cmp esi, 0x0000A76E
    je ok238
    mov eax, esi
    mov dx, 238
    jmp fail
ok238:
    ; case 239: lea bx, [esi+disp32]
    mov esi, 0x00007FFF
    db 0x67, 0x8D, 0x9E, 0x7C, 0x4F, 0x9B, 0x4C
    cmp ebx, 0x39D5CF7B
    je ok239
    mov eax, ebx
    mov dx, 239
    jmp fail
ok239:
    ; case 240: lea sp, [eax+eax*4-47]
    mov eax, 0xFFFF0000
    db 0x67, 0x8D, 0x64, 0x80, 0xD1
    cmp esp, 0x0000FFD1
    je ok240
    mov eax, esp
    mov dx, 240
    jmp fail
ok240:
    ; case 241: lea ax, [ecx+esi*8]
    mov ecx, 0x00007FFF
    mov esi, 0x9571CDBC
    db 0x67, 0x8D, 0x04, 0xF1
    cmp eax, 0xFFFFEDDF
    je ok241
    mov dx, 241
    jmp fail
ok241:
    ; case 242: lea cx, [esp+eax*2+disp32]
    mov esp, 0xF448FE26
    mov eax, 0x00010000
    db 0x67, 0x8D, 0x8C, 0x44, 0x26, 0xD7, 0xDE, 0x9C
    cmp ecx, 0x0000D54C
    je ok242
    mov eax, ecx
    mov dx, 242
    jmp fail
ok242:
    ; case 243: lea bx, [ecx+esi*2+disp32]
    mov ecx, 0x9E23B9A2
    mov esi, 0x58A3AEBD
    db 0x67, 0x8D, 0x9C, 0x71, 0x3E, 0x94, 0x87, 0xE1
    cmp ebx, 0x39D5AB5A
    je ok243
    mov eax, ebx
    mov dx, 243
    jmp fail
ok243:
    ; case 244: lea ebp, [di]
    mov edi, 0xA5F8EF37
    db 0x66, 0x8D, 0x2D
    cmp ebp, 0x0000EF37
    je ok244
    mov eax, ebp
    mov dx, 244
    jmp fail
ok244:
    ; case 245: lea esi, [bp+disp16]
    mov ebp, 0xFFFFFFFF
    db 0x66, 0x8D, 0xB6, 0xA1, 0xCC
    cmp esi, 0x0000CCA0
    je ok245
    mov eax, esi
    mov dx, 245
    jmp fail
ok245:
    ; case 246: lea ebp, [di+disp16]
    mov edi, 0x1FC65BBE
    db 0x66, 0x8D, 0xAD, 0x74, 0x4D
    cmp ebp, 0x0000A932
    je ok246
    mov eax, ebp
    mov dx, 246
    jmp fail
ok246:
    ; case 247: lea bp, [di+disp16]
    mov edi, 0x69D13C9D
    db 0x8D, 0xAD, 0xE6, 0xDD
    cmp ebp, 0x00001A83
    je ok247
    mov eax, ebp
    mov dx, 247
    jmp fail
ok247:
    ; case 248: lea bx, [bp+di+disp16]
    mov ebp, 0xE23F15DF
    mov edi, 0x28C81311
    db 0x8D, 0x9B, 0x06, 0x4F
    cmp ebx, 0x39D577F6
    je ok248
    mov eax, ebx
    mov dx, 248
    jmp fail
ok248:
    ; case 249: lea cx, [ecx+edx*1]
    mov ecx, 0x376DF522
    mov edx, 0x65B570F5
    db 0x67, 0x8D, 0x0C, 0x11
    cmp ecx, 0x376D6617
    je ok249
    mov eax, ecx
    mov dx, 249
    jmp fail
ok249:
    ; case 250: lea sp, [si+disp16]
    mov esi, 0x9E2D2363
    db 0x8D, 0xA4, 0x98, 0x80
    cmp esp, 0xF448A3FB
    je ok250
    mov eax, esp
    mov dx, 250
    jmp fail
ok250:
    ; case 251: lea ax, [edi+ecx*8-7]
    mov edi, 0x8AA84BC9
    mov ecx, 0x76015F57
    db 0x67, 0x8D, 0x44, 0xCF, 0xF9
    cmp eax, 0x0001467A
    je ok251
    mov dx, 251
    jmp fail
ok251:
    ; case 252: lea si, [edx+edx*2]
    mov edx, 0xE51D970B
    db 0x67, 0x8D, 0x34, 0x52
    cmp esi, 0x9E2DC521
    je ok252
    mov eax, esi
    mov dx, 252
    jmp fail
ok252:
    ; case 253: lea bp, [eax+esi*8+43]
    mov eax, 0x3BC4FF72
    mov esi, 0x7B3C3A27
    db 0x67, 0x8D, 0x6C, 0xF0, 0x2B
    cmp ebp, 0xE23FD0D5
    je ok253
    mov eax, ebp
    mov dx, 253
    jmp fail
ok253:
    ; case 254: lea ebp, [di]
    mov edi, 0x6935256F
    db 0x66, 0x8D, 0x2D
    cmp ebp, 0x0000256F
    je ok254
    mov eax, ebp
    mov dx, 254
    jmp fail
ok254:
    ; case 255: lea cx, [esi+edi*1-83]
    mov esi, 0xD2992218
    mov edi, 0x9FD8A1DF
    db 0x67, 0x8D, 0x4C, 0x3E, 0xAD
    cmp ecx, 0x7601C3A4
    je ok255
    mov eax, ecx
    mov dx, 255
    jmp fail
ok255:
    ; case 256: lea sp, [esp+esi*1+disp32]
    mov esp, 0x512EF8B8
    mov esi, 0xFFFFFFFF
    db 0x67, 0x8D, 0xA4, 0x34, 0xDC, 0x68, 0xA2, 0xD0
    cmp esp, 0x512E6193
    je ok256
    mov eax, esp
    mov dx, 256
    jmp fail
ok256:
    ; case 257: lea bx, [ecx+ebp*4+disp32]
    mov ecx, 0x68A2C42B
    mov ebp, 0x972AE0E7
    db 0x67, 0x8D, 0x9C, 0xA9, 0xB1, 0xF6, 0x5B, 0x11
    cmp ebx, 0x39D53E78
    je ok257
    mov eax, ebx
    mov dx, 257
    jmp fail
ok257:
    ; case 258: lea si, [ebx*8+disp32]
    mov ebx, 0x09F79D74
    db 0x67, 0x8D, 0x34, 0xDD, 0xB2, 0xA2, 0xAE, 0xE4
    cmp esi, 0xFFFF8E52
    je ok258
    mov eax, esi
    mov dx, 258
    jmp fail
ok258:
    ; case 259: lea si, [disp16]
    db 0x8D, 0x36, 0x17, 0xC6
    cmp esi, 0xFFFFC617
    je ok259
    mov eax, esi
    mov dx, 259
    jmp fail
ok259:
    ; case 260: lea edx, [bp+si]
    mov ebp, 0x00010000
    mov esi, 0x8E8DE75A
    db 0x66, 0x8D, 0x12
    cmp edx, 0x0000E75A
    je ok260
    mov eax, edx
    mov dx, 260
    jmp fail
ok260:
    ; case 261: lea esi, [bp+25]
    mov ebp, 0x4409A7DA
    db 0x66, 0x8D, 0x76, 0x19
    cmp esi, 0x0000A7F3
    je ok261
    mov eax, esi
    mov dx, 261
    jmp fail
ok261:
    ; case 262: lea bx, [edi+edi*2+107]
    mov edi, 0xFFFF0000
    db 0x67, 0x8D, 0x5C, 0x7F, 0x6B
    cmp ebx, 0x09F7006B
    je ok262
    mov eax, ebx
    mov dx, 262
    jmp fail
ok262:
    ; case 263: lea ebp, [di+9]
    mov edi, 0xFFFF0000
    db 0x66, 0x8D, 0x6D, 0x09
    cmp ebp, 0x00000009
    je ok263
    mov eax, ebp
    mov dx, 263
    jmp fail
ok263:
    ; case 264: lea edx, [bp+si]
    mov ebp, 0xBC79162D
    mov esi, 0x6954A3B9
    db 0x66, 0x8D, 0x12
    cmp edx, 0x0000B9E6
    je ok264
    mov eax, edx
    mov dx, 264
    jmp fail
ok264:
    ; case 265: lea ecx, [bx+di+disp16]
    mov ebx, 0x9C95C16E
    mov edi, 0x00000001
    db 0x66, 0x8D, 0x89, 0x18, 0x8F
    cmp ecx, 0x00005087
    je ok265
    mov eax, ecx
    mov dx, 265
    jmp fail
ok265:
    ; case 266: lea esi, [disp16]
    db 0x66, 0x8D, 0x36, 0x5D, 0xAD
    cmp esi, 0x0000AD5D
    je ok266
    mov eax, esi
    mov dx, 266
    jmp fail
ok266:
    ; case 267: lea edx, [bp+si+disp16]
    mov ebp, 0x1E9A6F72
    mov esi, 0xE5009CB7
    db 0x66, 0x8D, 0x92, 0x90, 0xE7
    cmp edx, 0x0000F3B9
    je ok267
    mov eax, edx
    mov dx, 267
    jmp fail
ok267:
    ; case 268: lea bx, [ebx]
    mov ebx, 0x00008000
    db 0x67, 0x8D, 0x1B
    cmp ebx, 0x00008000
    je ok268
    mov eax, ebx
    mov dx, 268
    jmp fail
ok268:
    ; case 269: lea dx, [esp+edx*4]
    mov esp, 0xD1A6A489
    mov edx, 0x034D48F7
    db 0x67, 0x8D, 0x14, 0x94
    cmp edx, 0x034DC865
    je ok269
    mov eax, edx
    mov dx, 269
    jmp fail
ok269:
    ; case 270: lea cx, [ebx+eax*8+disp32]
    mov ebx, 0x0F129D2C
    mov eax, 0xB2E447CC
    db 0x67, 0x8D, 0x8C, 0xC3, 0x2C, 0x53, 0x25, 0xB2
    cmp ecx, 0x00002EB8
    je ok270
    mov eax, ecx
    mov dx, 270
    jmp fail
ok270:
    ; case 271: lea cx, [bx+di]
    mov ebx, 0xFFFFFFFF
    mov edi, 0x6A25905E
    db 0x8D, 0x09
    cmp ecx, 0x0000905D
    je ok271
    mov eax, ecx
    mov dx, 271
    jmp fail
ok271:
    ; case 272: lea ax, [bx+si]
    mov ebx, 0x00007FFF
    mov esi, 0xFFFFFFFF
    db 0x8D, 0x00
    cmp eax, 0xB2E47FFE
    je ok272
    mov dx, 272
    jmp fail
ok272:
    ; case 273: lea si, [edi+edi*4-104]
    mov edi, 0xFFFFFFFF
    db 0x67, 0x8D, 0x74, 0xBF, 0x98
    cmp esi, 0xFFFFFF93
    je ok273
    mov eax, esi
    mov dx, 273
    jmp fail
ok273:
    ; case 274: lea bp, [ebx+none*1]
    mov ebx, 0x7FFFFFFF
    db 0x67, 0x8D, 0x2C, 0x23
    cmp ebp, 0x1E9AFFFF
    je ok274
    mov eax, ebp
    mov dx, 274
    jmp fail
ok274:
    ; case 275: lea bx, [ecx+edx*8+disp32]
    mov ecx, 0xBAF6C1E5
    mov edx, 0x0A6D4D35
    db 0x67, 0x8D, 0x9C, 0xD1, 0xB5, 0x3B, 0xA9, 0x68
    cmp ebx, 0x7FFF6742
    je ok275
    mov eax, ebx
    mov dx, 275
    jmp fail
ok275:
    ; case 276: lea bx, [eax+ecx*2+disp32]
    mov eax, 0x105F7107
    mov ecx, 0x6A158ACD
    db 0x67, 0x8D, 0x9C, 0x48, 0xF3, 0x92, 0xE4, 0x26
    cmp ebx, 0x7FFF1994
    je ok276
    mov eax, ebx
    mov dx, 276
    jmp fail
ok276:
    ; case 277: lea ebx, [bp+di]
    mov ebp, 0x74CB13B4
    mov edi, 0x00010000
    db 0x66, 0x8D, 0x1B
    cmp ebx, 0x000013B4
    je ok277
    mov eax, ebx
    mov dx, 277
    jmp fail
ok277:
    ; case 278: lea di, [eax+56]
    mov eax, 0x7FFFFFFF
    db 0x67, 0x8D, 0x78, 0x38
    cmp edi, 0x00010037
    je ok278
    mov eax, edi
    mov dx, 278
    jmp fail
ok278:
    ; case 279: lea cx, [eax+edi*8]
    mov eax, 0x704FC97E
    mov edi, 0xCAB75CA3
    db 0x67, 0x8D, 0x0C, 0xF8
    cmp ecx, 0x6A15AE96
    je ok279
    mov eax, ecx
    mov dx, 279
    jmp fail
ok279:
    ; case 280: lea sp, [edx+eax*2-114]
    mov edx, 0x660C37BD
    mov eax, 0xD1F8FE90
    db 0x67, 0x8D, 0x64, 0x42, 0x8E
    cmp esp, 0xD1A6346B
    je ok280
    mov eax, esp
    mov dx, 280
    jmp fail
ok280:
    ; case 281: lea eax, [bx+si-34]
    mov ebx, 0xFFFFFFFF
    mov esi, 0xEF9DA02D
    db 0x66, 0x8D, 0x40, 0xDE
    cmp eax, 0x0000A00A
    je ok281
    mov dx, 281
    jmp fail
ok281:
    ; case 282: lea si, [esp+edx*1+disp32]
    mov esp, 0x16EDE169
    mov edx, 0x9B6A79AA
    db 0x67, 0x8D, 0xB4, 0x14, 0x91, 0xFE, 0xE6, 0xEB
    cmp esi, 0xEF9D59A4
    je ok282
    mov eax, esi
    mov dx, 282
    jmp fail
ok282:
    ; case 283: lea si, [disp16]
    db 0x8D, 0x36, 0xD0, 0x8F
    cmp esi, 0xEF9D8FD0
    je ok283
    mov eax, esi
    mov dx, 283
    jmp fail
ok283:
    ; case 284: lea si, [bp+2]
    mov ebp, 0x703BC263
    db 0x8D, 0x76, 0x02
    cmp esi, 0xEF9DC265
    je ok284
    mov eax, esi
    mov dx, 284
    jmp fail
ok284:
    ; case 285: lea sp, [si]
    mov esi, 0x9508AD3A
    db 0x8D, 0x24
    cmp esp, 0x16EDAD3A
    je ok285
    mov eax, esp
    mov dx, 285
    jmp fail
ok285:
    ; case 286: lea bx, [ebx+ebx*1-15]
    mov ebx, 0x062480A5
    db 0x67, 0x8D, 0x5C, 0x1B, 0xF1
    cmp ebx, 0x0624013B
    je ok286
    mov eax, ebx
    mov dx, 286
    jmp fail
ok286:
    ; case 287: lea bp, [edx+esi*4]
    mov edx, 0x26AC3B3D
    mov esi, 0x00007FFF
    db 0x67, 0x8D, 0x2C, 0xB2
    cmp ebp, 0x703B3B39
    je ok287
    mov eax, ebp
    mov dx, 287
    jmp fail
ok287:
    ; case 288: lea bx, [bp+di]
    mov ebp, 0x5154B7BD
    mov edi, 0x7FFFFFFF
    db 0x8D, 0x1B
    cmp ebx, 0x0624B7BC
    je ok288
    mov eax, ebx
    mov dx, 288
    jmp fail
ok288:
    ; case 289: lea ax, [edi+esi*8+33]
    mov edi, 0x007C8C8E
    mov esi, 0x00000000
    db 0x67, 0x8D, 0x44, 0xF7, 0x21
    cmp eax, 0x00008CAF
    je ok289
    mov dx, 289
    jmp fail
ok289:
    ; case 290: lea sp, [esp+eax*1+19]
    mov esp, 0xA076D746
    mov eax, 0xBCBED569
    db 0x67, 0x8D, 0x64, 0x04, 0x13
    cmp esp, 0xA076ACC2
    je ok290
    mov eax, esp
    mov dx, 290
    jmp fail
ok290:
    ; case 291: lea ecx, [bx+di]
    mov ebx, 0xBF818924
    mov edi, 0xF7DCF240
    db 0x66, 0x8D, 0x09
    cmp ecx, 0x00007B64
    je ok291
    mov eax, ecx
    mov dx, 291
    jmp fail
ok291:
    ; case 292: lea bx, [esp+ebx*1]
    mov esp, 0xBBB528B0
    mov ebx, 0xD1A22BC2
    db 0x67, 0x8D, 0x1C, 0x1C
    cmp ebx, 0xD1A25472
    je ok292
    mov eax, ebx
    mov dx, 292
    jmp fail
ok292:
    ; case 293: lea sp, [edx+ecx*2+disp32]
    mov edx, 0xD93A57B3
    mov ecx, 0x4784636E
    db 0x67, 0x8D, 0xA4, 0x4A, 0x99, 0xD3, 0xBF, 0x84
    cmp esp, 0xBBB5F228
    je ok293
    mov eax, esp
    mov dx, 293
    jmp fail
ok293:
    ; case 294: lea sp, [esi+ebp*8+60]
    mov esi, 0x6A5575F0
    mov ebp, 0x2762F3F3
    db 0x67, 0x8D, 0x64, 0xEE, 0x3C
    cmp esp, 0xBBB515C4
    je ok294
    mov eax, esp
    mov dx, 294
    jmp fail
ok294:
    ; case 295: lea sp, [esi-117]
    mov esi, 0xB288C9AC
    db 0x67, 0x8D, 0x66, 0x8B
    cmp esp, 0xBBB5C937
    je ok295
    mov eax, esp
    mov dx, 295
    jmp fail
ok295:
    ; case 296: lea ax, [ebx+ebx*2-71]
    mov ebx, 0x00000001
    db 0x67, 0x8D, 0x44, 0x5B, 0xB9
    cmp eax, 0xBCBEFFBC
    je ok296
    mov dx, 296
    jmp fail
ok296:
    ; case 297: lea ax, [ecx-117]
    mov ecx, 0xFFFF0000
    db 0x67, 0x8D, 0x41, 0x8B
    cmp eax, 0xBCBEFF8B
    je ok297
    mov dx, 297
    jmp fail
ok297:
    ; case 298: lea ax, [eax]
    mov eax, 0x889AA845
    db 0x67, 0x8D, 0x00
    cmp eax, 0x889AA845
    je ok298
    mov dx, 298
    jmp fail
ok298:
    ; case 299: lea ebp, [di+disp16]
    mov edi, 0x00008000
    db 0x66, 0x8D, 0xAD, 0x94, 0x85
    cmp ebp, 0x00000594
    je ok299
    mov eax, ebp
    mov dx, 299
    jmp fail
ok299:
    ; case 300: lea dx, [edi+edi*1-18]
    mov edi, 0xF8A7B4C3
    db 0x67, 0x8D, 0x54, 0x3F, 0xEE
    cmp edx, 0xD93A6974
    je ok300
    mov eax, edx
    mov dx, 300
    jmp fail
ok300:
    ; case 301: lea si, [ebx+esi*4]
    mov ebx, 0x78CC0122
    mov esi, 0x0000FFFF
    db 0x67, 0x8D, 0x34, 0xB3
    cmp esi, 0x0000011E
    je ok301
    mov eax, esi
    mov dx, 301
    jmp fail
ok301:
    ; case 302: lea dx, [bp+si+disp16]
    mov ebp, 0x66A9E77B
    mov esi, 0xCD7B5E82
    db 0x8D, 0x92, 0xFF, 0x51
    cmp edx, 0xD93A97FC
    je ok302
    mov eax, edx
    mov dx, 302
    jmp fail
ok302:
    ; case 303: lea ax, [esp+ecx*1]
    mov esp, 0x1BDCFF85
    mov ecx, 0x00010000
    db 0x67, 0x8D, 0x04, 0x0C
    cmp eax, 0x889AFF85
    je ok303
    mov dx, 303
    jmp fail
ok303:
    ; case 304: lea bx, [edx+ebx*4]
    mov edx, 0x87B3D249
    mov ebx, 0xFFFFFFFF
    db 0x67, 0x8D, 0x1C, 0x9A
    cmp ebx, 0xFFFFD245
    je ok304
    mov eax, ebx
    mov dx, 304
    jmp fail
ok304:
    ; case 305: lea cx, [bx+di+28]
    mov ebx, 0x795FAAED
    mov edi, 0x00010000
    db 0x8D, 0x49, 0x1C
    cmp ecx, 0x0001AB09
    je ok305
    mov eax, ecx
    mov dx, 305
    jmp fail
ok305:
    ; case 306: lea dx, [esi+eax*2+disp32]
    mov esi, 0x4A5716AB
    mov eax, 0xCE74FB80
    db 0x67, 0x8D, 0x94, 0x46, 0x7E, 0xA6, 0xDF, 0x60
    cmp edx, 0x87B3B429
    je ok306
    mov eax, edx
    mov dx, 306
    jmp fail
ok306:
    ; case 307: lea ax, [edx+edi*4+disp32]
    mov edx, 0x00008000
    mov edi, 0x4B6B853F
    db 0x67, 0x8D, 0x84, 0xBA, 0x92, 0x1A, 0xD7, 0x9C
    cmp eax, 0xCE74AF8E
    je ok307
    mov dx, 307
    jmp fail
ok307:
    ; case 308: lea dx, [edi+ebp*2+disp32]
    mov edi, 0x9C54411A
    mov ebp, 0x3004E29B
    db 0x67, 0x8D, 0x94, 0x6F, 0xCF, 0x19, 0x8F, 0xFA
    cmp edx, 0x0000201F
    je ok308
    mov eax, edx
    mov dx, 308
    jmp fail
ok308:
    ; case 309: lea edi, [bx-33]
    mov ebx, 0x7437C079
    db 0x66, 0x8D, 0x7F, 0xDF
    cmp edi, 0x0000C058
    je ok309
    mov eax, edi
    mov dx, 309
    jmp fail
ok309:
    mov al, 0x01
    out STATUS_PORT, al
    hlt

fail:
    out DATA_PORT, eax
    movzx eax, dx
    out DATA_PORT, eax
    mov al, 0xF1
    out STATUS_PORT, al
    hlt
