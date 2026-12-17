; p2i_sibnx.asm - P2i Lab: 32-bit addresses with a SIB byte that names no index (100b) while its scale field is not 0. Intel
; calls the result undefined; the 80386 scales the base (captures of a real 386EX, SingleStepTests 678D and 67668D: 28 cases of
; 28 each), and this core does the same. Without a base either ([disp32]) the displacement is taken as it is (no capture of that).
; gen_p2i_sibnx.py, seed 20261217: LEA with every scale, base and displacement size, then loads.
; Status port E0: 01 every case matches; F1 the first case that differs, after the value read and the case number on port E4.
BITS 16
org 0

STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
SEGX        equ 0x3000

start:
    cli
    mov ax, SEGX
    mov ds, ax
    ; case 1: lea ebx, [eax*2], scale field 1
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x1C, 0x60
    cmp ebx, 0xFFFFFFFE
    je ok1
    mov eax, ebx
    mov dx, 1
    jmp fail
ok1:
    ; case 2: lea eax, [eax*2 + disp8], scale field 1
    mov eax, 0x00004039
    db 0x66, 0x67, 0x8D, 0x44, 0x60, 0x19
    cmp eax, 0x0000808B
    je ok2
    mov eax, eax
    mov dx, 2
    jmp fail
ok2:
    ; case 3: lea ebp, [eax*2 + disp32], scale field 1
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x60, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebp, 0xFFFFFFEE
    je ok3
    mov eax, ebp
    mov dx, 3
    jmp fail
ok3:
    ; case 4: lea ebp, [ecx*2], scale field 1
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x2C, 0x61
    cmp ebp, 0xFFFFFFFE
    je ok4
    mov eax, ebp
    mov dx, 4
    jmp fail
ok4:
    ; case 5: lea edx, [ecx*2 + disp8], scale field 1
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x54, 0x61, 0x7A
    cmp edx, 0x0000007C
    je ok5
    mov eax, edx
    mov dx, 5
    jmp fail
ok5:
    ; case 6: lea ebp, [ecx*2 + disp32], scale field 1
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x61, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebp, 0xFFFFFFEE
    je ok6
    mov eax, ebp
    mov dx, 6
    jmp fail
ok6:
    ; case 7: lea ecx, [edx*2], scale field 1
    mov edx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x62
    cmp ecx, 0xFFFFFFFE
    je ok7
    mov eax, ecx
    mov dx, 7
    jmp fail
ok7:
    ; case 8: lea eax, [edx*2 + disp8], scale field 1
    mov edx, 0x00002A5B
    db 0x66, 0x67, 0x8D, 0x44, 0x62, 0x64
    cmp eax, 0x0000551A
    je ok8
    mov eax, eax
    mov dx, 8
    jmp fail
ok8:
    ; case 9: lea ecx, [edx*2 + disp32], scale field 1
    mov edx, 0x000065E9
    db 0x66, 0x67, 0x8D, 0x8C, 0x62, 0x00, 0x00, 0x00, 0x42
    cmp ecx, 0x4200CBD2
    je ok9
    mov eax, ecx
    mov dx, 9
    jmp fail
ok9:
    ; case 10: lea eax, [ebx*2], scale field 1
    mov ebx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x04, 0x63
    cmp eax, 0xFFFFFFFE
    je ok10
    mov eax, eax
    mov dx, 10
    jmp fail
ok10:
    ; case 11: lea eax, [ebx*2 + disp8], scale field 1
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x44, 0x63, 0xF4
    cmp eax, 0xFFFFFFF4
    je ok11
    mov eax, eax
    mov dx, 11
    jmp fail
ok11:
    ; case 12: lea ecx, [ebx*2 + disp32], scale field 1
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x8C, 0x63, 0x01, 0x00, 0x00, 0x40
    cmp ecx, 0x40000001
    je ok12
    mov eax, ecx
    mov dx, 12
    jmp fail
ok12:
    ; case 13: lea edx, [esp*2], scale field 1
    mov esp, 0x00007949
    db 0x66, 0x67, 0x8D, 0x14, 0x64
    cmp edx, 0x0000F292
    je ok13
    mov eax, edx
    mov dx, 13
    jmp fail
ok13:
    ; case 14: lea edi, [esp*2 + disp8], scale field 1
    mov esp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x7C, 0x64, 0x10
    cmp edi, 0x00000012
    je ok14
    mov eax, edi
    mov dx, 14
    jmp fail
ok14:
    ; case 15: lea eax, [esp*2 + disp32], scale field 1
    mov esp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x84, 0x64, 0x7F, 0x0E, 0xC9, 0x5B
    cmp eax, 0x5BC90E7D
    je ok15
    mov eax, eax
    mov dx, 15
    jmp fail
ok15:
    ; case 16: lea ebx, [ + disp32], scale field 1
    db 0x66, 0x67, 0x8D, 0x1C, 0x65, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebx, 0xFFFFFFF0
    je ok16
    mov eax, ebx
    mov dx, 16
    jmp fail
ok16:
    ; case 17: lea ebp, [ebp*2 + disp8], scale field 1
    mov ebp, 0x80000000
    db 0x66, 0x67, 0x8D, 0x6C, 0x65, 0xF1
    cmp ebp, 0xFFFFFFF1
    je ok17
    mov eax, ebp
    mov dx, 17
    jmp fail
ok17:
    ; case 18: lea ecx, [ebp*2 + disp32], scale field 1
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0x65, 0x26, 0xCF, 0xE8, 0xE2
    cmp ecx, 0xE2E8CF24
    je ok18
    mov eax, ecx
    mov dx, 18
    jmp fail
ok18:
    ; case 19: lea ebp, [esi*2], scale field 1
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x2C, 0x66
    cmp ebp, 0x00000002
    je ok19
    mov eax, ebp
    mov dx, 19
    jmp fail
ok19:
    ; case 20: lea eax, [esi*2 + disp8], scale field 1
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x44, 0x66, 0xF4
    cmp eax, 0xFFFFFFF6
    je ok20
    mov eax, eax
    mov dx, 20
    jmp fail
ok20:
    ; case 21: lea eax, [esi*2 + disp32], scale field 1
    mov esi, 0x000073CD
    db 0x66, 0x67, 0x8D, 0x84, 0x66, 0xF0, 0xFF, 0xFF, 0xFF
    cmp eax, 0x0000E78A
    je ok21
    mov eax, eax
    mov dx, 21
    jmp fail
ok21:
    ; case 22: lea edx, [edi*2], scale field 1
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x14, 0x67
    cmp edx, 0xFFFFFFFE
    je ok22
    mov eax, edx
    mov dx, 22
    jmp fail
ok22:
    ; case 23: lea eax, [edi*2 + disp8], scale field 1
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x44, 0x67, 0x90
    cmp eax, 0xFFFFFF92
    je ok23
    mov eax, eax
    mov dx, 23
    jmp fail
ok23:
    ; case 24: lea ebp, [edi*2 + disp32], scale field 1
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x67, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebp, 0xFFFFFFEE
    je ok24
    mov eax, ebp
    mov dx, 24
    jmp fail
ok24:
    ; case 25: lea esi, [eax*4], scale field 2
    mov eax, 0x00000403
    db 0x66, 0x67, 0x8D, 0x34, 0xA0
    cmp esi, 0x0000100C
    je ok25
    mov eax, esi
    mov dx, 25
    jmp fail
ok25:
    ; case 26: lea ebx, [eax*4 + disp8], scale field 2
    mov eax, 0x0000E486
    db 0x66, 0x67, 0x8D, 0x5C, 0xA0, 0x90
    cmp ebx, 0x000391A8
    je ok26
    mov eax, ebx
    mov dx, 26
    jmp fail
ok26:
    ; case 27: lea ebx, [eax*4 + disp32], scale field 2
    mov eax, 0x1B9E4B2C
    db 0x66, 0x67, 0x8D, 0x9C, 0xA0, 0x01, 0x00, 0x00, 0x40
    cmp ebx, 0xAE792CB1
    je ok27
    mov eax, ebx
    mov dx, 27
    jmp fail
ok27:
    ; case 28: lea edi, [ecx*4], scale field 2
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x3C, 0xA1
    cmp edi, 0x00000004
    je ok28
    mov eax, edi
    mov dx, 28
    jmp fail
