; P2i Lab: LEA with every 32-bit addressing form, 32-bit destination.
; gen_p2i_lea.py seed 20261208, 717 cases. The expected values come from the model of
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
    mov eax, 0xF614AFAA
    mov ecx, 0xFFFFFFFF
    mov edx, 0x1F55C0DF
    mov ebx, 0xA16AF5DE
    mov esp, 0x7FFFFFFF
    mov ebp, 0xFFFFFFFF
    mov esi, 0xFE03C600
    mov edi, 0xDDE310B2
    ; case 1: lea eax, [eax]
    mov eax, 0xAC502949
    db 0x66, 0x67, 0x8D, 0x00
    cmp eax, 0xAC502949
    je ok1
    mov dx, 1
    jmp fail
ok1:
    ; case 2: lea ecx, [ecx]
    mov ecx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x09
    cmp ecx, 0x0000FFFF
    je ok2
    mov eax, ecx
    mov dx, 2
    jmp fail
ok2:
    ; case 3: lea edx, [edx]
    mov edx, 0x9DF68E69
    db 0x66, 0x67, 0x8D, 0x12
    cmp edx, 0x9DF68E69
    je ok3
    mov eax, edx
    mov dx, 3
    jmp fail
ok3:
    ; case 4: lea ebx, [ebx]
    mov ebx, 0x99D52A4E
    db 0x66, 0x67, 0x8D, 0x1B
    cmp ebx, 0x99D52A4E
    je ok4
    mov eax, ebx
    mov dx, 4
    jmp fail
ok4:
    ; case 5: lea esp, [eax+eax*1]
    mov eax, 0x99782590
    db 0x66, 0x67, 0x8D, 0x24, 0x00
    cmp esp, 0x32F04B20
    je ok5
    mov eax, esp
    mov dx, 5
    jmp fail
ok5:
    ; case 6: lea ebp, [ecx+eax*1]
    mov ecx, 0xA7B202AB
    mov eax, 0x92170626
    db 0x66, 0x67, 0x8D, 0x2C, 0x01
    cmp ebp, 0x39C908D1
    je ok6
    mov eax, ebp
    mov dx, 6
    jmp fail
ok6:
    ; case 7: lea esi, [edx+eax*1]
    mov edx, 0xE886BABD
    mov eax, 0xA1C86F7F
    db 0x66, 0x67, 0x8D, 0x34, 0x02
    cmp esi, 0x8A4F2A3C
    je ok7
    mov eax, esi
    mov dx, 7
    jmp fail
ok7:
    ; case 8: lea edi, [ebx+eax*1]
    mov ebx, 0x110696FA
    mov eax, 0x80000000
    db 0x66, 0x67, 0x8D, 0x3C, 0x03
    cmp edi, 0x910696FA
    je ok8
    mov eax, edi
    mov dx, 8
    jmp fail
ok8:
    ; case 9: lea eax, [esp+eax*1]
    mov esp, 0xB7590F43
    mov eax, 0xD973EC23
    db 0x66, 0x67, 0x8D, 0x04, 0x04
    cmp eax, 0x90CCFB66
    je ok9
    mov dx, 9
    jmp fail
ok9:
    ; case 10: lea ecx, [eax*1+disp32]
    mov eax, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x05, 0x6F, 0xC0, 0xDE, 0xB1
    cmp ecx, 0xB1DFC06E
    je ok10
    mov eax, ecx
    mov dx, 10
    jmp fail
ok10:
    ; case 11: lea edx, [esi+eax*1]
    mov esi, 0xA85DD668
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x14, 0x06
    cmp edx, 0xA85DD667
    je ok11
    mov eax, edx
    mov dx, 11
    jmp fail
ok11:
    ; case 12: lea ebx, [edi+eax*1]
    mov edi, 0x0000FFFF
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x1C, 0x07
    cmp ebx, 0x0000FFFE
    je ok12
    mov eax, ebx
    mov dx, 12
    jmp fail
ok12:
    ; case 13: lea esp, [eax+ecx*1]
    mov eax, 0x1611DB84
    mov ecx, 0x07C8DC35
    db 0x66, 0x67, 0x8D, 0x24, 0x08
    cmp esp, 0x1DDAB7B9
    je ok13
    mov eax, esp
    mov dx, 13
    jmp fail
ok13:
    ; case 14: lea ebp, [ecx+ecx*1]
    mov ecx, 0x3F16194E
    db 0x66, 0x67, 0x8D, 0x2C, 0x09
    cmp ebp, 0x7E2C329C
    je ok14
    mov eax, ebp
    mov dx, 14
    jmp fail
ok14:
    ; case 15: lea esi, [edx+ecx*1]
    mov edx, 0x7FFFFFFF
    mov ecx, 0xEC2A4872
    db 0x66, 0x67, 0x8D, 0x34, 0x0A
    cmp esi, 0x6C2A4871
    je ok15
    mov eax, esi
    mov dx, 15
    jmp fail
ok15:
    ; case 16: lea edi, [ebx+ecx*1]
    mov ebx, 0x4C4CA6E5
    mov ecx, 0x2529B664
    db 0x66, 0x67, 0x8D, 0x3C, 0x0B
    cmp edi, 0x71765D49
    je ok16
    mov eax, edi
    mov dx, 16
    jmp fail
ok16:
    ; case 17: lea eax, [esp+ecx*1]
    mov esp, 0xBE8B1695
    mov ecx, 0x0F788D42
    db 0x66, 0x67, 0x8D, 0x04, 0x0C
    cmp eax, 0xCE03A3D7
    je ok17
    mov dx, 17
    jmp fail
ok17:
    ; case 18: lea ecx, [ecx*1+disp32]
    mov ecx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x0D, 0x5D, 0xA5, 0x32, 0x9E
    cmp ecx, 0x9E33A55C
    je ok18
    mov eax, ecx
    mov dx, 18
    jmp fail
ok18:
    ; case 19: lea edx, [esi+ecx*1]
    mov esi, 0x00000001
    mov ecx, 0x2A891EA5
    db 0x66, 0x67, 0x8D, 0x14, 0x0E
    cmp edx, 0x2A891EA6
    je ok19
    mov eax, edx
    mov dx, 19
    jmp fail
ok19:
    ; case 20: lea ebx, [edi+ecx*1]
    mov edi, 0x69FA46D9
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x1C, 0x0F
    cmp ebx, 0x69FB46D9
    je ok20
    mov eax, ebx
    mov dx, 20
    jmp fail
ok20:
    ; case 21: lea esp, [eax+edx*1]
    mov eax, 0xBD4B3C6F
    mov edx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x24, 0x10
    cmp esp, 0xBD4BBC6E
    je ok21
    mov eax, esp
    mov dx, 21
    jmp fail
ok21:
    ; case 22: lea ebp, [ecx+edx*1]
    mov ecx, 0x5C896651
    mov edx, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x2C, 0x11
    cmp ebp, 0x5C886651
    je ok22
    mov eax, ebp
    mov dx, 22
    jmp fail
ok22:
    ; case 23: lea esi, [edx+edx*1]
    mov edx, 0x80A35F54
    db 0x66, 0x67, 0x8D, 0x34, 0x12
    cmp esi, 0x0146BEA8
    je ok23
    mov eax, esi
    mov dx, 23
    jmp fail
ok23:
    ; case 24: lea edi, [ebx+edx*1]
    mov ebx, 0xBE47FF95
    mov edx, 0x96813B5D
    db 0x66, 0x67, 0x8D, 0x3C, 0x13
    cmp edi, 0x54C93AF2
    je ok24
    mov eax, edi
    mov dx, 24
    jmp fail
ok24:
    ; case 25: lea eax, [esp+edx*1]
    mov esp, 0xC5A02245
    mov edx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x04, 0x14
    cmp eax, 0xC5A0A244
    je ok25
    mov dx, 25
    jmp fail
ok25:
    ; case 26: lea ecx, [edx*1+disp32]
    mov edx, 0xAD8C656A
    db 0x66, 0x67, 0x8D, 0x0C, 0x15, 0x46, 0x8D, 0xA4, 0xA7
    cmp ecx, 0x5530F2B0
    je ok26
    mov eax, ecx
    mov dx, 26
    jmp fail
ok26:
    ; case 27: lea edx, [esi+edx*1]
    mov esi, 0x80000000
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x14, 0x16
    cmp edx, 0x80000001
    je ok27
    mov eax, edx
    mov dx, 27
    jmp fail
ok27:
    ; case 28: lea ebx, [edi+edx*1]
    mov edi, 0x0F0C3571
    mov edx, 0x05E8EBB0
    db 0x66, 0x67, 0x8D, 0x1C, 0x17
    cmp ebx, 0x14F52121
    je ok28
    mov eax, ebx
    mov dx, 28
    jmp fail
ok28:
    ; case 29: lea esp, [eax+ebx*1]
    mov eax, 0x3ADC3240
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x24, 0x18
    cmp esp, 0xBADC323F
    je ok29
    mov eax, esp
    mov dx, 29
    jmp fail
ok29:
    ; case 30: lea ebp, [ecx+ebx*1]
    mov ecx, 0x1E42EFD5
    mov ebx, 0xE65DD876
    db 0x66, 0x67, 0x8D, 0x2C, 0x19
    cmp ebp, 0x04A0C84B
    je ok30
    mov eax, ebp
    mov dx, 30
    jmp fail
ok30:
    ; case 31: lea esi, [edx+ebx*1]
    mov edx, 0xFFFFFFFF
    mov ebx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x34, 0x1A
    cmp esi, 0x0000FFFF
    je ok31
    mov eax, esi
    mov dx, 31
    jmp fail
ok31:
    ; case 32: lea edi, [ebx+ebx*1]
    mov ebx, 0x76DC255D
    db 0x66, 0x67, 0x8D, 0x3C, 0x1B
    cmp edi, 0xEDB84ABA
    je ok32
    mov eax, edi
    mov dx, 32
    jmp fail
ok32:
    ; case 33: lea eax, [esp+ebx*1]
    mov esp, 0x80000000
    mov ebx, 0x99B05F4B
    db 0x66, 0x67, 0x8D, 0x04, 0x1C
    cmp eax, 0x19B05F4B
    je ok33
    mov dx, 33
    jmp fail
ok33:
    ; case 34: lea ecx, [ebx*1+disp32]
    mov ebx, 0x86166536
    db 0x66, 0x67, 0x8D, 0x0C, 0x1D, 0x74, 0xA2, 0xA7, 0x12
    cmp ecx, 0x98BE07AA
    je ok34
    mov eax, ecx
    mov dx, 34
    jmp fail
ok34:
    ; case 35: lea edx, [esi+ebx*1]
    mov esi, 0x4E0BA080
    mov ebx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x14, 0x1E
    cmp edx, 0x4E0C207F
    je ok35
    mov eax, edx
    mov dx, 35
    jmp fail
ok35:
    ; case 36: lea ebx, [edi+ebx*1]
    mov edi, 0x7070E40D
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x1C, 0x1F
    cmp ebx, 0xF070E40D
    je ok36
    mov eax, ebx
    mov dx, 36
    jmp fail
ok36:
    ; case 37: lea esp, [eax+none*1]
    mov eax, 0x7BA5940F
    db 0x66, 0x67, 0x8D, 0x24, 0x20
    cmp esp, 0x7BA5940F
    je ok37
    mov eax, esp
    mov dx, 37
    jmp fail
ok37:
    ; case 38: lea ebp, [ecx+none*1]
    mov ecx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x2C, 0x21
    cmp ebp, 0x00007FFF
    je ok38
    mov eax, ebp
    mov dx, 38
    jmp fail
ok38:
    ; case 39: lea esi, [edx+none*1]
    mov edx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x34, 0x22
    cmp esi, 0x00008000
    je ok39
    mov eax, esi
    mov dx, 39
    jmp fail
ok39:
    ; case 40: lea edi, [ebx+none*1]
    mov ebx, 0x160B7DED
    db 0x66, 0x67, 0x8D, 0x3C, 0x23
    cmp edi, 0x160B7DED
    je ok40
    mov eax, edi
    mov dx, 40
    jmp fail
ok40:
    ; case 41: lea eax, [esp+none*1]
    mov esp, 0x00000000
    db 0x66, 0x67, 0x8D, 0x04, 0x24
    cmp eax, 0x00000000
    je ok41
    mov dx, 41
    jmp fail
ok41:
    ; case 42: lea ecx, [none*1+disp32]
    db 0x66, 0x67, 0x8D, 0x0C, 0x25, 0x94, 0xCD, 0x07, 0xC5
    cmp ecx, 0xC507CD94
    je ok42
    mov eax, ecx
    mov dx, 42
    jmp fail
ok42:
    ; case 43: lea edx, [esi+none*1]
    mov esi, 0xF68AE644
    db 0x66, 0x67, 0x8D, 0x14, 0x26
    cmp edx, 0xF68AE644
    je ok43
    mov eax, edx
    mov dx, 43
    jmp fail
ok43:
    ; case 44: lea ebx, [edi+none*1]
    mov edi, 0x3DF06E60
    db 0x66, 0x67, 0x8D, 0x1C, 0x27
    cmp ebx, 0x3DF06E60
    je ok44
    mov eax, ebx
    mov dx, 44
    jmp fail
ok44:
    ; case 45: lea esp, [eax+ebp*1]
    mov eax, 0x0000FFFF
    mov ebp, 0x99811640
    db 0x66, 0x67, 0x8D, 0x24, 0x28
    cmp esp, 0x9982163F
    je ok45
    mov eax, esp
    mov dx, 45
    jmp fail
ok45:
    ; case 46: lea ebp, [ecx+ebp*1]
    mov ecx, 0x7FFFFFFF
    mov ebp, 0xAAA92442
    db 0x66, 0x67, 0x8D, 0x2C, 0x29
    cmp ebp, 0x2AA92441
    je ok46
    mov eax, ebp
    mov dx, 46
    jmp fail
ok46:
    ; case 47: lea esi, [edx+ebp*1]
    mov edx, 0xA2214F5D
    mov ebp, 0x5D45B5E9
    db 0x66, 0x67, 0x8D, 0x34, 0x2A
    cmp esi, 0xFF670546
    je ok47
    mov eax, esi
    mov dx, 47
    jmp fail
ok47:
    ; case 48: lea edi, [ebx+ebp*1]
    mov ebx, 0x6D056127
    mov ebp, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x3C, 0x2B
    cmp edi, 0x6D066126
    je ok48
    mov eax, edi
    mov dx, 48
    jmp fail
ok48:
    ; case 49: lea eax, [esp+ebp*1]
    mov esp, 0x7ED70E9C
    mov ebp, 0xF72A38E2
    db 0x66, 0x67, 0x8D, 0x04, 0x2C
    cmp eax, 0x7601477E
    je ok49
    mov dx, 49
    jmp fail
ok49:
    ; case 50: lea ecx, [ebp*1+disp32]
    mov ebp, 0x07E34837
    db 0x66, 0x67, 0x8D, 0x0C, 0x2D, 0xF7, 0x63, 0x1D, 0x9B
    cmp ecx, 0xA300AC2E
    je ok50
    mov eax, ecx
    mov dx, 50
    jmp fail
ok50:
    ; case 51: lea edx, [esi+ebp*1]
    mov esi, 0xFFFFFFFF
    mov ebp, 0xF6F7D5F6
    db 0x66, 0x67, 0x8D, 0x14, 0x2E
    cmp edx, 0xF6F7D5F5
    je ok51
    mov eax, edx
    mov dx, 51
    jmp fail
ok51:
    ; case 52: lea ebx, [edi+ebp*1]
    mov edi, 0x90A15903
    mov ebp, 0x2AA67CBD
    db 0x66, 0x67, 0x8D, 0x1C, 0x2F
    cmp ebx, 0xBB47D5C0
    je ok52
    mov eax, ebx
    mov dx, 52
    jmp fail
ok52:
    ; case 53: lea esp, [eax+esi*1]
    mov eax, 0x00000000
    mov esi, 0xAB8FFDA1
    db 0x66, 0x67, 0x8D, 0x24, 0x30
    cmp esp, 0xAB8FFDA1
    je ok53
    mov eax, esp
    mov dx, 53
    jmp fail
ok53:
    ; case 54: lea ebp, [ecx+esi*1]
    mov ecx, 0xE3D5B674
    mov esi, 0xD965A9F9
    db 0x66, 0x67, 0x8D, 0x2C, 0x31
    cmp ebp, 0xBD3B606D
    je ok54
    mov eax, ebp
    mov dx, 54
    jmp fail
ok54:
    ; case 55: lea esi, [edx+esi*1]
    mov edx, 0x7480F025
    mov esi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x34, 0x32
    cmp esi, 0x7481F025
    je ok55
    mov eax, esi
    mov dx, 55
    jmp fail
ok55:
    ; case 56: lea edi, [ebx+esi*1]
    mov ebx, 0x3F2B393F
    mov esi, 0xFA10697F
    db 0x66, 0x67, 0x8D, 0x3C, 0x33
    cmp edi, 0x393BA2BE
    je ok56
    mov eax, edi
    mov dx, 56
    jmp fail
ok56:
    ; case 57: lea eax, [esp+esi*1]
    mov esp, 0x00000001
    mov esi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x04, 0x34
    cmp eax, 0x00008000
    je ok57
    mov dx, 57
    jmp fail
ok57:
    ; case 58: lea ecx, [esi*1+disp32]
    mov esi, 0x2E4C060C
    db 0x66, 0x67, 0x8D, 0x0C, 0x35, 0xF4, 0x92, 0x68, 0xD5
    cmp ecx, 0x03B49900
    je ok58
    mov eax, ecx
    mov dx, 58
    jmp fail
ok58:
    ; case 59: lea edx, [esi+esi*1]
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x14, 0x36
    cmp edx, 0xFFFFFFFE
    je ok59
    mov eax, edx
    mov dx, 59
    jmp fail
ok59:
    ; case 60: lea ebx, [edi+esi*1]
    mov edi, 0x29E3EA81
    mov esi, 0x3F45A875
    db 0x66, 0x67, 0x8D, 0x1C, 0x37
    cmp ebx, 0x692992F6
    je ok60
    mov eax, ebx
    mov dx, 60
    jmp fail
ok60:
    ; case 61: lea esp, [eax+edi*1]
    mov eax, 0x6DC4311A
    mov edi, 0x97468C1A
    db 0x66, 0x67, 0x8D, 0x24, 0x38
    cmp esp, 0x050ABD34
    je ok61
    mov eax, esp
    mov dx, 61
    jmp fail
ok61:
    ; case 62: lea ebp, [ecx+edi*1]
    mov ecx, 0xAF7EE4BD
    mov edi, 0x42C1C02D
    db 0x66, 0x67, 0x8D, 0x2C, 0x39
    cmp ebp, 0xF240A4EA
    je ok62
    mov eax, ebp
    mov dx, 62
    jmp fail
ok62:
    ; case 63: lea esi, [edx+edi*1]
    mov edx, 0xB9B33DEE
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x34, 0x3A
    cmp esi, 0xB9B33DEF
    je ok63
    mov eax, esi
    mov dx, 63
    jmp fail
ok63:
    ; case 64: lea edi, [ebx+edi*1]
    mov ebx, 0xBBE6029E
    mov edi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x3C, 0x3B
    cmp edi, 0xBBE6829D
    je ok64
    mov eax, edi
    mov dx, 64
    jmp fail
ok64:
    ; case 65: lea eax, [esp+edi*1]
    mov esp, 0xE702C156
    mov edi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x04, 0x3C
    cmp eax, 0xE703C156
    je ok65
    mov dx, 65
    jmp fail
ok65:
    ; case 66: lea ecx, [edi*1+disp32]
    mov edi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x3D, 0x19, 0xB2, 0xB0, 0x76
    cmp ecx, 0x76B13218
    je ok66
    mov eax, ecx
    mov dx, 66
    jmp fail
ok66:
    ; case 67: lea edx, [esi+edi*1]
    mov esi, 0x0632B616
    mov edi, 0x8D9AAD0A
    db 0x66, 0x67, 0x8D, 0x14, 0x3E
    cmp edx, 0x93CD6320
    je ok67
    mov eax, edx
    mov dx, 67
    jmp fail
ok67:
    ; case 68: lea ebx, [edi+edi*1]
    mov edi, 0xA0141ED5
    db 0x66, 0x67, 0x8D, 0x1C, 0x3F
    cmp ebx, 0x40283DAA
    je ok68
    mov eax, ebx
    mov dx, 68
    jmp fail
ok68:
    ; case 69: lea esp, [eax+eax*2]
    mov eax, 0xA72C8674
    db 0x66, 0x67, 0x8D, 0x24, 0x40
    cmp esp, 0xF585935C
    je ok69
    mov eax, esp
    mov dx, 69
    jmp fail
ok69:
    ; case 70: lea ebp, [ecx+eax*2]
    mov ecx, 0xDE093668
    mov eax, 0x2E127F78
    db 0x66, 0x67, 0x8D, 0x2C, 0x41
    cmp ebp, 0x3A2E3558
    je ok70
    mov eax, ebp
    mov dx, 70
    jmp fail
ok70:
    ; case 71: lea esi, [edx+eax*2]
    mov edx, 0x643E757A
    mov eax, 0x4477250F
    db 0x66, 0x67, 0x8D, 0x34, 0x42
    cmp esi, 0xED2CBF98
    je ok71
    mov eax, esi
    mov dx, 71
    jmp fail
ok71:
    ; case 72: lea edi, [ebx+eax*2]
    mov ebx, 0x643FB83D
    mov eax, 0x99287A2D
    db 0x66, 0x67, 0x8D, 0x3C, 0x43
    cmp edi, 0x9690AC97
    je ok72
    mov eax, edi
    mov dx, 72
    jmp fail
ok72:
    ; case 73: lea eax, [esp+eax*2]
    mov esp, 0xFFFFFFFF
    mov eax, 0x734C5CC0
    db 0x66, 0x67, 0x8D, 0x04, 0x44
    cmp eax, 0xE698B97F
    je ok73
    mov dx, 73
    jmp fail
ok73:
    ; case 74: lea ecx, [eax*2+disp32]
    mov eax, 0x00000000
    db 0x66, 0x67, 0x8D, 0x0C, 0x45, 0xD1, 0x28, 0xC6, 0xF0
    cmp ecx, 0xF0C628D1
    je ok74
    mov eax, ecx
    mov dx, 74
    jmp fail
ok74:
    ; case 75: lea edx, [esi+eax*2]
    mov esi, 0x00000000
    mov eax, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x14, 0x46
    cmp edx, 0x0001FFFE
    je ok75
    mov eax, edx
    mov dx, 75
    jmp fail
ok75:
    ; case 76: lea ebx, [edi+eax*2]
    mov edi, 0xD7C2A554
    mov eax, 0x0B1045DB
    db 0x66, 0x67, 0x8D, 0x1C, 0x47
    cmp ebx, 0xEDE3310A
    je ok76
    mov eax, ebx
    mov dx, 76
    jmp fail
ok76:
    ; case 77: lea esp, [eax+ecx*2]
    mov eax, 0x00007FFF
    mov ecx, 0x1F40D210
    db 0x66, 0x67, 0x8D, 0x24, 0x48
    cmp esp, 0x3E82241F
    je ok77
    mov eax, esp
    mov dx, 77
    jmp fail
ok77:
    ; case 78: lea ebp, [ecx+ecx*2]
    mov ecx, 0x28B49614
    db 0x66, 0x67, 0x8D, 0x2C, 0x49
    cmp ebp, 0x7A1DC23C
    je ok78
    mov eax, ebp
    mov dx, 78
    jmp fail
ok78:
    ; case 79: lea esi, [edx+ecx*2]
    mov edx, 0x2432409C
    mov ecx, 0x1395C180
    db 0x66, 0x67, 0x8D, 0x34, 0x4A
    cmp esi, 0x4B5DC39C
    je ok79
    mov eax, esi
    mov dx, 79
    jmp fail
ok79:
    ; case 80: lea edi, [ebx+ecx*2]
    mov ebx, 0x35389372
    mov ecx, 0x3091328A
    db 0x66, 0x67, 0x8D, 0x3C, 0x4B
    cmp edi, 0x965AF886
    je ok80
    mov eax, edi
    mov dx, 80
    jmp fail
ok80:
    ; case 81: lea eax, [esp+ecx*2]
    mov esp, 0xFE169134
    mov ecx, 0x4BD0034B
    db 0x66, 0x67, 0x8D, 0x04, 0x4C
    cmp eax, 0x95B697CA
    je ok81
    mov dx, 81
    jmp fail
ok81:
    ; case 82: lea ecx, [ecx*2+disp32]
    mov ecx, 0xE39E720F
    db 0x66, 0x67, 0x8D, 0x0C, 0x4D, 0xC9, 0xB6, 0xAF, 0x84
    cmp ecx, 0x4BEC9AE7
    je ok82
    mov eax, ecx
    mov dx, 82
    jmp fail
ok82:
    ; case 83: lea edx, [esi+ecx*2]
    mov esi, 0x6902651D
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x14, 0x4E
    cmp edx, 0x6904651D
    je ok83
    mov eax, edx
    mov dx, 83
    jmp fail
ok83:
    ; case 84: lea ebx, [edi+ecx*2]
    mov edi, 0x106073AE
    mov ecx, 0xB39A64FD
    db 0x66, 0x67, 0x8D, 0x1C, 0x4F
    cmp ebx, 0x77953DA8
    je ok84
    mov eax, ebx
    mov dx, 84
    jmp fail
ok84:
    ; case 85: lea esp, [eax+edx*2]
    mov eax, 0x00008000
    mov edx, 0x9B4AB3B3
    db 0x66, 0x67, 0x8D, 0x24, 0x50
    cmp esp, 0x3695E766
    je ok85
    mov eax, esp
    mov dx, 85
    jmp fail
ok85:
    ; case 86: lea ebp, [ecx+edx*2]
    mov ecx, 0x2986025D
    mov edx, 0x007381F3
    db 0x66, 0x67, 0x8D, 0x2C, 0x51
    cmp ebp, 0x2A6D0643
    je ok86
    mov eax, ebp
    mov dx, 86
    jmp fail
ok86:
    ; case 87: lea esi, [edx+edx*2]
    mov edx, 0x9A3D56CE
    db 0x66, 0x67, 0x8D, 0x34, 0x52
    cmp esi, 0xCEB8046A
    je ok87
    mov eax, esi
    mov dx, 87
    jmp fail
ok87:
    ; case 88: lea edi, [ebx+edx*2]
    mov ebx, 0x54FB02D6
    mov edx, 0x8C0D918F
    db 0x66, 0x67, 0x8D, 0x3C, 0x53
    cmp edi, 0x6D1625F4
    je ok88
    mov eax, edi
    mov dx, 88
    jmp fail
ok88:
    ; case 89: lea eax, [esp+edx*2]
    mov esp, 0xAA5AD6C2
    mov edx, 0xB33A1B90
    db 0x66, 0x67, 0x8D, 0x04, 0x54
    cmp eax, 0x10CF0DE2
    je ok89
    mov dx, 89
    jmp fail
ok89:
    ; case 90: lea ecx, [edx*2+disp32]
    mov edx, 0x01D37E9A
    db 0x66, 0x67, 0x8D, 0x0C, 0x55, 0x64, 0xF9, 0x6F, 0x72
    cmp ecx, 0x7616F698
    je ok90
    mov eax, ecx
    mov dx, 90
    jmp fail
ok90:
    ; case 91: lea edx, [esi+edx*2]
    mov esi, 0xEF339D85
    mov edx, 0xA7A91158
    db 0x66, 0x67, 0x8D, 0x14, 0x56
    cmp edx, 0x3E85C035
    je ok91
    mov eax, edx
    mov dx, 91
    jmp fail
ok91:
    ; case 92: lea ebx, [edi+edx*2]
    mov edi, 0x00008000
    mov edx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x1C, 0x57
    cmp ebx, 0x00017FFE
    je ok92
    mov eax, ebx
    mov dx, 92
    jmp fail
ok92:
    ; case 93: lea esp, [eax+ebx*2]
    mov eax, 0x25313519
    mov ebx, 0xDBC15970
    db 0x66, 0x67, 0x8D, 0x24, 0x58
    cmp esp, 0xDCB3E7F9
    je ok93
    mov eax, esp
    mov dx, 93
    jmp fail
ok93:
    ; case 94: lea ebp, [ecx+ebx*2]
    mov ecx, 0x87D4F236
    mov ebx, 0xAD4C7C04
    db 0x66, 0x67, 0x8D, 0x2C, 0x59
    cmp ebp, 0xE26DEA3E
    je ok94
    mov eax, ebp
    mov dx, 94
    jmp fail
ok94:
    ; case 95: lea esi, [edx+ebx*2]
    mov edx, 0x3BB747F1
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x34, 0x5A
    cmp esi, 0x3BB747EF
    je ok95
    mov eax, esi
    mov dx, 95
    jmp fail
ok95:
    ; case 96: lea edi, [ebx+ebx*2]
    mov ebx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x3C, 0x5B
    cmp edi, 0xFFFFFFFD
    je ok96
    mov eax, edi
    mov dx, 96
    jmp fail
ok96:
    ; case 97: lea eax, [esp+ebx*2]
    mov esp, 0xB7FFDF3D
    mov ebx, 0x00BC3BC3
    db 0x66, 0x67, 0x8D, 0x04, 0x5C
    cmp eax, 0xB97856C3
    je ok97
    mov dx, 97
    jmp fail
ok97:
    ; case 98: lea ecx, [ebx*2+disp32]
    mov ebx, 0x12718127
    db 0x66, 0x67, 0x8D, 0x0C, 0x5D, 0xBD, 0xBF, 0x6E, 0x13
    cmp ecx, 0x3851C20B
    je ok98
    mov eax, ecx
    mov dx, 98
    jmp fail
ok98:
    ; case 99: lea edx, [esi+ebx*2]
    mov esi, 0xDED210E1
    mov ebx, 0xA8ADDB48
    db 0x66, 0x67, 0x8D, 0x14, 0x5E
    cmp edx, 0x302DC771
    je ok99
    mov eax, edx
    mov dx, 99
    jmp fail
