#!/usr/bin/env python3
"""Re-type selected BF16 tensors of a GGUF file (everything else is copied byte-for-byte).

usage: gguf_retype.py IN.gguf OUT.gguf --pattern REGEX --to {F16,Q8_0} [--dry-run]

Only tensors whose name matches REGEX *and* whose type is BF16 are converted.
Needs only numpy (works with old numpy on JetPack 5). Metadata (KV) bytes are kept verbatim.
"""
import argparse, re, struct, sys, os
import numpy as np

T_F32, T_F16, T_Q8_0, T_BF16 = 0, 1, 8, 30
# (block size, bytes per block) for types we may meet; others are only copied (size from offsets)
ap = argparse.ArgumentParser()
ap.add_argument('inp'); ap.add_argument('out')
ap.add_argument('--pattern', required=True)
ap.add_argument('--to', choices=['F16', 'Q8_0'], required=True)
ap.add_argument('--dry-run', action='store_true')
a = ap.parse_args()
pat = re.compile(a.pattern)
to = {'F16': T_F16, 'Q8_0': T_Q8_0}[a.to]

f = open(a.inp, 'rb')
def rd(n): return f.read(n)
def u32(): return struct.unpack('<I', rd(4))[0]
def u64(): return struct.unpack('<Q', rd(8))[0]
def rstr(): n = u64(); return rd(n)
SCALAR = {0: 1, 1: 1, 2: 2, 3: 2, 4: 4, 5: 4, 6: 4, 7: 1, 10: 8, 11: 8, 12: 8}
alignment = 32
def skip_val(t, key=None):
    global alignment
    if t in SCALAR:
        b = rd(SCALAR[t])
        if key == b'general.alignment': alignment = struct.unpack('<I', b)[0]
    elif t == 8: rstr()
    elif t == 9:
        at = u32(); n = u64()
        if at in SCALAR: rd(SCALAR[at] * n)
        else:
            for _ in range(n): skip_val(at)
    else: raise ValueError(t)

assert rd(4) == b'GGUF'
version = u32(); nt = u64(); nkv = u64()
kv_start = f.tell()
for _ in range(nkv):
    k = rstr(); skip_val(u32(), k)
kv_bytes_end = f.tell()
f.seek(kv_start); kv_raw = rd(kv_bytes_end - kv_start)

tensors = []
for _ in range(nt):
    name = rstr(); nd = u32(); dims = [u64() for _ in range(nd)]; ty = u32(); off = u64()
    tensors.append(dict(name=name, dims=dims, type=ty, off=off))
pos = f.tell()
data_start = (pos + alignment - 1) // alignment * alignment
fsize = os.path.getsize(a.inp)
offs = sorted(t['off'] for t in tensors) + [fsize - data_start]
nxt = {o: offs[i + 1] for i, o in enumerate(offs[:-1])}

def nelem(t):
    n = 1
    for d in t['dims']: n *= d
    return n

def new_size(t):
    n = nelem(t)
    if to == T_F16: return n * 2
    assert t['dims'][0] % 32 == 0, t['name']
    return n // 32 * 34

plan = []
for t in tensors:
    conv = t['type'] == T_BF16 and pat.search(t['name'].decode()) is not None
    size = new_size(t) if conv else None
    # payload size: exact for converted, otherwise the span up to the next tensor (keeps padding semantics)
    t['conv'] = conv
    t['src_size'] = nelem(t) * 2 if conv else nxt[t['off']] - t['off']
    t['new_size'] = size
    plan.append(t)

nconv = sum(t['conv'] for t in plan)
saved = sum(t['src_size'] - t['new_size'] for t in plan if t['conv'])
print(f'tensors {nt}, converting {nconv} to {a.to}, size change {-saved/2**20:+.1f} MiB', file=sys.stderr)
for t in plan:
    if t['conv']: print('  ', t['name'].decode(), t['dims'], file=sys.stderr)
if a.dry_run or nconv == 0:
    sys.exit(0)

def pad(n): return (n + alignment - 1) // alignment * alignment

# new offsets (relative to data start)
cur = 0
for t in sorted(plan, key=lambda t: t['off']):
    t['new_off'] = cur
    if t['conv']:
        cur = pad(cur + t['new_size'])
    else:
        # keep original span (already aligned padding included) but re-align start
        cur = pad(cur + t['src_size'])

def conv_bf16(raw):
    u = np.frombuffer(raw, dtype=np.uint16).astype(np.uint32) << 16
    x = u.view(np.float32)
    if to == T_F16:
        if np.abs(x).max() > 65504: raise SystemExit('F16 overflow')
        return x.astype(np.float16).tobytes()
    xb = x.reshape(-1, 32)
    amax = np.abs(xb).max(axis=1)
    d = amax / 127.0
    idv = np.where(d > 0, 1.0 / np.where(d > 0, d, 1), 0.0).astype(np.float32)
    v = xb * idv[:, None]
    q = (np.sign(v) * np.floor(np.abs(v) + 0.5)).astype(np.int8)   # roundf like ggml
    out = np.empty((xb.shape[0], 34), dtype=np.uint8)
    out[:, 0:2] = d.astype(np.float16).view(np.uint8).reshape(-1, 2)
    out[:, 2:] = q.view(np.uint8)
    return out.tobytes()

with open(a.out, 'wb') as o:
    o.write(b'GGUF'); o.write(struct.pack('<IQQ', version, nt, nkv)); o.write(kv_raw)
    for t in plan:  # original order
        o.write(struct.pack('<Q', len(t['name']))); o.write(t['name'])
        o.write(struct.pack('<I', len(t['dims'])))
        for d in t['dims']: o.write(struct.pack('<Q', d))
        o.write(struct.pack('<I', to if t['conv'] else t['type']))
        o.write(struct.pack('<Q', t['new_off']))
    o.write(b'\0' * (pad(o.tell()) - o.tell()))
    base = o.tell()
    for t in sorted(plan, key=lambda t: t['off']):
        assert o.tell() == base + t['new_off'], t['name']
        f.seek(data_start + t['off'])
        if t['conv']:
            b = conv_bf16(f.read(t['src_size']))
            assert len(b) == t['new_size']
            o.write(b)
        else:
            left = t['src_size']
            while left:
                chunk = f.read(min(left, 64 << 20)); o.write(chunk); left -= len(chunk)
        o.write(b'\0' * (pad(o.tell() - base) - (o.tell() - base)))
print('wrote', a.out, os.path.getsize(a.out), file=sys.stderr)