ok28:
    ; case 29: lea edx, [ecx*4 + disp8], scale field 2
    mov ecx, 0x00001CC2
    db 0x66, 0x67, 0x8D, 0x54, 0xA1, 0xEA
    cmp edx, 0x000072F2
    je ok29
    mov eax, edx
    mov dx, 29
    jmp fail
ok29:
    ; case 30: lea edx, [ecx*4 + disp32], scale field 2
    mov ecx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x94, 0xA1, 0x00, 0x00, 0x00, 0xC5
    cmp edx, 0xC5000000
    je ok30
    mov eax, edx
    mov dx, 30
    jmp fail
ok30:
    ; case 31: lea esi, [edx*4], scale field 2
    mov edx, 0xBE3DA8C1
    db 0x66, 0x67, 0x8D, 0x34, 0xA2
    cmp esi, 0xF8F6A304
    je ok31
    mov eax, esi
    mov dx, 31
    jmp fail
ok31:
    ; case 32: lea ebp, [edx*4 + disp8], scale field 2
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x6C, 0xA2, 0xCE
    cmp ebp, 0xFFFFFFD2
    je ok32
    mov eax, ebp
    mov dx, 32
    jmp fail
ok32:
    ; case 33: lea eax, [edx*4 + disp32], scale field 2
    mov edx, 0x861328F6
    db 0x66, 0x67, 0x8D, 0x84, 0xA2, 0x01, 0x00, 0x00, 0x40
    cmp eax, 0x584CA3D9
    je ok33
    mov eax, eax
    mov dx, 33
    jmp fail
ok33:
    ; case 34: lea esi, [ebx*4], scale field 2
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x34, 0xA3
    cmp esi, 0x00000000
    je ok34
    mov eax, esi
    mov dx, 34
    jmp fail
ok34:
    ; case 35: lea eax, [ebx*4 + disp8], scale field 2
    mov ebx, 0x00001E26
    db 0x66, 0x67, 0x8D, 0x44, 0xA3, 0x94
    cmp eax, 0x0000782C
    je ok35
    mov eax, eax
    mov dx, 35
    jmp fail
ok35:
    ; case 36: lea edi, [ebx*4 + disp32], scale field 2
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0xA3, 0x47, 0xB7, 0x9E, 0xE4
    cmp edi, 0xE49EB743
    je ok36
    mov eax, edi
    mov dx, 36
    jmp fail
ok36:
    ; case 37: lea ebx, [esp*4], scale field 2
    mov esp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x1C, 0xA4
    cmp ebx, 0xFFFFFFFC
    je ok37
    mov eax, ebx
    mov dx, 37
    jmp fail
ok37:
    ; case 38: lea eax, [esp*4 + disp8], scale field 2
    mov esp, 0x00002C77
    db 0x66, 0x67, 0x8D, 0x44, 0xA4, 0x49
    cmp eax, 0x0000B225
    je ok38
    mov eax, eax
    mov dx, 38
    jmp fail
ok38:
    ; case 39: lea ebx, [esp*4 + disp32], scale field 2
    mov esp, 0x4A75C2E0
    db 0x66, 0x67, 0x8D, 0x9C, 0xA4, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebx, 0x29D70B70
    je ok39
    mov eax, ebx
    mov dx, 39
    jmp fail
ok39:
    ; case 40: lea eax, [ + disp32], scale field 2
    db 0x66, 0x67, 0x8D, 0x04, 0xA5, 0x52, 0xBB, 0xFB, 0x85
    cmp eax, 0x85FBBB52
    je ok40
    mov eax, eax
    mov dx, 40
    jmp fail
ok40:
    ; case 41: lea ecx, [ebp*4 + disp8], scale field 2
    mov ebp, 0xF7411DF9
    db 0x66, 0x67, 0x8D, 0x4C, 0xA5, 0xBA
    cmp ecx, 0xDD04779E
    je ok41
    mov eax, ecx
    mov dx, 41
    jmp fail
ok41:
    ; case 42: lea eax, [ebp*4 + disp32], scale field 2
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x84, 0xA5, 0xF0, 0xFF, 0xFF, 0xFF
    cmp eax, 0xFFFFFFEC
    je ok42
    mov eax, eax
    mov dx, 42
    jmp fail
ok42:
    ; case 43: lea eax, [esi*4], scale field 2
    mov esi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x04, 0xA6
    cmp eax, 0x00000000
    je ok43
    mov eax, eax
    mov dx, 43
    jmp fail
ok43:
    ; case 44: lea ebx, [esi*4 + disp8], scale field 2
    mov esi, 0x79CD501F
    db 0x66, 0x67, 0x8D, 0x5C, 0xA6, 0x73
    cmp ebx, 0xE73540EF
    je ok44
    mov eax, ebx
    mov dx, 44
    jmp fail
ok44:
    ; case 45: lea esi, [esi*4 + disp32], scale field 2
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xB4, 0xA6, 0x5B, 0x8D, 0xDF, 0xED
    cmp esi, 0xEDDF8D57
    je ok45
    mov eax, esi
    mov dx, 45
    jmp fail
ok45:
    ; case 46: lea ebp, [edi*4], scale field 2
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x2C, 0xA7
    cmp ebp, 0xFFFFFFFC
    je ok46
    mov eax, ebp
    mov dx, 46
    jmp fail
ok46:
    ; case 47: lea esi, [edi*4 + disp8], scale field 2
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x74, 0xA7, 0x28
    cmp esi, 0x0000002C
    je ok47
    mov eax, esi
    mov dx, 47
    jmp fail
ok47:
    ; case 48: lea ebx, [edi*4 + disp32], scale field 2
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x9C, 0xA7, 0x00, 0x00, 0x00, 0x01
    cmp ebx, 0x01000000
    je ok48
    mov eax, ebx
    mov dx, 48
    jmp fail
ok48:
    ; case 49: lea edi, [eax*8], scale field 3
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x3C, 0xE0
    cmp edi, 0xFFFFFFF8
    je ok49
    mov eax, edi
    mov dx, 49
    jmp fail
ok49:
    ; case 50: lea ebp, [eax*8 + disp8], scale field 3
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x6C, 0xE0, 0xBA
    cmp ebp, 0xFFFFFFB2
    je ok50
    mov eax, ebp
    mov dx, 50
    jmp fail
ok50:
    ; case 51: lea ecx, [eax*8 + disp32], scale field 3
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0xE0, 0x00, 0x00, 0x00, 0xCD
    cmp ecx, 0xCCFFFFF8
    je ok51
    mov eax, ecx
    mov dx, 51
    jmp fail
ok51:
    ; case 52: lea eax, [ecx*8], scale field 3
    mov ecx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x04, 0xE1
    cmp eax, 0x00000000
    je ok52
    mov eax, eax
    mov dx, 52
    jmp fail
ok52:
    ; case 53: lea ebx, [ecx*8 + disp8], scale field 3
    mov ecx, 0x3ED02092
    db 0x66, 0x67, 0x8D, 0x5C, 0xE1, 0x26
    cmp ebx, 0xF68104B6
    je ok53
    mov eax, ebx
    mov dx, 53
    jmp fail
ok53:
    ; case 54: lea eax, [ecx*8 + disp32], scale field 3
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x84, 0xE1, 0xF0, 0xFF, 0xFF, 0xFF
    cmp eax, 0xFFFFFFF8
    je ok54
    mov eax, eax
    mov dx, 54
    jmp fail
ok54:
    ; case 55: lea ebp, [edx*8], scale field 3
    mov edx, 0xB1FE6C3B
    db 0x66, 0x67, 0x8D, 0x2C, 0xE2
    cmp ebp, 0x8FF361D8
    je ok55
    mov eax, ebp
    mov dx, 55
    jmp fail
ok55:
    ; case 56: lea esi, [edx*8 + disp8], scale field 3
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x74, 0xE2, 0xE2
    cmp esi, 0xFFFFFFEA
    je ok56
    mov eax, esi
    mov dx, 56
    jmp fail
ok56:
    ; case 57: lea edi, [edx*8 + disp32], scale field 3
    mov edx, 0x0000C82F
    db 0x66, 0x67, 0x8D, 0xBC, 0xE2, 0x01, 0x00, 0x00, 0x40
    cmp edi, 0x40064179
    je ok57
    mov eax, edi
    mov dx, 57
    jmp fail
