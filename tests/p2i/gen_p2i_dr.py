# gen_p2i_dr.py P2I_DIR OUT_DIR: the LDS / LES programs of real and V86 mode with a debug register armed from the start (the decoder's fast paths are off
# then, and the entry is the table's own): p2i_ldsles_rm_dr, p2i_ldsles_v86_dr. Same words expected as without.
import sys, json
src, out = sys.argv[1], sys.argv[2]
for p in ('p2i_ldsles_rm', 'p2i_ldsles_v86'):
    a = open('%s/%s.asm' % (src, p), encoding='utf-8').read().replace('\r\n', '\n')
    old = '\nstart:\n    cli\n'
    assert a.count(old) == 1, p
    a = a.replace(old, old + '''    mov eax, 0x0DEADBE0             ; (gen_p2i_dr.py) an execution breakpoint armed at an address that is never reached
    mov dr0, eax
    mov eax, 0x00000001
    mov dr7, eax
    mov eax, dr7                    ; (it must be armed: the second word on port E4)
    test al, 1
    jnz short .dr_armed
    mov al, 0xEE
    out STATUS_PORT, al
.dr_armed:
''')
    j = json.loads(open('%s/%s.json' % (src, p), encoding='utf-8').read())
    j['asm'] = p + '_dr.asm'
    open('%s/%s_dr.asm' % (out, p), 'w', newline='\n').write(a)
    open('%s/%s_dr.json' % (out, p), 'w', newline='\n').write(json.dumps(j, indent=2) + '\n')
print('written')
