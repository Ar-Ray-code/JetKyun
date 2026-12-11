#!/usr/bin/env python3
"""Per-tensor-type sizes of a GGUF file and active bytes per token for MoE models. usage: gguf_sizes.py <model.gguf>"""
import struct,sys,re,collections
f=open(sys.argv[1],"rb")
def u32(): return struct.unpack("<I",f.read(4))[0]
def u64(): return struct.unpack("<Q",f.read(8))[0]
def s(): n=u64(); return f.read(n).decode()
TS={0:4,1:2,2:1,3:1,6:1,7:1,8:1,9:1,10:1,11:1,12:1,13:1,14:1,15:1,30:2}
def val(t):
    if t in (0,1,7): f.read(1)
    elif t in (2,3): f.read(2)
    elif t in (4,5,6): f.read(4)
    elif t in (10,11,12): f.read(8)
    elif t==8: s()
    elif t==9:
        at=u32(); n=u64()
        for _ in range(n): val(at)
assert f.read(4)==b"GGUF"; v=u32(); nt=u64(); nkv=u64()
for _ in range(nkv): k=s(); val(u32())
ts=[]
for _ in range(nt):
    name=s(); nd=u32(); dims=[u64() for _ in range(nd)]; ty=u32(); off=u64(); ts.append([name,dims,ty,off])
import os
pos=f.tell(); align=32; start=(pos+align-1)//align*align
end=os.path.getsize(sys.argv[1])-start
offs=sorted(t[3] for t in ts)+[end]
nxt={o:offs[i+1] for i,o in enumerate(offs[:-1])}
TN={0:"F32",1:"F16",8:"Q8_0",12:"Q4_K",13:"Q5_K",14:"Q6_K",30:"BF16"}
agg=collections.Counter(); cnt=collections.Counter()
for name,dims,ty,off in ts:
    n=re.sub(r"blk\.\d+\.","blk.N.",name); k=(n,TN.get(ty,ty),tuple(dims)); agg[k]+=nxt[off]-off; cnt[k]+=1
exp=dense=0
for k,b in sorted(agg.items(),key=lambda x:-x[1]):
    print(f"{k[0]:38s} {str(k[1]):5s} {str(k[2]):22s} x{cnt[k]:3d} {b/2**20:9.1f} MiB")
    if "_exps" in k[0]: exp+=b
    elif k[0]!="token_embd.weight": dense+=b
print("experts MiB %.0f active8/256 %.0f dense(non-emb) MiB %.0f"%(exp/2**20,exp/32/2**20,dense/2**20))