ok57:
    ; case 58: lea edi, [ebx*8], scale field 3
    mov ebx, 0x00004264
    db 0x66, 0x67, 0x8D, 0x3C, 0xE3
    cmp edi, 0x00021320
    je ok58
    mov eax, edi
    mov dx, 58
    jmp fail
ok58:
    ; case 59: lea eax, [ebx*8 + disp8], scale field 3
    mov ebx, 0x00007746
    db 0x66, 0x67, 0x8D, 0x44, 0xE3, 0x9F
    cmp eax, 0x0003B9CF
    je ok59
    mov eax, eax
    mov dx, 59
    jmp fail
ok59:
    ; case 60: lea edi, [ebx*8 + disp32], scale field 3
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0xE3, 0xF0, 0xFF, 0xFF, 0xFF
    cmp edi, 0xFFFFFFE8
    je ok60
    mov eax, edi
    mov dx, 60
    jmp fail
ok60:
    ; case 61: lea ecx, [esp*8], scale field 3
    mov esp, 0x7B6F0B3A
    db 0x66, 0x67, 0x8D, 0x0C, 0xE4
    cmp ecx, 0xDB7859D0
    je ok61
    mov eax, ecx
    mov dx, 61
    jmp fail
ok61:
    ; case 62: lea ebp, [esp*8 + disp8], scale field 3
    mov esp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x6C, 0xE4, 0x25
    cmp ebp, 0x0000001D
    je ok62
    mov eax, ebp
    mov dx, 62
    jmp fail
ok62:
    ; case 63: lea ecx, [esp*8 + disp32], scale field 3
    mov esp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x8C, 0xE4, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ecx, 0xFFFFFFF8
    je ok63
    mov eax, ecx
    mov dx, 63
    jmp fail
ok63:
    ; case 64: lea eax, [ + disp32], scale field 3
    db 0x66, 0x67, 0x8D, 0x04, 0xE5, 0x01, 0x00, 0x00, 0x40
    cmp eax, 0x40000001
    je ok64
    mov eax, eax
    mov dx, 64
    jmp fail
ok64:
    ; case 65: lea eax, [ebp*8 + disp8], scale field 3
    mov ebp, 0xFEB3BB13
    db 0x66, 0x67, 0x8D, 0x44, 0xE5, 0x09
    cmp eax, 0xF59DD8A1
    je ok65
    mov eax, eax
    mov dx, 65
    jmp fail
ok65:
    ; case 66: lea ebx, [ebp*8 + disp32], scale field 3
    mov ebp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x9C, 0xE5, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebx, 0xFFFFFFF8
    je ok66
    mov eax, ebx
    mov dx, 66
    jmp fail
ok66:
    ; case 67: lea ebx, [esi*8], scale field 3
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x1C, 0xE6
    cmp ebx, 0x00000008
    je ok67
    mov eax, ebx
    mov dx, 67
    jmp fail
ok67:
    ; case 68: lea ecx, [esi*8 + disp8], scale field 3
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x4C, 0xE6, 0xCC
    cmp ecx, 0xFFFFFFC4
    je ok68
    mov eax, ecx
    mov dx, 68
    jmp fail
ok68:
    ; case 69: lea eax, [esi*8 + disp32], scale field 3
    mov esi, 0x0D3B02D0
    db 0x66, 0x67, 0x8D, 0x84, 0xE6, 0x00, 0x00, 0x00, 0x6C
    cmp eax, 0xD5D81680
    je ok69
    mov eax, eax
    mov dx, 69
    jmp fail
ok69:
    ; case 70: lea eax, [edi*8], scale field 3
    mov edi, 0xD6C9AD66
    db 0x66, 0x67, 0x8D, 0x04, 0xE7
    cmp eax, 0xB64D6B30
    je ok70
    mov eax, eax
    mov dx, 70
    jmp fail
ok70:
    ; case 71: lea edx, [edi*8 + disp8], scale field 3
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x54, 0xE7, 0x98
    cmp edx, 0xFFFFFF90
    je ok71
    mov eax, edx
    mov dx, 71
    jmp fail
ok71:
    ; case 72: lea esi, [edi*8 + disp32], scale field 3
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xB4, 0xE7, 0x01, 0x00, 0x00, 0x40
    cmp esi, 0x3FFFFFF9
    je ok72
    mov eax, esi
    mov dx, 72
    jmp fail
ok72:
    ; case 73: lea ebx, [eax*2], scale field 1
    mov eax, 0xBFC6B60C
    db 0x66, 0x67, 0x8D, 0x1C, 0x60
    cmp ebx, 0x7F8D6C18
    je ok73
    mov eax, ebx
    mov dx, 73
    jmp fail
ok73:
    ; case 74: lea ebx, [eax*2 + disp8], scale field 1
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x60, 0x01
    cmp ebx, 0xFFFFFFFF
    je ok74
    mov eax, ebx
    mov dx, 74
    jmp fail
ok74:
    ; case 75: lea ecx, [eax*2 + disp32], scale field 1
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0x60, 0x00, 0x00, 0x00, 0xB2
    cmp ecx, 0xB1FFFFFE
    je ok75
    mov eax, ecx
    mov dx, 75
    jmp fail
ok75:
    ; case 76: lea eax, [ecx*2], scale field 1
    mov ecx, 0x356183E6
    db 0x66, 0x67, 0x8D, 0x04, 0x61
    cmp eax, 0x6AC307CC
    je ok76
    mov eax, eax
    mov dx, 76
    jmp fail
ok76:
    ; case 77: lea esi, [ecx*2 + disp8], scale field 1
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x74, 0x61, 0x4C
    cmp esi, 0x0000004E
    je ok77
    mov eax, esi
    mov dx, 77
    jmp fail
ok77:
    ; case 78: lea edi, [ecx*2 + disp32], scale field 1
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xBC, 0x61, 0x01, 0x00, 0x00, 0x40
    cmp edi, 0x40000003
    je ok78
    mov eax, edi
    mov dx, 78
    jmp fail
ok78:
    ; case 79: lea esi, [edx*2], scale field 1
    mov edx, 0xCD8739A5
    db 0x66, 0x67, 0x8D, 0x34, 0x62
    cmp esi, 0x9B0E734A
    je ok79
    mov eax, esi
    mov dx, 79
    jmp fail
ok79:
    ; case 80: lea eax, [edx*2 + disp8], scale field 1
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x44, 0x62, 0x91
    cmp eax, 0xFFFFFF8F
    je ok80
    mov eax, eax
    mov dx, 80
    jmp fail
ok80:
    ; case 81: lea edi, [edx*2 + disp32], scale field 1
    mov edx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0x62, 0x01, 0x00, 0x00, 0x40
    cmp edi, 0x3FFFFFFF
    je ok81
    mov eax, edi
    mov dx, 81
    jmp fail
ok81:
    ; case 82: lea edx, [ebx*2], scale field 1
    mov ebx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x14, 0x63
    cmp edx, 0x00000002
    je ok82
    mov eax, edx
    mov dx, 82
    jmp fail
ok82:
    ; case 83: lea ebx, [ebx*2 + disp8], scale field 1
    mov ebx, 0x000064FF
    db 0x66, 0x67, 0x8D, 0x5C, 0x63, 0x11
    cmp ebx, 0x0000CA0F
    je ok83
    mov eax, ebx
    mov dx, 83
    jmp fail
ok83:
    ; case 84: lea eax, [ebx*2 + disp32], scale field 1
    mov ebx, 0x0000FE12
    db 0x66, 0x67, 0x8D, 0x84, 0x63, 0xB0, 0x42, 0x70, 0x63
    cmp eax, 0x63723ED4
    je ok84
    mov eax, eax
    mov dx, 84
    jmp fail
ok84:
    ; case 85: lea edi, [esp*2], scale field 1
    mov esp, 0x3649BEE0
    db 0x66, 0x67, 0x8D, 0x3C, 0x64
    cmp edi, 0x6C937DC0
    je ok85
    mov eax, edi
    mov dx, 85
    jmp fail