ok99:
    ; case 100: lea ebx, [edi+ebx*2]
    mov edi, 0x77BD2D4B
    mov ebx, 0x02004A17
    db 0x66, 0x67, 0x8D, 0x1C, 0x5F
    cmp ebx, 0x7BBDC179
    je ok100
    mov eax, ebx
    mov dx, 100
    jmp fail
ok100:
    ; case 101: lea esp, [eax+ebp*2]
    mov eax, 0x770781AF
    mov ebp, 0x8F0217D1
    db 0x66, 0x67, 0x8D, 0x24, 0x68
    cmp esp, 0x950BB151
    je ok101
    mov eax, esp
    mov dx, 101
    jmp fail
ok101:
    ; case 102: lea ebp, [ecx+ebp*2]
    mov ecx, 0x31FE000E
    mov ebp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x2C, 0x69
    cmp ebp, 0x31FE0010
    je ok102
    mov eax, ebp
    mov dx, 102
    jmp fail
ok102:
    ; case 103: lea esi, [edx+ebp*2]
    mov edx, 0xCA377A96
    mov ebp, 0xD435D06B
    db 0x66, 0x67, 0x8D, 0x34, 0x6A
    cmp esi, 0x72A31B6C
    je ok103
    mov eax, esi
    mov dx, 103
    jmp fail
ok103:
    ; case 104: lea edi, [ebx+ebp*2]
    mov ebx, 0xEAE885F1
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x3C, 0x6B
    cmp edi, 0xEAE985F1
    je ok104
    mov eax, edi
    mov dx, 104
    jmp fail
ok104:
    ; case 105: lea eax, [esp+ebp*2]
    mov esp, 0x00000000
    mov ebp, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x04, 0x6C
    cmp eax, 0x0000FFFE
    je ok105
    mov dx, 105
    jmp fail
ok105:
    ; case 106: lea ecx, [ebp*2+disp32]
    mov ebp, 0x4E16284B
    db 0x66, 0x67, 0x8D, 0x0C, 0x6D, 0xA4, 0x52, 0x78, 0xC2
    cmp ecx, 0x5EA4A33A
    je ok106
    mov eax, ecx
    mov dx, 106
    jmp fail
ok106:
    ; case 107: lea edx, [esi+ebp*2]
    mov esi, 0xF939492D
    mov ebp, 0x63A6433F
    db 0x66, 0x67, 0x8D, 0x14, 0x6E
    cmp edx, 0xC085CFAB
    je ok107
    mov eax, edx
    mov dx, 107
    jmp fail
ok107:
    ; case 108: lea ebx, [edi+ebp*2]
    mov edi, 0x00008000
    mov ebp, 0xAB2D22E9
    db 0x66, 0x67, 0x8D, 0x1C, 0x6F
    cmp ebx, 0x565AC5D2
    je ok108
    mov eax, ebx
    mov dx, 108
    jmp fail
ok108:
    ; case 109: lea esp, [eax+esi*2]
    mov eax, 0x00007FFF
    mov esi, 0x9BF7A9F4
    db 0x66, 0x67, 0x8D, 0x24, 0x70
    cmp esp, 0x37EFD3E7
    je ok109
    mov eax, esp
    mov dx, 109
    jmp fail
ok109:
    ; case 110: lea ebp, [ecx+esi*2]
    mov ecx, 0xFFFFFFFF
    mov esi, 0x79621D4B
    db 0x66, 0x67, 0x8D, 0x2C, 0x71
    cmp ebp, 0xF2C43A95
    je ok110
    mov eax, ebp
    mov dx, 110
    jmp fail
ok110:
    ; case 111: lea esi, [edx+esi*2]
    mov edx, 0x0000FFFF
    mov esi, 0x1F98212B
    db 0x66, 0x67, 0x8D, 0x34, 0x72
    cmp esi, 0x3F314255
    je ok111
    mov eax, esi
    mov dx, 111
    jmp fail
ok111:
    ; case 112: lea edi, [ebx+esi*2]
    mov ebx, 0x00000001
    mov esi, 0x1B35B91C
    db 0x66, 0x67, 0x8D, 0x3C, 0x73
    cmp edi, 0x366B7239
    je ok112
    mov eax, edi
    mov dx, 112
    jmp fail
ok112:
    ; case 113: lea eax, [esp+esi*2]
    mov esp, 0x00000001
    mov esi, 0x00000000
    db 0x66, 0x67, 0x8D, 0x04, 0x74
    cmp eax, 0x00000001
    je ok113
    mov dx, 113
    jmp fail
ok113:
    ; case 114: lea ecx, [esi*2+disp32]
    mov esi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x0C, 0x75, 0x37, 0x2E, 0xC9, 0x0B
    cmp ecx, 0x0BCA2E35
    je ok114
    mov eax, ecx
    mov dx, 114
    jmp fail
ok114:
    ; case 115: lea edx, [esi+esi*2]
    mov esi, 0x31C0F79D
    db 0x66, 0x67, 0x8D, 0x14, 0x76
    cmp edx, 0x9542E6D7
    je ok115
    mov eax, edx
    mov dx, 115
    jmp fail
ok115:
    ; case 116: lea ebx, [edi+esi*2]
    mov edi, 0x9DAB0588
    mov esi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x1C, 0x77
    cmp ebx, 0x9DAB0586
    je ok116
    mov eax, ebx
    mov dx, 116
    jmp fail
ok116:
    ; case 117: lea esp, [eax+edi*2]
    mov eax, 0x1A38810C
    mov edi, 0xE101533B
    db 0x66, 0x67, 0x8D, 0x24, 0x78
    cmp esp, 0xDC3B2782
    je ok117
    mov eax, esp
    mov dx, 117
    jmp fail
ok117:
    ; case 118: lea ebp, [ecx+edi*2]
    mov ecx, 0xC7D1781F
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x2C, 0x79
    cmp ebp, 0xC7D1781D
    je ok118
    mov eax, ebp
    mov dx, 118
    jmp fail
ok118:
    ; case 119: lea esi, [edx+edi*2]
    mov edx, 0x80735066
    mov edi, 0x7733E971
    db 0x66, 0x67, 0x8D, 0x34, 0x7A
    cmp esi, 0x6EDB2348
    je ok119
    mov eax, esi
    mov dx, 119
    jmp fail
ok119:
    ; case 120: lea edi, [ebx+edi*2]
    mov ebx, 0xF7BC9D0E
    mov edi, 0x4A80190B
    db 0x66, 0x67, 0x8D, 0x3C, 0x7B
    cmp edi, 0x8CBCCF24
    je ok120
    mov eax, edi
    mov dx, 120
    jmp fail
ok120:
    ; case 121: lea eax, [esp+edi*2]
    mov esp, 0xB1C3569B
    mov edi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x04, 0x7C
    cmp eax, 0xB1C55699
    je ok121
    mov dx, 121
    jmp fail
ok121:
    ; case 122: lea ecx, [edi*2+disp32]
    mov edi, 0xC63A32D4
    db 0x66, 0x67, 0x8D, 0x0C, 0x7D, 0xB4, 0x6D, 0xF5, 0x6C
    cmp ecx, 0xF969D35C
    je ok122
    mov eax, ecx
    mov dx, 122
    jmp fail
ok122:
    ; case 123: lea edx, [esi+edi*2]
    mov esi, 0x5B269CF5
    mov edi, 0xDBB1FE76
    db 0x66, 0x67, 0x8D, 0x14, 0x7E
    cmp edx, 0x128A99E1
    je ok123
    mov eax, edx
    mov dx, 123
    jmp fail
ok123:
    ; case 124: lea ebx, [edi+edi*2]
    mov edi, 0xD103F77E
    db 0x66, 0x67, 0x8D, 0x1C, 0x7F
    cmp ebx, 0x730BE67A
    je ok124
    mov eax, ebx
    mov dx, 124
    jmp fail
ok124:
    ; case 125: lea esp, [eax+eax*4]
    mov eax, 0x92B5D1F4
    db 0x66, 0x67, 0x8D, 0x24, 0x80
    cmp esp, 0xDD8D19C4
    je ok125
    mov eax, esp
    mov dx, 125
    jmp fail
ok125:
    ; case 126: lea ebp, [ecx+eax*4]
    mov ecx, 0xE469F8B8
    mov eax, 0x00000000
    db 0x66, 0x67, 0x8D, 0x2C, 0x81
    cmp ebp, 0xE469F8B8
    je ok126
    mov eax, ebp
    mov dx, 126
    jmp fail
ok126:
    ; case 127: lea esi, [edx+eax*4]
    mov edx, 0x80000000
    mov eax, 0x6D10659F
    db 0x66, 0x67, 0x8D, 0x34, 0x82
    cmp esi, 0x3441967C
    je ok127
    mov eax, esi
    mov dx, 127
    jmp fail
ok127:
    ; case 128: lea edi, [ebx+eax*4]
    mov ebx, 0x79A152C8
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0x3C, 0x83
    cmp edi, 0x79A552C8
    je ok128
    mov eax, edi
    mov dx, 128
    jmp fail
ok128:
    ; case 129: lea eax, [esp+eax*4]
    mov esp, 0x00000001
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0x04, 0x84
    cmp eax, 0x00040001
    je ok129
    mov dx, 129
    jmp fail
ok129:
    ; case 130: lea ecx, [eax*4+disp32]
    mov eax, 0xDFFA44B9
    db 0x66, 0x67, 0x8D, 0x0C, 0x85, 0x30, 0x50, 0x9A, 0x20
    cmp ecx, 0xA0836314
    je ok130
    mov eax, ecx
    mov dx, 130
    jmp fail
ok130:
    ; case 131: lea edx, [esi+eax*4]
    mov esi, 0xBB279C3C
    mov eax, 0xFD0ABE70
    db 0x66, 0x67, 0x8D, 0x14, 0x86
    cmp edx, 0xAF5295FC
    je ok131
    mov eax, edx
    mov dx, 131
    jmp fail
ok131:
    ; case 132: lea ebx, [edi+eax*4]
    mov edi, 0x967B198A
    mov eax, 0x9334ABD5
    db 0x66, 0x67, 0x8D, 0x1C, 0x87
    cmp ebx, 0xE34DC8DE
    je ok132
    mov eax, ebx
    mov dx, 132
    jmp fail
ok132:
    ; case 133: lea esp, [eax+ecx*4]
    mov eax, 0xBDE85DC5
    mov ecx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x24, 0x88
    cmp esp, 0xBDEC5DC1
    je ok133
    mov eax, esp
    mov dx, 133
    jmp fail
ok133:
    ; case 134: lea ebp, [ecx+ecx*4]
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x2C, 0x89
    cmp ebp, 0x7FFFFFFB
    je ok134
    mov eax, ebp
    mov dx, 134
    jmp fail
ok134:
    ; case 135: lea esi, [edx+ecx*4]
    mov edx, 0x52C962E7
    mov ecx, 0x0B28B045
    db 0x66, 0x67, 0x8D, 0x34, 0x8A
    cmp esi, 0x7F6C23FB
    je ok135
    mov eax, esi
    mov dx, 135
    jmp fail
ok135:
    ; case 136: lea edi, [ebx+ecx*4]
    mov ebx, 0x0000FFFF
    mov ecx, 0x4812E9C2
    db 0x66, 0x67, 0x8D, 0x3C, 0x8B
    cmp edi, 0x204CA707
    je ok136
    mov eax, edi
    mov dx, 136
    jmp fail
ok136:
    ; case 137: lea eax, [esp+ecx*4]
    mov esp, 0x0000FFFF
    mov ecx, 0xE96158B2
    db 0x66, 0x67, 0x8D, 0x04, 0x8C
    cmp eax, 0xA58662C7
    je ok137
    mov dx, 137
    jmp fail
ok137:
    ; case 138: lea ecx, [ecx*4+disp32]
    mov ecx, 0xA0BDC958
    db 0x66, 0x67, 0x8D, 0x0C, 0x8D, 0xBE, 0xBF, 0xA9, 0x71
    cmp ecx, 0xF4A0E51E
    je ok138
    mov eax, ecx
    mov dx, 138
    jmp fail
ok138:
    ; case 139: lea edx, [esi+ecx*4]
    mov esi, 0x5A9ECAE4
    mov ecx, 0x02C8FD19
    db 0x66, 0x67, 0x8D, 0x14, 0x8E
    cmp edx, 0x65C2BF48
    je ok139
    mov eax, edx
    mov dx, 139
    jmp fail
ok139:
    ; case 140: lea ebx, [edi+ecx*4]
    mov edi, 0xF545C3ED
    mov ecx, 0x8D513ABF
    db 0x66, 0x67, 0x8D, 0x1C, 0x8F
    cmp ebx, 0x2A8AAEE9
    je ok140
    mov eax, ebx
    mov dx, 140
    jmp fail
ok140:
    ; case 141: lea esp, [eax+edx*4]
    mov eax, 0x3EE2BE46
    mov edx, 0x81FA7129
    db 0x66, 0x67, 0x8D, 0x24, 0x90
    cmp esp, 0x46CC82EA
    je ok141
    mov eax, esp
    mov dx, 141
    jmp fail
ok141:
    ; case 142: lea ebp, [ecx+edx*4]
    mov ecx, 0x8AFD9150
    mov edx, 0xB38667C4
    db 0x66, 0x67, 0x8D, 0x2C, 0x91
    cmp ebp, 0x59173060
    je ok142
    mov eax, ebp
    mov dx, 142
    jmp fail
ok142:
    ; case 143: lea esi, [edx+edx*4]
    mov edx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x34, 0x92
    cmp esi, 0x80000000
    je ok143
    mov eax, esi
    mov dx, 143
    jmp fail
ok143:
    ; case 144: lea edi, [ebx+edx*4]
    mov ebx, 0x241D710B
    mov edx, 0xE12DCF57
    db 0x66, 0x67, 0x8D, 0x3C, 0x93
    cmp edi, 0xA8D4AE67
    je ok144
    mov eax, edi
    mov dx, 144
    jmp fail
ok144:
    ; case 145: lea eax, [esp+edx*4]
    mov esp, 0xEC835B45
    mov edx, 0xE69A3ACA
    db 0x66, 0x67, 0x8D, 0x04, 0x94
    cmp eax, 0x86EC466D
    je ok145
    mov dx, 145
    jmp fail
ok145:
    ; case 146: lea ecx, [edx*4+disp32]
    mov edx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x0C, 0x95, 0xF6, 0x88, 0xEF, 0xE6
    cmp ecx, 0xE6F188F6
    je ok146
    mov eax, ecx
    mov dx, 146
    jmp fail
ok146:
    ; case 147: lea edx, [esi+edx*4]
    mov esi, 0x1CB06101
    mov edx, 0xFC032724
    db 0x66, 0x67, 0x8D, 0x14, 0x96
    cmp edx, 0x0CBCFD91
    je ok147
    mov eax, edx
    mov dx, 147
    jmp fail
ok147:
    ; case 148: lea ebx, [edi+edx*4]
    mov edi, 0x00007FFF
    mov edx, 0xC4002B39
    db 0x66, 0x67, 0x8D, 0x1C, 0x97
    cmp ebx, 0x10012CE3
    je ok148
    mov eax, ebx
    mov dx, 148
    jmp fail
ok148:
    ; case 149: lea esp, [eax+ebx*4]
    mov eax, 0x7FFFFFFF
    mov ebx, 0x4A40673D
    db 0x66, 0x67, 0x8D, 0x24, 0x98
    cmp esp, 0xA9019CF3
    je ok149
    mov eax, esp
    mov dx, 149
    jmp fail
ok149:
    ; case 150: lea ebp, [ecx+ebx*4]
    mov ecx, 0x72887A24
    mov ebx, 0xBBBB770C
    db 0x66, 0x67, 0x8D, 0x2C, 0x99
    cmp ebp, 0x61765654
    je ok150
    mov eax, ebp
    mov dx, 150
    jmp fail
ok150:
    ; case 151: lea esi, [edx+ebx*4]
    mov edx, 0x6144E475
    mov ebx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x34, 0x9A
    cmp esi, 0x6144E479
    je ok151
    mov eax, esi
    mov dx, 151
    jmp fail
ok151:
    ; case 152: lea edi, [ebx+ebx*4]
    mov ebx, 0x387CD674
    db 0x66, 0x67, 0x8D, 0x3C, 0x9B
    cmp edi, 0x1A703044
    je ok152
    mov eax, edi
    mov dx, 152
    jmp fail
ok152:
    ; case 153: lea eax, [esp+ebx*4]
    mov esp, 0x80000000
    mov ebx, 0xB9DBCCD1
    db 0x66, 0x67, 0x8D, 0x04, 0x9C
    cmp eax, 0x676F3344
    je ok153
    mov dx, 153
    jmp fail
ok153:
    ; case 154: lea ecx, [ebx*4+disp32]
    mov ebx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x0C, 0x9D, 0x8D, 0x13, 0x11, 0xCC
    cmp ecx, 0xCC111391
    je ok154
    mov eax, ecx
    mov dx, 154
    jmp fail
ok154:
    ; case 155: lea edx, [esi+ebx*4]
    mov esi, 0x7CAE5BB2
    mov ebx, 0x2A8ECEEB
    db 0x66, 0x67, 0x8D, 0x14, 0x9E
    cmp edx, 0x26E9975E
    je ok155
    mov eax, edx
    mov dx, 155
    jmp fail
ok155:
    ; case 156: lea ebx, [edi+ebx*4]
    mov edi, 0x224ABB2E
    mov ebx, 0x00000000
    db 0x66, 0x67, 0x8D, 0x1C, 0x9F
    cmp ebx, 0x224ABB2E
    je ok156
    mov eax, ebx
    mov dx, 156
    jmp fail
ok156:
    ; case 157: lea esp, [eax+ebp*4]
    mov eax, 0x00008000
    mov ebp, 0xC8229B37
    db 0x66, 0x67, 0x8D, 0x24, 0xA8
    cmp esp, 0x208AECDC
    je ok157
    mov eax, esp
    mov dx, 157
    jmp fail
ok157:
    ; case 158: lea ebp, [ecx+ebp*4]
    mov ecx, 0x78E31248
    mov ebp, 0x31FB8367
    db 0x66, 0x67, 0x8D, 0x2C, 0xA9
    cmp ebp, 0x40D11FE4
    je ok158
    mov eax, ebp
    mov dx, 158
    jmp fail
ok158:
    ; case 159: lea esi, [edx+ebp*4]
    mov edx, 0x49EDE993
    mov ebp, 0x43202E5C
    db 0x66, 0x67, 0x8D, 0x34, 0xAA
    cmp esi, 0x566EA303
    je ok159
    mov eax, esi
    mov dx, 159
    jmp fail
ok159:
    ; case 160: lea edi, [ebx+ebp*4]
    mov ebx, 0xCDE5B879
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x3C, 0xAB
    cmp edi, 0xCDE7B879
    je ok160
    mov eax, edi
    mov dx, 160
    jmp fail
ok160:
    ; case 161: lea eax, [esp+ebp*4]
    mov esp, 0x00010000
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x04, 0xAC
    cmp eax, 0x00030000
    je ok161
    mov dx, 161
    jmp fail
ok161:
    ; case 162: lea ecx, [ebp*4+disp32]
    mov ebp, 0x5915A7CC
    db 0x66, 0x67, 0x8D, 0x0C, 0xAD, 0x22, 0x48, 0x0D, 0x72
    cmp ecx, 0xD663E752
    je ok162
    mov eax, ecx
    mov dx, 162
    jmp fail
ok162:
    ; case 163: lea edx, [esi+ebp*4]
    mov esi, 0xB4055CC2
    mov ebp, 0x5C458AEF
    db 0x66, 0x67, 0x8D, 0x14, 0xAE
    cmp edx, 0x251B887E
    je ok163
    mov eax, edx
    mov dx, 163
    jmp fail
ok163:
    ; case 164: lea ebx, [edi+ebp*4]
    mov edi, 0xD77E69AD
    mov ebp, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x1C, 0xAF
    cmp ebx, 0xD77A69AD
    je ok164
    mov eax, ebx
    mov dx, 164
    jmp fail
ok164:
    ; case 165: lea esp, [eax+esi*4]
    mov eax, 0x6A79BA6C
    mov esi, 0xD57EFD18
    db 0x66, 0x67, 0x8D, 0x24, 0xB0
    cmp esp, 0xC075AECC
    je ok165
    mov eax, esp
    mov dx, 165
    jmp fail
ok165:
    ; case 166: lea ebp, [ecx+esi*4]
    mov ecx, 0xFFFFFFFF
    mov esi, 0x6A5B56B6
    db 0x66, 0x67, 0x8D, 0x2C, 0xB1
    cmp ebp, 0xA96D5AD7
    je ok166
    mov eax, ebp
    mov dx, 166
    jmp fail
ok166:
    ; case 167: lea esi, [edx+esi*4]
    mov edx, 0x80000000
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x34, 0xB2
    cmp esi, 0x7FFFFFFC
    je ok167
    mov eax, esi
    mov dx, 167
    jmp fail
ok167:
    ; case 168: lea edi, [ebx+esi*4]
    mov ebx, 0x08E4D9C1
    mov esi, 0xD71AE022
    db 0x66, 0x67, 0x8D, 0x3C, 0xB3
    cmp edi, 0x65505A49
    je ok168
    mov eax, edi
    mov dx, 168
    jmp fail
ok168:
    ; case 169: lea eax, [esp+esi*4]
    mov esp, 0x054A0AF3
    mov esi, 0x1263F40B
    db 0x66, 0x67, 0x8D, 0x04, 0xB4
    cmp eax, 0x4ED9DB1F
    je ok169
    mov dx, 169
    jmp fail
ok169:
    ; case 170: lea ecx, [esi*4+disp32]
    mov esi, 0xF7159A04
    db 0x66, 0x67, 0x8D, 0x0C, 0xB5, 0xC7, 0x66, 0x62, 0x1F
    cmp ecx, 0xFBB8CED7
    je ok170
    mov eax, ecx
    mov dx, 170
    jmp fail
ok170:
    ; case 171: lea edx, [esi+esi*4]
    mov esi, 0x23BC942E
    db 0x66, 0x67, 0x8D, 0x14, 0xB6
    cmp edx, 0xB2AEE4E6
    je ok171
    mov eax, edx
    mov dx, 171
    jmp fail
ok171:
    ; case 172: lea ebx, [edi+esi*4]
    mov edi, 0xB54FDB7B
    mov esi, 0x00000000
    db 0x66, 0x67, 0x8D, 0x1C, 0xB7
    cmp ebx, 0xB54FDB7B
    je ok172
    mov eax, ebx
    mov dx, 172
    jmp fail
ok172:
    ; case 173: lea esp, [eax+edi*4]
    mov eax, 0x30BC6F71
    mov edi, 0x8F4F7556
    db 0x66, 0x67, 0x8D, 0x24, 0xB8
    cmp esp, 0x6DFA44C9
    je ok173
    mov eax, esp
    mov dx, 173
    jmp fail
ok173:
    ; case 174: lea ebp, [ecx+edi*4]
    mov ecx, 0x00007FFF
    mov edi, 0x5BF57397
    db 0x66, 0x67, 0x8D, 0x2C, 0xB9
    cmp ebp, 0x6FD64E5B
    je ok174
    mov eax, ebp
    mov dx, 174
    jmp fail
ok174:
    ; case 175: lea esi, [edx+edi*4]
    mov edx, 0xD1A540EF
    mov edi, 0xE79C3798
    db 0x66, 0x67, 0x8D, 0x34, 0xBA
    cmp esi, 0x70161F4F
    je ok175
    mov eax, esi
    mov dx, 175
    jmp fail
ok175:
    ; case 176: lea edi, [ebx+edi*4]
    mov ebx, 0xFFFF0000
    mov edi, 0x64DE39D8
    db 0x66, 0x67, 0x8D, 0x3C, 0xBB
    cmp edi, 0x9377E760
    je ok176
    mov eax, edi
    mov dx, 176
    jmp fail
ok176:
    ; case 177: lea eax, [esp+edi*4]
    mov esp, 0xFF279275
    mov edi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x04, 0xBC
    cmp eax, 0xFF299271
    je ok177
    mov dx, 177
    jmp fail
ok177:
    ; case 178: lea ecx, [edi*4+disp32]
    mov edi, 0xA35143F7
    db 0x66, 0x67, 0x8D, 0x0C, 0xBD, 0x08, 0x64, 0xA9, 0xF4
    cmp ecx, 0x81EE73E4
    je ok178
    mov eax, ecx
    mov dx, 178
    jmp fail
ok178:
    ; case 179: lea edx, [esi+edi*4]
    mov esi, 0xA15DF1C0
    mov edi, 0xCBB481D6
    db 0x66, 0x67, 0x8D, 0x14, 0xBE
    cmp edx, 0xD02FF918
    je ok179
    mov eax, edx
    mov dx, 179
    jmp fail
ok179:
    ; case 180: lea ebx, [edi+edi*4]
    mov edi, 0x287C1CDA
    db 0x66, 0x67, 0x8D, 0x1C, 0xBF
    cmp ebx, 0xCA6C9042
    je ok180
    mov eax, ebx
    mov dx, 180
    jmp fail
ok180:
    ; case 181: lea esp, [eax+eax*8]
    mov eax, 0x3E8A43FD
    db 0x66, 0x67, 0x8D, 0x24, 0xC0
    cmp esp, 0x32DC63E5
    je ok181
    mov eax, esp
    mov dx, 181
    jmp fail
ok181:
    ; case 182: lea ebp, [ecx+eax*8]
    mov ecx, 0x265EF85D
    mov eax, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x2C, 0xC1
    cmp ebp, 0x2656F85D
    je ok182
    mov eax, ebp
    mov dx, 182
    jmp fail
ok182:
    ; case 183: lea esi, [edx+eax*8]
    mov edx, 0x00007FFF
    mov eax, 0x3EF739F8
    db 0x66, 0x67, 0x8D, 0x34, 0xC2
    cmp esi, 0xF7BA4FBF
    je ok183
    mov eax, esi
    mov dx, 183
    jmp fail
ok183:
    ; case 184: lea edi, [ebx+eax*8]
    mov ebx, 0x80000000
    mov eax, 0x5EE142CE
    db 0x66, 0x67, 0x8D, 0x3C, 0xC3
    cmp edi, 0x770A1670
    je ok184
    mov eax, edi
    mov dx, 184
    jmp fail
ok184:
    ; case 185: lea eax, [esp+eax*8]
    mov esp, 0x2F47B844
    mov eax, 0xFC569482
    db 0x66, 0x67, 0x8D, 0x04, 0xC4
    cmp eax, 0x11FC5C54
    je ok185
    mov dx, 185
    jmp fail
ok185:
    ; case 186: lea ecx, [eax*8+disp32]
    mov eax, 0x73B3C57D
    db 0x66, 0x67, 0x8D, 0x0C, 0xC5, 0xCB, 0x42, 0x2A, 0x2F
    cmp ecx, 0xCCC86EB3
    je ok186
    mov eax, ecx
    mov dx, 186
    jmp fail
ok186:
    ; case 187: lea edx, [esi+eax*8]
    mov esi, 0xECCE30AE
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x14, 0xC6
    cmp edx, 0xECCE30B6
    je ok187
    mov eax, edx
    mov dx, 187
    jmp fail
ok187:
    ; case 188: lea ebx, [edi+eax*8]
    mov edi, 0x0000FFFF
    mov eax, 0x65A1CB0E
    db 0x66, 0x67, 0x8D, 0x1C, 0xC7
    cmp ebx, 0x2D0F586F
    je ok188
    mov eax, ebx
    mov dx, 188
    jmp fail
ok188:
    ; case 189: lea esp, [eax+ecx*8]
    mov eax, 0x49577FEF
    mov ecx, 0x50A80FC9
    db 0x66, 0x67, 0x8D, 0x24, 0xC8
    cmp esp, 0xCE97FE37
    je ok189
    mov eax, esp
    mov dx, 189
    jmp fail
ok189:
    ; case 190: lea ebp, [ecx+ecx*8]
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x2C, 0xC9
    cmp ebp, 0x7FFFFFF7
    je ok190
    mov eax, ebp
    mov dx, 190
    jmp fail
ok190:
    ; case 191: lea esi, [edx+ecx*8]
    mov edx, 0x6EA2FEC2
    mov ecx, 0xD3A7B8C0
    db 0x66, 0x67, 0x8D, 0x34, 0xCA
    cmp esi, 0x0BE0C4C2
    je ok191
    mov eax, esi
    mov dx, 191
    jmp fail
ok191:
    ; case 192: lea edi, [ebx+ecx*8]
    mov ebx, 0xBB60D2DB
    mov ecx, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x3C, 0xCB
    cmp edi, 0xBB58D2DB
    je ok192
    mov eax, edi
    mov dx, 192
    jmp fail
ok192:
    ; case 193: lea eax, [esp+ecx*8]
    mov esp, 0x00000000
    mov ecx, 0x9F03BA88
    db 0x66, 0x67, 0x8D, 0x04, 0xCC
    cmp eax, 0xF81DD440
    je ok193
    mov dx, 193
    jmp fail
ok193:
    ; case 194: lea ecx, [ecx*8+disp32]
    mov ecx, 0xDF064EFD
    db 0x66, 0x67, 0x8D, 0x0C, 0xCD, 0x03, 0x3A, 0xED, 0x9B
    cmp ecx, 0x941FB1EB
    je ok194
    mov eax, ecx
    mov dx, 194
    jmp fail
ok194:
    ; case 195: lea edx, [esi+ecx*8]
    mov esi, 0xB471C68D
    mov ecx, 0x032ADF8D
    db 0x66, 0x67, 0x8D, 0x14, 0xCE
    cmp edx, 0xCDC8C2F5
    je ok195
    mov eax, edx
    mov dx, 195
    jmp fail
ok195:
    ; case 196: lea ebx, [edi+ecx*8]
    mov edi, 0x00000001
    mov ecx, 0x90F16C09
    db 0x66, 0x67, 0x8D, 0x1C, 0xCF
    cmp ebx, 0x878B6049
    je ok196
    mov eax, ebx
    mov dx, 196
    jmp fail
