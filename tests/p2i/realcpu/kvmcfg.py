# kvmcfg.py PROGRAMS_DIR OUT_DIR NAME...: for kvmrun, from a program's .json and its .bin (made by the test runner): NAME.cfg and NAME.img
import sys, json, struct, importlib.util
from pathlib import Path
src, out = Path(sys.argv[1]), Path(sys.argv[2])
spec = importlib.util.spec_from_file_location('tp', src.parent / 'test_protected_mode.py'); tp = importlib.util.module_from_spec(spec); spec.loader.exec_module(tp)
for n in sys.argv[3:]:
    c = tp._unhex(json.load(open(src / (n + '.json')))); b = src / (n + '.bin')
    if not b.exists(): print('no .bin:', n); continue
    m = bytearray()
    def put(a, d):
        if len(m) < a + len(d): m.extend(bytes(a + len(d) - len(m)))
        m[a:a + len(d)] = d
    pt = c.get('page_tables', [])
    if pt:
        for a, d in tp.generate_page_tables(pt, page_dir_addr=c['cr3'] & 0xFFFFF000).items(): put(a, d)
    base = 0x10000
    for p in pt:
        if p[0] == c['seg_cache']['CS']['base']: base = p[1]; break
    put(base, b.read_bytes()); (out / (n + '.img')).write_bytes(m)
    prot = 0 if c.get('start_mode', 'protected').lower() == 'real' else 1; sel = c.get('initial_selectors', {}); sc = c.get('seg_cache', {})
    ds = {'CS': 8 if prot else base >> 4, 'DS': 0x10, 'SS': 0x18, 'ES': 0x20, 'FS': 0x28, 'GS': 0x30}; L = []
    for s in ('CS', 'DS', 'SS', 'ES', 'FS', 'GS'):
        v = sel.get(s, ds[s] if prot or s == 'CS' else 0)
        if sc: q = sc[s]; e = (q['base'], q['limit'] & 0xFFFFF, q['flags'])
        elif prot: e = ({'CS': 0x10000000, 'DS': 0x20000000, 'SS': 0x30000000}.get(s, 0), 0xFFFFF, 0xA1E0 if s == 'CS' else 0x21E0)
        else: e = (base if s == 'CS' else 0, 0xFFFF, 0xA900 if s == 'CS' else 0x2900)
        L.append('%s %#x %#x %#x %#x' % ((s.lower(), v) + e))
    L += ['cr0 %#x' % c['cr0'], 'cr3 %#x' % c['cr3'], 'eip %#x' % c['eip'], 'prot %d' % prot, 'd_init %d' % c.get('d_init', prot),
          'continue_on_hlt %d' % int(bool(c.get('continue_on_hlt', False)))]
    (out / (n + '.cfg')).write_text('\n'.join(L) + '\n')
