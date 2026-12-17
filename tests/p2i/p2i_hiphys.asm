; p2i_hiphys.asm (P2i Lab): reads at physical addresses above the largest memory (128 MB).
;
; Eight pages at linear 70000h are mapped to physical addresses with the bits 31 to 27 set in different ways. The bench's memory
; repeats itself every 512 KB, so they show the same bytes as the pages at 50000h. The same walk is done over both: loads of every
; size, some across two lines, PUSH, FILD of 64 bits, LODS, with loads of other lines in between; eight pages of one set of the data
; cache, so that most of them miss. A line's fill must go out with the high bits of its own address, whoever asked for it before.
; Port E4: the two checksums (the same). Status port E0: 01, F1 if they differ.

BITS 32
ORG 0
STATUS_PORT equ 0xE0
DATA_PORT   equ 0xE4
CODEB       equ 0x00010000              ; this program's base
PT          equ 0x00001000              ; the page table of the first 4 MB
LOW         equ 0x00050000
HIGH        equ 0x00070000
BUF         equ 0x00030000

start:
    mov esp, 0x0004F000
    cld
    mov eax, cr0
    or eax, 0x22                        ; CR0.NE and MP
    mov cr0, eax
    fninit
    mov edi, LOW                        ; the pattern
fill:
    mov eax, edi
    imul eax, eax, 0x9E3779B1
    mov [edi], eax
    add edi, 4
    cmp edi, LOW + 0x8000
    jb fill
    xor ebx, ebx                        ; the eight pages
pte:
    mov eax, [CODEB + phys + ebx * 4]
    mov [PT + (HIGH >> 12) * 4 + ebx * 4], eax
    inc ebx
    cmp ebx, 8
    jb pte
    mov eax, cr3
    mov cr3, eax

    mov ebx, LOW
    call walk
    mov [BUF + 0x100], ebp
    mov ebx, HIGH
    call walk
    mov eax, [BUF + 0x100]
    out DATA_PORT, eax
    mov eax, ebp
    out DATA_PORT, eax
    cmp ebp, [BUF + 0x100]
    mov al, 0x01
    je status
    mov al, 0xF1
status:
    out STATUS_PORT, al
    hlt

; EBX: the first of the eight pages. EBP: the checksum
walk:
    mov ebp, 0x12345678
    xor esi, esi                        ; the place in the page
.place:
    mov edi, ebx
    mov ecx, 8
.page:
    mov eax, [edi + esi]                ; a dword
    rol ebp, 3
    add ebp, eax
    mov edx, esi                        ; another line, always at LOW
    xor edx, 0x7A0
    mov eax, [LOW + 0x3000 + edx]
    xor ebp, eax
    movzx eax, word [edi + esi + 0x202] ; a word
    movsx edx, byte [edi + esi + 0x413] ; a byte
    rol ebp, 3
    add ebp, eax
    xor ebp, edx
    push dword [edi + esi + 0x610]      ; the microcode's read
    mov eax, [edi + esi + 0x81E]        ; across two lines every fourth place
    pop edx
    rol ebp, 3
    add ebp, eax
    xor ebp, edx
    fild qword [edi + esi + 0xA08]      ; 64 bits
    mov eax, [LOW + 0x5000 + esi]
    fistp qword [BUF]
    xor ebp, eax
    rol ebp, 3
    add ebp, [BUF]
    xor ebp, [BUF + 4]
    push esi
    lea esi, [edi + esi + 0xC04]        ; a string instruction's read
    lodsd
    pop esi
    rol ebp, 3
    add ebp, eax
    add edi, 0x1000
    dec ecx
    jnz .page
    add esi, 36
    cmp esi, 0x200
    jb .place
    ret

align 4
phys: dd 0x08050003, 0x10051003, 0x20052003, 0x40053003, 0x80054003, 0xF0055003, 0xC0056003, 0x78057003