ok196:
    ; case 197: lea esp, [eax+edx*8]
    mov eax, 0xAFFDFCA4
    mov edx, 0xBD65BE4B
    db 0x66, 0x67, 0x8D, 0x24, 0xD0
    cmp esp, 0x9B2BEEFC
    je ok197
    mov eax, esp
    mov dx, 197
    jmp fail
ok197:
    ; case 198: lea ebp, [ecx+edx*8]
    mov ecx, 0x71CDF604
    mov edx, 0x487DA492
    db 0x66, 0x67, 0x8D, 0x2C, 0xD1
    cmp ebp, 0xB5BB1A94
    je ok198
    mov eax, ebp
    mov dx, 198
    jmp fail
ok198:
    ; case 199: lea esi, [edx+edx*8]
    mov edx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x34, 0xD2
    cmp esi, 0x00090000
    je ok199
    mov eax, esi
    mov dx, 199
    jmp fail
ok199:
    ; case 200: lea edi, [ebx+edx*8]
    mov ebx, 0x38527260
    mov edx, 0xB6AA2874
    db 0x66, 0x67, 0x8D, 0x3C, 0xD3
    cmp edi, 0xEDA3B600
    je ok200
    mov eax, edi
    mov dx, 200
    jmp fail
ok200:
    ; case 201: lea eax, [esp+edx*8]
    mov esp, 0xE63BEC81
    mov edx, 0x1BC13FA5
    db 0x66, 0x67, 0x8D, 0x04, 0xD4
    cmp eax, 0xC445E9A9
    je ok201
    mov dx, 201
    jmp fail
ok201:
    ; case 202: lea ecx, [edx*8+disp32]
    mov edx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x0C, 0xD5, 0xD6, 0xF9, 0xAA, 0x1A
    cmp ecx, 0x1AAAF9D6
    je ok202
    mov eax, ecx
    mov dx, 202
    jmp fail
ok202:
    ; case 203: lea edx, [esi+edx*8]
    mov esi, 0xF9A6C336
    mov edx, 0x2594835A
    db 0x66, 0x67, 0x8D, 0x14, 0xD6
    cmp edx, 0x264ADE06
    je ok203
    mov eax, edx
    mov dx, 203
    jmp fail
ok203:
    ; case 204: lea ebx, [edi+edx*8]
    mov edi, 0x8B1A67FA
    mov edx, 0x6F03AC4A
    db 0x66, 0x67, 0x8D, 0x1C, 0xD7
    cmp ebx, 0x0337CA4A
    je ok204
    mov eax, ebx
    mov dx, 204
    jmp fail
ok204:
    ; case 205: lea esp, [eax+ebx*8]
    mov eax, 0x00010000
    mov ebx, 0xBC6BD6EA
    db 0x66, 0x67, 0x8D, 0x24, 0xD8
    cmp esp, 0xE35FB750
    je ok205
    mov eax, esp
    mov dx, 205
    jmp fail
ok205:
    ; case 206: lea ebp, [ecx+ebx*8]
    mov ecx, 0xA69EB576
    mov ebx, 0x5D2DE796
    db 0x66, 0x67, 0x8D, 0x2C, 0xD9
    cmp ebp, 0x900DF226
    je ok206
    mov eax, ebp
    mov dx, 206
    jmp fail
ok206:
    ; case 207: lea esi, [edx+ebx*8]
    mov edx, 0x00007FFF
    mov ebx, 0xE706A0C5
    db 0x66, 0x67, 0x8D, 0x34, 0xDA
    cmp esi, 0x38358627
    je ok207
    mov eax, esi
    mov dx, 207
    jmp fail
ok207:
    ; case 208: lea edi, [ebx+ebx*8]
    mov ebx, 0xA1BFBD8A
    db 0x66, 0x67, 0x8D, 0x3C, 0xDB
    cmp edi, 0xAFBDA9DA
    je ok208
    mov eax, edi
    mov dx, 208
    jmp fail
ok208:
    ; case 209: lea eax, [esp+ebx*8]
    mov esp, 0x00000001
    mov ebx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x04, 0xDC
    cmp eax, 0x00040001
    je ok209
    mov dx, 209
    jmp fail
ok209:
    ; case 210: lea ecx, [ebx*8+disp32]
    mov ebx, 0x0B941EA2
    db 0x66, 0x67, 0x8D, 0x0C, 0xDD, 0xB5, 0xD0, 0x6C, 0x3B
    cmp ecx, 0x980DC5C5
    je ok210
    mov eax, ecx
    mov dx, 210
    jmp fail
ok210:
    ; case 211: lea edx, [esi+ebx*8]
    mov esi, 0x7FFFFFFF
    mov ebx, 0xEEEB3532
    db 0x66, 0x67, 0x8D, 0x14, 0xDE
    cmp edx, 0xF759A98F
    je ok211
    mov eax, edx
    mov dx, 211
    jmp fail
ok211:
    ; case 212: lea ebx, [edi+ebx*8]
    mov edi, 0x71D25EE6
    mov ebx, 0xC7C6BCB8
    db 0x66, 0x67, 0x8D, 0x1C, 0xDF
    cmp ebx, 0xB00844A6
    je ok212
    mov eax, ebx
    mov dx, 212
    jmp fail
ok212:
    ; case 213: lea esp, [eax+ebp*8]
    mov eax, 0x95B2F536
    mov ebp, 0x94EB8387
    db 0x66, 0x67, 0x8D, 0x24, 0xE8
    cmp esp, 0x3D0F116E
    je ok213
    mov eax, esp
    mov dx, 213
    jmp fail
ok213:
    ; case 214: lea ebp, [ecx+ebp*8]
    mov ecx, 0xA3053B77
    mov ebp, 0xEE021D21
    db 0x66, 0x67, 0x8D, 0x2C, 0xE9
    cmp ebp, 0x1316247F
    je ok214
    mov eax, ebp
    mov dx, 214
    jmp fail
ok214:
    ; case 215: lea esi, [edx+ebp*8]
    mov edx, 0x46761665
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x34, 0xEA
    cmp esi, 0x467A1665
    je ok215
    mov eax, esi
    mov dx, 215
    jmp fail
ok215:
    ; case 216: lea edi, [ebx+ebp*8]
    mov ebx, 0xDAF2269B
    mov ebp, 0x2D5AA94A
    db 0x66, 0x67, 0x8D, 0x3C, 0xEB
    cmp edi, 0x45C770EB
    je ok216
    mov eax, edi
    mov dx, 216
    jmp fail
ok216:
    ; case 217: lea eax, [esp+ebp*8]
    mov esp, 0xE4E189FF
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x04, 0xEC
    cmp eax, 0xE4E189F7
    je ok217
    mov dx, 217
    jmp fail
ok217:
    ; case 218: lea ecx, [ebp*8+disp32]
    mov ebp, 0xDEE1119A
    db 0x66, 0x67, 0x8D, 0x0C, 0xED, 0x50, 0x2F, 0x93, 0x99
    cmp ecx, 0x909BBC20
    je ok218
    mov eax, ecx
    mov dx, 218
    jmp fail
ok218:
    ; case 219: lea edx, [esi+ebp*8]
    mov esi, 0xEECA37A4
    mov ebp, 0x01865809
    db 0x66, 0x67, 0x8D, 0x14, 0xEE
    cmp edx, 0xFAFCF7EC
    je ok219
    mov eax, edx
    mov dx, 219
    jmp fail
ok219:
    ; case 220: lea ebx, [edi+ebp*8]
    mov edi, 0x06A36FA9
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x1C, 0xEF
    cmp ebx, 0x06A76FA9
    je ok220
    mov eax, ebx
    mov dx, 220
    jmp fail
ok220:
    ; case 221: lea esp, [eax+esi*8]
    mov eax, 0x75F89889
    mov esi, 0x00000000
    db 0x66, 0x67, 0x8D, 0x24, 0xF0
    cmp esp, 0x75F89889
    je ok221
    mov eax, esp
    mov dx, 221
    jmp fail
ok221:
    ; case 222: lea ebp, [ecx+esi*8]
    mov ecx, 0xFFFF0000
    mov esi, 0x00008000
    db 0x66, 0x67, 0x8D, 0x2C, 0xF1
    cmp ebp, 0x00030000
    je ok222
    mov eax, ebp
    mov dx, 222
    jmp fail
ok222:
    ; case 223: lea esi, [edx+esi*8]
    mov edx, 0x9CD65584
    mov esi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x34, 0xF2
    cmp esi, 0x9CDE557C
    je ok223
    mov eax, esi
    mov dx, 223
    jmp fail
ok223:
    ; case 224: lea edi, [ebx+esi*8]
    mov ebx, 0xC5FB24F4
    mov esi, 0xB966CBCF
    db 0x66, 0x67, 0x8D, 0x3C, 0xF3
    cmp edi, 0x9131836C
    je ok224
    mov eax, edi
    mov dx, 224
    jmp fail
ok224:
    ; case 225: lea eax, [esp+esi*8]
    mov esp, 0x00010000
    mov esi, 0x7E545BB7
    db 0x66, 0x67, 0x8D, 0x04, 0xF4
    cmp eax, 0xF2A3DDB8
    je ok225
    mov dx, 225
    jmp fail
ok225:
    ; case 226: lea ecx, [esi*8+disp32]
    mov esi, 0x65757993
    db 0x66, 0x67, 0x8D, 0x0C, 0xF5, 0x4A, 0x0E, 0x96, 0x6C
    cmp ecx, 0x9841DAE2
    je ok226
    mov eax, ecx
    mov dx, 226
    jmp fail
ok226:
    ; case 227: lea edx, [esi+esi*8]
    mov esi, 0xC9CEE0D4
    db 0x66, 0x67, 0x8D, 0x14, 0xF6
    cmp edx, 0x1845E774
    je ok227
    mov eax, edx
    mov dx, 227
    jmp fail
ok227:
    ; case 228: lea ebx, [edi+esi*8]
    mov edi, 0x00000001
    mov esi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x1C, 0xF7
    cmp ebx, 0x0003FFF9
    je ok228
    mov eax, ebx
    mov dx, 228
    jmp fail
ok228:
    ; case 229: lea esp, [eax+edi*8]
    mov eax, 0x4750D42B
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x24, 0xF8
    cmp esp, 0x4750D433
    je ok229
    mov eax, esp
    mov dx, 229
    jmp fail
ok229:
    ; case 230: lea ebp, [ecx+edi*8]
    mov ecx, 0x3E2AD2AA
    mov edi, 0x2607893A
    db 0x66, 0x67, 0x8D, 0x2C, 0xF9
    cmp ebp, 0x6E671C7A
    je ok230
    mov eax, ebp
    mov dx, 230
    jmp fail
ok230:
    ; case 231: lea esi, [edx+edi*8]
    mov edx, 0xFFFF0000
    mov edi, 0xE8C0FF66
    db 0x66, 0x67, 0x8D, 0x34, 0xFA
    cmp esi, 0x4606FB30
    je ok231
    mov eax, esi
    mov dx, 231
    jmp fail
ok231:
    ; case 232: lea edi, [ebx+edi*8]
    mov ebx, 0x00007FFF
    mov edi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x3C, 0xFB
    cmp edi, 0x00087FFF
    je ok232
    mov eax, edi
    mov dx, 232
    jmp fail
ok232:
    ; case 233: lea eax, [esp+edi*8]
    mov esp, 0x76CF3905
    mov edi, 0xF8AE03ED
    db 0x66, 0x67, 0x8D, 0x04, 0xFC
    cmp eax, 0x3C3F586D
    je ok233
    mov dx, 233
    jmp fail
ok233:
    ; case 234: lea ecx, [edi*8+disp32]
    mov edi, 0x32B394E8
    db 0x66, 0x67, 0x8D, 0x0C, 0xFD, 0x59, 0xAE, 0x38, 0xEE
    cmp ecx, 0x83D55599
    je ok234
    mov eax, ecx
    mov dx, 234
    jmp fail
ok234:
    ; case 235: lea edx, [esi+edi*8]
    mov esi, 0x80000000
    mov edi, 0x8D852404
    db 0x66, 0x67, 0x8D, 0x14, 0xFE
    cmp edx, 0xEC292020
    je ok235
    mov eax, edx
    mov dx, 235
    jmp fail
ok235:
    ; case 236: lea ebx, [edi+edi*8]
    mov edi, 0xC970D1EB
    db 0x66, 0x67, 0x8D, 0x1C, 0xFF
    cmp ebx, 0x14F76143
    je ok236
    mov eax, ebx
    mov dx, 236
    jmp fail
ok236:
    ; case 237: lea esp, [disp32]
    db 0x66, 0x67, 0x8D, 0x25, 0x75, 0x4D, 0x92, 0x9F
    cmp esp, 0x9F924D75
    je ok237
    mov eax, esp
    mov dx, 237
    jmp fail
ok237:
    ; case 238: lea ebp, [esi]
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x2E
    cmp ebp, 0x00000001
    je ok238
    mov eax, ebp
    mov dx, 238
    jmp fail
ok238:
    ; case 239: lea esi, [edi]
    mov edi, 0x693584FD
    db 0x66, 0x67, 0x8D, 0x37
    cmp esi, 0x693584FD
    je ok239
    mov eax, esi
    mov dx, 239
    jmp fail
ok239:
    ; case 240: lea edi, [eax+105]
    mov eax, 0x93A3CE6F
    db 0x66, 0x67, 0x8D, 0x78, 0x69
    cmp edi, 0x93A3CED8
    je ok240
    mov eax, edi
    mov dx, 240
    jmp fail
ok240:
    ; case 241: lea eax, [ecx-80]
    mov ecx, 0x58312F8F
    db 0x66, 0x67, 0x8D, 0x41, 0xB0
    cmp eax, 0x58312F3F
    je ok241
    mov dx, 241
    jmp fail
ok241:
    ; case 242: lea ecx, [edx-47]
    mov edx, 0xAF52377A
    db 0x66, 0x67, 0x8D, 0x4A, 0xD1
    cmp ecx, 0xAF52374B
    je ok242
    mov eax, ecx
    mov dx, 242
    jmp fail
ok242:
    ; case 243: lea edx, [ebx+14]
    mov ebx, 0xE6AE8D6C
    db 0x66, 0x67, 0x8D, 0x53, 0x0E
    cmp edx, 0xE6AE8D7A
    je ok243
    mov eax, edx
    mov dx, 243
    jmp fail
ok243:
    ; case 244: lea ebx, [eax+eax*1-34]
    mov eax, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x00, 0xDE
    cmp ebx, 0x0001FFDC
    je ok244
    mov eax, ebx
    mov dx, 244
    jmp fail
ok244:
    ; case 245: lea esp, [ecx+eax*1+86]
    mov ecx, 0x80000000
    mov eax, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x64, 0x01, 0x56
    cmp esp, 0x80010055
    je ok245
    mov eax, esp
    mov dx, 245
    jmp fail
ok245:
    ; case 246: lea ebp, [edx+eax*1+28]
    mov edx, 0x886A29EF
    mov eax, 0x3D2100CC
    db 0x66, 0x67, 0x8D, 0x6C, 0x02, 0x1C
    cmp ebp, 0xC58B2AD7
    je ok246
    mov eax, ebp
    mov dx, 246
    jmp fail
ok246:
    ; case 247: lea esi, [ebx+eax*1+93]
    mov ebx, 0xFFFFFFFF
    mov eax, 0xE7AF024F
    db 0x66, 0x67, 0x8D, 0x74, 0x03, 0x5D
    cmp esi, 0xE7AF02AB
    je ok247
    mov eax, esi
    mov dx, 247
    jmp fail
ok247:
    ; case 248: lea edi, [esp+eax*1-112]
    mov esp, 0x6AF94203
    mov eax, 0x80387CA3
    db 0x66, 0x67, 0x8D, 0x7C, 0x04, 0x90
    cmp edi, 0xEB31BE36
    je ok248
    mov eax, edi
    mov dx, 248
    jmp fail
ok248:
    ; case 249: lea eax, [ebp+eax*1-54]
    mov ebp, 0x9312B701
    mov eax, 0xD158DCF1
    db 0x66, 0x67, 0x8D, 0x44, 0x05, 0xCA
    cmp eax, 0x646B93BC
    je ok249
    mov dx, 249
    jmp fail
ok249:
    ; case 250: lea ecx, [esi+eax*1-57]
    mov esi, 0xAB47B5F7
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x4C, 0x06, 0xC7
    cmp ecx, 0xAB47B5BF
    je ok250
    mov eax, ecx
    mov dx, 250
    jmp fail
ok250:
    ; case 251: lea edx, [edi+eax*1-97]
    mov edi, 0x14D807F0
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x54, 0x07, 0x9F
    cmp edx, 0x14D8078E
    je ok251
    mov eax, edx
    mov dx, 251
    jmp fail
ok251:
    ; case 252: lea ebx, [eax+ecx*1+64]
    mov eax, 0xFFFFFFFF
    mov ecx, 0x04BCCC70
    db 0x66, 0x67, 0x8D, 0x5C, 0x08, 0x40
    cmp ebx, 0x04BCCCAF
    je ok252
    mov eax, ebx
    mov dx, 252
    jmp fail
ok252:
    ; case 253: lea esp, [ecx+ecx*1+112]
    mov ecx, 0x4556A1B3
    db 0x66, 0x67, 0x8D, 0x64, 0x09, 0x70
    cmp esp, 0x8AAD43D6
    je ok253
    mov eax, esp
    mov dx, 253
    jmp fail
ok253:
    ; case 254: lea ebp, [edx+ecx*1-68]
    mov edx, 0x80000000
    mov ecx, 0x91B766A2
    db 0x66, 0x67, 0x8D, 0x6C, 0x0A, 0xBC
    cmp ebp, 0x11B7665E
    je ok254
    mov eax, ebp
    mov dx, 254
    jmp fail
ok254:
    ; case 255: lea esi, [ebx+ecx*1+101]
    mov ebx, 0x73388978
    mov ecx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x74, 0x0B, 0x65
    cmp esi, 0x733909DD
    je ok255
    mov eax, esi
    mov dx, 255
    jmp fail
ok255:
    ; case 256: lea edi, [esp+ecx*1-102]
    mov esp, 0xD9989906
    mov ecx, 0x78244E82
    db 0x66, 0x67, 0x8D, 0x7C, 0x0C, 0x9A
    cmp edi, 0x51BCE722
    je ok256
    mov eax, edi
    mov dx, 256
    jmp fail
ok256:
    ; case 257: lea eax, [ebp+ecx*1-82]
    mov ebp, 0x1517FCA9
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x44, 0x0D, 0xAE
    cmp eax, 0x1518FC57
    je ok257
    mov dx, 257
    jmp fail
ok257:
    ; case 258: lea ecx, [esi+ecx*1+39]
    mov esi, 0xEBA02EBD
    mov ecx, 0xFAF739C3
    db 0x66, 0x67, 0x8D, 0x4C, 0x0E, 0x27
    cmp ecx, 0xE69768A7
    je ok258
    mov eax, ecx
    mov dx, 258
    jmp fail
ok258:
    ; case 259: lea edx, [edi+ecx*1-39]
    mov edi, 0x6A34803E
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x54, 0x0F, 0xD9
    cmp edx, 0x6A358017
    je ok259
    mov eax, edx
    mov dx, 259
    jmp fail
ok259:
    ; case 260: lea ebx, [eax+edx*1+109]
    mov eax, 0x00010000
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x10, 0x6D
    cmp ebx, 0x0001006C
    je ok260
    mov eax, ebx
    mov dx, 260
    jmp fail
ok260:
    ; case 261: lea esp, [ecx+edx*1+100]
    mov ecx, 0x4C1A8C33
    mov edx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x64, 0x11, 0x64
    cmp esp, 0xCC1A8C97
    je ok261
    mov eax, esp
    mov dx, 261
    jmp fail
ok261:
    ; case 262: lea ebp, [edx+edx*1+30]
    mov edx, 0xDA834AAE
    db 0x66, 0x67, 0x8D, 0x6C, 0x12, 0x1E
    cmp ebp, 0xB506957A
    je ok262
    mov eax, ebp
    mov dx, 262
    jmp fail
ok262:
    ; case 263: lea esi, [ebx+edx*1+34]
    mov ebx, 0x24056E92
    mov edx, 0x50930677
    db 0x66, 0x67, 0x8D, 0x74, 0x13, 0x22
    cmp esi, 0x7498752B
    je ok263
    mov eax, esi
    mov dx, 263
    jmp fail
ok263:
    ; case 264: lea edi, [esp+edx*1-124]
    mov esp, 0xFE5A117B
    mov edx, 0x216050BF
    db 0x66, 0x67, 0x8D, 0x7C, 0x14, 0x84
    cmp edi, 0x1FBA61BE
    je ok264
    mov eax, edi
    mov dx, 264
    jmp fail
ok264:
    ; case 265: lea eax, [ebp+edx*1+98]
    mov ebp, 0x2BA9779F
    mov edx, 0x2C39BA5B
    db 0x66, 0x67, 0x8D, 0x44, 0x15, 0x62
    cmp eax, 0x57E3325C
    je ok265
    mov dx, 265
    jmp fail
ok265:
    ; case 266: lea ecx, [esi+edx*1+20]
    mov esi, 0x9F18F21E
    mov edx, 0xA3D57BAF
    db 0x66, 0x67, 0x8D, 0x4C, 0x16, 0x14
    cmp ecx, 0x42EE6DE1
    je ok266
    mov eax, ecx
    mov dx, 266
    jmp fail
ok266:
    ; case 267: lea edx, [edi+edx*1+119]
    mov edi, 0xCC8D25DE
    mov edx, 0xB9012044
    db 0x66, 0x67, 0x8D, 0x54, 0x17, 0x77
    cmp edx, 0x858E4699
    je ok267
    mov eax, edx
    mov dx, 267
    jmp fail
ok267:
    ; case 268: lea ebx, [eax+ebx*1-92]
    mov eax, 0xA5C4D0EC
    mov ebx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x18, 0xA4
    cmp ebx, 0xA5C5D08F
    je ok268
    mov eax, ebx
    mov dx, 268
    jmp fail
ok268:
    ; case 269: lea esp, [ecx+ebx*1-69]
    mov ecx, 0xFFFFFFFF
    mov ebx, 0x2A7533E0
    db 0x66, 0x67, 0x8D, 0x64, 0x19, 0xBB
    cmp esp, 0x2A75339A
    je ok269
    mov eax, esp
    mov dx, 269
    jmp fail
ok269:
    ; case 270: lea ebp, [edx+ebx*1+68]
    mov edx, 0x7835648B
    mov ebx, 0x0C067779
    db 0x66, 0x67, 0x8D, 0x6C, 0x1A, 0x44
    cmp ebp, 0x843BDC48
    je ok270
    mov eax, ebp
    mov dx, 270
    jmp fail
ok270:
    ; case 271: lea esi, [ebx+ebx*1+7]
    mov ebx, 0xFE318D6C
    db 0x66, 0x67, 0x8D, 0x74, 0x1B, 0x07
    cmp esi, 0xFC631ADF
    je ok271
    mov eax, esi
    mov dx, 271
    jmp fail
ok271:
    ; case 272: lea edi, [esp+ebx*1-118]
    mov esp, 0x00007FFF
    mov ebx, 0x90B0B5B6
    db 0x66, 0x67, 0x8D, 0x7C, 0x1C, 0x8A
    cmp edi, 0x90B1353F
    je ok272
    mov eax, edi
    mov dx, 272
    jmp fail
ok272:
    ; case 273: lea eax, [ebp+ebx*1+61]
    mov ebp, 0x6598EB36
    mov ebx, 0xB3FBACBC
    db 0x66, 0x67, 0x8D, 0x44, 0x1D, 0x3D
    cmp eax, 0x1994982F
    je ok273
    mov dx, 273
    jmp fail
ok273:
    ; case 274: lea ecx, [esi+ebx*1-51]
    mov esi, 0x2FDE918D
    mov ebx, 0xC67F5042
    db 0x66, 0x67, 0x8D, 0x4C, 0x1E, 0xCD
    cmp ecx, 0xF65DE19C
    je ok274
    mov eax, ecx
    mov dx, 274
    jmp fail
ok274:
    ; case 275: lea edx, [edi+ebx*1+119]
    mov edi, 0xC6F1CF0E
    mov ebx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x54, 0x1F, 0x77
    cmp edx, 0xC6F24F85
    je ok275
    mov eax, edx
    mov dx, 275
    jmp fail
ok275:
    ; case 276: lea ebx, [eax+none*1+99]
    mov eax, 0x7CECF88B
    db 0x66, 0x67, 0x8D, 0x5C, 0x20, 0x63
    cmp ebx, 0x7CECF8EE
    je ok276
    mov eax, ebx
    mov dx, 276
    jmp fail
ok276:
    ; case 277: lea esp, [ecx+none*1-34]
    mov ecx, 0x763D1F01
    db 0x66, 0x67, 0x8D, 0x64, 0x21, 0xDE
    cmp esp, 0x763D1EDF
    je ok277
    mov eax, esp
    mov dx, 277
    jmp fail
ok277:
    ; case 278: lea ebp, [edx+none*1-65]
    mov edx, 0xED7CB9AF
    db 0x66, 0x67, 0x8D, 0x6C, 0x22, 0xBF
    cmp ebp, 0xED7CB96E
    je ok278
    mov eax, ebp
    mov dx, 278
    jmp fail
ok278:
    ; case 279: lea esi, [ebx+none*1+47]
    mov ebx, 0x811FBDAD
    db 0x66, 0x67, 0x8D, 0x74, 0x23, 0x2F
    cmp esi, 0x811FBDDC
    je ok279
    mov eax, esi
    mov dx, 279
    jmp fail
ok279:
    ; case 280: lea edi, [esp+none*1-9]
    mov esp, 0xB48122E6
    db 0x66, 0x67, 0x8D, 0x7C, 0x24, 0xF7
    cmp edi, 0xB48122DD
    je ok280
    mov eax, edi
    mov dx, 280
    jmp fail
ok280:
    ; case 281: lea eax, [ebp+none*1+37]
    mov ebp, 0x00010000
    db 0x66, 0x67, 0x8D, 0x44, 0x25, 0x25
    cmp eax, 0x00010025
    je ok281
    mov dx, 281
    jmp fail
ok281:
    ; case 282: lea ecx, [esi+none*1+17]
    mov esi, 0x6663202A
    db 0x66, 0x67, 0x8D, 0x4C, 0x26, 0x11
    cmp ecx, 0x6663203B
    je ok282
    mov eax, ecx
    mov dx, 282
    jmp fail
ok282:
    ; case 283: lea edx, [edi+none*1-61]
    mov edi, 0x3928DE34
    db 0x66, 0x67, 0x8D, 0x54, 0x27, 0xC3
    cmp edx, 0x3928DDF7
    je ok283
    mov eax, edx
    mov dx, 283
    jmp fail
ok283:
    ; case 284: lea ebx, [eax+ebp*1-41]
    mov eax, 0xAB44A821
    mov ebp, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x28, 0xD7
    cmp ebx, 0xAB4527F7
    je ok284
    mov eax, ebx
    mov dx, 284
    jmp fail
ok284:
    ; case 285: lea esp, [ecx+ebp*1+20]
    mov ecx, 0x03A4A33B
    mov ebp, 0xD6B854CA
    db 0x66, 0x67, 0x8D, 0x64, 0x29, 0x14
    cmp esp, 0xDA5CF819
    je ok285
    mov eax, esp
    mov dx, 285
    jmp fail
ok285:
    ; case 286: lea ebp, [edx+ebp*1-35]
    mov edx, 0x43AD2C5A
    mov ebp, 0x82ED7DE5
    db 0x66, 0x67, 0x8D, 0x6C, 0x2A, 0xDD
    cmp ebp, 0xC69AAA1C
    je ok286
    mov eax, ebp
    mov dx, 286
    jmp fail
ok286:
    ; case 287: lea esi, [ebx+ebp*1-54]
    mov ebx, 0xDDC8D316
    mov ebp, 0xBD90DC81
    db 0x66, 0x67, 0x8D, 0x74, 0x2B, 0xCA
    cmp esi, 0x9B59AF61
    je ok287
    mov eax, esi
    mov dx, 287
    jmp fail
ok287:
    ; case 288: lea edi, [esp+ebp*1+107]
    mov esp, 0x2D2A9D7E
    mov ebp, 0xD308EC07
    db 0x66, 0x67, 0x8D, 0x7C, 0x2C, 0x6B
    cmp edi, 0x003389F0
    je ok288
    mov eax, edi
    mov dx, 288
    jmp fail
ok288:
    ; case 289: lea eax, [ebp+ebp*1-55]
    mov ebp, 0x436E8AAD
    db 0x66, 0x67, 0x8D, 0x44, 0x2D, 0xC9
    cmp eax, 0x86DD1523
    je ok289
    mov dx, 289
    jmp fail
ok289:
    ; case 290: lea ecx, [esi+ebp*1-43]
    mov esi, 0x228A6B19
    mov ebp, 0x5F684DC3
    db 0x66, 0x67, 0x8D, 0x4C, 0x2E, 0xD5
    cmp ecx, 0x81F2B8B1
    je ok290
    mov eax, ecx
    mov dx, 290
    jmp fail
ok290:
    ; case 291: lea edx, [edi+ebp*1+92]
    mov edi, 0xD753C460
    mov ebp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x54, 0x2F, 0x5C
    cmp edx, 0xD753C4BB
    je ok291
    mov eax, edx
    mov dx, 291
    jmp fail
ok291:
    ; case 292: lea ebx, [eax+esi*1-74]
    mov eax, 0x3FD36059
    mov esi, 0x0A0EA497
    db 0x66, 0x67, 0x8D, 0x5C, 0x30, 0xB6
    cmp ebx, 0x49E204A6
    je ok292
    mov eax, ebx
    mov dx, 292
    jmp fail
ok292:
    ; case 293: lea esp, [ecx+esi*1+43]
    mov ecx, 0xF50A25D0
    mov esi, 0x19EF031B
    db 0x66, 0x67, 0x8D, 0x64, 0x31, 0x2B
    cmp esp, 0x0EF92916
    je ok293
    mov eax, esp
    mov dx, 293
    jmp fail
