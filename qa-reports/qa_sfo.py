import struct, sys, glob, os

def parse_sfo(path):
    d = open(path, 'rb').read()
    if d[:4] != b'\x00PSF':
        return None
    _, _, key_off, data_off, count = struct.unpack('<4sIIII', d[:20])
    out = {}
    for i in range(count):
        ent = d[20 + i * 16: 20 + (i + 1) * 16]
        koff, fmt, length, maxlen, doff = struct.unpack('<HHIII', ent)
        key = d[key_off + koff: d.index(b'\x00', key_off + koff)].decode()
        raw = d[data_off + doff: data_off + doff + length]
        if fmt == 0x0404:   # integer
            out[key] = (hex(struct.unpack('<I', raw[:4])[0]), 'int')
        else:
            out[key] = (raw.rstrip(b'\x00').decode(errors='replace'), 'str')
    return out

for p in sys.argv[1:]:
    print('==', p)
    r = parse_sfo(p)
    if r is None:
        print('  not a SFO'); continue
    for k in ('ATTRIBUTE', 'ATTRIBUTE2', 'TITLE_ID', 'APP_VER', 'CONTENT_ID'):
        if k in r:
            print('  %-12s %s' % (k, r[k][0]))
    if 'ATTRIBUTE' in r:
        attr = int(r['ATTRIBUTE'][0], 16)
        print('  bit 0x00010000 (7 cores) set:', bool(attr & 0x00010000))