ok85:
    ; case 86: lea ebp, [esp*2 + disp8], scale field 1
    mov esp, 0x38CF5596
    db 0x66, 0x67, 0x8D, 0x6C, 0x64, 0xAE
    cmp ebp, 0x719EAADA
    je ok86
    mov eax, ebp
    mov dx, 86
    jmp fail
ok86:
    ; case 87: lea ecx, [esp*2 + disp32], scale field 1
    mov esp, 0x80000000
    db 0x66, 0x67, 0x8D, 0x8C, 0x64, 0x00, 0x00, 0x00, 0x58
    cmp ecx, 0x58000000
    je ok87
    mov eax, ecx
    mov dx, 87
    jmp fail
ok87:
    ; case 88: lea ebx, [ + disp32], scale field 1
    db 0x66, 0x67, 0x8D, 0x1C, 0x65, 0xF0, 0xFF, 0xFF, 0xFF
    cmp ebx, 0xFFFFFFF0
    je ok88
    mov eax, ebx
    mov dx, 88
    jmp fail
ok88:
    ; case 89: lea eax, [ebp*2 + disp8], scale field 1
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x44, 0x65, 0x0A
    cmp eax, 0x00000008
    je ok89
    mov eax, eax
    mov dx, 89
    jmp fail
ok89:
    ; case 90: lea edx, [ebp*2 + disp32], scale field 1
    mov ebp, 0x00B68966
    db 0x66, 0x67, 0x8D, 0x94, 0x65, 0x01, 0x00, 0x00, 0x40
    cmp edx, 0x416D12CD
    je ok90
    mov eax, edx
    mov dx, 90
    jmp fail
ok90:
    ; case 91: lea edx, [esi*2], scale field 1
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x14, 0x66
    cmp edx, 0xFFFFFFFE
    je ok91
    mov eax, edx
    mov dx, 91
    jmp fail
ok91:
    ; case 92: lea ecx, [esi*2 + disp8], scale field 1
    mov esi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x4C, 0x66, 0x83
    cmp ecx, 0xFFFFFF83
    je ok92
    mov eax, ecx
    mov dx, 92
    jmp fail
ok92:
    ; case 93: lea ebx, [esi*2 + disp32], scale field 1
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x9C, 0x66, 0x00, 0x00, 0x00, 0xBB
    cmp ebx, 0xBB000002
    je ok93
    mov eax, ebx
    mov dx, 93
    jmp fail
ok93:
    ; case 94: lea ecx, [edi*2], scale field 1
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x67
    cmp ecx, 0xFFFFFFFE
    je ok94
    mov eax, ecx
    mov dx, 94
    jmp fail
ok94:
    ; case 95: lea ecx, [edi*2 + disp8], scale field 1
    mov edi, 0xA339FC1E
    db 0x66, 0x67, 0x8D, 0x4C, 0x67, 0x4B
    cmp ecx, 0x4673F887
    je ok95
    mov eax, ecx
    mov dx, 95
    jmp fail
ok95:
    ; case 96: lea ebx, [edi*2 + disp32], scale field 1
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x9C, 0x67, 0x01, 0x00, 0x00, 0x40
    cmp ebx, 0x40000001
    je ok96
    mov eax, ebx
    mov dx, 96
    jmp fail
ok96:
    ; case 97: lea esi, [eax*4], scale field 2
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x34, 0xA0
    cmp esi, 0x00000004
    je ok97
    mov eax, esi
    mov dx, 97
    jmp fail
ok97:
    ; case 98: lea eax, [eax*4 + disp8], scale field 2
    mov eax, 0xF148214E
    db 0x66, 0x67, 0x8D, 0x44, 0xA0, 0x98
    cmp eax, 0xC52084D0
    je ok98
    mov eax, eax
    mov dx, 98
    jmp fail
ok98:
    ; case 99: lea eax, [eax*4 + disp32], scale field 2
    mov eax, 0x85348BC7
    db 0x66, 0x67, 0x8D, 0x84, 0xA0, 0xF0, 0xFF, 0xFF, 0xFF
    cmp eax, 0x14D22F0C
    je ok99
    mov eax, eax
    mov dx, 99
    jmp fail
ok99:
    ; case 100: lea eax, [ecx*4], scale field 2
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x04, 0xA1
    cmp eax, 0xFFFFFFFC
    je ok100
    mov eax, eax
    mov dx, 100
    jmp fail
ok100:
    ; case 101: lea ecx, [ecx*4 + disp8], scale field 2
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x4C, 0xA1, 0x48
    cmp ecx, 0x00000044
    je ok101
    mov eax, ecx
    mov dx, 101
    jmp fail
ok101:
    ; case 102: lea ebp, [ecx*4 + disp32], scale field 2
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0xA1, 0xF3, 0xCD, 0xEB, 0xE5
    cmp ebp, 0xE5EBCDEF
    je ok102
    mov eax, ebp
    mov dx, 102
    jmp fail
ok102:
    ; case 103: lea ebx, [edx*4], scale field 2
    mov edx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x1C, 0xA2
    cmp ebx, 0xFFFFFFFC
    je ok103
    mov eax, ebx
    mov dx, 103
    jmp fail
ok103:
    ; case 104: lea ecx, [edx*4 + disp8], scale field 2
    mov edx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x4C, 0xA2, 0x7E
    cmp ecx, 0x0000007E
    je ok104
    mov eax, ecx
    mov dx, 104
    jmp fail
ok104:
    ; case 105: lea eax, [edx*4 + disp32], scale field 2
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x84, 0xA2, 0x01, 0x00, 0x00, 0x40
    cmp eax, 0x3FFFFFFD
    je ok105
    mov eax, eax
    mov dx, 105
    jmp fail
ok105:
    ; case 106: lea eax, [ebx*4], scale field 2
    mov ebx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x04, 0xA3
    cmp eax, 0xFFFFFFFC
    je ok106
    mov eax, eax
    mov dx, 106
    jmp fail
ok106:
    ; case 107: lea ebx, [ebx*4 + disp8], scale field 2
    mov ebx, 0x0000940D
    db 0x66, 0x67, 0x8D, 0x5C, 0xA3, 0x17
    cmp ebx, 0x0002504B
    je ok107
    mov eax, ebx
    mov dx, 107
    jmp fail
ok107:
    ; case 108: lea ecx, [ebx*4 + disp32], scale field 2
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0xA3, 0x00, 0x00, 0x00, 0x7D
    cmp ecx, 0x7CFFFFFC
    je ok108
    mov eax, ecx
    mov dx, 108
    jmp fail
ok108:
    ; case 109: lea edi, [esp*4], scale field 2
    mov esp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x3C, 0xA4
    cmp edi, 0x00000004
    je ok109
    mov eax, edi
    mov dx, 109
    jmp fail
ok109:
    ; case 110: lea esi, [esp*4 + disp8], scale field 2
    mov esp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x74, 0xA4, 0xBB
    cmp esi, 0xFFFFFFBF
    je ok110
    mov eax, esi
    mov dx, 110
    jmp fail
ok110:
    ; case 111: lea edi, [esp*4 + disp32], scale field 2
    mov esp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0xA4, 0xF0, 0xFF, 0xFF, 0xFF
    cmp edi, 0xFFFFFFEC
    je ok111
    mov eax, edi
    mov dx, 111
    jmp fail
ok111:
    ; case 112: lea ebp, [ + disp32], scale field 2
    db 0x66, 0x67, 0x8D, 0x2C, 0xA5, 0x01, 0x00, 0x00, 0x40
    cmp ebp, 0x40000001
    je ok112
    mov eax, ebp
    mov dx, 112
    jmp fail
ok112:
    ; case 113: lea ebp, [ebp*4 + disp8], scale field 2
    mov ebp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x6C, 0xA5, 0x62
    cmp ebp, 0x0000005E
    je ok113
    mov eax, ebp
    mov dx, 113
    jmp fail
ok113:
    ; case 114: lea ebp, [ebp*4 + disp32], scale field 2
    mov ebp, 0x80000000
    db 0x66, 0x67, 0x8D, 0xAC, 0xA5, 0x01, 0x00, 0x00, 0x40
    cmp ebp, 0x40000001
    je ok114
    mov eax, ebp
    mov dx, 114
    jmp fail
