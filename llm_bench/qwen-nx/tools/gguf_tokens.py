#!/usr/bin/env python3
"""Decode a GGUF vocabulary (GPT-2 byte-level BPE) to text. usage: gguf_tokens.py <model.gguf> <out.json>"""
import struct,sys,json
f=open(sys.argv[1],"rb")
def u32(): return struct.unpack("<I",f.read(4))[0]
def u64(): return struct.unpack("<Q",f.read(8))[0]
def s(): n=u64(); return f.read(n).decode("utf-8","replace")
SZ={0:1,1:1,2:2,3:2,4:4,5:4,6:4,7:1,10:8,11:8,12:8}
def skip(t):
    if t in SZ: f.read(SZ[t])
    elif t==8: s()
    elif t==9:
        at=u32(); n=u64()
        if at in SZ: f.read(SZ[at]*n)
        else:
            for _ in range(n): skip(at)
assert f.read(4)==b"GGUF"; u32(); nt=u64(); nkv=u64()
tokens=None
for _ in range(nkv):
    k=s(); t=u32()
    if k=="tokenizer.ggml.tokens":
        at=u32(); n=u64(); tokens=[s() for _ in range(n)]
    else: skip(t)
# GPT-2 byte-level decoding
bs=list(range(ord("!"),ord("~")+1))+list(range(ord("¡"),ord("¬")+1))+list(range(ord("®"),ord("ÿ")+1))
cs=bs[:]; n=0
for b in range(256):
    if b not in bs: bs.append(b); cs.append(256+n); n+=1
dec={chr(c):b for b,c in zip(bs,cs)}
out=[]
for t in tokens:
    try: out.append(bytes(dec[ch] for ch in t).decode("utf-8","replace"))
    except KeyError: out.append(t)
json.dump(out,open(sys.argv[2],"w"),ensure_ascii=False)
print(len(out))