ok293:
    ; case 294: lea ebp, [edx+esi*1+85]
    mov edx, 0x4E008C21
    mov esi, 0x9F87B40D
    db 0x66, 0x67, 0x8D, 0x6C, 0x32, 0x55
    cmp ebp, 0xED884083
    je ok294
    mov eax, ebp
    mov dx, 294
    jmp fail
ok294:
    ; case 295: lea esi, [ebx+esi*1+2]
    mov ebx, 0x8B703AE3
    mov esi, 0x00000000
    db 0x66, 0x67, 0x8D, 0x74, 0x33, 0x02
    cmp esi, 0x8B703AE5
    je ok295
    mov eax, esi
    mov dx, 295
    jmp fail
ok295:
    ; case 296: lea edi, [esp+esi*1+102]
    mov esp, 0xCB586274
    mov esi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x7C, 0x34, 0x66
    cmp edi, 0x4B5862DA
    je ok296
    mov eax, edi
    mov dx, 296
    jmp fail
ok296:
    ; case 297: lea eax, [ebp+esi*1-115]
    mov ebp, 0x85F00953
    mov esi, 0xBF1ACE71
    db 0x66, 0x67, 0x8D, 0x44, 0x35, 0x8D
    cmp eax, 0x450AD751
    je ok297
    mov dx, 297
    jmp fail
ok297:
    ; case 298: lea ecx, [esi+esi*1-67]
    mov esi, 0x625D4789
    db 0x66, 0x67, 0x8D, 0x4C, 0x36, 0xBD
    cmp ecx, 0xC4BA8ECF
    je ok298
    mov eax, ecx
    mov dx, 298
    jmp fail
ok298:
    ; case 299: lea edx, [edi+esi*1-108]
    mov edi, 0x853F16AC
    mov esi, 0xE225B94A
    db 0x66, 0x67, 0x8D, 0x54, 0x37, 0x94
    cmp edx, 0x6764CF8A
    je ok299
    mov eax, edx
    mov dx, 299
    jmp fail
ok299:
    ; case 300: lea ebx, [eax+edi*1+74]
    mov eax, 0x35BDAEB4
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x5C, 0x38, 0x4A
    cmp ebx, 0xB5BDAEFE
    je ok300
    mov eax, ebx
    mov dx, 300
    jmp fail
ok300:
    ; case 301: lea esp, [ecx+edi*1+20]
    mov ecx, 0x0A37EA4E
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x64, 0x39, 0x14
    cmp esp, 0x8A37EA62
    je ok301
    mov eax, esp
    mov dx, 301
    jmp fail
ok301:
    ; case 302: lea ebp, [edx+edi*1-53]
    mov edx, 0xDD7C7CBD
    mov edi, 0xC1CEFE49
    db 0x66, 0x67, 0x8D, 0x6C, 0x3A, 0xCB
    cmp ebp, 0x9F4B7AD1
    je ok302
    mov eax, ebp
    mov dx, 302
    jmp fail
ok302:
    ; case 303: lea esi, [ebx+edi*1-37]
    mov ebx, 0x357D514A
    mov edi, 0x32D1D997
    db 0x66, 0x67, 0x8D, 0x74, 0x3B, 0xDB
    cmp esi, 0x684F2ABC
    je ok303
    mov eax, esi
    mov dx, 303
    jmp fail
ok303:
    ; case 304: lea edi, [esp+edi*1-1]
    mov esp, 0xAE0819F9
    mov edi, 0x1AF591C8
    db 0x66, 0x67, 0x8D, 0x7C, 0x3C, 0xFF
    cmp edi, 0xC8FDABC0
    je ok304
    mov eax, edi
    mov dx, 304
    jmp fail
ok304:
    ; case 305: lea eax, [ebp+edi*1-110]
    mov ebp, 0xD96319C5
    mov edi, 0x5E3A4811
    db 0x66, 0x67, 0x8D, 0x44, 0x3D, 0x92
    cmp eax, 0x379D6168
    je ok305
    mov dx, 305
    jmp fail
ok305:
    ; case 306: lea ecx, [esi+edi*1+55]
    mov esi, 0x007BFE35
    mov edi, 0x535ADE8B
    db 0x66, 0x67, 0x8D, 0x4C, 0x3E, 0x37
    cmp ecx, 0x53D6DCF7
    je ok306
    mov eax, ecx
    mov dx, 306
    jmp fail
ok306:
    ; case 307: lea edx, [edi+edi*1-36]
    mov edi, 0xE66F84C5
    db 0x66, 0x67, 0x8D, 0x54, 0x3F, 0xDC
    cmp edx, 0xCCDF0966
    je ok307
    mov eax, edx
    mov dx, 307
    jmp fail
ok307:
    ; case 308: lea ebx, [eax+eax*2-22]
    mov eax, 0x80000000
    db 0x66, 0x67, 0x8D, 0x5C, 0x40, 0xEA
    cmp ebx, 0x7FFFFFEA
    je ok308
    mov eax, ebx
    mov dx, 308
    jmp fail
ok308:
    ; case 309: lea esp, [ecx+eax*2+115]
    mov ecx, 0x00000000
    mov eax, 0x46812E49
    db 0x66, 0x67, 0x8D, 0x64, 0x41, 0x73
    cmp esp, 0x8D025D05
    je ok309
    mov eax, esp
    mov dx, 309
    jmp fail
ok309:
    ; case 310: lea ebp, [edx+eax*2+94]
    mov edx, 0xDF84DC56
    mov eax, 0xD25F3DB6
    db 0x66, 0x67, 0x8D, 0x6C, 0x42, 0x5E
    cmp ebp, 0x84435820
    je ok310
    mov eax, ebp
    mov dx, 310
    jmp fail
ok310:
    ; case 311: lea esi, [ebx+eax*2-8]
    mov ebx, 0x046143A9
    mov eax, 0x6921E827
    db 0x66, 0x67, 0x8D, 0x74, 0x43, 0xF8
    cmp esi, 0xD6A513EF
    je ok311
    mov eax, esi
    mov dx, 311
    jmp fail
ok311:
    ; case 312: lea edi, [esp+eax*2+53]
    mov esp, 0xD4DAB977
    mov eax, 0x5658192A
    db 0x66, 0x67, 0x8D, 0x7C, 0x44, 0x35
    cmp edi, 0x818AEC00
    je ok312
    mov eax, edi
    mov dx, 312
    jmp fail
ok312:
    ; case 313: lea eax, [ebp+eax*2+89]
    mov ebp, 0xEDE6917C
    mov eax, 0x9C7C10B7
    db 0x66, 0x67, 0x8D, 0x44, 0x45, 0x59
    cmp eax, 0x26DEB343
    je ok313
    mov dx, 313
    jmp fail
ok313:
    ; case 314: lea ecx, [esi+eax*2-81]
    mov esi, 0x694C0605
    mov eax, 0x0C5D34BC
    db 0x66, 0x67, 0x8D, 0x4C, 0x46, 0xAF
    cmp ecx, 0x82066F2C
    je ok314
    mov eax, ecx
    mov dx, 314
    jmp fail
ok314:
    ; case 315: lea edx, [edi+eax*2+35]
    mov edi, 0x00010000
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x54, 0x47, 0x23
    cmp edx, 0x00010025
    je ok315
    mov eax, edx
    mov dx, 315
    jmp fail
ok315:
    ; case 316: lea ebx, [eax+ecx*2+101]
    mov eax, 0x7FFFFFFF
    mov ecx, 0x026432E2
    db 0x66, 0x67, 0x8D, 0x5C, 0x48, 0x65
    cmp ebx, 0x84C86628
    je ok316
    mov eax, ebx
    mov dx, 316
    jmp fail
ok316:
    ; case 317: lea esp, [ecx+ecx*2-97]
    mov ecx, 0x81C2F2CF
    db 0x66, 0x67, 0x8D, 0x64, 0x49, 0x9F
    cmp esp, 0x8548D80C
    je ok317
    mov eax, esp
    mov dx, 317
    jmp fail
ok317:
    ; case 318: lea ebp, [edx+ecx*2+20]
    mov edx, 0x16E4A69A
    mov ecx, 0x51C02A64
    db 0x66, 0x67, 0x8D, 0x6C, 0x4A, 0x14
    cmp ebp, 0xBA64FB76
    je ok318
    mov eax, ebp
    mov dx, 318
    jmp fail
ok318:
    ; case 319: lea esi, [ebx+ecx*2+67]
    mov ebx, 0x00010000
    mov ecx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x74, 0x4B, 0x43
    cmp esi, 0x00030041
    je ok319
    mov eax, esi
    mov dx, 319
    jmp fail
ok319:
    ; case 320: lea edi, [esp+ecx*2+85]
    mov esp, 0x9058CC44
    mov ecx, 0xAC0080FE
    db 0x66, 0x67, 0x8D, 0x7C, 0x4C, 0x55
    cmp edi, 0xE859CE95
    je ok320
    mov eax, edi
    mov dx, 320
    jmp fail
ok320:
    ; case 321: lea eax, [ebp+ecx*2-28]
    mov ebp, 0x675435C7
    mov ecx, 0xF834BDCD
    db 0x66, 0x67, 0x8D, 0x44, 0x4D, 0xE4
    cmp eax, 0x57BDB145
    je ok321
    mov dx, 321
    jmp fail
ok321:
    ; case 322: lea ecx, [esi+ecx*2+24]
    mov esi, 0x00000000
    mov ecx, 0xAF2D4BBD
    db 0x66, 0x67, 0x8D, 0x4C, 0x4E, 0x18
    cmp ecx, 0x5E5A9792
    je ok322
    mov eax, ecx
    mov dx, 322
    jmp fail
ok322:
    ; case 323: lea edx, [edi+ecx*2+103]
    mov edi, 0xFFFF0000
    mov ecx, 0x00000000
    db 0x66, 0x67, 0x8D, 0x54, 0x4F, 0x67
    cmp edx, 0xFFFF0067
    je ok323
    mov eax, edx
    mov dx, 323
    jmp fail
ok323:
    ; case 324: lea ebx, [eax+edx*2+88]
    mov eax, 0xE8A86E24
    mov edx, 0xBF22FC10
    db 0x66, 0x67, 0x8D, 0x5C, 0x50, 0x58
    cmp ebx, 0x66EE669C
    je ok324
    mov eax, ebx
    mov dx, 324
    jmp fail
ok324:
    ; case 325: lea esp, [ecx+edx*2+34]
    mov ecx, 0x8C2D5321
    mov edx, 0xA7463F06
    db 0x66, 0x67, 0x8D, 0x64, 0x51, 0x22
    cmp esp, 0xDAB9D14F
    je ok325
    mov eax, esp
    mov dx, 325
    jmp fail
ok325:
    ; case 326: lea ebp, [edx+edx*2+5]
    mov edx, 0xA9227311
    db 0x66, 0x67, 0x8D, 0x6C, 0x52, 0x05
    cmp ebp, 0xFB675938
    je ok326
    mov eax, ebp
    mov dx, 326
    jmp fail
ok326:
    ; case 327: lea esi, [ebx+edx*2-113]
    mov ebx, 0x164D45C1
    mov edx, 0xD8BFEF50
    db 0x66, 0x67, 0x8D, 0x74, 0x53, 0x8F
    cmp esi, 0xC7CD23F0
    je ok327
    mov eax, esi
    mov dx, 327
    jmp fail
ok327:
    ; case 328: lea edi, [esp+edx*2-119]
    mov esp, 0x00007FFF
    mov edx, 0xBA45069B
    db 0x66, 0x67, 0x8D, 0x7C, 0x54, 0x89
    cmp edi, 0x748A8CBE
    je ok328
    mov eax, edi
    mov dx, 328
    jmp fail
ok328:
    ; case 329: lea eax, [ebp+edx*2-3]
    mov ebp, 0x4787008D
    mov edx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x44, 0x55, 0xFD
    cmp eax, 0x47880088
    je ok329
    mov dx, 329
    jmp fail
ok329:
    ; case 330: lea ecx, [esi+edx*2+55]
    mov esi, 0x72AFCC7B
    mov edx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x4C, 0x56, 0x37
    cmp ecx, 0x72B0CCB0
    je ok330
    mov eax, ecx
    mov dx, 330
    jmp fail
ok330:
    ; case 331: lea edx, [edi+edx*2+85]
    mov edi, 0xD37DC21A
    mov edx, 0xE5232538
    db 0x66, 0x67, 0x8D, 0x54, 0x57, 0x55
    cmp edx, 0x9DC40CDF
    je ok331
    mov eax, edx
    mov dx, 331
    jmp fail
ok331:
    ; case 332: lea ebx, [eax+ebx*2-10]
    mov eax, 0xB762B9DE
    mov ebx, 0x93EAF49E
    db 0x66, 0x67, 0x8D, 0x5C, 0x58, 0xF6
    cmp ebx, 0xDF38A310
    je ok332
    mov eax, ebx
    mov dx, 332
    jmp fail
ok332:
    ; case 333: lea esp, [ecx+ebx*2-99]
    mov ecx, 0x6F123976
    mov ebx, 0xD66AD3CE
    db 0x66, 0x67, 0x8D, 0x64, 0x59, 0x9D
    cmp esp, 0x1BE7E0AF
    je ok333
    mov eax, esp
    mov dx, 333
    jmp fail
ok333:
    ; case 334: lea ebp, [edx+ebx*2-21]
    mov edx, 0x443AC147
    mov ebx, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x6C, 0x5A, 0xEB
    cmp ebp, 0x4438C132
    je ok334
    mov eax, ebp
    mov dx, 334
    jmp fail
ok334:
    ; case 335: lea esi, [ebx+ebx*2+0]
    mov ebx, 0x8BF6A829
    db 0x66, 0x67, 0x8D, 0x74, 0x5B, 0x00
    cmp esi, 0xA3E3F87B
    je ok335
    mov eax, esi
    mov dx, 335
    jmp fail
ok335:
    ; case 336: lea edi, [esp+ebx*2-104]
    mov esp, 0x2EBEE1CE
    mov ebx, 0xA355B01D
    db 0x66, 0x67, 0x8D, 0x7C, 0x5C, 0x98
    cmp edi, 0x756A41A0
    je ok336
    mov eax, edi
    mov dx, 336
    jmp fail
ok336:
    ; case 337: lea eax, [ebp+ebx*2-46]
    mov ebp, 0xCEF5DC51
    mov ebx, 0x8423CA7C
    db 0x66, 0x67, 0x8D, 0x44, 0x5D, 0xD2
    cmp eax, 0xD73D711B
    je ok337
    mov dx, 337
    jmp fail
ok337:
    ; case 338: lea ecx, [esi+ebx*2+49]
    mov esi, 0x00000001
    mov ebx, 0x82D8D4F4
    db 0x66, 0x67, 0x8D, 0x4C, 0x5E, 0x31
    cmp ecx, 0x05B1AA1A
    je ok338
    mov eax, ecx
    mov dx, 338
    jmp fail
ok338:
    ; case 339: lea edx, [edi+ebx*2+47]
    mov edi, 0xFFD287DD
    mov ebx, 0x3ABF8525
    db 0x66, 0x67, 0x8D, 0x54, 0x5F, 0x2F
    cmp edx, 0x75519256
    je ok339
    mov eax, edx
    mov dx, 339
    jmp fail
ok339:
    ; case 340: lea ebx, [eax+ebp*2+27]
    mov eax, 0x94B5AC7B
    mov ebp, 0x80053755
    db 0x66, 0x67, 0x8D, 0x5C, 0x68, 0x1B
    cmp ebx, 0x94C01B40
    je ok340
    mov eax, ebx
    mov dx, 340
    jmp fail
ok340:
    ; case 341: lea esp, [ecx+ebp*2+60]
    mov ecx, 0x2288E029
    mov ebp, 0xBDF45C26
    db 0x66, 0x67, 0x8D, 0x64, 0x69, 0x3C
    cmp esp, 0x9E7198B1
    je ok341
    mov eax, esp
    mov dx, 341
    jmp fail
ok341:
    ; case 342: lea ebp, [edx+ebp*2-19]
    mov edx, 0xEBB8B929
    mov ebp, 0xA95ABFC9
    db 0x66, 0x67, 0x8D, 0x6C, 0x6A, 0xED
    cmp ebp, 0x3E6E38A8
    je ok342
    mov eax, ebp
    mov dx, 342
    jmp fail
ok342:
    ; case 343: lea esi, [ebx+ebp*2+29]
    mov ebx, 0x905B8711
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x74, 0x6B, 0x1D
    cmp esi, 0x905B872C
    je ok343
    mov eax, esi
    mov dx, 343
    jmp fail
ok343:
    ; case 344: lea edi, [esp+ebp*2-9]
    mov esp, 0x584237C0
    mov ebp, 0x54E33EAE
    db 0x66, 0x67, 0x8D, 0x7C, 0x6C, 0xF7
    cmp edi, 0x0208B513
    je ok344
    mov eax, edi
    mov dx, 344
    jmp fail
ok344:
    ; case 345: lea eax, [ebp+ebp*2+50]
    mov ebp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x44, 0x6D, 0x32
    cmp eax, 0x0000002F
    je ok345
    mov dx, 345
    jmp fail
ok345:
    ; case 346: lea ecx, [esi+ebp*2-98]
    mov esi, 0xCD0E88EE
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x4C, 0x6E, 0x9E
    cmp ecx, 0xCD0F888C
    je ok346
    mov eax, ecx
    mov dx, 346
    jmp fail
ok346:
    ; case 347: lea edx, [edi+ebp*2+115]
    mov edi, 0x09ED8EDA
    mov ebp, 0x50EB6FA7
    db 0x66, 0x67, 0x8D, 0x54, 0x6F, 0x73
    cmp edx, 0xABC46E9B
    je ok347
    mov eax, edx
    mov dx, 347
    jmp fail
ok347:
    ; case 348: lea ebx, [eax+esi*2+123]
    mov eax, 0xFFFFFFFF
    mov esi, 0x96882FB4
    db 0x66, 0x67, 0x8D, 0x5C, 0x70, 0x7B
    cmp ebx, 0x2D105FE2
    je ok348
    mov eax, ebx
    mov dx, 348
    jmp fail
ok348:
    ; case 349: lea esp, [ecx+esi*2+83]
    mov ecx, 0x00007FFF
    mov esi, 0x4EADFCFF
    db 0x66, 0x67, 0x8D, 0x64, 0x71, 0x53
    cmp esp, 0x9D5C7A50
    je ok349
    mov eax, esp
    mov dx, 349
    jmp fail
ok349:
    ; case 350: lea ebp, [edx+esi*2-73]
    mov edx, 0xDCBE33C3
    mov esi, 0x9C6D5C5A
    db 0x66, 0x67, 0x8D, 0x6C, 0x72, 0xB7
    cmp ebp, 0x1598EC2E
    je ok350
    mov eax, ebp
    mov dx, 350
    jmp fail
ok350:
    ; case 351: lea esi, [ebx+esi*2+50]
    mov ebx, 0xC63E2695
    mov esi, 0x4B21308F
    db 0x66, 0x67, 0x8D, 0x74, 0x73, 0x32
    cmp esi, 0x5C8087E5
    je ok351
    mov eax, esi
    mov dx, 351
    jmp fail
ok351:
    ; case 352: lea edi, [esp+esi*2-10]
    mov esp, 0x154CB272
    mov esi, 0x259799DF
    db 0x66, 0x67, 0x8D, 0x7C, 0x74, 0xF6
    cmp edi, 0x607BE626
    je ok352
    mov eax, edi
    mov dx, 352
    jmp fail
ok352:
    ; case 353: lea eax, [ebp+esi*2+24]
    mov ebp, 0xC2DEA1E0
    mov esi, 0xE37C24B7
    db 0x66, 0x67, 0x8D, 0x44, 0x75, 0x18
    cmp eax, 0x89D6EB66
    je ok353
    mov dx, 353
    jmp fail
ok353:
    ; case 354: lea ecx, [esi+esi*2+15]
    mov esi, 0x69B5D10F
    db 0x66, 0x67, 0x8D, 0x4C, 0x76, 0x0F
    cmp ecx, 0x3D21733C
    je ok354
    mov eax, ecx
    mov dx, 354
    jmp fail
ok354:
    ; case 355: lea edx, [edi+esi*2+6]
    mov edi, 0x04234DDF
    mov esi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x54, 0x77, 0x06
    cmp edx, 0x04234DE3
    je ok355
    mov eax, edx
    mov dx, 355
    jmp fail
ok355:
    ; case 356: lea ebx, [eax+edi*2-99]
    mov eax, 0xC44041F6
    mov edi, 0xB7BB5DE3
    db 0x66, 0x67, 0x8D, 0x5C, 0x78, 0x9D
    cmp ebx, 0x33B6FD59
    je ok356
    mov eax, ebx
    mov dx, 356
    jmp fail
ok356:
    ; case 357: lea esp, [ecx+edi*2-106]
    mov ecx, 0x25DCAF30
    mov edi, 0x47B05867
    db 0x66, 0x67, 0x8D, 0x64, 0x79, 0x96
    cmp esp, 0xB53D5F94
    je ok357
    mov eax, esp
    mov dx, 357
    jmp fail
ok357:
    ; case 358: lea ebp, [edx+edi*2+18]
    mov edx, 0xE049E6D9
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x6C, 0x7A, 0x12
    cmp ebp, 0xE049E6E9
    je ok358
    mov eax, ebp
    mov dx, 358
    jmp fail
ok358:
    ; case 359: lea esi, [ebx+edi*2+104]
    mov ebx, 0xFFFFFFFF
    mov edi, 0x04327535
    db 0x66, 0x67, 0x8D, 0x74, 0x7B, 0x68
    cmp esi, 0x0864EAD1
    je ok359
    mov eax, esi
    mov dx, 359
    jmp fail
ok359:
    ; case 360: lea edi, [esp+edi*2-109]
    mov esp, 0x57168089
    mov edi, 0x36DB931A
    db 0x66, 0x67, 0x8D, 0x7C, 0x7C, 0x93
    cmp edi, 0xC4CDA650
    je ok360
    mov eax, edi
    mov dx, 360
    jmp fail
ok360:
    ; case 361: lea eax, [ebp+edi*2-102]
    mov ebp, 0xEE4E94DD
    mov edi, 0x497B130C
    db 0x66, 0x67, 0x8D, 0x44, 0x7D, 0x9A
    cmp eax, 0x8144BA8F
    je ok361
    mov dx, 361
    jmp fail
ok361:
    ; case 362: lea ecx, [esi+edi*2-92]
    mov esi, 0x00007FFF
    mov edi, 0x84C7FCCB
    db 0x66, 0x67, 0x8D, 0x4C, 0x7E, 0xA4
    cmp ecx, 0x09907939
    je ok362
    mov eax, ecx
    mov dx, 362
    jmp fail
ok362:
    ; case 363: lea edx, [edi+edi*2-118]
    mov edi, 0xC94A7A03
    db 0x66, 0x67, 0x8D, 0x54, 0x7F, 0x8A
    cmp edx, 0x5BDF6D93
    je ok363
    mov eax, edx
    mov dx, 363
    jmp fail
ok363:
    ; case 364: lea ebx, [eax+eax*4+26]
    mov eax, 0x7C71CBA9
    db 0x66, 0x67, 0x8D, 0x5C, 0x80, 0x1A
    cmp ebx, 0x6E38FA67
    je ok364
    mov eax, ebx
    mov dx, 364
    jmp fail
ok364:
    ; case 365: lea esp, [ecx+eax*4+3]
    mov ecx, 0x7FFFFFFF
    mov eax, 0x46D95CD0
    db 0x66, 0x67, 0x8D, 0x64, 0x81, 0x03
    cmp esp, 0x9B657342
    je ok365
    mov eax, esp
    mov dx, 365
    jmp fail
ok365:
    ; case 366: lea ebp, [edx+eax*4+78]
    mov edx, 0x6FA0F509
    mov eax, 0x8C6719A4
    db 0x66, 0x67, 0x8D, 0x6C, 0x82, 0x4E
    cmp ebp, 0xA13D5BE7
    je ok366
    mov eax, ebp
    mov dx, 366
    jmp fail
ok366:
    ; case 367: lea esi, [ebx+eax*4-107]
    mov ebx, 0x49EC2616
    mov eax, 0xB174CE86
    db 0x66, 0x67, 0x8D, 0x74, 0x83, 0x95
    cmp esi, 0x0FBF5FC3
    je ok367
    mov eax, esi
    mov dx, 367
    jmp fail
ok367:
    ; case 368: lea edi, [esp+eax*4+94]
    mov esp, 0xD82919A5
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x7C, 0x84, 0x5E
    cmp edi, 0xD8291A07
    je ok368
    mov eax, edi
    mov dx, 368
    jmp fail
ok368:
    ; case 369: lea eax, [ebp+eax*4+33]
    mov ebp, 0xCA1297C7
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0x44, 0x85, 0x21
    cmp eax, 0xCA1697E8
    je ok369
    mov dx, 369
    jmp fail
ok369:
    ; case 370: lea ecx, [esi+eax*4+92]
    mov esi, 0x4D2225C4
    mov eax, 0x800020BF
    db 0x66, 0x67, 0x8D, 0x4C, 0x86, 0x5C
    cmp ecx, 0x4D22A91C
    je ok370
    mov eax, ecx
    mov dx, 370
    jmp fail
ok370:
    ; case 371: lea edx, [edi+eax*4+108]
    mov edi, 0x00007FFF
    mov eax, 0x442B6B16
    db 0x66, 0x67, 0x8D, 0x54, 0x87, 0x6C
    cmp edx, 0x10AE2CC3
    je ok371
    mov eax, edx
    mov dx, 371
    jmp fail
ok371:
    ; case 372: lea ebx, [eax+ecx*4-8]
    mov eax, 0x00008000
    mov ecx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x5C, 0x88, 0xF8
    cmp ebx, 0x00027FF8
    je ok372
    mov eax, ebx
    mov dx, 372
    jmp fail
ok372:
    ; case 373: lea esp, [ecx+ecx*4-59]
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x64, 0x89, 0xC5
    cmp esp, 0x0004FFC5
    je ok373
    mov eax, esp
    mov dx, 373
    jmp fail
ok373:
    ; case 374: lea ebp, [edx+ecx*4+100]
    mov edx, 0x38A30E7F
    mov ecx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x6C, 0x8A, 0x64
    cmp ebp, 0x38A50EDF
    je ok374
    mov eax, ebp
    mov dx, 374
    jmp fail
ok374:
    ; case 375: lea esi, [ebx+ecx*4-45]
    mov ebx, 0x0000FFFF
    mov ecx, 0xF3E450C3
    db 0x66, 0x67, 0x8D, 0x74, 0x8B, 0xD3
    cmp esi, 0xCF9242DE
    je ok375
    mov eax, esi
    mov dx, 375
    jmp fail
ok375:
    ; case 376: lea edi, [esp+ecx*4+79]
    mov esp, 0x7FFFFFFF
    mov ecx, 0xA4A93876
    db 0x66, 0x67, 0x8D, 0x7C, 0x8C, 0x4F
    cmp edi, 0x12A4E226
    je ok376
    mov eax, edi
    mov dx, 376
    jmp fail
ok376:
    ; case 377: lea eax, [ebp+ecx*4-123]
    mov ebp, 0xBF64AC0B
    mov ecx, 0xACD61DFA
    db 0x66, 0x67, 0x8D, 0x44, 0x8D, 0x85
    cmp eax, 0x72BD2378
    je ok377
    mov dx, 377
    jmp fail
ok377:
    ; case 378: lea ecx, [esi+ecx*4+68]
    mov esi, 0x1EC9C7F1
    mov ecx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x4C, 0x8E, 0x44
    cmp ecx, 0x1EC9C831
    je ok378
    mov eax, ecx
    mov dx, 378
    jmp fail
ok378:
    ; case 379: lea edx, [edi+ecx*4+29]
    mov edi, 0x969E044A
    mov ecx, 0x386A9739
    db 0x66, 0x67, 0x8D, 0x54, 0x8F, 0x1D
    cmp edx, 0x7848614B
    je ok379
    mov eax, edx
    mov dx, 379
    jmp fail
ok379:
    ; case 380: lea ebx, [eax+edx*4-56]
    mov eax, 0x2D0E74E7
    mov edx, 0x195CF053
    db 0x66, 0x67, 0x8D, 0x5C, 0x90, 0xC8
    cmp ebx, 0x928235FB
    je ok380
    mov eax, ebx
    mov dx, 380
    jmp fail
ok380:
    ; case 381: lea esp, [ecx+edx*4-20]
    mov ecx, 0x9EAD1404
    mov edx, 0xE7DA7A52
    db 0x66, 0x67, 0x8D, 0x64, 0x91, 0xEC
    cmp esp, 0x3E16FD38
    je ok381
    mov eax, esp
    mov dx, 381
    jmp fail
ok381:
    ; case 382: lea ebp, [edx+edx*4+108]
    mov edx, 0xFFC5E39D
    db 0x66, 0x67, 0x8D, 0x6C, 0x92, 0x6C
    cmp ebp, 0xFEDD727D
    je ok382
    mov eax, ebp
    mov dx, 382
    jmp fail
ok382:
    ; case 383: lea esi, [ebx+edx*4-116]
    mov ebx, 0xA8F61FC8
    mov edx, 0xB1A102B0
    db 0x66, 0x67, 0x8D, 0x74, 0x93, 0x8C
    cmp esi, 0x6F7A2A14
    je ok383
    mov eax, esi
    mov dx, 383
    jmp fail
ok383:
    ; case 384: lea edi, [esp+edx*4+42]
    mov esp, 0x6AF1ADC2
    mov edx, 0x0B91615D
    db 0x66, 0x67, 0x8D, 0x7C, 0x94, 0x2A
    cmp edi, 0x99373360
    je ok384
    mov eax, edi
    mov dx, 384
    jmp fail
ok384:
    ; case 385: lea eax, [ebp+edx*4-107]
    mov ebp, 0xC79FC93C
    mov edx, 0x4B7F9A88
    db 0x66, 0x67, 0x8D, 0x44, 0x95, 0x95
    cmp eax, 0xF59E32F1
    je ok385
    mov dx, 385
    jmp fail