ok114:
    ; case 115: lea esi, [esi*4], scale field 2
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x34, 0xA6
    cmp esi, 0xFFFFFFFC
    je ok115
    mov eax, esi
    mov dx, 115
    jmp fail
ok115:
    ; case 116: lea esi, [esi*4 + disp8], scale field 2
    mov esi, 0x000065EB
    db 0x66, 0x67, 0x8D, 0x74, 0xA6, 0x6F
    cmp esi, 0x0001981B
    je ok116
    mov eax, esi
    mov dx, 116
    jmp fail
ok116:
    ; case 117: lea edx, [esi*4 + disp32], scale field 2
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x94, 0xA6, 0x00, 0x00, 0x00, 0xAB
    cmp edx, 0xAAFFFFFC
    je ok117
    mov eax, edx
    mov dx, 117
    jmp fail
ok117:
    ; case 118: lea ebp, [edi*4], scale field 2
    mov edi, 0x0000715E
    db 0x66, 0x67, 0x8D, 0x2C, 0xA7
    cmp ebp, 0x0001C578
    je ok118
    mov eax, ebp
    mov dx, 118
    jmp fail
ok118:
    ; case 119: lea esi, [edi*4 + disp8], scale field 2
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x74, 0xA7, 0xF0
    cmp esi, 0xFFFFFFF0
    je ok119
    mov eax, esi
    mov dx, 119
    jmp fail
ok119:
    ; case 120: lea eax, [edi*4 + disp32], scale field 2
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x84, 0xA7, 0x00, 0x00, 0x00, 0x41
    cmp eax, 0x40FFFFFC
    je ok120
    mov eax, eax
    mov dx, 120
    jmp fail
ok120:
    ; case 121: lea edi, [eax*8], scale field 3
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x3C, 0xE0
    cmp edi, 0xFFFFFFF8
    je ok121
    mov eax, edi
    mov dx, 121
    jmp fail
ok121:
    ; case 122: lea edx, [eax*8 + disp8], scale field 3
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x54, 0xE0, 0xE5
    cmp edx, 0xFFFFFFED
    je ok122
    mov eax, edx
    mov dx, 122
    jmp fail
ok122:
    ; case 123: lea esi, [eax*8 + disp32], scale field 3
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xB4, 0xE0, 0xF0, 0xFF, 0xFF, 0xFF
    cmp esi, 0xFFFFFFE8
    je ok123
    mov eax, esi
    mov dx, 123
    jmp fail
ok123:
    ; case 124: lea ebp, [ecx*8], scale field 3
    mov ecx, 0xC1974E99
    db 0x66, 0x67, 0x8D, 0x2C, 0xE1
    cmp ebp, 0x0CBA74C8
    je ok124
    mov eax, ebp
    mov dx, 124
    jmp fail
ok124:
    ; case 125: lea edi, [ecx*8 + disp8], scale field 3
    mov ecx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x7C, 0xE1, 0x3A
    cmp edi, 0x0000003A
    je ok125
    mov eax, edi
    mov dx, 125
    jmp fail
ok125:
    ; case 126: lea ebx, [ecx*8 + disp32], scale field 3
    mov ecx, 0x177AC97E
    db 0x66, 0x67, 0x8D, 0x9C, 0xE1, 0x01, 0x50, 0x30, 0xEE
    cmp ebx, 0xAA069BF1
    je ok126
    mov eax, ebx
    mov dx, 126
    jmp fail
ok126:
    ; case 127: lea edi, [edx*8], scale field 3
    mov edx, 0x00005D33
    db 0x66, 0x67, 0x8D, 0x3C, 0xE2
    cmp edi, 0x0002E998
    je ok127
    mov eax, edi
    mov dx, 127
    jmp fail
ok127:
    ; case 128: lea edx, [edx*8 + disp8], scale field 3
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x54, 0xE2, 0x11
    cmp edx, 0x00000019
    je ok128
    mov eax, edx
    mov dx, 128
    jmp fail
ok128:
    ; case 129: lea edi, [edx*8 + disp32], scale field 3
    mov edx, 0x1BEC0A7B
    db 0x66, 0x67, 0x8D, 0xBC, 0xE2, 0x97, 0xC9, 0xA3, 0x91
    cmp edi, 0x71041D6F
    je ok129
    mov eax, edi
    mov dx, 129
    jmp fail
ok129:
    ; case 130: lea eax, [ebx*8], scale field 3
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x04, 0xE3
    cmp eax, 0xFFFFFFF8
    je ok130
    mov eax, eax
    mov dx, 130
    jmp fail
ok130:
    ; case 131: lea edi, [ebx*8 + disp8], scale field 3
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x7C, 0xE3, 0xD8
    cmp edi, 0xFFFFFFD8
    je ok131
    mov eax, edi
    mov dx, 131
    jmp fail
ok131:
    ; case 132: lea edi, [ebx*8 + disp32], scale field 3
    mov ebx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xBC, 0xE3, 0x00, 0x00, 0x00, 0x90
    cmp edi, 0x90000008
    je ok132
    mov eax, edi
    mov dx, 132
    jmp fail
ok132:
    ; case 133: lea ecx, [esp*8], scale field 3
    mov esp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x0C, 0xE4
    cmp ecx, 0xFFFFFFF8
    je ok133
    mov eax, ecx
    mov dx, 133
    jmp fail
ok133:
    ; case 134: lea esi, [esp*8 + disp8], scale field 3
    mov esp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x74, 0xE4, 0x5F
    cmp esi, 0x00000057
    je ok134
    mov eax, esi
    mov dx, 134
    jmp fail
ok134:
    ; case 135: lea edx, [esp*8 + disp32], scale field 3
    mov esp, 0xEEAA417E
    db 0x66, 0x67, 0x8D, 0x94, 0xE4, 0x85, 0x61, 0x5F, 0x62
    cmp edx, 0xD7B16D75
    je ok135
    mov eax, edx
    mov dx, 135
    jmp fail
ok135:
    ; case 136: lea eax, [ + disp32], scale field 3
    db 0x66, 0x67, 0x8D, 0x04, 0xE5, 0x00, 0x00, 0x00, 0xA4
    cmp eax, 0xA4000000
    je ok136
    mov eax, eax
    mov dx, 136
    jmp fail
ok136:
    ; case 137: lea ebp, [ebp*8 + disp8], scale field 3
    mov ebp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x6C, 0xE5, 0x37
    cmp ebp, 0x0000003F
    je ok137
    mov eax, ebp
    mov dx, 137
    jmp fail
ok137:
    ; case 138: lea esi, [ebp*8 + disp32], scale field 3
    mov ebp, 0x00004933
    db 0x66, 0x67, 0x8D, 0xB4, 0xE5, 0x0F, 0x6F, 0x9E, 0xF3
    cmp esi, 0xF3A0B8A7
    je ok138
    mov eax, esi
    mov dx, 138
    jmp fail
ok138:
    ; case 139: lea ebp, [esi*8], scale field 3
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x2C, 0xE6
    cmp ebp, 0x00000008
    je ok139
    mov eax, ebp
    mov dx, 139
    jmp fail
ok139:
    ; case 140: lea esi, [esi*8 + disp8], scale field 3
    mov esi, 0x0000C499
    db 0x66, 0x67, 0x8D, 0x74, 0xE6, 0x6D
    cmp esi, 0x00062535
    je ok140
    mov eax, esi
    mov dx, 140
    jmp fail
ok140:
    ; case 141: lea edx, [esi*8 + disp32], scale field 3
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x94, 0xE6, 0x00, 0x00, 0x00, 0x28
    cmp edx, 0x27FFFFF8
    je ok141
    mov eax, edx
    mov dx, 141
    jmp fail
ok141:
    ; case 142: lea edi, [edi*8], scale field 3
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x3C, 0xE7
    cmp edi, 0xFFFFFFF8
    je ok142
    mov eax, edi
    mov dx, 142
    jmp fail
ok142:
    ; case 143: lea esi, [edi*8 + disp8], scale field 3
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x74, 0xE7, 0x9A
    cmp esi, 0xFFFFFF92
    je ok143
    mov eax, esi
    mov dx, 143
    jmp fail
