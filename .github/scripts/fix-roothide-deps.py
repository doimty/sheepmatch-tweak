#!/usr/bin/env python3
"""把 dylib 的 CydiaSubstrate 绝对依赖改写为 roothide 可解析的 @rpath 形式。

--check: 只检测不改写；若发现需要改写的绝对路径则退出 1（供 CI 把关）。
"""
import struct, sys, os

def patch(path, old, new, check=False):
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
    if not check:
        open(path, 'wb').write(d)
    print('%s: replaced %d' % (path, changed))
    return changed

if __name__ == '__main__':
    args = sys.argv[1:]
    check = False
    if args and args[0] == '--check':
        check = True
        args = args[1:]
    p = args[0]
    changed = patch(p, '/Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate',
             '@rpath/CydiaSubstrate.framework/CydiaSubstrate', check=check)
    if check and changed:
        print('%s: still links absolute CydiaSubstrate path (%d); '
              'fix the link-time dependency instead of repacking' % (p, changed),
              file=sys.stderr)
        sys.exit(1)