ok385:
    ; case 386: lea ecx, [esi+edx*4-4]
    mov esi, 0x00008000
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x4C, 0x96, 0xFC
    cmp ecx, 0x00007FF8
    je ok386
    mov eax, ecx
    mov dx, 386
    jmp fail
ok386:
    ; case 387: lea edx, [edi+edx*4-27]
    mov edi, 0x80000000
    mov edx, 0x8E7C2D4D
    db 0x66, 0x67, 0x8D, 0x54, 0x97, 0xE5
    cmp edx, 0xB9F0B519
    je ok387
    mov eax, edx
    mov dx, 387
    jmp fail
ok387:
    ; case 388: lea ebx, [eax+ebx*4+79]
    mov eax, 0xA5FE88DC
    mov ebx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0x98, 0x4F
    cmp ebx, 0xA6028927
    je ok388
    mov eax, ebx
    mov dx, 388
    jmp fail
ok388:
    ; case 389: lea esp, [ecx+ebx*4+78]
    mov ecx, 0xDD216C52
    mov ebx, 0x00000000
    db 0x66, 0x67, 0x8D, 0x64, 0x99, 0x4E
    cmp esp, 0xDD216CA0
    je ok389
    mov eax, esp
    mov dx, 389
    jmp fail
ok389:
    ; case 390: lea ebp, [edx+ebx*4-60]
    mov edx, 0xAD6C18D0
    mov ebx, 0xE5870B8F
    db 0x66, 0x67, 0x8D, 0x6C, 0x9A, 0xC4
    cmp ebp, 0x438846D0
    je ok390
    mov eax, ebp
    mov dx, 390
    jmp fail
ok390:
    ; case 391: lea esi, [ebx+ebx*4+73]
    mov ebx, 0x71667424
    db 0x66, 0x67, 0x8D, 0x74, 0x9B, 0x49
    cmp esi, 0x370044FD
    je ok391
    mov eax, esi
    mov dx, 391
    jmp fail
ok391:
    ; case 392: lea edi, [esp+ebx*4+31]
    mov esp, 0x1EAEBFF4
    mov ebx, 0x48E996B7
    db 0x66, 0x67, 0x8D, 0x7C, 0x9C, 0x1F
    cmp edi, 0x42551AEF
    je ok392
    mov eax, edi
    mov dx, 392
    jmp fail
ok392:
    ; case 393: lea eax, [ebp+ebx*4+33]
    mov ebp, 0xFFFFFFFF
    mov ebx, 0x5A2DF6BA
    db 0x66, 0x67, 0x8D, 0x44, 0x9D, 0x21
    cmp eax, 0x68B7DB08
    je ok393
    mov dx, 393
    jmp fail
ok393:
    ; case 394: lea ecx, [esi+ebx*4+36]
    mov esi, 0x49BB2536
    mov ebx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x4C, 0x9E, 0x24
    cmp ecx, 0x49BF255A
    je ok394
    mov eax, ecx
    mov dx, 394
    jmp fail
ok394:
    ; case 395: lea edx, [edi+ebx*4+122]
    mov edi, 0xBA3F41E0
    mov ebx, 0x27D05CBC
    db 0x66, 0x67, 0x8D, 0x54, 0x9F, 0x7A
    cmp edx, 0x5980B54A
    je ok395
    mov eax, edx
    mov dx, 395
    jmp fail
ok395:
    ; case 396: lea ebx, [eax+ebp*4+17]
    mov eax, 0x00000001
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0x5C, 0xA8, 0x11
    cmp ebx, 0x00020012
    je ok396
    mov eax, ebx
    mov dx, 396
    jmp fail
ok396:
    ; case 397: lea esp, [ecx+ebp*4-46]
    mov ecx, 0x78C96AA2
    mov ebp, 0xD8D03C3A
    db 0x66, 0x67, 0x8D, 0x64, 0xA9, 0xD2
    cmp esp, 0xDC0A5B5C
    je ok397
    mov eax, esp
    mov dx, 397
    jmp fail
ok397:
    ; case 398: lea ebp, [edx+ebp*4+99]
    mov edx, 0xA9EFA530
    mov ebp, 0xEB9B1AE9
    db 0x66, 0x67, 0x8D, 0x6C, 0xAA, 0x63
    cmp ebp, 0x585C1137
    je ok398
    mov eax, ebp
    mov dx, 398
    jmp fail
ok398:
    ; case 399: lea esi, [ebx+ebp*4-38]
    mov ebx, 0xBD94312B
    mov ebp, 0xB1114F67
    db 0x66, 0x67, 0x8D, 0x74, 0xAB, 0xDA
    cmp esi, 0x81D96EA1
    je ok399
    mov eax, esi
    mov dx, 399
    jmp fail
ok399:
    ; case 400: lea edi, [esp+ebp*4+90]
    mov esp, 0x737A4A25
    mov ebp, 0x233A8730
    db 0x66, 0x67, 0x8D, 0x7C, 0xAC, 0x5A
    cmp edi, 0x0064673F
    je ok400
    mov eax, edi
    mov dx, 400
    jmp fail
ok400:
    ; case 401: lea eax, [ebp+ebp*4+39]
    mov ebp, 0x2F03E243
    db 0x66, 0x67, 0x8D, 0x44, 0xAD, 0x27
    cmp eax, 0xEB136B76
    je ok401
    mov dx, 401
    jmp fail
ok401:
    ; case 402: lea ecx, [esi+ebp*4+126]
    mov esi, 0x8859C0CA
    mov ebp, 0x1BEC8074
    db 0x66, 0x67, 0x8D, 0x4C, 0xAE, 0x7E
    cmp ecx, 0xF80BC318
    je ok402
    mov eax, ecx
    mov dx, 402
    jmp fail
ok402:
    ; case 403: lea edx, [edi+ebp*4-3]
    mov edi, 0xECFFD05C
    mov ebp, 0xDF877D44
    db 0x66, 0x67, 0x8D, 0x54, 0xAF, 0xFD
    cmp edx, 0x6B1DC569
    je ok403
    mov eax, edx
    mov dx, 403
    jmp fail
ok403:
    ; case 404: lea ebx, [eax+esi*4-51]
    mov eax, 0x80000000
    mov esi, 0x00008000
    db 0x66, 0x67, 0x8D, 0x5C, 0xB0, 0xCD
    cmp ebx, 0x8001FFCD
    je ok404
    mov eax, ebx
    mov dx, 404
    jmp fail
ok404:
    ; case 405: lea esp, [ecx+esi*4+11]
    mov ecx, 0x0000FFFF
    mov esi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x64, 0xB1, 0x0B
    cmp esp, 0x00030006
    je ok405
    mov eax, esp
    mov dx, 405
    jmp fail
ok405:
    ; case 406: lea ebp, [edx+esi*4-46]
    mov edx, 0x00008000
    mov esi, 0xE76A34E2
    db 0x66, 0x67, 0x8D, 0x6C, 0xB2, 0xD2
    cmp ebp, 0x9DA9535A
    je ok406
    mov eax, ebp
    mov dx, 406
    jmp fail
ok406:
    ; case 407: lea esi, [ebx+esi*4-113]
    mov ebx, 0x80000000
    mov esi, 0x1D2B031F
    db 0x66, 0x67, 0x8D, 0x74, 0xB3, 0x8F
    cmp esi, 0xF4AC0C0B
    je ok407
    mov eax, esi
    mov dx, 407
    jmp fail
ok407:
    ; case 408: lea edi, [esp+esi*4+88]
    mov esp, 0xBE9A975C
    mov esi, 0xDBC0FDF8
    db 0x66, 0x67, 0x8D, 0x7C, 0xB4, 0x58
    cmp edi, 0x2D9E8F94
    je ok408
    mov eax, edi
    mov dx, 408
    jmp fail
ok408:
    ; case 409: lea eax, [ebp+esi*4+30]
    mov ebp, 0x80000000
    mov esi, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x44, 0xB5, 0x1E
    cmp eax, 0x7FFC001E
    je ok409
    mov dx, 409
    jmp fail
ok409:
    ; case 410: lea ecx, [esi+esi*4+2]
    mov esi, 0xF1777201
    db 0x66, 0x67, 0x8D, 0x4C, 0xB6, 0x02
    cmp ecx, 0xB7553A07
    je ok410
    mov eax, ecx
    mov dx, 410
    jmp fail
ok410:
    ; case 411: lea edx, [edi+esi*4-26]
    mov edi, 0x4A0FB02E
    mov esi, 0x7A684BB8
    db 0x66, 0x67, 0x8D, 0x54, 0xB7, 0xE6
    cmp edx, 0x33B0DEF4
    je ok411
    mov eax, edx
    mov dx, 411
    jmp fail
ok411:
    ; case 412: lea ebx, [eax+edi*4+126]
    mov eax, 0x507C6EC0
    mov edi, 0x070C4FBD
    db 0x66, 0x67, 0x8D, 0x5C, 0xB8, 0x7E
    cmp ebx, 0x6CADAE32
    je ok412
    mov eax, ebx
    mov dx, 412
    jmp fail
ok412:
    ; case 413: lea esp, [ecx+edi*4-122]
    mov ecx, 0xCBB41F4B
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x64, 0xB9, 0x86
    cmp esp, 0xCBB41ED5
    je ok413
    mov eax, esp
    mov dx, 413
    jmp fail
ok413:
    ; case 414: lea ebp, [edx+edi*4+48]
    mov edx, 0xFFFFFFFF
    mov edi, 0xFCADAA44
    db 0x66, 0x67, 0x8D, 0x6C, 0xBA, 0x30
    cmp ebp, 0xF2B6A93F
    je ok414
    mov eax, ebp
    mov dx, 414
    jmp fail
ok414:
    ; case 415: lea esi, [ebx+edi*4-63]
    mov ebx, 0x77741F84
    mov edi, 0xFB099AF5
    db 0x66, 0x67, 0x8D, 0x74, 0xBB, 0xC1
    cmp esi, 0x639A8B19
    je ok415
    mov eax, esi
    mov dx, 415
    jmp fail
ok415:
    ; case 416: lea edi, [esp+edi*4-7]
    mov esp, 0x00000000
    mov edi, 0x2CB3FB6B
    db 0x66, 0x67, 0x8D, 0x7C, 0xBC, 0xF9
    cmp edi, 0xB2CFEDA5
    je ok416
    mov eax, edi
    mov dx, 416
    jmp fail
ok416:
    ; case 417: lea eax, [ebp+edi*4+116]
    mov ebp, 0xA88761A2
    mov edi, 0xB58B7F71
    db 0x66, 0x67, 0x8D, 0x44, 0xBD, 0x74
    cmp eax, 0x7EB55FDA
    je ok417
    mov dx, 417
    jmp fail
ok417:
    ; case 418: lea ecx, [esi+edi*4+50]
    mov esi, 0x504BA55B
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x4C, 0xBE, 0x32
    cmp ecx, 0x504BA58D
    je ok418
    mov eax, ecx
    mov dx, 418
    jmp fail
ok418:
    ; case 419: lea edx, [edi+edi*4-111]
    mov edi, 0xED4212BF
    db 0x66, 0x67, 0x8D, 0x54, 0xBF, 0x91
    cmp edx, 0xA24A5D4C
    je ok419
    mov eax, edx
    mov dx, 419
    jmp fail
ok419:
    ; case 420: lea ebx, [eax+eax*8-100]
    mov eax, 0xBC7BEDF9
    db 0x66, 0x67, 0x8D, 0x5C, 0xC0, 0x9C
    cmp ebx, 0xA05B5D5D
    je ok420
    mov eax, ebx
    mov dx, 420
    jmp fail
ok420:
    ; case 421: lea esp, [ecx+eax*8+60]
    mov ecx, 0xC76BF6C1
    mov eax, 0x2F0701CF
    db 0x66, 0x67, 0x8D, 0x64, 0xC1, 0x3C
    cmp esp, 0x3FA40575
    je ok421
    mov eax, esp
    mov dx, 421
    jmp fail
ok421:
    ; case 422: lea ebp, [edx+eax*8-126]
    mov edx, 0xCE196E94
    mov eax, 0x00008000
    db 0x66, 0x67, 0x8D, 0x6C, 0xC2, 0x82
    cmp ebp, 0xCE1D6E16
    je ok422
    mov eax, ebp
    mov dx, 422
    jmp fail
ok422:
    ; case 423: lea esi, [ebx+eax*8+23]
    mov ebx, 0x02D8C0E4
    mov eax, 0x4C09D0B7
    db 0x66, 0x67, 0x8D, 0x74, 0xC3, 0x17
    cmp esi, 0x632746B3
    je ok423
    mov eax, esi
    mov dx, 423
    jmp fail
ok423:
    ; case 424: lea edi, [esp+eax*8+87]
    mov esp, 0x1A0ED06E
    mov eax, 0x5953E37B
    db 0x66, 0x67, 0x8D, 0x7C, 0xC4, 0x57
    cmp edi, 0xE4ADEC9D
    je ok424
    mov eax, edi
    mov dx, 424
    jmp fail
ok424:
    ; case 425: lea eax, [ebp+eax*8+97]
    mov ebp, 0x00010000
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x44, 0xC5, 0x61
    cmp eax, 0x00010059
    je ok425
    mov dx, 425
    jmp fail
ok425:
    ; case 426: lea ecx, [esi+eax*8+13]
    mov esi, 0x00007FFF
    mov eax, 0xDC098516
    db 0x66, 0x67, 0x8D, 0x4C, 0xC6, 0x0D
    cmp ecx, 0xE04CA8BC
    je ok426
    mov eax, ecx
    mov dx, 426
    jmp fail
ok426:
    ; case 427: lea edx, [edi+eax*8+93]
    mov edi, 0xBB994868
    mov eax, 0xEA1EE368
    db 0x66, 0x67, 0x8D, 0x54, 0xC7, 0x5D
    cmp edx, 0x0C906405
    je ok427
    mov eax, edx
    mov dx, 427
    jmp fail
ok427:
    ; case 428: lea ebx, [eax+ecx*8-1]
    mov eax, 0x3D721E76
    mov ecx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x5C, 0xC8, 0xFF
    cmp ebx, 0x3D761E75
    je ok428
    mov eax, ebx
    mov dx, 428
    jmp fail
ok428:
    ; case 429: lea esp, [ecx+ecx*8-103]
    mov ecx, 0xA72F6F20
    db 0x66, 0x67, 0x8D, 0x64, 0xC9, 0x99
    cmp esp, 0xE0AAE7B9
    je ok429
    mov eax, esp
    mov dx, 429
    jmp fail
ok429:
    ; case 430: lea ebp, [edx+ecx*8-13]
    mov edx, 0x00000000
    mov ecx, 0x7AA06CFA
    db 0x66, 0x67, 0x8D, 0x6C, 0xCA, 0xF3
    cmp ebp, 0xD50367C3
    je ok430
    mov eax, ebp
    mov dx, 430
    jmp fail
ok430:
    ; case 431: lea esi, [ebx+ecx*8-10]
    mov ebx, 0x23B8E44A
    mov ecx, 0xC2B08A38
    db 0x66, 0x67, 0x8D, 0x74, 0xCB, 0xF6
    cmp esi, 0x393D3600
    je ok431
    mov eax, esi
    mov dx, 431
    jmp fail
ok431:
    ; case 432: lea edi, [esp+ecx*8+54]
    mov esp, 0x00000000
    mov ecx, 0xD089D9BE
    db 0x66, 0x67, 0x8D, 0x7C, 0xCC, 0x36
    cmp edi, 0x844ECE26
    je ok432
    mov eax, edi
    mov dx, 432
    jmp fail
ok432:
    ; case 433: lea eax, [ebp+ecx*8-18]
    mov ebp, 0xD57AF47C
    mov ecx, 0x9FEA09C8
    db 0x66, 0x67, 0x8D, 0x44, 0xCD, 0xEE
    cmp eax, 0xD4CB42AA
    je ok433
    mov dx, 433
    jmp fail
ok433:
    ; case 434: lea ecx, [esi+ecx*8+80]
    mov esi, 0xDD052319
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x4C, 0xCE, 0x50
    cmp ecx, 0xDD052371
    je ok434
    mov eax, ecx
    mov dx, 434
    jmp fail
ok434:
    ; case 435: lea edx, [edi+ecx*8+8]
    mov edi, 0x21FA5B51
    mov ecx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x54, 0xCF, 0x08
    cmp edx, 0x21FA5B51
    je ok435
    mov eax, edx
    mov dx, 435
    jmp fail
ok435:
    ; case 436: lea ebx, [eax+edx*8+46]
    mov eax, 0x00000001
    mov edx, 0x94EDB86B
    db 0x66, 0x67, 0x8D, 0x5C, 0xD0, 0x2E
    cmp ebx, 0xA76DC387
    je ok436
    mov eax, ebx
    mov dx, 436
    jmp fail
ok436:
    ; case 437: lea esp, [ecx+edx*8+100]
    mov ecx, 0x3AB12D04
    mov edx, 0x9A619F06
    db 0x66, 0x67, 0x8D, 0x64, 0xD1, 0x64
    cmp esp, 0x0DBE2598
    je ok437
    mov eax, esp
    mov dx, 437
    jmp fail
ok437:
    ; case 438: lea ebp, [edx+edx*8-48]
    mov edx, 0x7F6111A5
    db 0x66, 0x67, 0x8D, 0x6C, 0xD2, 0xD0
    cmp ebp, 0x7A699E9D
    je ok438
    mov eax, ebp
    mov dx, 438
    jmp fail
ok438:
    ; case 439: lea esi, [ebx+edx*8-63]
    mov ebx, 0xF009C99E
    mov edx, 0x01727964
    db 0x66, 0x67, 0x8D, 0x74, 0xD3, 0xC1
    cmp esi, 0xFB9D947F
    je ok439
    mov eax, esi
    mov dx, 439
    jmp fail
ok439:
    ; case 440: lea edi, [esp+edx*8+21]
    mov esp, 0xDFCCC4E2
    mov edx, 0xC6BAA01F
    db 0x66, 0x67, 0x8D, 0x7C, 0xD4, 0x15
    cmp edi, 0x15A1C5EF
    je ok440
    mov eax, edi
    mov dx, 440
    jmp fail
ok440:
    ; case 441: lea eax, [ebp+edx*8-84]
    mov ebp, 0xFA28A313
    mov edx, 0x39C86FC7
    db 0x66, 0x67, 0x8D, 0x44, 0xD5, 0xAC
    cmp eax, 0xC86C20F7
    je ok441
    mov dx, 441
    jmp fail
ok441:
    ; case 442: lea ecx, [esi+edx*8-88]
    mov esi, 0x7FFFFFFF
    mov edx, 0x34F9699A
    db 0x66, 0x67, 0x8D, 0x4C, 0xD6, 0xA8
    cmp ecx, 0x27CB4C77
    je ok442
    mov eax, ecx
    mov dx, 442
    jmp fail
ok442:
    ; case 443: lea edx, [edi+edx*8+86]
    mov edi, 0xF6C38569
    mov edx, 0x550F0468
    db 0x66, 0x67, 0x8D, 0x54, 0xD7, 0x56
    cmp edx, 0x9F3BA8FF
    je ok443
    mov eax, edx
    mov dx, 443
    jmp fail
ok443:
    ; case 444: lea ebx, [eax+ebx*8+71]
    mov eax, 0x00000000
    mov ebx, 0xE0826D2E
    db 0x66, 0x67, 0x8D, 0x5C, 0xD8, 0x47
    cmp ebx, 0x041369B7
    je ok444
    mov eax, ebx
    mov dx, 444
    jmp fail
ok444:
    ; case 445: lea esp, [ecx+ebx*8+114]
    mov ecx, 0x1D270284
    mov ebx, 0x10DA4FD0
    db 0x66, 0x67, 0x8D, 0x64, 0xD9, 0x72
    cmp esp, 0xA3F98176
    je ok445
    mov eax, esp
    mov dx, 445
    jmp fail
ok445:
    ; case 446: lea ebp, [edx+ebx*8+18]
    mov edx, 0xCE9E32FE
    mov ebx, 0xACF3E0F0
    db 0x66, 0x67, 0x8D, 0x6C, 0xDA, 0x12
    cmp ebp, 0x363D3A90
    je ok446
    mov eax, ebp
    mov dx, 446
    jmp fail
ok446:
    ; case 447: lea esi, [ebx+ebx*8-44]
    mov ebx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x74, 0xDB, 0xD4
    cmp esi, 0x00047FCB
    je ok447
    mov eax, esi
    mov dx, 447
    jmp fail
ok447:
    ; case 448: lea edi, [esp+ebx*8+71]
    mov esp, 0x2C5EC569
    mov ebx, 0x6656E943
    db 0x66, 0x67, 0x8D, 0x7C, 0xDC, 0x47
    cmp edi, 0x5F160FC8
    je ok448
    mov eax, edi
    mov dx, 448
    jmp fail
ok448:
    ; case 449: lea eax, [ebp+ebx*8+71]
    mov ebp, 0xA5F1DED2
    mov ebx, 0x40F4FA6B
    db 0x66, 0x67, 0x8D, 0x44, 0xDD, 0x47
    cmp eax, 0xAD99B271
    je ok449
    mov dx, 449
    jmp fail
ok449:
    ; case 450: lea ecx, [esi+ebx*8-97]
    mov esi, 0x127588A7
    mov ebx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x4C, 0xDE, 0x9F
    cmp ecx, 0x127D883E
    je ok450
    mov eax, ecx
    mov dx, 450
    jmp fail
ok450:
    ; case 451: lea edx, [edi+ebx*8+110]
    mov edi, 0x052AB3BF
    mov ebx, 0xD9B316EA
    db 0x66, 0x67, 0x8D, 0x54, 0xDF, 0x6E
    cmp edx, 0xD2C36B7D
    je ok451
    mov eax, edx
    mov dx, 451
    jmp fail
ok451:
    ; case 452: lea ebx, [eax+ebp*8+11]
    mov eax, 0xDF8C6066
    mov ebp, 0x80000000
    db 0x66, 0x67, 0x8D, 0x5C, 0xE8, 0x0B
    cmp ebx, 0xDF8C6071
    je ok452
    mov eax, ebx
    mov dx, 452
    jmp fail
ok452:
    ; case 453: lea esp, [ecx+ebp*8-4]
    mov ecx, 0xCE76D17A
    mov ebp, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x64, 0xE9, 0xFC
    cmp esp, 0xCE76D16E
    je ok453
    mov eax, esp
    mov dx, 453
    jmp fail
ok453:
    ; case 454: lea ebp, [edx+ebp*8+91]
    mov edx, 0x0000FFFF
    mov ebp, 0x546F62E9
    db 0x66, 0x67, 0x8D, 0x6C, 0xEA, 0x5B
    cmp ebp, 0xA37C17A2
    je ok454
    mov eax, ebp
    mov dx, 454
    jmp fail
ok454:
    ; case 455: lea esi, [ebx+ebp*8+120]
    mov ebx, 0x19A8F211
    mov ebp, 0x9655C43B
    db 0x66, 0x67, 0x8D, 0x74, 0xEB, 0x78
    cmp esi, 0xCC571461
    je ok455
    mov eax, esi
    mov dx, 455
    jmp fail
ok455:
    ; case 456: lea edi, [esp+ebp*8-89]
    mov esp, 0x3F97A20B
    mov ebp, 0xBC2D164F
    db 0x66, 0x67, 0x8D, 0x7C, 0xEC, 0xA7
    cmp edi, 0x2100542A
    je ok456
    mov eax, edi
    mov dx, 456
    jmp fail
ok456:
    ; case 457: lea eax, [ebp+ebp*8-44]
    mov ebp, 0xA63FB159
    db 0x66, 0x67, 0x8D, 0x44, 0xED, 0xD4
    cmp eax, 0xD83D3BF5
    je ok457
    mov dx, 457
    jmp fail
ok457:
    ; case 458: lea ecx, [esi+ebp*8-124]
    mov esi, 0x956FA0D8
    mov ebp, 0xD2A53E4D
    db 0x66, 0x67, 0x8D, 0x4C, 0xEE, 0x84
    cmp ecx, 0x2A9992C4
    je ok458
    mov eax, ecx
    mov dx, 458
    jmp fail
ok458:
    ; case 459: lea edx, [edi+ebp*8+69]
    mov edi, 0xFDA28AF7
    mov ebp, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x54, 0xEF, 0x45
    cmp edx, 0xFDAA8B34
    je ok459
    mov eax, edx
    mov dx, 459
    jmp fail
ok459:
    ; case 460: lea ebx, [eax+esi*8-16]
    mov eax, 0xE339944B
    mov esi, 0x6361AB63
    db 0x66, 0x67, 0x8D, 0x5C, 0xF0, 0xF0
    cmp ebx, 0xFE46EF53
    je ok460
    mov eax, ebx
    mov dx, 460
    jmp fail
ok460:
    ; case 461: lea esp, [ecx+esi*8+126]
    mov ecx, 0xB3FCCD4A
    mov esi, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x64, 0xF1, 0x7E
    cmp esp, 0xB3F4CDC8
    je ok461
    mov eax, esp
    mov dx, 461
    jmp fail
ok461:
    ; case 462: lea ebp, [edx+esi*8-88]
    mov edx, 0xD778DE5C
    mov esi, 0x40C00519
    db 0x66, 0x67, 0x8D, 0x6C, 0xF2, 0xA8
    cmp ebp, 0xDD7906CC
    je ok462
    mov eax, ebp
    mov dx, 462
    jmp fail
ok462:
    ; case 463: lea esi, [ebx+esi*8-4]
    mov ebx, 0x00000001
    mov esi, 0xBCDF19A2
    db 0x66, 0x67, 0x8D, 0x74, 0xF3, 0xFC
    cmp esi, 0xE6F8CD0D
    je ok463
    mov eax, esi
    mov dx, 463
    jmp fail
ok463:
    ; case 464: lea edi, [esp+esi*8-47]
    mov esp, 0x0000FFFF
    mov esi, 0xFB672015
    db 0x66, 0x67, 0x8D, 0x7C, 0xF4, 0xD1
    cmp edi, 0xDB3A0078
    je ok464
    mov eax, edi
    mov dx, 464
    jmp fail
ok464:
    ; case 465: lea eax, [ebp+esi*8+61]
    mov ebp, 0x00007FFF
    mov esi, 0x70370BB0
    db 0x66, 0x67, 0x8D, 0x44, 0xF5, 0x3D
    cmp eax, 0x81B8DDBC
    je ok465
    mov dx, 465
    jmp fail
ok465:
    ; case 466: lea ecx, [esi+esi*8-64]
    mov esi, 0x9861F64A
    db 0x66, 0x67, 0x8D, 0x4C, 0xF6, 0xC0
    cmp ecx, 0x5B71A85A
    je ok466
    mov eax, ecx
    mov dx, 466
    jmp fail
ok466:
    ; case 467: lea edx, [edi+esi*8+1]
    mov edi, 0x811D601D
    mov esi, 0x12016B6E
    db 0x66, 0x67, 0x8D, 0x54, 0xF7, 0x01
    cmp edx, 0x1128BB8E
    je ok467
    mov eax, edx
    mov dx, 467
    jmp fail
ok467:
    ; case 468: lea ebx, [eax+edi*8+76]
    mov eax, 0xFFFF0000
    mov edi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x5C, 0xF8, 0x4C
    cmp ebx, 0xFFFF0044
    je ok468
    mov eax, ebx
    mov dx, 468
    jmp fail
ok468:
    ; case 469: lea esp, [ecx+edi*8+47]
    mov ecx, 0xAE2E9F99
    mov edi, 0x64831CC7
    db 0x66, 0x67, 0x8D, 0x64, 0xF9, 0x2F
    cmp esp, 0xD2478600
    je ok469
    mov eax, esp
    mov dx, 469
    jmp fail
ok469:
    ; case 470: lea ebp, [edx+edi*8+78]
    mov edx, 0xF003F42C
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x6C, 0xFA, 0x4E
    cmp ebp, 0xF003F47A
    je ok470
    mov eax, ebp
    mov dx, 470
    jmp fail
ok470:
    ; case 471: lea esi, [ebx+edi*8+30]
    mov ebx, 0xEFE978F3
    mov edi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x74, 0xFB, 0x1E
    cmp esi, 0xEFF17911
    je ok471
    mov eax, esi
    mov dx, 471
    jmp fail
ok471:
    ; case 472: lea edi, [esp+edi*8-91]
    mov esp, 0x1328CB49
    mov edi, 0x00000001
    db 0x66, 0x67, 0x8D, 0x7C, 0xFC, 0xA5
    cmp edi, 0x1328CAF6
    je ok472
    mov eax, edi
    mov dx, 472
    jmp fail
ok472:
    ; case 473: lea eax, [ebp+edi*8+115]
    mov ebp, 0x00008000
    mov edi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x44, 0xFD, 0x73
    cmp eax, 0x0000806B
    je ok473
    mov dx, 473
    jmp fail
ok473:
    ; case 474: lea ecx, [esi+edi*8-27]
    mov esi, 0x00008000
    mov edi, 0xC5D872AB
    db 0x66, 0x67, 0x8D, 0x4C, 0xFE, 0xE5
    cmp ecx, 0x2EC4153D
    je ok474
    mov eax, ecx
    mov dx, 474
    jmp fail
ok474:
    ; case 475: lea edx, [edi+edi*8-107]
    mov edi, 0x00008000
    db 0x66, 0x67, 0x8D, 0x54, 0xFF, 0x95
    cmp edx, 0x00047F95
    je ok475
    mov eax, edx
    mov dx, 475
    jmp fail
ok475:
    ; case 476: lea ebx, [ebp+75]
    mov ebp, 0x66CE132C
    db 0x66, 0x67, 0x8D, 0x5D, 0x4B
    cmp ebx, 0x66CE1377
    je ok476
    mov eax, ebx
    mov dx, 476
    jmp fail
ok476:
    ; case 477: lea esp, [esi-85]
    mov esi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x66, 0xAB
    cmp esp, 0x0000FFAB
    je ok477
    mov eax, esp
    mov dx, 477
    jmp fail