ok143:
    ; case 144: lea eax, [edi*8 + disp32], scale field 3
    mov edi, 0x9679B0A2
    db 0x66, 0x67, 0x8D, 0x84, 0xE7, 0x01, 0x00, 0x00, 0x40
    cmp eax, 0xF3CD8511
    je ok144
    mov eax, eax
    mov dx, 144
    jmp fail
ok144:
    ; the loads read a table whose dword at offset x holds x * 10001h + 1234h
    xor ebx, ebx
fill:
    mov eax, ebx
    imul eax, eax, 0x10001
    add eax, 0x1234
    mov [bx], eax
    add bx, 4
    cmp bx, 0x2000
    jb fill
    ; case 145: mov esi, [eax*2], scale field 1
    mov eax, 0x00000190
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0x60
    cmp esi, 0x03201554
    je ok145
    mov eax, esi
    mov dx, 145
    jmp fail
ok145:
    ; case 146: mov edx, [eax*2 + disp8], scale field 1
    mov eax, 0x000001EC
    db 0x66, 0x67, 0x3E, 0x8B, 0x54, 0x60, 0x38
    cmp edx, 0x04101644
    je ok146
    mov eax, edx
    mov dx, 146
    jmp fail
ok146:
    ; case 147: mov ecx, [eax*2 + disp32], scale field 1
    mov eax, 0x00000110
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0x60, 0xFC, 0x01, 0x00, 0x00
    cmp ecx, 0x041C1650
    je ok147
    mov eax, ecx
    mov dx, 147
    jmp fail
ok147:
    ; case 148: mov eax, [ecx*2], scale field 1
    mov ecx, 0x00000108
    db 0x66, 0x67, 0x3E, 0x8B, 0x04, 0x61
    cmp eax, 0x02101444
    je ok148
    mov eax, eax
    mov dx, 148
    jmp fail
ok148:
    ; case 149: mov edi, [ecx*2 + disp8], scale field 1
    mov ecx, 0x00000024
    db 0x66, 0x67, 0x3E, 0x8B, 0x7C, 0x61, 0x18
    cmp edi, 0x00601294
    je ok149
    mov eax, edi
    mov dx, 149
    jmp fail
ok149:
    ; case 150: mov ecx, [ecx*2 + disp32], scale field 1
    mov ecx, 0x00000218
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0x61, 0x84, 0x0A, 0x00, 0x00
    cmp ecx, 0x0EB420E8
    je ok150
    mov eax, ecx
    mov dx, 150
    jmp fail
ok150:
    ; case 151: mov ecx, [edx*2], scale field 1
    mov edx, 0x000000B8
    db 0x66, 0x67, 0x3E, 0x8B, 0x0C, 0x62
    cmp ecx, 0x017013A4
    je ok151
    mov eax, ecx
    mov dx, 151
    jmp fail
ok151:
    ; case 152: mov eax, [edx*2 + disp8], scale field 1
    mov edx, 0x0000018C
    db 0x66, 0x67, 0x3E, 0x8B, 0x44, 0x62, 0xD0
    cmp eax, 0x02E8151C
    je ok152
    mov eax, eax
    mov dx, 152
    jmp fail
ok152:
    ; case 153: mov ebx, [edx*2 + disp32], scale field 1
    mov edx, 0x000000B4
    db 0x66, 0x67, 0x3E, 0x8B, 0x9C, 0x62, 0xF0, 0x02, 0x00, 0x00
    cmp ebx, 0x0458168C
    je ok153
    mov eax, ebx
    mov dx, 153
    jmp fail
ok153:
    ; case 154: mov esi, [ebx*2], scale field 1
    mov ebx, 0x00000284
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0x63
    cmp esi, 0x0508173C
    je ok154
    mov eax, esi
    mov dx, 154
    jmp fail
ok154:
    ; case 155: mov edi, [ebx*2 + disp8], scale field 1
    mov ebx, 0x00000270
    db 0x66, 0x67, 0x3E, 0x8B, 0x7C, 0x63, 0xDC
    cmp edi, 0x04BC16F0
    je ok155
    mov eax, edi
    mov dx, 155
    jmp fail
ok155:
    ; case 156: mov ecx, [ebx*2 + disp32], scale field 1
    mov ebx, 0x00000280
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0x63, 0xC0, 0x0D, 0x00, 0x00
    cmp ecx, 0x12C024F4
    je ok156
    mov eax, ecx
    mov dx, 156
    jmp fail
ok156:
    ; case 157: mov edx, [ + disp32], scale field 1
    db 0x66, 0x67, 0x3E, 0x8B, 0x14, 0x65, 0x80, 0x0E, 0x00, 0x00
    cmp edx, 0x0E8020B4
    je ok157
    mov eax, edx
    mov dx, 157
    jmp fail
ok157:
    ; case 158: mov ebx, [ebp*2 + disp8], scale field 1
    mov ebp, 0x00000044
    db 0x66, 0x67, 0x3E, 0x8B, 0x5C, 0x65, 0x00
    cmp ebx, 0x008812BC
    je ok158
    mov eax, ebx
    mov dx, 158
    jmp fail
ok158:
    ; case 159: mov ebx, [ebp*2 + disp32], scale field 1
    mov ebp, 0x00000104
    db 0x66, 0x67, 0x3E, 0x8B, 0x9C, 0x65, 0x50, 0x0A, 0x00, 0x00
    cmp ebx, 0x0C581E8C
    je ok159
    mov eax, ebx
    mov dx, 159
    jmp fail
ok159:
    ; case 160: mov esi, [ + disp32], scale field 1
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0x65, 0x70, 0x03, 0x00, 0x00
    cmp esi, 0x037015A4
    je ok160
    mov eax, esi
    mov dx, 160
    jmp fail
ok160:
    ; case 161: mov eax, [ebp*2 + disp8], scale field 1
    mov ebp, 0x000000D0
    db 0x66, 0x67, 0x3E, 0x8B, 0x44, 0x65, 0x0C
    cmp eax, 0x01AC13E0
    je ok161
    mov eax, eax
    mov dx, 161
    jmp fail
ok161:
    ; case 162: mov edx, [ebp*2 + disp32], scale field 1
    mov ebp, 0x00000038
    db 0x66, 0x67, 0x3E, 0x8B, 0x94, 0x65, 0x0C, 0x04, 0x00, 0x00
    cmp edx, 0x047C16B0
    je ok162
    mov eax, edx
    mov dx, 162
    jmp fail
ok162:
    ; case 163: mov edx, [esi*2], scale field 1
    mov esi, 0x0000005C
    db 0x66, 0x67, 0x3E, 0x8B, 0x14, 0x66
    cmp edx, 0x00B812EC
    je ok163
    mov eax, edx
    mov dx, 163
    jmp fail
ok163:
    ; case 164: mov ebx, [esi*2 + disp8], scale field 1
    mov esi, 0x0000024C
    db 0x66, 0x67, 0x3E, 0x8B, 0x5C, 0x66, 0xF8
    cmp ebx, 0x049016C4
    je ok164
    mov eax, ebx
    mov dx, 164
    jmp fail
ok164:
    ; case 165: mov eax, [esi*2 + disp32], scale field 1
    mov esi, 0x00000200
    db 0x66, 0x67, 0x3E, 0x8B, 0x84, 0x66, 0x30, 0x04, 0x00, 0x00
    cmp eax, 0x08301A64
    je ok165
    mov eax, eax
    mov dx, 165
    jmp fail
ok165:
    ; case 166: mov esi, [edi*2], scale field 1
    mov edi, 0x000000BC
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0x67
    cmp esi, 0x017813AC
    je ok166
    mov eax, esi
    mov dx, 166
    jmp fail
ok166:
    ; case 167: mov ecx, [edi*2 + disp8], scale field 1
    mov edi, 0x00000290
    db 0x66, 0x67, 0x3E, 0x8B, 0x4C, 0x67, 0xFC
    cmp ecx, 0x051C1750
    je ok167
    mov eax, ecx
    mov dx, 167
    jmp fail
ok167:
    ; case 168: mov ebx, [edi*2 + disp32], scale field 1
    mov edi, 0x000001C4
    db 0x66, 0x67, 0x3E, 0x8B, 0x9C, 0x67, 0x6C, 0x02, 0x00, 0x00
    cmp ebx, 0x05F41828
    je ok168
    mov eax, ebx
    mov dx, 168
    jmp fail
