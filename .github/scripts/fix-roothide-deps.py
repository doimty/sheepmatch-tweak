#!/usr/bin/env python3
"""把 dylib 的 CydiaSubstrate 绝对依赖改写为 roothide 可解析的 @rpath 形式。"""
import struct, sys, os

def patch(path, old, new):
    d = bytearray(open(path, 'rb').read())
    old_b = old.encode() + b'\0'
    new_b = new.encode() + b'\0'
    if len(new_b) > len(old_b):
        new_b = new_b[:len(old_b)-1] + b'\0'
    magics = []
    m = struct.unpack('>I', d[:4])[0]
    if m == 0xcafebabe:
        n = struct.unpack('>I', d[4:8])[0]
        for i in range(n):
            b = 8 + i * 20
            cpu, sub, off, sz, al = struct.unpack('>iiIII', d[b:b+20])
            magics.append(off)
    else:
        magics = [0]
    changed = 0
    for base in magics:
        ncmds = struct.unpack('<I', d[base+16:base+20])[0]
        q = base + 32
        for _ in range(ncmds):
            cmd, size = struct.unpack('<II', d[q:q+8])
            if cmd in (0xc, 0xd, 0x18f, 0x8000001f):
                noff = struct.unpack('<I', d[q+8:q+12])[0]
                s = bytes(d[q+noff:q+size]).split(b'\0')[0]
                if s == old.encode():
                    pad = size - noff
                    rep = new_b + b'\0' * (pad - len(new_b))
                    d[q+noff:q+noff+pad] = rep[:pad]
                    changed += 1
            q += size
    open(path, 'wb').write(d)
    print('%s: replaced %d' % (path, changed))
    return changed

if __name__ == '__main__':
    p = sys.argv[1]
    patch(p, '/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate',
             '@rpath/CydiaSubstrate.framework/CydiaSubstrate')