ok477:
    ; case 478: lea ebp, [edi+90]
    mov edi, 0xD405348F
    db 0x66, 0x67, 0x8D, 0x6F, 0x5A
    cmp ebp, 0xD40534E9
    je ok478
    mov eax, ebp
    mov dx, 478
    jmp fail
ok478:
    ; case 479: lea esi, [eax+disp32]
    mov eax, 0xB53FEDE1
    db 0x66, 0x67, 0x8D, 0xB0, 0x99, 0xBB, 0x26, 0x16
    cmp esi, 0xCB66A97A
    je ok479
    mov eax, esi
    mov dx, 479
    jmp fail
ok479:
    ; case 480: lea edi, [ecx+disp32]
    mov ecx, 0x648AD58F
    db 0x66, 0x67, 0x8D, 0xB9, 0x47, 0x1A, 0xAE, 0x55
    cmp edi, 0xBA38EFD6
    je ok480
    mov eax, edi
    mov dx, 480
    jmp fail
ok480:
    ; case 481: lea eax, [edx+disp32]
    mov edx, 0xF684CAE3
    db 0x66, 0x67, 0x8D, 0x82, 0x2D, 0x99, 0xA2, 0xFF
    cmp eax, 0xF6276410
    je ok481
    mov dx, 481
    jmp fail
ok481:
    ; case 482: lea ecx, [ebx+disp32]
    mov ebx, 0x6D55C051
    db 0x66, 0x67, 0x8D, 0x8B, 0xDF, 0x75, 0x33, 0x9B
    cmp ecx, 0x08893630
    je ok482
    mov eax, ecx
    mov dx, 482
    jmp fail
ok482:
    ; case 483: lea edx, [eax+eax*1+disp32]
    mov eax, 0x26783D26
    db 0x66, 0x67, 0x8D, 0x94, 0x00, 0x2D, 0x26, 0x4A, 0x66
    cmp edx, 0xB33AA079
    je ok483
    mov eax, edx
    mov dx, 483
    jmp fail
ok483:
    ; case 484: lea ebx, [ecx+eax*1+disp32]
    mov ecx, 0x291046A8
    mov eax, 0x6EFDACDE
    db 0x66, 0x67, 0x8D, 0x9C, 0x01, 0xE0, 0x23, 0xE7, 0x1A
    cmp ebx, 0xB2F51766
    je ok484
    mov eax, ebx
    mov dx, 484
    jmp fail
ok484:
    ; case 485: lea esp, [edx+eax*1+disp32]
    mov edx, 0xE800395C
    mov eax, 0x488B842A
    db 0x66, 0x67, 0x8D, 0xA4, 0x02, 0xB3, 0x7D, 0xE8, 0x96
    cmp esp, 0xC7743B39
    je ok485
    mov eax, esp
    mov dx, 485
    jmp fail
ok485:
    ; case 486: lea ebp, [ebx+eax*1+disp32]
    mov ebx, 0x89D193CC
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0xAC, 0x03, 0xD0, 0x7D, 0x8A, 0xB7
    cmp ebp, 0x415D119C
    je ok486
    mov eax, ebp
    mov dx, 486
    jmp fail
ok486:
    ; case 487: lea esi, [esp+eax*1+disp32]
    mov esp, 0x1C48EF18
    mov eax, 0x7D013F8A
    db 0x66, 0x67, 0x8D, 0xB4, 0x04, 0xFE, 0x04, 0x7E, 0x90
    cmp esi, 0x29C833A0
    je ok487
    mov eax, esi
    mov dx, 487
    jmp fail
ok487:
    ; case 488: lea edi, [ebp+eax*1+disp32]
    mov ebp, 0xF6067A40
    mov eax, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0x05, 0xD6, 0x3B, 0xB6, 0xF3
    cmp edi, 0xE9BCB615
    je ok488
    mov eax, edi
    mov dx, 488
    jmp fail
ok488:
    ; case 489: lea eax, [esi+eax*1+disp32]
    mov esi, 0xBEE2C3FD
    mov eax, 0x86F29F09
    db 0x66, 0x67, 0x8D, 0x84, 0x06, 0xF4, 0xBB, 0x87, 0xBD
    cmp eax, 0x035D1EFA
    je ok489
    mov dx, 489
    jmp fail
ok489:
    ; case 490: lea ecx, [edi+eax*1+disp32]
    mov edi, 0x7401B2EF
    mov eax, 0xD7134385
    db 0x66, 0x67, 0x8D, 0x8C, 0x07, 0xAA, 0x9D, 0xDA, 0x30
    cmp ecx, 0x7BEF941E
    je ok490
    mov eax, ecx
    mov dx, 490
    jmp fail
ok490:
    ; case 491: lea edx, [eax+ecx*1+disp32]
    mov eax, 0x226FFC01
    mov ecx, 0x1A6CA169
    db 0x66, 0x67, 0x8D, 0x94, 0x08, 0x2C, 0x26, 0x62, 0x3B
    cmp edx, 0x783EC396
    je ok491
    mov eax, edx
    mov dx, 491
    jmp fail
ok491:
    ; case 492: lea ebx, [ecx+ecx*1+disp32]
    mov ecx, 0x0D2A1C8A
    db 0x66, 0x67, 0x8D, 0x9C, 0x09, 0xD8, 0x13, 0x0B, 0xA6
    cmp ebx, 0xC05F4CEC
    je ok492
    mov eax, ebx
    mov dx, 492
    jmp fail
ok492:
    ; case 493: lea esp, [edx+ecx*1+disp32]
    mov edx, 0xAB8375F5
    mov ecx, 0x92FB2CD4
    db 0x66, 0x67, 0x8D, 0xA4, 0x0A, 0xFD, 0xF8, 0xC7, 0xC6
    cmp esp, 0x05469BC6
    je ok493
    mov eax, esp
    mov dx, 493
    jmp fail
ok493:
    ; case 494: lea ebp, [ebx+ecx*1+disp32]
    mov ebx, 0x0000FFFF
    mov ecx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x0B, 0x60, 0x4C, 0x7D, 0x58
    cmp ebp, 0x587E4C5E
    je ok494
    mov eax, ebp
    mov dx, 494
    jmp fail
ok494:
    ; case 495: lea esi, [esp+ecx*1+disp32]
    mov esp, 0x98852924
    mov ecx, 0x00000000
    db 0x66, 0x67, 0x8D, 0xB4, 0x0C, 0x02, 0xE4, 0x71, 0x01
    cmp esi, 0x99F70D26
    je ok495
    mov eax, esi
    mov dx, 495
    jmp fail
ok495:
    ; case 496: lea edi, [ebp+ecx*1+disp32]
    mov ebp, 0x00008000
    mov ecx, 0x0D6DF12C
    db 0x66, 0x67, 0x8D, 0xBC, 0x0D, 0x70, 0x8C, 0x57, 0xD4
    cmp edi, 0xE1C5FD9C
    je ok496
    mov eax, edi
    mov dx, 496
    jmp fail
ok496:
    ; case 497: lea eax, [esi+ecx*1+disp32]
    mov esi, 0x0000FFFF
    mov ecx, 0xB282E624
    db 0x66, 0x67, 0x8D, 0x84, 0x0E, 0x73, 0x7E, 0xDC, 0x02
    cmp eax, 0xB5606496
    je ok497
    mov dx, 497
    jmp fail
ok497:
    ; case 498: lea ecx, [edi+ecx*1+disp32]
    mov edi, 0xFFFFFFFF
    mov ecx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x8C, 0x0F, 0x54, 0x41, 0x1D, 0x39
    cmp ecx, 0x391DC153
    je ok498
    mov eax, ecx
    mov dx, 498
    jmp fail
ok498:
    ; case 499: lea edx, [eax+edx*1+disp32]
    mov eax, 0x3DE47370
    mov edx, 0xB80BA211
    db 0x66, 0x67, 0x8D, 0x94, 0x10, 0x2D, 0xB9, 0xBA, 0xCE
    cmp edx, 0xC4AACEAE
    je ok499
    mov eax, edx
    mov dx, 499
    jmp fail
ok499:
    ; case 500: lea ebx, [ecx+edx*1+disp32]
    mov ecx, 0x80000000
    mov edx, 0xF0DEDDD9
    db 0x66, 0x67, 0x8D, 0x9C, 0x11, 0x39, 0x9F, 0x3D, 0xF8
    cmp ebx, 0x691C7D12
    je ok500
    mov eax, ebx
    mov dx, 500
    jmp fail
ok500:
    ; case 501: lea esp, [edx+edx*1+disp32]
    mov edx, 0x9DB75650
    db 0x66, 0x67, 0x8D, 0xA4, 0x12, 0xDA, 0x26, 0x84, 0x42
    cmp esp, 0x7DF2D37A
    je ok501
    mov eax, esp
    mov dx, 501
    jmp fail
ok501:
    ; case 502: lea ebp, [ebx+edx*1+disp32]
    mov ebx, 0x7FFFFFFF
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x13, 0x1E, 0xDC, 0xA6, 0xC8
    cmp ebp, 0x48A6DC1C
    je ok502
    mov eax, ebp
    mov dx, 502
    jmp fail
ok502:
    ; case 503: lea esi, [esp+edx*1+disp32]
    mov esp, 0x582AEA33
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xB4, 0x14, 0x53, 0x00, 0x41, 0x13
    cmp esi, 0x6B6BEA87
    je ok503
    mov eax, esi
    mov dx, 503
    jmp fail
ok503:
    ; case 504: lea edi, [ebp+edx*1+disp32]
    mov ebp, 0x201A614D
    mov edx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0x15, 0x97, 0x86, 0x91, 0xE3
    cmp edi, 0x03ACE7E3
    je ok504
    mov eax, edi
    mov dx, 504
    jmp fail
ok504:
    ; case 505: lea eax, [esi+edx*1+disp32]
    mov esi, 0x3CB72B09
    mov edx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x84, 0x16, 0x74, 0x39, 0x31, 0xF5
    cmp eax, 0x31E8E47D
    je ok505
    mov dx, 505
    jmp fail
ok505:
    ; case 506: lea ecx, [edi+edx*1+disp32]
    mov edi, 0xFFFF0000
    mov edx, 0x07251DE4
    db 0x66, 0x67, 0x8D, 0x8C, 0x17, 0xA6, 0x80, 0x15, 0xD9
    cmp ecx, 0xE0399E8A
    je ok506
    mov eax, ecx
    mov dx, 506
    jmp fail
ok506:
    ; case 507: lea edx, [eax+ebx*1+disp32]
    mov eax, 0xAA8ABBAD
    mov ebx, 0x40D06CBB
    db 0x66, 0x67, 0x8D, 0x94, 0x18, 0x94, 0xE9, 0xB1, 0xF0
    cmp edx, 0xDC0D11FC
    je ok507
    mov eax, edx
    mov dx, 507
    jmp fail
ok507:
    ; case 508: lea ebx, [ecx+ebx*1+disp32]
    mov ecx, 0x06003F1D
    mov ebx, 0xD6911B09
    db 0x66, 0x67, 0x8D, 0x9C, 0x19, 0xDF, 0xAC, 0xCF, 0xEC
    cmp ebx, 0xC9610705
    je ok508
    mov eax, ebx
    mov dx, 508
    jmp fail
ok508:
    ; case 509: lea esp, [edx+ebx*1+disp32]
    mov edx, 0x1D681DDC
    mov ebx, 0xE389F9AF
    db 0x66, 0x67, 0x8D, 0xA4, 0x1A, 0x61, 0xB5, 0x39, 0x61
    cmp esp, 0x622BCCEC
    je ok509
    mov eax, esp
    mov dx, 509
    jmp fail
ok509:
    ; case 510: lea ebp, [ebx+ebx*1+disp32]
    mov ebx, 0x00008000
    db 0x66, 0x67, 0x8D, 0xAC, 0x1B, 0xFE, 0xB6, 0x84, 0x4B
    cmp ebp, 0x4B85B6FE
    je ok510
    mov eax, ebp
    mov dx, 510
    jmp fail
ok510:
    ; case 511: lea esi, [esp+ebx*1+disp32]
    mov esp, 0x80DFDA26
    mov ebx, 0xBE1AF480
    db 0x66, 0x67, 0x8D, 0xB4, 0x1C, 0xB3, 0x39, 0x1A, 0x60
    cmp esi, 0x9F150859
    je ok511
    mov eax, esi
    mov dx, 511
    jmp fail
ok511:
    ; case 512: lea edi, [ebp+ebx*1+disp32]
    mov ebp, 0xFE77BDE7
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0xBC, 0x1D, 0x75, 0xDA, 0x6C, 0xC7
    cmp edi, 0x45E4985C
    je ok512
    mov eax, edi
    mov dx, 512
    jmp fail
ok512:
    ; case 513: lea eax, [esi+ebx*1+disp32]
    mov esi, 0xDA901DCA
    mov ebx, 0x864951DC
    db 0x66, 0x67, 0x8D, 0x84, 0x1E, 0xA7, 0xE4, 0xFF, 0x4A
    cmp eax, 0xABD9544D
    je ok513
    mov dx, 513
    jmp fail
ok513:
    ; case 514: lea ecx, [edi+ebx*1+disp32]
    mov edi, 0x9F3ED49E
    mov ebx, 0xD4C7CE4C
    db 0x66, 0x67, 0x8D, 0x8C, 0x1F, 0xA3, 0x5D, 0x05, 0xA7
    cmp ecx, 0x1B0C008D
    je ok514
    mov eax, ecx
    mov dx, 514
    jmp fail
ok514:
    ; case 515: lea edx, [eax+none*1+disp32]
    mov eax, 0x73AEA4C1
    db 0x66, 0x67, 0x8D, 0x94, 0x20, 0xC6, 0xB8, 0x1B, 0x60
    cmp edx, 0xD3CA5D87
    je ok515
    mov eax, edx
    mov dx, 515
    jmp fail
ok515:
    ; case 516: lea ebx, [ecx+none*1+disp32]
    mov ecx, 0x00000000
    db 0x66, 0x67, 0x8D, 0x9C, 0x21, 0xE4, 0x7E, 0xF7, 0x9C
    cmp ebx, 0x9CF77EE4
    je ok516
    mov eax, ebx
    mov dx, 516
    jmp fail
ok516:
    ; case 517: lea esp, [edx+none*1+disp32]
    mov edx, 0x7461A970
    db 0x66, 0x67, 0x8D, 0xA4, 0x22, 0xA3, 0x70, 0xE8, 0xA5
    cmp esp, 0x1A4A1A13
    je ok517
    mov eax, esp
    mov dx, 517
    jmp fail
ok517:
    ; case 518: lea ebp, [ebx+none*1+disp32]
    mov ebx, 0xAF7E8CAA
    db 0x66, 0x67, 0x8D, 0xAC, 0x23, 0xE7, 0x80, 0xA7, 0xDB
    cmp ebp, 0x8B260D91
    je ok518
    mov eax, ebp
    mov dx, 518
    jmp fail
ok518:
    ; case 519: lea esi, [esp+none*1+disp32]
    mov esp, 0x93B1518A
    db 0x66, 0x67, 0x8D, 0xB4, 0x24, 0x11, 0x3E, 0xD1, 0x5B
    cmp esi, 0xEF828F9B
    je ok519
    mov eax, esi
    mov dx, 519
    jmp fail
ok519:
    ; case 520: lea edi, [ebp+none*1+disp32]
    mov ebp, 0x00000000
    db 0x66, 0x67, 0x8D, 0xBC, 0x25, 0xF9, 0x34, 0xAB, 0x87
    cmp edi, 0x87AB34F9
    je ok520
    mov eax, edi
    mov dx, 520
    jmp fail
ok520:
    ; case 521: lea eax, [esi+none*1+disp32]
    mov esi, 0x84F34158
    db 0x66, 0x67, 0x8D, 0x84, 0x26, 0xF5, 0xFF, 0x63, 0x59
    cmp eax, 0xDE57414D
    je ok521
    mov dx, 521
    jmp fail
ok521:
    ; case 522: lea ecx, [edi+none*1+disp32]
    mov edi, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x8C, 0x27, 0x75, 0x41, 0xCC, 0x58
    cmp ecx, 0x58CCC174
    je ok522
    mov eax, ecx
    mov dx, 522
    jmp fail
ok522:
    ; case 523: lea edx, [eax+ebp*1+disp32]
    mov eax, 0x00000001
    mov ebp, 0x1FF7FD3D
    db 0x66, 0x67, 0x8D, 0x94, 0x28, 0xB7, 0x1A, 0xE3, 0x05
    cmp edx, 0x25DB17F5
    je ok523
    mov eax, edx
    mov dx, 523
    jmp fail
ok523:
    ; case 524: lea ebx, [ecx+ebp*1+disp32]
    mov ecx, 0x3A5C48F9
    mov ebp, 0xBA8B2808
    db 0x66, 0x67, 0x8D, 0x9C, 0x29, 0xAF, 0xAE, 0xE7, 0x6C
    cmp ebx, 0x61CF1FB0
    je ok524
    mov eax, ebx
    mov dx, 524
    jmp fail
ok524:
    ; case 525: lea esp, [edx+ebp*1+disp32]
    mov edx, 0x22304E90
    mov ebp, 0x6891F09C
    db 0x66, 0x67, 0x8D, 0xA4, 0x2A, 0x92, 0x62, 0x6C, 0xB4
    cmp esp, 0x3F2EA1BE
    je ok525
    mov eax, esp
    mov dx, 525
    jmp fail
ok525:
    ; case 526: lea ebp, [ebx+ebp*1+disp32]
    mov ebx, 0x3C6B844B
    mov ebp, 0x34B0E4FA
    db 0x66, 0x67, 0x8D, 0xAC, 0x2B, 0xA7, 0xF5, 0x7A, 0x40
    cmp ebp, 0xB1975EEC
    je ok526
    mov eax, ebp
    mov dx, 526
    jmp fail
ok526:
    ; case 527: lea esi, [esp+ebp*1+disp32]
    mov esp, 0x5AECC560
    mov ebp, 0x00000000
    db 0x66, 0x67, 0x8D, 0xB4, 0x2C, 0x74, 0xB8, 0xBA, 0x93
    cmp esi, 0xEEA77DD4
    je ok527
    mov eax, esi
    mov dx, 527
    jmp fail
ok527:
    ; case 528: lea edi, [ebp+ebp*1+disp32]
    mov ebp, 0x00000001
    db 0x66, 0x67, 0x8D, 0xBC, 0x2D, 0xDE, 0x76, 0xDF, 0x90
    cmp edi, 0x90DF76E0
    je ok528
    mov eax, edi
    mov dx, 528
    jmp fail
ok528:
    ; case 529: lea eax, [esi+ebp*1+disp32]
    mov esi, 0x130DCDA7
    mov ebp, 0x712ABD54
    db 0x66, 0x67, 0x8D, 0x84, 0x2E, 0xCD, 0xDA, 0xD1, 0x8D
    cmp eax, 0x120A65C8
    je ok529
    mov dx, 529
    jmp fail
ok529:
    ; case 530: lea ecx, [edi+ebp*1+disp32]
    mov edi, 0x7D7070BF
    mov ebp, 0x74A98CAA
    db 0x66, 0x67, 0x8D, 0x8C, 0x2F, 0x9F, 0xCD, 0xBA, 0x0C
    cmp ecx, 0xFED4CB08
    je ok530
    mov eax, ecx
    mov dx, 530
    jmp fail
ok530:
    ; case 531: lea edx, [eax+esi*1+disp32]
    mov eax, 0x45D99A22
    mov esi, 0x00010000
    db 0x66, 0x67, 0x8D, 0x94, 0x30, 0x38, 0xD1, 0x90, 0xFF
    cmp edx, 0x456B6B5A
    je ok531
    mov eax, edx
    mov dx, 531
    jmp fail
ok531:
    ; case 532: lea ebx, [ecx+esi*1+disp32]
    mov ecx, 0x3AB1559F
    mov esi, 0x1C1EB793
    db 0x66, 0x67, 0x8D, 0x9C, 0x31, 0x0B, 0x0F, 0x00, 0xAC
    cmp ebx, 0x02D01C3D
    je ok532
    mov eax, ebx
    mov dx, 532
    jmp fail
ok532:
    ; case 533: lea esp, [edx+esi*1+disp32]
    mov edx, 0xFFFFFFFF
    mov esi, 0x81B40F66
    db 0x66, 0x67, 0x8D, 0xA4, 0x32, 0x86, 0x18, 0x6D, 0xD8
    cmp esp, 0x5A2127EB
    je ok533
    mov eax, esp
    mov dx, 533
    jmp fail
ok533:
    ; case 534: lea ebp, [ebx+esi*1+disp32]
    mov ebx, 0xAD7D77C5
    mov esi, 0xE8D91FB4
    db 0x66, 0x67, 0x8D, 0xAC, 0x33, 0x1D, 0xEA, 0x0D, 0xF2
    cmp ebp, 0x88648196
    je ok534
    mov eax, ebp
    mov dx, 534
    jmp fail
ok534:
    ; case 535: lea esi, [esp+esi*1+disp32]
    mov esp, 0x7FFFFFFF
    mov esi, 0x00000001
    db 0x66, 0x67, 0x8D, 0xB4, 0x34, 0x8B, 0xEE, 0xCD, 0x4C
    cmp esi, 0xCCCDEE8B
    je ok535
    mov eax, esi
    mov dx, 535
    jmp fail
ok535:
    ; case 536: lea edi, [ebp+esi*1+disp32]
    mov ebp, 0xFCDAE689
    mov esi, 0x87A78DC5
    db 0x66, 0x67, 0x8D, 0xBC, 0x35, 0x31, 0x3E, 0x20, 0xDD
    cmp edi, 0x61A2B27F
    je ok536
    mov eax, edi
    mov dx, 536
    jmp fail
ok536:
    ; case 537: lea eax, [esi+esi*1+disp32]
    mov esi, 0x5A7C5123
    db 0x66, 0x67, 0x8D, 0x84, 0x36, 0x20, 0x78, 0x14, 0xA3
    cmp eax, 0x580D1A66
    je ok537
    mov dx, 537
    jmp fail
ok537:
    ; case 538: lea ecx, [edi+esi*1+disp32]
    mov edi, 0x2396B653
    mov esi, 0x4546F7EA
    db 0x66, 0x67, 0x8D, 0x8C, 0x37, 0x39, 0x63, 0xF8, 0xB6
    cmp ecx, 0x1FD61176
    je ok538
    mov eax, ecx
    mov dx, 538
    jmp fail
ok538:
    ; case 539: lea edx, [eax+edi*1+disp32]
    mov eax, 0x28AEC684
    mov edi, 0x6EE2D29D
    db 0x66, 0x67, 0x8D, 0x94, 0x38, 0x02, 0x73, 0x29, 0x67
    cmp edx, 0xFEBB0C23
    je ok539
    mov eax, edx
    mov dx, 539
    jmp fail
ok539:
    ; case 540: lea ebx, [ecx+edi*1+disp32]
    mov ecx, 0x00008000
    mov edi, 0x00008000
    db 0x66, 0x67, 0x8D, 0x9C, 0x39, 0x3C, 0x51, 0xDF, 0x01
    cmp ebx, 0x01E0513C
    je ok540
    mov eax, ebx
    mov dx, 540
    jmp fail
ok540:
    ; case 541: lea esp, [edx+edi*1+disp32]
    mov edx, 0x6B4E1EB3
    mov edi, 0x33B0ADD9
    db 0x66, 0x67, 0x8D, 0xA4, 0x3A, 0x33, 0x68, 0xE9, 0x29
    cmp esp, 0xC8E834BF
    je ok541
    mov eax, esp
    mov dx, 541
    jmp fail
ok541:
    ; case 542: lea ebp, [ebx+edi*1+disp32]
    mov ebx, 0x03522391
    mov edi, 0x42290A5C
    db 0x66, 0x67, 0x8D, 0xAC, 0x3B, 0x90, 0x28, 0x91, 0x54
    cmp ebp, 0x9A0C567D
    je ok542
    mov eax, ebp
    mov dx, 542
    jmp fail
ok542:
    ; case 543: lea esi, [esp+edi*1+disp32]
    mov esp, 0xFFFF0000
    mov edi, 0xB7048F99
    db 0x66, 0x67, 0x8D, 0xB4, 0x3C, 0xBF, 0xFE, 0x30, 0x28
    cmp esi, 0xDF348E58
    je ok543
    mov eax, esi
    mov dx, 543
    jmp fail
ok543:
    ; case 544: lea edi, [ebp+edi*1+disp32]
    mov ebp, 0xB19C9143
    mov edi, 0xD87C6AE6
    db 0x66, 0x67, 0x8D, 0xBC, 0x3D, 0x94, 0x21, 0x7E, 0x85
    cmp edi, 0x0F971DBD
    je ok544
    mov eax, edi
    mov dx, 544
    jmp fail
ok544:
    ; case 545: lea eax, [esi+edi*1+disp32]
    mov esi, 0x00008000
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0x84, 0x3E, 0xEE, 0x29, 0x8B, 0xCB
    cmp eax, 0x4B8BA9EE
    je ok545
    mov dx, 545
    jmp fail
ok545:
    ; case 546: lea ecx, [edi+edi*1+disp32]
    mov edi, 0x46DD71F9
    db 0x66, 0x67, 0x8D, 0x8C, 0x3F, 0x0E, 0x78, 0x42, 0x91
    cmp ecx, 0x1EFD5C00
    je ok546
    mov eax, ecx
    mov dx, 546
    jmp fail
ok546:
    ; case 547: lea edx, [eax+eax*2+disp32]
    mov eax, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x94, 0x40, 0x92, 0x21, 0x53, 0x99
    cmp edx, 0x9956218F
    je ok547
    mov eax, edx
    mov dx, 547
    jmp fail
ok547:
    ; case 548: lea ebx, [ecx+eax*2+disp32]
    mov ecx, 0x00007FFF
    mov eax, 0xE3CB5DF7
    db 0x66, 0x67, 0x8D, 0x9C, 0x41, 0xA8, 0xF5, 0x53, 0x7F
    cmp ebx, 0x46EB3195
    je ok548
    mov eax, ebx
    mov dx, 548
    jmp fail
ok548:
    ; case 549: lea esp, [edx+eax*2+disp32]
    mov edx, 0xD959C8C8
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0xA4, 0x42, 0x16, 0x4C, 0xE9, 0x5D
    cmp esp, 0x374314E0
    je ok549
    mov eax, esp
    mov dx, 549
    jmp fail
ok549:
    ; case 550: lea ebp, [ebx+eax*2+disp32]
    mov ebx, 0xDD3DDCF8
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0xAC, 0x43, 0x9B, 0x13, 0x82, 0x98
    cmp ebp, 0x75C1F093
    je ok550
    mov eax, ebp
    mov dx, 550
    jmp fail
ok550:
    ; case 551: lea esi, [esp+eax*2+disp32]
    mov esp, 0x43DD2EEE
    mov eax, 0xA959C932
    db 0x66, 0x67, 0x8D, 0xB4, 0x44, 0x83, 0x04, 0x0D, 0x15
    cmp esi, 0xAB9DC5D5
    je ok551
    mov eax, esi
    mov dx, 551
    jmp fail
ok551:
    ; case 552: lea edi, [ebp+eax*2+disp32]
    mov ebp, 0xFFFF0000
    mov eax, 0x157FC6DB
    db 0x66, 0x67, 0x8D, 0xBC, 0x45, 0xBC, 0x39, 0x79, 0xFC
    cmp edi, 0x2777C772
    je ok552
    mov eax, edi
    mov dx, 552
    jmp fail
ok552:
    ; case 553: lea eax, [esi+eax*2+disp32]
    mov esi, 0xA6355CC4
    mov eax, 0x00000001
    db 0x66, 0x67, 0x8D, 0x84, 0x46, 0x76, 0xE2, 0xA0, 0x35
    cmp eax, 0xDBD63F3C
    je ok553
    mov dx, 553
    jmp fail
ok553:
    ; case 554: lea ecx, [edi+eax*2+disp32]
    mov edi, 0x0F62489F
    mov eax, 0x37798859
    db 0x66, 0x67, 0x8D, 0x8C, 0x47, 0x5D, 0x4F, 0x0A, 0x6A
    cmp ecx, 0xE85FA8AE
    je ok554
    mov eax, ecx
    mov dx, 554
    jmp fail
ok554:
    ; case 555: lea edx, [eax+ecx*2+disp32]
    mov eax, 0x473FBCF8
    mov ecx, 0x4635E5D1
    db 0x66, 0x67, 0x8D, 0x94, 0x48, 0xD6, 0xC6, 0xFD, 0x52
    cmp edx, 0x26A94F70
    je ok555
    mov eax, edx
    mov dx, 555
    jmp fail
ok555:
    ; case 556: lea ebx, [ecx+ecx*2+disp32]
    mov ecx, 0xAAD9BE46
    db 0x66, 0x67, 0x8D, 0x9C, 0x49, 0x47, 0xF9, 0x86, 0x2E
    cmp ebx, 0x2F143419
    je ok556
    mov eax, ebx
    mov dx, 556
    jmp fail
ok556:
    ; case 557: lea esp, [edx+ecx*2+disp32]
    mov edx, 0x72DF94AA
    mov ecx, 0x270CCAE1
    db 0x66, 0x67, 0x8D, 0xA4, 0x4A, 0x7A, 0x1C, 0x79, 0x53
    cmp esp, 0x147246E6
    je ok557
    mov eax, esp
    mov dx, 557
    jmp fail
ok557:
    ; case 558: lea ebp, [ebx+ecx*2+disp32]
    mov ebx, 0x260CC5CD
    mov ecx, 0xA0123BD5
    db 0x66, 0x67, 0x8D, 0xAC, 0x4B, 0xC0, 0x99, 0x9D, 0xC7
    cmp ebp, 0x2DCED737
    je ok558
    mov eax, ebp
    mov dx, 558
    jmp fail
ok558:
    ; case 559: lea esi, [esp+ecx*2+disp32]
    mov esp, 0xD64794B8
    mov ecx, 0xDD58E25C
    db 0x66, 0x67, 0x8D, 0xB4, 0x4C, 0xD6, 0x78, 0x2C, 0xF5
    cmp esi, 0x8625D246
    je ok559
    mov eax, esi
    mov dx, 559
    jmp fail