ok168:
    ; case 169: mov eax, [eax*4], scale field 2
    mov eax, 0x00000180
    db 0x66, 0x67, 0x3E, 0x8B, 0x04, 0xA0
    cmp eax, 0x06001834
    je ok169
    mov eax, eax
    mov dx, 169
    jmp fail
ok169:
    ; case 170: mov edx, [eax*4 + disp8], scale field 2
    mov eax, 0x00000158
    db 0x66, 0x67, 0x3E, 0x8B, 0x54, 0xA0, 0x2C
    cmp edx, 0x058C17C0
    je ok170
    mov eax, edx
    mov dx, 170
    jmp fail
ok170:
    ; case 171: mov edi, [eax*4 + disp32], scale field 2
    mov eax, 0x000000A4
    db 0x66, 0x67, 0x3E, 0x8B, 0xBC, 0xA0, 0x44, 0x00, 0x00, 0x00
    cmp edi, 0x02D41508
    je ok171
    mov eax, edi
    mov dx, 171
    jmp fail
ok171:
    ; case 172: mov ecx, [ecx*4], scale field 2
    mov ecx, 0x0000005C
    db 0x66, 0x67, 0x3E, 0x8B, 0x0C, 0xA1
    cmp ecx, 0x017013A4
    je ok172
    mov eax, ecx
    mov dx, 172
    jmp fail
ok172:
    ; case 173: mov esi, [ecx*4 + disp8], scale field 2
    mov ecx, 0x000002D0
    db 0x66, 0x67, 0x3E, 0x8B, 0x74, 0xA1, 0x24
    cmp esi, 0x0B641D98
    je ok173
    mov eax, esi
    mov dx, 173
    jmp fail
ok173:
    ; case 174: mov edi, [ecx*4 + disp32], scale field 2
    mov ecx, 0x0000020C
    db 0x66, 0x67, 0x3E, 0x8B, 0xBC, 0xA1, 0x08, 0x0E, 0x00, 0x00
    cmp edi, 0x1638286C
    je ok174
    mov eax, edi
    mov dx, 174
    jmp fail
ok174:
    ; case 175: mov edi, [edx*4], scale field 2
    mov edx, 0x00000070
    db 0x66, 0x67, 0x3E, 0x8B, 0x3C, 0xA2
    cmp edi, 0x01C013F4
    je ok175
    mov eax, edi
    mov dx, 175
    jmp fail
ok175:
    ; case 176: mov ecx, [edx*4 + disp8], scale field 2
    mov edx, 0x00000118
    db 0x66, 0x67, 0x3E, 0x8B, 0x4C, 0xA2, 0x3C
    cmp ecx, 0x049C16D0
    je ok176
    mov eax, ecx
    mov dx, 176
    jmp fail
ok176:
    ; case 177: mov eax, [edx*4 + disp32], scale field 2
    mov edx, 0x00000150
    db 0x66, 0x67, 0x3E, 0x8B, 0x84, 0xA2, 0x6C, 0x0F, 0x00, 0x00
    cmp eax, 0x14AC26E0
    je ok177
    mov eax, eax
    mov dx, 177
    jmp fail
ok177:
    ; case 178: mov edx, [ebx*4], scale field 2
    mov ebx, 0x000000A0
    db 0x66, 0x67, 0x3E, 0x8B, 0x14, 0xA3
    cmp edx, 0x028014B4
    je ok178
    mov eax, edx
    mov dx, 178
    jmp fail
ok178:
    ; case 179: mov ebx, [ebx*4 + disp8], scale field 2
    mov ebx, 0x00000298
    db 0x66, 0x67, 0x3E, 0x8B, 0x5C, 0xA3, 0xC0
    cmp ebx, 0x0A201C54
    je ok179
    mov eax, ebx
    mov dx, 179
    jmp fail
ok179:
    ; case 180: mov edx, [ebx*4 + disp32], scale field 2
    mov ebx, 0x00000058
    db 0x66, 0x67, 0x3E, 0x8B, 0x94, 0xA3, 0x0C, 0x09, 0x00, 0x00
    cmp edx, 0x0A6C1CA0
    je ok180
    mov eax, edx
    mov dx, 180
    jmp fail
ok180:
    ; case 181: mov esi, [ + disp32], scale field 2
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0xA5, 0xD0, 0x00, 0x00, 0x00
    cmp esi, 0x00D01304
    je ok181
    mov eax, esi
    mov dx, 181
    jmp fail
ok181:
    ; case 182: mov esi, [ebp*4 + disp8], scale field 2
    mov ebp, 0x00000248
    db 0x66, 0x67, 0x3E, 0x8B, 0x74, 0xA5, 0xCC
    cmp esi, 0x08EC1B20
    je ok182
    mov eax, esi
    mov dx, 182
    jmp fail
ok182:
    ; case 183: mov eax, [ebp*4 + disp32], scale field 2
    mov ebp, 0x000000F8
    db 0x66, 0x67, 0x3E, 0x8B, 0x84, 0xA5, 0xF8, 0x0F, 0x00, 0x00
    cmp eax, 0x13D8260C
    je ok183
    mov eax, eax
    mov dx, 183
    jmp fail
ok183:
    ; case 184: mov ebx, [ + disp32], scale field 2
    db 0x66, 0x67, 0x3E, 0x8B, 0x1C, 0xA5, 0xE8, 0x05, 0x00, 0x00
    cmp ebx, 0x05E8181C
    je ok184
    mov eax, ebx
    mov dx, 184
    jmp fail
ok184:
    ; case 185: mov edx, [ebp*4 + disp8], scale field 2
    mov ebp, 0x000002D4
    db 0x66, 0x67, 0x3E, 0x8B, 0x54, 0xA5, 0x28
    cmp edx, 0x0B781DAC
    je ok185
    mov eax, edx
    mov dx, 185
    jmp fail
ok185:
    ; case 186: mov eax, [ebp*4 + disp32], scale field 2
    mov ebp, 0x0000005C
    db 0x66, 0x67, 0x3E, 0x8B, 0x84, 0xA5, 0x28, 0x06, 0x00, 0x00
    cmp eax, 0x079819CC
    je ok186
    mov eax, eax
    mov dx, 186
    jmp fail
ok186:
    ; case 187: mov eax, [esi*4], scale field 2
    mov esi, 0x00000050
    db 0x66, 0x67, 0x3E, 0x8B, 0x04, 0xA6
    cmp eax, 0x01401374
    je ok187
    mov eax, eax
    mov dx, 187
    jmp fail
ok187:
    ; case 188: mov esi, [esi*4 + disp8], scale field 2
    mov esi, 0x000002C0
    db 0x66, 0x67, 0x3E, 0x8B, 0x74, 0xA6, 0x3C
    cmp esi, 0x0B3C1D70
    je ok188
    mov eax, esi
    mov dx, 188
    jmp fail
ok188:
    ; case 189: mov eax, [esi*4 + disp32], scale field 2
    mov esi, 0x000001B4
    db 0x66, 0x67, 0x3E, 0x8B, 0x84, 0xA6, 0x4C, 0x0D, 0x00, 0x00
    cmp eax, 0x141C2650
    je ok189
    mov eax, eax
    mov dx, 189
    jmp fail
ok189:
    ; case 190: mov edx, [edi*4], scale field 2
    mov edi, 0x00000224
    db 0x66, 0x67, 0x3E, 0x8B, 0x14, 0xA7
    cmp edx, 0x08901AC4
    je ok190
    mov eax, edx
    mov dx, 190
    jmp fail
ok190:
    ; case 191: mov ebx, [edi*4 + disp8], scale field 2
    mov edi, 0x0000029C
    db 0x66, 0x67, 0x3E, 0x8B, 0x5C, 0xA7, 0x2C
    cmp ebx, 0x0A9C1CD0
    je ok191
    mov eax, ebx
    mov dx, 191
    jmp fail
ok191:
    ; case 192: mov esi, [edi*4 + disp32], scale field 2
    mov edi, 0x00000280
    db 0x66, 0x67, 0x3E, 0x8B, 0xB4, 0xA7, 0xF0, 0x08, 0x00, 0x00
    cmp esi, 0x12F02524
    je ok192
    mov eax, esi
    mov dx, 192
    jmp fail
