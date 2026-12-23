# handprog.py NAME BODYFILE OUTDIR: a small protected-mode program around a body (32-bit code at level 0, flat data, words on port E4), in the
# skeleton of p2i_segold: OUTDIR/NAME.asm and .json. BEGIN = next case, OUTR reg, TRY instruction (a fault shows FA0000vv, error code, CR2)
import sys
from pathlib import Path
S = str(Path(__file__).resolve().parent.parent)
n, body, out = sys.argv[1], open(sys.argv[2]).read(), sys.argv[3]
a = open(S + '/p2i_segold.asm').read()
h = a[a.index('BITS 32'):a.index('; one far pointer load behind one test')] + 'times 0x600 - ($ - $$) db 0x90\n' + a[a.index('start:\n    cli'):a.index('    ; ---- A\n')]
t = h + body + '\n    mov al, 1\n    out STATUS_PORT, al\n    hlt\n'
open('%s/%s.asm' % (out, n), 'w').write(t); open('%s/%s.json' % (out, n), 'w').write(open(S + '/p2i_segold.json').read().replace('p2i_segold', n).replace('"cycles": 400000', '"cycles": 600000'))