ok559:
    ; case 560: lea edi, [ebp+ecx*2+disp32]
    mov ebp, 0x0FFF61C8
    mov ecx, 0xBBC5830F
    db 0x66, 0x67, 0x8D, 0xBC, 0x4D, 0x2E, 0x97, 0x5C, 0x39
    cmp edi, 0xC0E6FF14
    je ok560
    mov eax, edi
    mov dx, 560
    jmp fail
ok560:
    ; case 561: lea eax, [esi+ecx*2+disp32]
    mov esi, 0x00000000
    mov ecx, 0x00010000
    db 0x66, 0x67, 0x8D, 0x84, 0x4E, 0xBD, 0x02, 0x80, 0x71
    cmp eax, 0x718202BD
    je ok561
    mov dx, 561
    jmp fail
ok561:
    ; case 562: lea ecx, [edi+ecx*2+disp32]
    mov edi, 0xA60350D5
    mov ecx, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0x8C, 0x4F, 0xC8, 0xCC, 0x2C, 0xC2
    cmp ecx, 0x682E1D9D
    je ok562
    mov eax, ecx
    mov dx, 562
    jmp fail
ok562:
    ; case 563: lea edx, [eax+edx*2+disp32]
    mov eax, 0x21BACFBE
    mov edx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x94, 0x50, 0xFE, 0x8B, 0x7A, 0xCE
    cmp edx, 0xF0355BBA
    je ok563
    mov eax, edx
    mov dx, 563
    jmp fail
ok563:
    ; case 564: lea ebx, [ecx+edx*2+disp32]
    mov ecx, 0xFFFFFFFF
    mov edx, 0x25A58D9C
    db 0x66, 0x67, 0x8D, 0x9C, 0x51, 0x56, 0x9C, 0xC3, 0xC5
    cmp ebx, 0x110EB78D
    je ok564
    mov eax, ebx
    mov dx, 564
    jmp fail
ok564:
    ; case 565: lea esp, [edx+edx*2+disp32]
    mov edx, 0x00000000
    db 0x66, 0x67, 0x8D, 0xA4, 0x52, 0xFB, 0x88, 0xF3, 0x57
    cmp esp, 0x57F388FB
    je ok565
    mov eax, esp
    mov dx, 565
    jmp fail
ok565:
    ; case 566: lea ebp, [ebx+edx*2+disp32]
    mov ebx, 0x80000000
    mov edx, 0x71DC40D6
    db 0x66, 0x67, 0x8D, 0xAC, 0x53, 0xAB, 0x85, 0x20, 0x72
    cmp ebp, 0xD5D90757
    je ok566
    mov eax, ebp
    mov dx, 566
    jmp fail
ok566:
    ; case 567: lea esi, [esp+edx*2+disp32]
    mov esp, 0xF6498613
    mov edx, 0x42D077B7
    db 0x66, 0x67, 0x8D, 0xB4, 0x54, 0xD7, 0xD5, 0x81, 0x35
    cmp esi, 0xB16C4B58
    je ok567
    mov eax, esi
    mov dx, 567
    jmp fail
ok567:
    ; case 568: lea edi, [ebp+edx*2+disp32]
    mov ebp, 0x9856A92B
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xBC, 0x55, 0x5D, 0xF6, 0xCB, 0xB5
    cmp edi, 0x4E229F8A
    je ok568
    mov eax, edi
    mov dx, 568
    jmp fail
ok568:
    ; case 569: lea eax, [esi+edx*2+disp32]
    mov esi, 0x676015FD
    mov edx, 0xA6E228A2
    db 0x66, 0x67, 0x8D, 0x84, 0x56, 0xF3, 0xB4, 0xCA, 0x08
    cmp eax, 0xBDEF1C34
    je ok569
    mov dx, 569
    jmp fail
ok569:
    ; case 570: lea ecx, [edi+edx*2+disp32]
    mov edi, 0xCB1178B9
    mov edx, 0xB0A120FB
    db 0x66, 0x67, 0x8D, 0x8C, 0x57, 0xD5, 0xE9, 0x34, 0x37
    cmp ecx, 0x6388A484
    je ok570
    mov eax, ecx
    mov dx, 570
    jmp fail
ok570:
    ; case 571: lea edx, [eax+ebx*2+disp32]
    mov eax, 0x00000000
    mov ebx, 0x92EC1535
    db 0x66, 0x67, 0x8D, 0x94, 0x58, 0x03, 0xF6, 0x1F, 0x9F
    cmp edx, 0xC4F8206D
    je ok571
    mov eax, edx
    mov dx, 571
    jmp fail
ok571:
    ; case 572: lea ebx, [ecx+ebx*2+disp32]
    mov ecx, 0x7B9C45BE
    mov ebx, 0x3BCEE801
    db 0x66, 0x67, 0x8D, 0x9C, 0x59, 0xC5, 0x3A, 0xD4, 0x0A
    cmp ebx, 0xFE0E5085
    je ok572
    mov eax, ebx
    mov dx, 572
    jmp fail
ok572:
    ; case 573: lea esp, [edx+ebx*2+disp32]
    mov edx, 0x00008000
    mov ebx, 0x3128D2C0
    db 0x66, 0x67, 0x8D, 0xA4, 0x5A, 0x34, 0xC0, 0x5F, 0x40
    cmp esp, 0xA2B1E5B4
    je ok573
    mov eax, esp
    mov dx, 573
    jmp fail
ok573:
    ; case 574: lea ebp, [ebx+ebx*2+disp32]
    mov ebx, 0xD0BB14B4
    db 0x66, 0x67, 0x8D, 0xAC, 0x5B, 0x0A, 0x12, 0xCF, 0x3D
    cmp ebp, 0xB0005026
    je ok574
    mov eax, ebp
    mov dx, 574
    jmp fail
ok574:
    ; case 575: lea esi, [esp+ebx*2+disp32]
    mov esp, 0x7FFFFFFF
    mov ebx, 0x08381C3D
    db 0x66, 0x67, 0x8D, 0xB4, 0x5C, 0xAA, 0x42, 0x79, 0x69
    cmp esi, 0xF9E97B23
    je ok575
    mov eax, esi
    mov dx, 575
    jmp fail
ok575:
    ; case 576: lea edi, [ebp+ebx*2+disp32]
    mov ebp, 0x812336BB
    mov ebx, 0x624BD412
    db 0x66, 0x67, 0x8D, 0xBC, 0x5D, 0x3D, 0x16, 0x9D, 0x63
    cmp edi, 0xA957F51C
    je ok576
    mov eax, edi
    mov dx, 576
    jmp fail
ok576:
    ; case 577: lea eax, [esi+ebx*2+disp32]
    mov esi, 0xF2A4666D
    mov ebx, 0xF369C4EE
    db 0x66, 0x67, 0x8D, 0x84, 0x5E, 0x07, 0x25, 0x4D, 0x3C
    cmp eax, 0x15C51550
    je ok577
    mov dx, 577
    jmp fail
ok577:
    ; case 578: lea ecx, [edi+ebx*2+disp32]
    mov edi, 0xB0ABA17E
    mov ebx, 0x80000000
    db 0x66, 0x67, 0x8D, 0x8C, 0x5F, 0x53, 0xC1, 0xE7, 0x70
    cmp ecx, 0x219362D1
    je ok578
    mov eax, ecx
    mov dx, 578
    jmp fail
ok578:
    ; case 579: lea edx, [eax+ebp*2+disp32]
    mov eax, 0xB2E8C903
    mov ebp, 0x7C7C8FD3
    db 0x66, 0x67, 0x8D, 0x94, 0x68, 0xCE, 0x89, 0xCE, 0xFD
    cmp edx, 0xA9B07277
    je ok579
    mov eax, edx
    mov dx, 579
    jmp fail
ok579:
    ; case 580: lea ebx, [ecx+ebp*2+disp32]
    mov ecx, 0x00007FFF
    mov ebp, 0x77201EA9
    db 0x66, 0x67, 0x8D, 0x9C, 0x69, 0x5D, 0x28, 0xC6, 0xB5
    cmp ebx, 0xA406E5AE
    je ok580
    mov eax, ebx
    mov dx, 580
    jmp fail
ok580:
    ; case 581: lea esp, [edx+ebp*2+disp32]
    mov edx, 0x1EF317CA
    mov ebp, 0x693B45A3
    db 0x66, 0x67, 0x8D, 0xA4, 0x6A, 0xC2, 0xC7, 0xF4, 0x43
    cmp esp, 0x355E6AD2
    je ok581
    mov eax, esp
    mov dx, 581
    jmp fail
ok581:
    ; case 582: lea ebp, [ebx+ebp*2+disp32]
    mov ebx, 0x40649526
    mov ebp, 0x241A294A
    db 0x66, 0x67, 0x8D, 0xAC, 0x6B, 0x21, 0xD6, 0x8A, 0x11
    cmp ebp, 0x9A23BDDB
    je ok582
    mov eax, ebp
    mov dx, 582
    jmp fail
ok582:
    ; case 583: lea esi, [esp+ebp*2+disp32]
    mov esp, 0x3FF0C48B
    mov ebp, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0xB4, 0x6C, 0xA1, 0x74, 0x3B, 0x25
    cmp esi, 0x652D392A
    je ok583
    mov eax, esi
    mov dx, 583
    jmp fail
ok583:
    ; case 584: lea edi, [ebp+ebp*2+disp32]
    mov ebp, 0x73CC512B
    db 0x66, 0x67, 0x8D, 0xBC, 0x6D, 0xBC, 0x9E, 0x66, 0xAB
    cmp edi, 0x06CB923D
    je ok584
    mov eax, edi
    mov dx, 584
    jmp fail
ok584:
    ; case 585: lea eax, [esi+ebp*2+disp32]
    mov esi, 0x00008000
    mov ebp, 0x5B91CC1C
    db 0x66, 0x67, 0x8D, 0x84, 0x6E, 0x25, 0x7F, 0xBC, 0xCC
    cmp eax, 0x83E0975D
    je ok585
    mov dx, 585
    jmp fail
ok585:
    ; case 586: lea ecx, [edi+ebp*2+disp32]
    mov edi, 0x6CCCC45B
    mov ebp, 0xA1D9D06C
    db 0x66, 0x67, 0x8D, 0x8C, 0x6F, 0x9D, 0xB2, 0xEA, 0x6C
    cmp ecx, 0x1D6B17D0
    je ok586
    mov eax, ecx
    mov dx, 586
    jmp fail
ok586:
    ; case 587: lea edx, [eax+esi*2+disp32]
    mov eax, 0xE788A575
    mov esi, 0x8E2394E9
    db 0x66, 0x67, 0x8D, 0x94, 0x70, 0x6B, 0x09, 0xB1, 0x63
    cmp edx, 0x6780D8B2
    je ok587
    mov eax, edx
    mov dx, 587
    jmp fail
ok587:
    ; case 588: lea ebx, [ecx+esi*2+disp32]
    mov ecx, 0x3EB21F4B
    mov esi, 0x00008000
    db 0x66, 0x67, 0x8D, 0x9C, 0x71, 0x94, 0x00, 0x9E, 0xF3
    cmp ebx, 0x32511FDF
    je ok588
    mov eax, ebx
    mov dx, 588
    jmp fail
ok588:
    ; case 589: lea esp, [edx+esi*2+disp32]
    mov edx, 0x3E13D5F9
    mov esi, 0x97E03C97
    db 0x66, 0x67, 0x8D, 0xA4, 0x72, 0xFF, 0xB0, 0x89, 0xCA
    cmp esp, 0x385E0026
    je ok589
    mov eax, esp
    mov dx, 589
    jmp fail
ok589:
    ; case 590: lea ebp, [ebx+esi*2+disp32]
    mov ebx, 0x00008000
    mov esi, 0x0B70D0DC
    db 0x66, 0x67, 0x8D, 0xAC, 0x73, 0x75, 0x54, 0x0D, 0x1D
    cmp ebp, 0x33EF762D
    je ok590
    mov eax, ebp
    mov dx, 590
    jmp fail
ok590:
    ; case 591: lea esi, [esp+esi*2+disp32]
    mov esp, 0x74402304
    mov esi, 0xFE1C87FC
    db 0x66, 0x67, 0x8D, 0xB4, 0x74, 0xB4, 0x3C, 0xCC, 0xCE
    cmp esi, 0x3F456FB0
    je ok591
    mov eax, esi
    mov dx, 591
    jmp fail
ok591:
    ; case 592: lea edi, [ebp+esi*2+disp32]
    mov ebp, 0xF637238A
    mov esi, 0x80000000
    db 0x66, 0x67, 0x8D, 0xBC, 0x75, 0xF0, 0x37, 0x47, 0x18
    cmp edi, 0x0E7E5B7A
    je ok592
    mov eax, edi
    mov dx, 592
    jmp fail
ok592:
    ; case 593: lea eax, [esi+esi*2+disp32]
    mov esi, 0x58AB39DC
    db 0x66, 0x67, 0x8D, 0x84, 0x76, 0x0F, 0xD8, 0x8C, 0x9C
    cmp eax, 0xA68E85A3
    je ok593
    mov dx, 593
    jmp fail
ok593:
    ; case 594: lea ecx, [edi+esi*2+disp32]
    mov edi, 0x00000000
    mov esi, 0xD9558CF3
    db 0x66, 0x67, 0x8D, 0x8C, 0x77, 0xA3, 0x6C, 0x29, 0x4F
    cmp ecx, 0x01D48689
    je ok594
    mov eax, ecx
    mov dx, 594
    jmp fail
ok594:
    ; case 595: lea edx, [eax+edi*2+disp32]
    mov eax, 0xBBE17E39
    mov edi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x94, 0x78, 0x70, 0x01, 0xAA, 0x25
    cmp edx, 0xE18D7FA7
    je ok595
    mov eax, edx
    mov dx, 595
    jmp fail
ok595:
    ; case 596: lea ebx, [ecx+edi*2+disp32]
    mov ecx, 0xE86B8451
    mov edi, 0x94FA680E
    db 0x66, 0x67, 0x8D, 0x9C, 0x79, 0xDF, 0xEF, 0x0C, 0x2F
    cmp ebx, 0x416D444C
    je ok596
    mov eax, ebx
    mov dx, 596
    jmp fail
ok596:
    ; case 597: lea esp, [edx+edi*2+disp32]
    mov edx, 0x00000001
    mov edi, 0x32E5EA74
    db 0x66, 0x67, 0x8D, 0xA4, 0x7A, 0x6C, 0xB9, 0x6C, 0xC6
    cmp esp, 0x2C388E55
    je ok597
    mov eax, esp
    mov dx, 597
    jmp fail
ok597:
    ; case 598: lea ebp, [ebx+edi*2+disp32]
    mov ebx, 0x00000000
    mov edi, 0x95C8B41B
    db 0x66, 0x67, 0x8D, 0xAC, 0x7B, 0xEF, 0x10, 0x64, 0xE8
    cmp ebp, 0x13F57925
    je ok598
    mov eax, ebp
    mov dx, 598
    jmp fail
ok598:
    ; case 599: lea esi, [esp+edi*2+disp32]
    mov esp, 0xEC88155E
    mov edi, 0x90080FC2
    db 0x66, 0x67, 0x8D, 0xB4, 0x7C, 0x53, 0x28, 0x41, 0x92
    cmp esi, 0x9ED95D35
    je ok599
    mov eax, esi
    mov dx, 599
    jmp fail
ok599:
    ; case 600: lea edi, [ebp+edi*2+disp32]
    mov ebp, 0x70C800E5
    mov edi, 0x4FE10148
    db 0x66, 0x67, 0x8D, 0xBC, 0x7D, 0xA1, 0xC8, 0x08, 0xA2
    cmp edi, 0xB292CC16
    je ok600
    mov eax, edi
    mov dx, 600
    jmp fail
ok600:
    ; case 601: lea eax, [esi+edi*2+disp32]
    mov esi, 0xE2458828
    mov edi, 0xD84A25DF
    db 0x66, 0x67, 0x8D, 0x84, 0x7E, 0xDB, 0x08, 0xE8, 0xBF
    cmp eax, 0x52C1DCC1
    je ok601
    mov dx, 601
    jmp fail
ok601:
    ; case 602: lea ecx, [edi+edi*2+disp32]
    mov edi, 0x6DA77676
    db 0x66, 0x67, 0x8D, 0x8C, 0x7F, 0xF1, 0x66, 0x6E, 0x32
    cmp ecx, 0x7B64CA53
    je ok602
    mov eax, ecx
    mov dx, 602
    jmp fail
ok602:
    ; case 603: lea edx, [eax+eax*4+disp32]
    mov eax, 0xD3BACC7E
    db 0x66, 0x67, 0x8D, 0x94, 0x80, 0x91, 0xBC, 0x8F, 0x3F
    cmp edx, 0x6235BB07
    je ok603
    mov eax, edx
    mov dx, 603
    jmp fail
ok603:
    ; case 604: lea ebx, [ecx+eax*4+disp32]
    mov ecx, 0x9A39CE75
    mov eax, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x9C, 0x81, 0x91, 0x7D, 0xFE, 0xA9
    cmp ebx, 0x44384C02
    je ok604
    mov eax, ebx
    mov dx, 604
    jmp fail
ok604:
    ; case 605: lea esp, [edx+eax*4+disp32]
    mov edx, 0xC4ADC76E
    mov eax, 0x0B35AA51
    db 0x66, 0x67, 0x8D, 0xA4, 0x82, 0x31, 0xA8, 0xBF, 0x91
    cmp esp, 0x834418E3
    je ok605
    mov eax, esp
    mov dx, 605
    jmp fail
ok605:
    ; case 606: lea ebp, [ebx+eax*4+disp32]
    mov ebx, 0x6319FFC5
    mov eax, 0xFFFF0000
    db 0x66, 0x67, 0x8D, 0xAC, 0x83, 0x31, 0xE4, 0x86, 0x72
    cmp ebp, 0xD59CE3F6
    je ok606
    mov eax, ebp
    mov dx, 606
    jmp fail
ok606:
    ; case 607: lea esi, [esp+eax*4+disp32]
    mov esp, 0x00000000
    mov eax, 0x80000000
    db 0x66, 0x67, 0x8D, 0xB4, 0x84, 0x13, 0xC7, 0x92, 0x2E
    cmp esi, 0x2E92C713
    je ok607
    mov eax, esi
    mov dx, 607
    jmp fail
ok607:
    ; case 608: lea edi, [ebp+eax*4+disp32]
    mov ebp, 0xFF6BFA02
    mov eax, 0x67E86CD7
    db 0x66, 0x67, 0x8D, 0xBC, 0x85, 0x11, 0xAC, 0x1C, 0xC2
    cmp edi, 0x612A596F
    je ok608
    mov eax, edi
    mov dx, 608
    jmp fail
ok608:
    ; case 609: lea eax, [esi+eax*4+disp32]
    mov esi, 0x00000000
    mov eax, 0xFD0FCFC1
    db 0x66, 0x67, 0x8D, 0x84, 0x86, 0x81, 0x61, 0x73, 0x31
    cmp eax, 0x25B2A085
    je ok609
    mov dx, 609
    jmp fail
ok609:
    ; case 610: lea ecx, [edi+eax*4+disp32]
    mov edi, 0xBA1BB283
    mov eax, 0x483B93F0
    db 0x66, 0x67, 0x8D, 0x8C, 0x87, 0xE5, 0x16, 0x76, 0xF2
    cmp ecx, 0xCD801928
    je ok610
    mov eax, ecx
    mov dx, 610
    jmp fail
ok610:
    ; case 611: lea edx, [eax+ecx*4+disp32]
    mov eax, 0x023C9F15
    mov ecx, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0x94, 0x88, 0xCA, 0x17, 0x2A, 0xF5
    cmp edx, 0xF766B6DB
    je ok611
    mov eax, edx
    mov dx, 611
    jmp fail
ok611:
    ; case 612: lea ebx, [ecx+ecx*4+disp32]
    mov ecx, 0x41E44291
    db 0x66, 0x67, 0x8D, 0x9C, 0x89, 0xCB, 0x59, 0x48, 0x14
    cmp ebx, 0x5DBDA6A0
    je ok612
    mov eax, ebx
    mov dx, 612
    jmp fail
ok612:
    ; case 613: lea esp, [edx+ecx*4+disp32]
    mov edx, 0x0000FFFF
    mov ecx, 0xE1C27D57
    db 0x66, 0x67, 0x8D, 0xA4, 0x8A, 0x94, 0x76, 0xDE, 0x55
    cmp esp, 0xDCE96BEF
    je ok613
    mov eax, esp
    mov dx, 613
    jmp fail
ok613:
    ; case 614: lea ebp, [ebx+ecx*4+disp32]
    mov ebx, 0x7FFFFFFF
    mov ecx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0x8B, 0x25, 0xC1, 0xA9, 0x9F
    cmp ebp, 0x1FA9C120
    je ok614
    mov eax, ebp
    mov dx, 614
    jmp fail
ok614:
    ; case 615: lea esi, [esp+ecx*4+disp32]
    mov esp, 0x27D56725
    mov ecx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xB4, 0x8C, 0x26, 0xA8, 0x32, 0x95
    cmp esi, 0xBD080F4F
    je ok615
    mov eax, esi
    mov dx, 615
    jmp fail
ok615:
    ; case 616: lea edi, [ebp+ecx*4+disp32]
    mov ebp, 0xAC16FA69
    mov ecx, 0x00000000
    db 0x66, 0x67, 0x8D, 0xBC, 0x8D, 0x34, 0x46, 0x4A, 0x9C
    cmp edi, 0x4861409D
    je ok616
    mov eax, edi
    mov dx, 616
    jmp fail
ok616:
    ; case 617: lea eax, [esi+ecx*4+disp32]
    mov esi, 0x00008000
    mov ecx, 0x9DF4C74E
    db 0x66, 0x67, 0x8D, 0x84, 0x8E, 0x13, 0x8B, 0x3A, 0x04
    cmp eax, 0x7C0E284B
    je ok617
    mov dx, 617
    jmp fail
ok617:
    ; case 618: lea ecx, [edi+ecx*4+disp32]
    mov edi, 0x174F2B9C
    mov ecx, 0x29C6D422
    db 0x66, 0x67, 0x8D, 0x8C, 0x8F, 0xE7, 0xAA, 0x80, 0x03
    cmp ecx, 0xC1EB270B
    je ok618
    mov eax, ecx
    mov dx, 618
    jmp fail
ok618:
    ; case 619: lea edx, [eax+edx*4+disp32]
    mov eax, 0x4D6A48C9
    mov edx, 0x9203AD8C
    db 0x66, 0x67, 0x8D, 0x94, 0x90, 0xC3, 0x75, 0x83, 0x38
    cmp edx, 0xCDFC74BC
    je ok619
    mov eax, edx
    mov dx, 619
    jmp fail
ok619:
    ; case 620: lea ebx, [ecx+edx*4+disp32]
    mov ecx, 0x01633BEC
    mov edx, 0xED9BED5F
    db 0x66, 0x67, 0x8D, 0x9C, 0x91, 0xB7, 0xF0, 0xF0, 0x88
    cmp ebx, 0x40C3E21F
    je ok620
    mov eax, ebx
    mov dx, 620
    jmp fail
ok620:
    ; case 621: lea esp, [edx+edx*4+disp32]
    mov edx, 0x0961C2AA
    db 0x66, 0x67, 0x8D, 0xA4, 0x92, 0x59, 0x41, 0x54, 0x4F
    cmp esp, 0x7E3D0EAB
    je ok621
    mov eax, esp
    mov dx, 621
    jmp fail
ok621:
    ; case 622: lea ebp, [ebx+edx*4+disp32]
    mov ebx, 0x45586DF4
    mov edx, 0x00008000
    db 0x66, 0x67, 0x8D, 0xAC, 0x93, 0xE9, 0x7F, 0x31, 0xEB
    cmp ebp, 0x308BEDDD
    je ok622
    mov eax, ebp
    mov dx, 622
    jmp fail
ok622:
    ; case 623: lea esi, [esp+edx*4+disp32]
    mov esp, 0xF7F94533
    mov edx, 0x80000000
    db 0x66, 0x67, 0x8D, 0xB4, 0x94, 0x5C, 0xF0, 0x0B, 0xC1
    cmp esi, 0xB905358F
    je ok623
    mov eax, esi
    mov dx, 623
    jmp fail
ok623:
    ; case 624: lea edi, [ebp+edx*4+disp32]
    mov ebp, 0xFF77A9E3
    mov edx, 0x4871D633
    db 0x66, 0x67, 0x8D, 0xBC, 0x95, 0x05, 0xBB, 0x52, 0xA8
    cmp edi, 0xC991BDB4
    je ok624
    mov eax, edi
    mov dx, 624
    jmp fail
ok624:
    ; case 625: lea eax, [esi+edx*4+disp32]
    mov esi, 0x00000001
    mov edx, 0x3D9536A1
    db 0x66, 0x67, 0x8D, 0x84, 0x96, 0x73, 0x77, 0x72, 0x7C
    cmp eax, 0x72C751F8
    je ok625
    mov dx, 625
    jmp fail
ok625:
    ; case 626: lea ecx, [edi+edx*4+disp32]
    mov edi, 0x6DD744AE
    mov edx, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0x97, 0xC6, 0x90, 0x01, 0x2B
    cmp ecx, 0x98DCD570
    je ok626
    mov eax, ecx
    mov dx, 626
    jmp fail
ok626:
    ; case 627: lea edx, [eax+ebx*4+disp32]
    mov eax, 0xC47D904F
    mov ebx, 0x97B2EF45
    db 0x66, 0x67, 0x8D, 0x94, 0x98, 0xA7, 0x3B, 0x9B, 0x2F
    cmp edx, 0x52E4890A
    je ok627
    mov eax, edx
    mov dx, 627
    jmp fail
ok627:
    ; case 628: lea ebx, [ecx+ebx*4+disp32]
    mov ecx, 0xC48FB970
    mov ebx, 0xE8F95789
    db 0x66, 0x67, 0x8D, 0x9C, 0x99, 0x9D, 0x8B, 0xE3, 0xF6
    cmp ebx, 0x5F58A331
    je ok628
    mov eax, ebx
    mov dx, 628
    jmp fail
ok628:
    ; case 629: lea esp, [edx+ebx*4+disp32]
    mov edx, 0x7FFFFFFF
    mov ebx, 0xDC8961B3
    db 0x66, 0x67, 0x8D, 0xA4, 0x9A, 0x4B, 0x16, 0x25, 0x2B
    cmp esp, 0x1D4A9D16
    je ok629
    mov eax, esp
    mov dx, 629
    jmp fail
ok629:
    ; case 630: lea ebp, [ebx+ebx*4+disp32]
    mov ebx, 0xD1747412
    db 0x66, 0x67, 0x8D, 0xAC, 0x9B, 0x0C, 0x6C, 0x60, 0x84
    cmp ebp, 0x9BA6B066
    je ok630
    mov eax, ebp
    mov dx, 630
    jmp fail
ok630:
    ; case 631: lea esi, [esp+ebx*4+disp32]
    mov esp, 0x64EE48D4
    mov ebx, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0xB4, 0x9C, 0x56, 0x51, 0xAF, 0xBE
    cmp esi, 0x239D9A26
    je ok631
    mov eax, esi
    mov dx, 631
    jmp fail
ok631:
    ; case 632: lea edi, [ebp+ebx*4+disp32]
    mov ebp, 0xFAF94A87
    mov ebx, 0xE9B649D0
    db 0x66, 0x67, 0x8D, 0xBC, 0x9D, 0x54, 0x6E, 0xBA, 0x5E
    cmp edi, 0x008CE01B
    je ok632
    mov eax, edi
    mov dx, 632
    jmp fail
ok632:
    ; case 633: lea eax, [esi+ebx*4+disp32]
    mov esi, 0xCB829F31
    mov ebx, 0x9CB92CC3
    db 0x66, 0x67, 0x8D, 0x84, 0x9E, 0xB3, 0xA8, 0x63, 0xEE
    cmp eax, 0x2CCAFAF0
    je ok633
    mov dx, 633
    jmp fail
ok633:
    ; case 634: lea ecx, [edi+ebx*4+disp32]
    mov edi, 0xCC8C9A62
    mov ebx, 0x4A646D6F
    db 0x66, 0x67, 0x8D, 0x8C, 0x9F, 0x0D, 0x63, 0x47, 0xD2
    cmp ecx, 0xC865B32B
    je ok634
    mov eax, ecx
    mov dx, 634
    jmp fail
ok634:
    ; case 635: lea edx, [eax+ebp*4+disp32]
    mov eax, 0xA23B9B10
    mov ebp, 0x5793DF0F
    db 0x66, 0x67, 0x8D, 0x94, 0xA8, 0xA1, 0x2B, 0x42, 0x29
    cmp edx, 0x29CD42ED
    je ok635
    mov eax, edx
    mov dx, 635
    jmp fail
ok635:
    ; case 636: lea ebx, [ecx+ebp*4+disp32]
    mov ecx, 0x00000000
    mov ebp, 0xB6591C79
    db 0x66, 0x67, 0x8D, 0x9C, 0xA9, 0xC0, 0x96, 0x1F, 0xCC
    cmp ebx, 0xA58408A4
    je ok636
    mov eax, ebx
    mov dx, 636
    jmp fail
ok636:
    ; case 637: lea esp, [edx+ebp*4+disp32]
    mov edx, 0x984EC44B
    mov ebp, 0x6E9881BE
    db 0x66, 0x67, 0x8D, 0xA4, 0xAA, 0x7F, 0xEE, 0xA6, 0x67
    cmp esp, 0xBA57B9C2
    je ok637
    mov eax, esp
    mov dx, 637
    jmp fail
ok637:
    ; case 638: lea ebp, [ebx+ebp*4+disp32]
    mov ebx, 0xFFFFFFFF
    mov ebp, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0xAC, 0xAB, 0x40, 0xF0, 0x72, 0x13
    cmp ebp, 0x1374F03B
    je ok638
    mov eax, ebp
    mov dx, 638
    jmp fail