ok192:
    ; case 193: mov edi, [eax*8], scale field 3
    mov eax, 0x000000B8
    db 0x66, 0x67, 0x3E, 0x8B, 0x3C, 0xE0
    cmp edi, 0x05C017F4
    je ok193
    mov eax, edi
    mov dx, 193
    jmp fail
ok193:
    ; case 194: mov esi, [eax*8 + disp8], scale field 3
    mov eax, 0x00000180
    db 0x66, 0x67, 0x3E, 0x8B, 0x74, 0xE0, 0xC8
    cmp esi, 0x0BC81DFC
    je ok194
    mov eax, esi
    mov dx, 194
    jmp fail
ok194:
    ; case 195: mov edx, [eax*8 + disp32], scale field 3
    mov eax, 0x00000108
    db 0x66, 0x67, 0x3E, 0x8B, 0x94, 0xE0, 0x90, 0x0F, 0x00, 0x00
    cmp edx, 0x17D02A04
    je ok195
    mov eax, edx
    mov dx, 195
    jmp fail
ok195:
    ; case 196: mov esi, [ecx*8], scale field 3
    mov ecx, 0x000000E8
    db 0x66, 0x67, 0x3E, 0x8B, 0x34, 0xE1
    cmp esi, 0x07401974
    je ok196
    mov eax, esi
    mov dx, 196
    jmp fail
ok196:
    ; case 197: mov edi, [ecx*8 + disp8], scale field 3
    mov ecx, 0x00000098
    db 0x66, 0x67, 0x3E, 0x8B, 0x7C, 0xE1, 0x14
    cmp edi, 0x04D41708
    je ok197
    mov eax, edi
    mov dx, 197
    jmp fail
ok197:
    ; case 198: mov edi, [ecx*8 + disp32], scale field 3
    mov ecx, 0x0000016C
    db 0x66, 0x67, 0x3E, 0x8B, 0xBC, 0xE1, 0xE4, 0x05, 0x00, 0x00
    cmp edi, 0x11442378
    je ok198
    mov eax, edi
    mov dx, 198
    jmp fail
ok198:
    ; case 199: mov ecx, [edx*8], scale field 3
    mov edx, 0x000001A8
    db 0x66, 0x67, 0x3E, 0x8B, 0x0C, 0xE2
    cmp ecx, 0x0D401F74
    je ok199
    mov eax, ecx
    mov dx, 199
    jmp fail
ok199:
    ; case 200: mov edi, [edx*8 + disp8], scale field 3
    mov edx, 0x00000070
    db 0x66, 0x67, 0x3E, 0x8B, 0x7C, 0xE2, 0x34
    cmp edi, 0x03B415E8
    je ok200
    mov eax, edi
    mov dx, 200
    jmp fail
ok200:
    ; case 201: mov ecx, [edx*8 + disp32], scale field 3
    mov edx, 0x00000184
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0xE2, 0xE0, 0x0F, 0x00, 0x00
    cmp ecx, 0x1C002E34
    je ok201
    mov eax, ecx
    mov dx, 201
    jmp fail
ok201:
    ; case 202: mov edi, [ebx*8], scale field 3
    mov ebx, 0x000000C4
    db 0x66, 0x67, 0x3E, 0x8B, 0x3C, 0xE3
    cmp edi, 0x06201854
    je ok202
    mov eax, edi
    mov dx, 202
    jmp fail
ok202:
    ; case 203: mov eax, [ebx*8 + disp8], scale field 3
    mov ebx, 0x000000BC
    db 0x66, 0x67, 0x3E, 0x8B, 0x44, 0xE3, 0x3C
    cmp eax, 0x061C1850
    je ok203
    mov eax, eax
    mov dx, 203
    jmp fail
ok203:
    ; case 204: mov edx, [ebx*8 + disp32], scale field 3
    mov ebx, 0x00000134
    db 0x66, 0x67, 0x3E, 0x8B, 0x94, 0xE3, 0x1C, 0x09, 0x00, 0x00
    cmp edx, 0x12BC24F0
    je ok204
    mov eax, edx
    mov dx, 204
    jmp fail
ok204:
    ; case 205: mov eax, [ + disp32], scale field 3
    db 0x66, 0x67, 0x3E, 0x8B, 0x04, 0xE5, 0x00, 0x04, 0x00, 0x00
    cmp eax, 0x04001634
    je ok205
    mov eax, eax
    mov dx, 205
    jmp fail
ok205:
    ; case 206: mov edx, [ebp*8 + disp8], scale field 3
    mov ebp, 0x000000A4
    db 0x66, 0x67, 0x3E, 0x8B, 0x54, 0xE5, 0x1C
    cmp edx, 0x053C1770
    je ok206
    mov eax, edx
    mov dx, 206
    jmp fail
ok206:
    ; case 207: mov ecx, [ebp*8 + disp32], scale field 3
    mov ebp, 0x00000284
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0xE5, 0xB8, 0x09, 0x00, 0x00
    cmp ecx, 0x1DD8300C
    je ok207
    mov eax, ecx
    mov dx, 207
    jmp fail
ok207:
    ; case 208: mov ecx, [ + disp32], scale field 3
    db 0x66, 0x67, 0x3E, 0x8B, 0x0C, 0xE5, 0x2C, 0x00, 0x00, 0x00
    cmp ecx, 0x002C1260
    je ok208
    mov eax, ecx
    mov dx, 208
    jmp fail
ok208:
    ; case 209: mov edi, [ebp*8 + disp8], scale field 3
    mov ebp, 0x000000C0
    db 0x66, 0x67, 0x3E, 0x8B, 0x7C, 0xE5, 0xD4
    cmp edi, 0x05D41808
    je ok209
    mov eax, edi
    mov dx, 209
    jmp fail
ok209:
    ; case 210: mov ebx, [ebp*8 + disp32], scale field 3
    mov ebp, 0x0000003C
    db 0x66, 0x67, 0x3E, 0x8B, 0x9C, 0xE5, 0x4C, 0x0F, 0x00, 0x00
    cmp ebx, 0x112C2360
    je ok210
    mov eax, ebx
    mov dx, 210
    jmp fail
ok210:
    ; case 211: mov ecx, [esi*8], scale field 3
    mov esi, 0x00000234
    db 0x66, 0x67, 0x3E, 0x8B, 0x0C, 0xE6
    cmp ecx, 0x11A023D4
    je ok211
    mov eax, ecx
    mov dx, 211
    jmp fail
ok211:
    ; case 212: mov ecx, [esi*8 + disp8], scale field 3
    mov esi, 0x0000005C
    db 0x66, 0x67, 0x3E, 0x8B, 0x4C, 0xE6, 0x1C
    cmp ecx, 0x02FC1530
    je ok212
    mov eax, ecx
    mov dx, 212
    jmp fail
ok212:
    ; case 213: mov edi, [esi*8 + disp32], scale field 3
    mov esi, 0x000000F4
    db 0x66, 0x67, 0x3E, 0x8B, 0xBC, 0xE6, 0x74, 0x0D, 0x00, 0x00
    cmp edi, 0x15142748
    je ok213
    mov eax, edi
    mov dx, 213
    jmp fail
ok213:
    ; case 214: mov edi, [edi*8], scale field 3
    mov edi, 0x00000100
    db 0x66, 0x67, 0x3E, 0x8B, 0x3C, 0xE7
    cmp edi, 0x08001A34
    je ok214
    mov eax, edi
    mov dx, 214
    jmp fail
ok214:
    ; case 215: mov edx, [edi*8 + disp8], scale field 3
    mov edi, 0x00000280
    db 0x66, 0x67, 0x3E, 0x8B, 0x54, 0xE7, 0xE0
    cmp edx, 0x13E02614
    je ok215
    mov eax, edx
    mov dx, 215
    jmp fail
ok215:
    ; case 216: mov ecx, [edi*8 + disp32], scale field 3
    mov edi, 0x0000018C
    db 0x66, 0x67, 0x3E, 0x8B, 0x8C, 0xE7, 0x78, 0x03, 0x00, 0x00
    cmp ecx, 0x0FD8220C
    je ok216
    mov eax, ecx
    mov dx, 216
    jmp fail
ok216:
    mov eax, 216
    out DATA_PORT, eax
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
