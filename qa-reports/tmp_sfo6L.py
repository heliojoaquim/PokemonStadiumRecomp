import struct, subprocess, sys
out = subprocess.run(["bash", "-c", "find /home/helio_coelho/stadiumPS4 -name param.sfo -not -path '*/.ccache/*' 2>/dev/null | head -8"],
                     capture_output=True, text=True).stdout.split()
print("found:", out)
for f in out:
    d = open(f, "rb").read()
    magic, ver, keyoff, dataoff, n = struct.unpack('<4sIIII', d[:20])
    print("==", f, "magic", magic, "entries", n)
    for i in range(n):
        k, fmt, ln, mx, off = struct.unpack('<HHIII', d[20+16*i:36+16*i])
        key = d[keyoff+k:d.index(b'\x00', keyoff+k)].decode()
        val = d[dataoff+off:dataoff+off+ln]
        if key in ('ATTRIBUTE', 'CATEGORY', 'APP_TYPE', 'TITLE_ID'):
            if fmt == 0x0404:
                print("  ", key, "int=%#x (%d)" % (struct.unpack('<I', val[:4])[0], struct.unpack('<I', val[:4])[0]))
            else:
                print("  ", key, repr(val.rstrip(b'\x00')))