ok638:
    ; case 639: lea esi, [esp+ebp*4+disp32]
    mov esp, 0xE45C4095
    mov ebp, 0x726FF63F
    db 0x66, 0x67, 0x8D, 0xB4, 0xAC, 0x3D, 0xAA, 0xBF, 0xCF
    cmp esi, 0x7DDBC3CE
    je ok639
    mov eax, esi
    mov dx, 639
    jmp fail
ok639:
    ; case 640: lea edi, [ebp+ebp*4+disp32]
    mov ebp, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xBC, 0xAD, 0x52, 0xE5, 0x74, 0xFA
    cmp edi, 0xFA74E54D
    je ok640
    mov eax, edi
    mov dx, 640
    jmp fail
ok640:
    ; case 641: lea eax, [esi+ebp*4+disp32]
    mov esi, 0x00008000
    mov ebp, 0x3991DF19
    db 0x66, 0x67, 0x8D, 0x84, 0xAE, 0xF6, 0xF7, 0x86, 0xBF
    cmp eax, 0xA5CEF45A
    je ok641
    mov dx, 641
    jmp fail
ok641:
    ; case 642: lea ecx, [edi+ebp*4+disp32]
    mov edi, 0x00000000
    mov ebp, 0xCE77464A
    db 0x66, 0x67, 0x8D, 0x8C, 0xAF, 0x6A, 0x5F, 0xED, 0xB5
    cmp ecx, 0xEFCA7892
    je ok642
    mov eax, ecx
    mov dx, 642
    jmp fail
ok642:
    ; case 643: lea edx, [eax+esi*4+disp32]
    mov eax, 0x0463C814
    mov esi, 0x7C5BDD15
    db 0x66, 0x67, 0x8D, 0x94, 0xB0, 0xE2, 0x15, 0x7B, 0x62
    cmp edx, 0x584E524A
    je ok643
    mov eax, edx
    mov dx, 643
    jmp fail
ok643:
    ; case 644: lea ebx, [ecx+esi*4+disp32]
    mov ecx, 0xC50F7C5C
    mov esi, 0xFA8B7E99
    db 0x66, 0x67, 0x8D, 0x9C, 0xB1, 0xF0, 0x96, 0xD8, 0x17
    cmp ebx, 0xC7160DB0
    je ok644
    mov eax, ebx
    mov dx, 644
    jmp fail
ok644:
    ; case 645: lea esp, [edx+esi*4+disp32]
    mov edx, 0x16FCF2FB
    mov esi, 0xE2F0A786
    db 0x66, 0x67, 0x8D, 0xA4, 0xB2, 0x48, 0xD1, 0xA0, 0x22
    cmp esp, 0xC560625B
    je ok645
    mov eax, esp
    mov dx, 645
    jmp fail
ok645:
    ; case 646: lea ebp, [ebx+esi*4+disp32]
    mov ebx, 0x64906B0E
    mov esi, 0xFFFFFFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0xB3, 0x24, 0x78, 0xC1, 0x96
    cmp ebp, 0xFB51E32E
    je ok646
    mov eax, ebp
    mov dx, 646
    jmp fail
ok646:
    ; case 647: lea esi, [esp+esi*4+disp32]
    mov esp, 0x7FFFFFFF
    mov esi, 0xDEC6846B
    db 0x66, 0x67, 0x8D, 0xB4, 0xB4, 0x33, 0x74, 0x0A, 0x52
    cmp esi, 0x4D2485DE
    je ok647
    mov eax, esi
    mov dx, 647
    jmp fail
ok647:
    ; case 648: lea edi, [ebp+esi*4+disp32]
    mov ebp, 0x5BC7F8C7
    mov esi, 0x4EE83F37
    db 0x66, 0x67, 0x8D, 0xBC, 0xB5, 0x4D, 0x05, 0x5A, 0xFB
    cmp edi, 0x92C2FAF0
    je ok648
    mov eax, edi
    mov dx, 648
    jmp fail
ok648:
    ; case 649: lea eax, [esi+esi*4+disp32]
    mov esi, 0xF393291D
    db 0x66, 0x67, 0x8D, 0x84, 0xB6, 0x8A, 0xF5, 0x8C, 0xE0
    cmp eax, 0xA26CC31B
    je ok649
    mov dx, 649
    jmp fail
ok649:
    ; case 650: lea ecx, [edi+esi*4+disp32]
    mov edi, 0xA8B73552
    mov esi, 0x20699E21
    db 0x66, 0x67, 0x8D, 0x8C, 0xB7, 0x70, 0x1F, 0xCF, 0x9D
    cmp ecx, 0xC82CCD46
    je ok650
    mov eax, ecx
    mov dx, 650
    jmp fail
ok650:
    ; case 651: lea edx, [eax+edi*4+disp32]
    mov eax, 0x6BE4BA9C
    mov edi, 0x39DD5F72
    db 0x66, 0x67, 0x8D, 0x94, 0xB8, 0x49, 0x84, 0x75, 0xDB
    cmp edx, 0x2ECFBCAD
    je ok651
    mov eax, edx
    mov dx, 651
    jmp fail
ok651:
    ; case 652: lea ebx, [ecx+edi*4+disp32]
    mov ecx, 0x0000FFFF
    mov edi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x9C, 0xB9, 0xFA, 0x80, 0x45, 0x26
    cmp ebx, 0x264A80F5
    je ok652
    mov eax, ebx
    mov dx, 652
    jmp fail
ok652:
    ; case 653: lea esp, [edx+edi*4+disp32]
    mov edx, 0x9D29AE3C
    mov edi, 0x1A945BF5
    db 0x66, 0x67, 0x8D, 0xA4, 0xBA, 0x92, 0x3A, 0xE8, 0xF6
    cmp esp, 0xFE6358A2
    je ok653
    mov eax, esp
    mov dx, 653
    jmp fail
ok653:
    ; case 654: lea ebp, [ebx+edi*4+disp32]
    mov ebx, 0x72CE4432
    mov edi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0xBB, 0xB8, 0xF6, 0x8B, 0xD8
    cmp ebp, 0x4B5E3AE6
    je ok654
    mov eax, ebp
    mov dx, 654
    jmp fail
ok654:
    ; case 655: lea esi, [esp+edi*4+disp32]
    mov esp, 0x7038A94E
    mov edi, 0xAF99A707
    db 0x66, 0x67, 0x8D, 0xB4, 0xBC, 0x40, 0xAD, 0x24, 0x6F
    cmp esi, 0x9DC3F2AA
    je ok655
    mov eax, esi
    mov dx, 655
    jmp fail
ok655:
    ; case 656: lea edi, [ebp+edi*4+disp32]
    mov ebp, 0x1F725B61
    mov edi, 0x80000000
    db 0x66, 0x67, 0x8D, 0xBC, 0xBD, 0xFA, 0x33, 0x9C, 0x49
    cmp edi, 0x690E8F5B
    je ok656
    mov eax, edi
    mov dx, 656
    jmp fail
ok656:
    ; case 657: lea eax, [esi+edi*4+disp32]
    mov esi, 0xFFFF0000
    mov edi, 0x030B959D
    db 0x66, 0x67, 0x8D, 0x84, 0xBE, 0x74, 0xD3, 0x29, 0x74
    cmp eax, 0x805729E8
    je ok657
    mov dx, 657
    jmp fail
ok657:
    ; case 658: lea ecx, [edi+edi*4+disp32]
    mov edi, 0x61D1EF95
    db 0x66, 0x67, 0x8D, 0x8C, 0xBF, 0x6B, 0x38, 0xC8, 0xB9
    cmp ecx, 0xA2E1E654
    je ok658
    mov eax, ecx
    mov dx, 658
    jmp fail
ok658:
    ; case 659: lea edx, [eax+eax*8+disp32]
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0x94, 0xC0, 0x10, 0x43, 0xA9, 0x18
    cmp edx, 0x18B24310
    je ok659
    mov eax, edx
    mov dx, 659
    jmp fail
ok659:
    ; case 660: lea ebx, [ecx+eax*8+disp32]
    mov ecx, 0x00008000
    mov eax, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0x9C, 0xC1, 0x6A, 0x3E, 0x8A, 0xAE
    cmp ebx, 0xAE8EBE62
    je ok660
    mov eax, ebx
    mov dx, 660
    jmp fail
ok660:
    ; case 661: lea esp, [edx+eax*8+disp32]
    mov edx, 0xFFFFFFFF
    mov eax, 0x56D00567
    db 0x66, 0x67, 0x8D, 0xA4, 0xC2, 0xBF, 0x8E, 0xA7, 0x76
    cmp esp, 0x2D27B9F6
    je ok661
    mov eax, esp
    mov dx, 661
    jmp fail
ok661:
    ; case 662: lea ebp, [ebx+eax*8+disp32]
    mov ebx, 0x80000000
    mov eax, 0x80000000
    db 0x66, 0x67, 0x8D, 0xAC, 0xC3, 0xB8, 0x65, 0x92, 0x0C
    cmp ebp, 0x8C9265B8
    je ok662
    mov eax, ebp
    mov dx, 662
    jmp fail
ok662:
    ; case 663: lea esi, [esp+eax*8+disp32]
    mov esp, 0x5A152EFF
    mov eax, 0x5A9D8CC7
    db 0x66, 0x67, 0x8D, 0xB4, 0xC4, 0x56, 0x6D, 0x57, 0x18
    cmp esi, 0x4759028D
    je ok663
    mov eax, esi
    mov dx, 663
    jmp fail
ok663:
    ; case 664: lea edi, [ebp+eax*8+disp32]
    mov ebp, 0x1FF77A07
    mov eax, 0x00010000
    db 0x66, 0x67, 0x8D, 0xBC, 0xC5, 0xD5, 0xD8, 0x62, 0xFA
    cmp edi, 0x1A6252DC
    je ok664
    mov eax, edi
    mov dx, 664
    jmp fail
ok664:
    ; case 665: lea eax, [esi+eax*8+disp32]
    mov esi, 0x19FB2E4A
    mov eax, 0x7242031D
    db 0x66, 0x67, 0x8D, 0x84, 0xC6, 0x49, 0x83, 0x4A, 0x98
    cmp eax, 0x4455CA7B
    je ok665
    mov dx, 665
    jmp fail
ok665:
    ; case 666: lea ecx, [edi+eax*8+disp32]
    mov edi, 0x0000FFFF
    mov eax, 0xD711368A
    db 0x66, 0x67, 0x8D, 0x8C, 0xC7, 0x44, 0x1B, 0xF1, 0x96
    cmp ecx, 0x4F7BCF93
    je ok666
    mov eax, ecx
    mov dx, 666
    jmp fail
ok666:
    ; case 667: lea edx, [eax+ecx*8+disp32]
    mov eax, 0x67102235
    mov ecx, 0x34DD29A3
    db 0x66, 0x67, 0x8D, 0x94, 0xC8, 0xAC, 0x8A, 0x42, 0x95
    cmp edx, 0xA33BF9F9
    je ok667
    mov eax, edx
    mov dx, 667
    jmp fail
ok667:
    ; case 668: lea ebx, [ecx+ecx*8+disp32]
    mov ecx, 0xCDE3FF02
    db 0x66, 0x67, 0x8D, 0x9C, 0xC9, 0x23, 0x73, 0xFE, 0xCE
    cmp ebx, 0x0C026A35
    je ok668
    mov eax, ebx
    mov dx, 668
    jmp fail
ok668:
    ; case 669: lea esp, [edx+ecx*8+disp32]
    mov edx, 0xDC99DA63
    mov ecx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0xA4, 0xCA, 0xED, 0x43, 0x3B, 0xDB
    cmp esp, 0xB7D91E48
    je ok669
    mov eax, esp
    mov dx, 669
    jmp fail
ok669:
    ; case 670: lea ebp, [ebx+ecx*8+disp32]
    mov ebx, 0x05993008
    mov ecx, 0xBFE46704
    db 0x66, 0x67, 0x8D, 0xAC, 0xCB, 0xC7, 0xDA, 0x30, 0x26
    cmp ebp, 0x2AED42EF
    je ok670
    mov eax, ebp
    mov dx, 670
    jmp fail
ok670:
    ; case 671: lea esi, [esp+ecx*8+disp32]
    mov esp, 0x00008000
    mov ecx, 0xA19FE0FC
    db 0x66, 0x67, 0x8D, 0xB4, 0xCC, 0x1B, 0x5E, 0xD7, 0x7C
    cmp esi, 0x89D6E5FB
    je ok671
    mov eax, esi
    mov dx, 671
    jmp fail
ok671:
    ; case 672: lea edi, [ebp+ecx*8+disp32]
    mov ebp, 0x2423B529
    mov ecx, 0x00007FFF
    db 0x66, 0x67, 0x8D, 0xBC, 0xCD, 0x50, 0xD6, 0x6E, 0xD5
    cmp edi, 0xF9968B71
    je ok672
    mov eax, edi
    mov dx, 672
    jmp fail
ok672:
    ; case 673: lea eax, [esi+ecx*8+disp32]
    mov esi, 0x7FFFFFFF
    mov ecx, 0x8E44A706
    db 0x66, 0x67, 0x8D, 0x84, 0xCE, 0xB3, 0xE3, 0x0A, 0xEA
    cmp eax, 0xDC301BE2
    je ok673
    mov dx, 673
    jmp fail
ok673:
    ; case 674: lea ecx, [edi+ecx*8+disp32]
    mov edi, 0xFA6BBAC6
    mov ecx, 0x599E92CF
    db 0x66, 0x67, 0x8D, 0x8C, 0xCF, 0x1A, 0x3C, 0xE7, 0xB5
    cmp ecx, 0x7D478D58
    je ok674
    mov eax, ecx
    mov dx, 674
    jmp fail
ok674:
    ; case 675: lea edx, [eax+edx*8+disp32]
    mov eax, 0xA7AD319B
    mov edx, 0x8ADD90CF
    db 0x66, 0x67, 0x8D, 0x94, 0xD0, 0xE3, 0x07, 0xDC, 0x11
    cmp edx, 0x1075BFF6
    je ok675
    mov eax, edx
    mov dx, 675
    jmp fail
ok675:
    ; case 676: lea ebx, [ecx+edx*8+disp32]
    mov ecx, 0x00007FFF
    mov edx, 0x4332C7D8
    db 0x66, 0x67, 0x8D, 0x9C, 0xD1, 0x11, 0x97, 0x8C, 0xCE
    cmp ebx, 0xE82355D0
    je ok676
    mov eax, ebx
    mov dx, 676
    jmp fail
ok676:
    ; case 677: lea esp, [edx+edx*8+disp32]
    mov edx, 0x0BC2830D
    db 0x66, 0x67, 0x8D, 0xA4, 0xD2, 0x0F, 0x48, 0xB4, 0x3C
    cmp esp, 0xA68AE384
    je ok677
    mov eax, esp
    mov dx, 677
    jmp fail
ok677:
    ; case 678: lea ebp, [ebx+edx*8+disp32]
    mov ebx, 0x5171587B
    mov edx, 0x7617A83A
    db 0x66, 0x67, 0x8D, 0xAC, 0xD3, 0x32, 0x1A, 0x39, 0xE2
    cmp ebp, 0xE467B47D
    je ok678
    mov eax, ebp
    mov dx, 678
    jmp fail
ok678:
    ; case 679: lea esi, [esp+edx*8+disp32]
    mov esp, 0x00008000
    mov edx, 0xCE418D5C
    db 0x66, 0x67, 0x8D, 0xB4, 0xD4, 0x3E, 0xC6, 0xC1, 0xB7
    cmp esi, 0x29CEB11E
    je ok679
    mov eax, esi
    mov dx, 679
    jmp fail
ok679:
    ; case 680: lea edi, [ebp+edx*8+disp32]
    mov ebp, 0xFFFF0000
    mov edx, 0x5DD1CE2D
    db 0x66, 0x67, 0x8D, 0xBC, 0xD5, 0xC4, 0xE9, 0x32, 0x27
    cmp edi, 0x15C05B2C
    je ok680
    mov eax, edi
    mov dx, 680
    jmp fail
ok680:
    ; case 681: lea eax, [esi+edx*8+disp32]
    mov esi, 0x4E883DA4
    mov edx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x84, 0xD6, 0x27, 0xB7, 0x0F, 0xD6
    cmp eax, 0x249BF4CB
    je ok681
    mov dx, 681
    jmp fail
ok681:
    ; case 682: lea ecx, [edi+edx*8+disp32]
    mov edi, 0xADC9E9E1
    mov edx, 0x00000001
    db 0x66, 0x67, 0x8D, 0x8C, 0xD7, 0x67, 0x1A, 0x72, 0x21
    cmp ecx, 0xCF3C0450
    je ok682
    mov eax, ecx
    mov dx, 682
    jmp fail
ok682:
    ; case 683: lea edx, [eax+ebx*8+disp32]
    mov eax, 0x2DB89A1F
    mov ebx, 0x00008000
    db 0x66, 0x67, 0x8D, 0x94, 0xD8, 0xC5, 0x25, 0x66, 0x2E
    cmp edx, 0x5C22BFE4
    je ok683
    mov eax, edx
    mov dx, 683
    jmp fail
ok683:
    ; case 684: lea ebx, [ecx+ebx*8+disp32]
    mov ecx, 0x00007FFF
    mov ebx, 0xA5734006
    db 0x66, 0x67, 0x8D, 0x9C, 0xD9, 0x5A, 0x00, 0xD2, 0x4A
    cmp ebx, 0x766C8089
    je ok684
    mov eax, ebx
    mov dx, 684
    jmp fail
ok684:
    ; case 685: lea esp, [edx+ebx*8+disp32]
    mov edx, 0x80000000
    mov ebx, 0x51F1A3B2
    db 0x66, 0x67, 0x8D, 0xA4, 0xDA, 0x8C, 0xDB, 0xE9, 0x94
    cmp esp, 0xA476F91C
    je ok685
    mov eax, esp
    mov dx, 685
    jmp fail
ok685:
    ; case 686: lea ebp, [ebx+ebx*8+disp32]
    mov ebx, 0xB8CC6A73
    db 0x66, 0x67, 0x8D, 0xAC, 0xDB, 0xF4, 0xDC, 0xDC, 0x87
    cmp ebp, 0x070C9AFF
    je ok686
    mov eax, ebp
    mov dx, 686
    jmp fail
ok686:
    ; case 687: lea esi, [esp+ebx*8+disp32]
    mov esp, 0x2C395390
    mov ebx, 0x3E8DDC83
    db 0x66, 0x67, 0x8D, 0xB4, 0xDC, 0xED, 0x90, 0x0D, 0x78
    cmp esi, 0x98B5C895
    je ok687
    mov eax, esi
    mov dx, 687
    jmp fail
ok687:
    ; case 688: lea edi, [ebp+ebx*8+disp32]
    mov ebp, 0x693851F5
    mov ebx, 0x00000001
    db 0x66, 0x67, 0x8D, 0xBC, 0xDD, 0x8D, 0xF2, 0x03, 0xB3
    cmp edi, 0x1C3C448A
    je ok688
    mov eax, edi
    mov dx, 688
    jmp fail
ok688:
    ; case 689: lea eax, [esi+ebx*8+disp32]
    mov esi, 0x9D93A0BB
    mov ebx, 0xEF7D0C39
    db 0x66, 0x67, 0x8D, 0x84, 0xDE, 0xC7, 0x5B, 0x45, 0x21
    cmp eax, 0x3AC15E4A
    je ok689
    mov dx, 689
    jmp fail
ok689:
    ; case 690: lea ecx, [edi+ebx*8+disp32]
    mov edi, 0x9ABB58F2
    mov ebx, 0xBD433A36
    db 0x66, 0x67, 0x8D, 0x8C, 0xDF, 0xBC, 0x15, 0xAA, 0x00
    cmp ecx, 0x857F405E
    je ok690
    mov eax, ecx
    mov dx, 690
    jmp fail
ok690:
    ; case 691: lea edx, [eax+ebp*8+disp32]
    mov eax, 0x7BA8C8DB
    mov ebp, 0xEE67C183
    db 0x66, 0x67, 0x8D, 0x94, 0xE8, 0xD7, 0xAA, 0x6D, 0x88
    cmp edx, 0x77547FCA
    je ok691
    mov eax, edx
    mov dx, 691
    jmp fail
ok691:
    ; case 692: lea ebx, [ecx+ebp*8+disp32]
    mov ecx, 0x80000000
    mov ebp, 0x7E90155F
    db 0x66, 0x67, 0x8D, 0x9C, 0xE9, 0x0A, 0x6B, 0xF4, 0xC5
    cmp ebx, 0x3A751602
    je ok692
    mov eax, ebx
    mov dx, 692
    jmp fail
ok692:
    ; case 693: lea esp, [edx+ebp*8+disp32]
    mov edx, 0x3D91460C
    mov ebp, 0xEB0D1B8D
    db 0x66, 0x67, 0x8D, 0xA4, 0xEA, 0x4D, 0x15, 0xE9, 0x84
    cmp esp, 0x1AE337C1
    je ok693
    mov eax, esp
    mov dx, 693
    jmp fail
ok693:
    ; case 694: lea ebp, [ebx+ebp*8+disp32]
    mov ebx, 0xC3D9CE71
    mov ebp, 0xCDD07032
    db 0x66, 0x67, 0x8D, 0xAC, 0xEB, 0xBE, 0x48, 0xB9, 0xF7
    cmp ebp, 0x2A1698BF
    je ok694
    mov eax, ebp
    mov dx, 694
    jmp fail
ok694:
    ; case 695: lea esi, [esp+ebp*8+disp32]
    mov esp, 0x7C3498A3
    mov ebp, 0xBB884EC2
    db 0x66, 0x67, 0x8D, 0xB4, 0xEC, 0x89, 0xD2, 0xB8, 0x72
    cmp esi, 0xCB2FE13C
    je ok695
    mov eax, esi
    mov dx, 695
    jmp fail
ok695:
    ; case 696: lea edi, [ebp+ebp*8+disp32]
    mov ebp, 0x00008000
    db 0x66, 0x67, 0x8D, 0xBC, 0xED, 0x13, 0x64, 0x3A, 0x55
    cmp edi, 0x553EE413
    je ok696
    mov eax, edi
    mov dx, 696
    jmp fail
ok696:
    ; case 697: lea eax, [esi+ebp*8+disp32]
    mov esi, 0xAEE32103
    mov ebp, 0xCE5FB173
    db 0x66, 0x67, 0x8D, 0x84, 0xEE, 0x93, 0xA1, 0x3C, 0x7C
    cmp eax, 0x9E1D4E2E
    je ok697
    mov dx, 697
    jmp fail
ok697:
    ; case 698: lea ecx, [edi+ebp*8+disp32]
    mov edi, 0xB7AA2985
    mov ebp, 0x00000001
    db 0x66, 0x67, 0x8D, 0x8C, 0xEF, 0x72, 0x5E, 0x75, 0x7E
    cmp ecx, 0x361F87FF
    je ok698
    mov eax, ecx
    mov dx, 698
    jmp fail
ok698:
    ; case 699: lea edx, [eax+esi*8+disp32]
    mov eax, 0xC1F4C162
    mov esi, 0x1DBCF52D
    db 0x66, 0x67, 0x8D, 0x94, 0xF0, 0x28, 0x1A, 0x31, 0x6F
    cmp edx, 0x1F0D84F2
    je ok699
    mov eax, edx
    mov dx, 699
    jmp fail
ok699:
    ; case 700: lea ebx, [ecx+esi*8+disp32]
    mov ecx, 0x00007FFF
    mov esi, 0x51FE8CD0
    db 0x66, 0x67, 0x8D, 0x9C, 0xF1, 0x40, 0xBC, 0x8B, 0xA4
    cmp ebx, 0x3480A2BF
    je ok700
    mov eax, ebx
    mov dx, 700
    jmp fail
ok700:
    ; case 701: lea esp, [edx+esi*8+disp32]
    mov edx, 0x498BEEB2
    mov esi, 0x8315E24A
    db 0x66, 0x67, 0x8D, 0xA4, 0xF2, 0x31, 0x60, 0x4D, 0x88
    cmp esp, 0xEA886133
    je ok701
    mov eax, esp
    mov dx, 701
    jmp fail
ok701:
    ; case 702: lea ebp, [ebx+esi*8+disp32]
    mov ebx, 0xF4503B59
    mov esi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0xAC, 0xF3, 0x9A, 0xA9, 0x30, 0xB1
    cmp ebp, 0xA588E4EB
    je ok702
    mov eax, ebp
    mov dx, 702
    jmp fail
ok702:
    ; case 703: lea esi, [esp+esi*8+disp32]
    mov esp, 0x0000FFFF
    mov esi, 0xEB46FC41
    db 0x66, 0x67, 0x8D, 0xB4, 0xF4, 0xDF, 0xAF, 0x3E, 0xD6
    cmp esi, 0x307791E6
    je ok703
    mov eax, esi
    mov dx, 703
    jmp fail
ok703:
    ; case 704: lea edi, [ebp+esi*8+disp32]
    mov ebp, 0x73829A62
    mov esi, 0x41AA247D
    db 0x66, 0x67, 0x8D, 0xBC, 0xF5, 0xDC, 0xB3, 0x3B, 0xE6
    cmp edi, 0x670F7226
    je ok704
    mov eax, edi
    mov dx, 704
    jmp fail
ok704:
    ; case 705: lea eax, [esi+esi*8+disp32]
    mov esi, 0x7FFFFFFF
    db 0x66, 0x67, 0x8D, 0x84, 0xF6, 0x12, 0x4C, 0x0D, 0x0D
    cmp eax, 0x8D0D4C09
    je ok705
    mov dx, 705
    jmp fail
ok705:
    ; case 706: lea ecx, [edi+esi*8+disp32]
    mov edi, 0xA8A09357
    mov esi, 0xF54DFCB0
    db 0x66, 0x67, 0x8D, 0x8C, 0xF7, 0x0C, 0x56, 0x87, 0x5C
    cmp ecx, 0xAF97CEE3
    je ok706
    mov eax, ecx
    mov dx, 706
    jmp fail
ok706:
    ; case 707: lea edx, [eax+edi*8+disp32]
    mov eax, 0x82F7D0E9
    mov edi, 0xDCD6F24C
    db 0x66, 0x67, 0x8D, 0x94, 0xF8, 0x8B, 0x67, 0xA6, 0x87
    cmp edx, 0xF155CAD4
    je ok707
    mov eax, edx
    mov dx, 707
    jmp fail
ok707:
    ; case 708: lea ebx, [ecx+edi*8+disp32]
    mov ecx, 0x1EB2B37C
    mov edi, 0x895C528D
    db 0x66, 0x67, 0x8D, 0x9C, 0xF9, 0x8C, 0x96, 0xEB, 0x9F
    cmp ebx, 0x0980DE70
    je ok708
    mov eax, ebx
    mov dx, 708
    jmp fail
ok708:
    ; case 709: lea esp, [edx+edi*8+disp32]
    mov edx, 0x6362166C
    mov edi, 0xD9CB0063
    db 0x66, 0x67, 0x8D, 0xA4, 0xFA, 0xDB, 0x76, 0x67, 0x60
    cmp esp, 0x9221905F
    je ok709
    mov eax, esp
    mov dx, 709
    jmp fail
ok709:
    ; case 710: lea ebp, [ebx+edi*8+disp32]
    mov ebx, 0x36B9D2FC
    mov edi, 0xED5240AA
    db 0x66, 0x67, 0x8D, 0xAC, 0xFB, 0x3C, 0xC6, 0x10, 0x47
    cmp ebp, 0xE85C9E88
    je ok710
    mov eax, ebp
    mov dx, 710
    jmp fail
ok710:
    ; case 711: lea esi, [esp+edi*8+disp32]
    mov esp, 0x04F34462
    mov edi, 0xA26F5BDD
    db 0x66, 0x67, 0x8D, 0xB4, 0xFC, 0xD5, 0x92, 0xCC, 0x36
    cmp esi, 0x4F3AB61F
    je ok711
    mov eax, esi
    mov dx, 711
    jmp fail
ok711:
    ; case 712: lea edi, [ebp+edi*8+disp32]
    mov ebp, 0x59626DA2
    mov edi, 0x00008000
    db 0x66, 0x67, 0x8D, 0xBC, 0xFD, 0xEB, 0x50, 0x6F, 0x03
    cmp edi, 0x5CD5BE8D
    je ok712
    mov eax, edi
    mov dx, 712
    jmp fail
ok712:
    ; case 713: lea eax, [esi+edi*8+disp32]
    mov esi, 0x6FAD18B5
    mov edi, 0x7C0031C2
    db 0x66, 0x67, 0x8D, 0x84, 0xFE, 0x87, 0x58, 0x35, 0x80
    cmp eax, 0xCFE3FF4C
    je ok713
    mov dx, 713
    jmp fail
ok713:
    ; case 714: lea ecx, [edi+edi*8+disp32]
    mov edi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x8C, 0xFF, 0x2E, 0x0C, 0x80, 0x7A
    cmp ecx, 0x7A890C25
    je ok714
    mov eax, ecx
    mov dx, 714
    jmp fail
ok714:
    ; case 715: lea edx, [ebp+disp32]
    mov ebp, 0xBBDD37B5
    db 0x66, 0x67, 0x8D, 0x95, 0xAB, 0xA8, 0xCE, 0x08
    cmp edx, 0xC4ABE060
    je ok715
    mov eax, edx
    mov dx, 715
    jmp fail
ok715:
    ; case 716: lea ebx, [esi+disp32]
    mov esi, 0x0000FFFF
    db 0x66, 0x67, 0x8D, 0x9E, 0xB9, 0xDC, 0x83, 0x8D
    cmp ebx, 0x8D84DCB8
    je ok716
    mov eax, ebx
    mov dx, 716
    jmp fail
ok716:
    ; case 717: lea esp, [edi+disp32]
    mov edi, 0xB33DB215
    db 0x66, 0x67, 0x8D, 0xA7, 0xE0, 0x7F, 0x7F, 0x94
    cmp esp, 0x47BD31F5
    je ok717
    mov eax, esp
    mov dx, 717
    jmp fail
ok717:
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
