"""Directed and deterministic randomized instruction-retirement checks."""
import argparse
import pathlib
import random
import subprocess
import tempfile

MASK = 0xffffffff
BREAK = 0x00100073
def u32(x): return x & MASK
def s32(x): return u32(x) - (1 << 32) if x & 0x80000000 else u32(x)
def I(d, a, imm, f=0, op=0x13):
    return ((imm & 4095) << 20) | (a << 15) | (f << 12) | (d << 7) | op
def R(d, a, b, f=0, f7=0):
    return (f7 << 25) | (b << 20) | (a << 15) | (f << 12) | (d << 7) | 0x33
def S(a, b, off, f):
    v = off & 4095
    return ((v >> 5) << 25) | (b << 20) | (a << 15) | (f << 12) | ((v & 31) << 7) | 0x23
def B(a, b, off, f):
    v = off & 8191
    return ((v >> 12) << 31) | (((v >> 5) & 63) << 25) | (b << 20) | (a << 15) | (f << 12) | (((v >> 1) & 15) << 8) | (((v >> 11) & 1) << 7) | 0x63
def J(d, off):
    v = off & ((1 << 21) - 1)
    return ((v >> 20) << 31) | (((v >> 1) & 1023) << 21) | (((v >> 11) & 1) << 20) | (((v >> 12) & 255) << 12) | (d << 7) | 0x6f
def upper(d, imm, op):
    return (imm & 0xfffff000) | (d << 7) | op
def ret(words, idx, d=0, value=0):
    return (idx*4, words[idx], int(bool(d)), d, u32(value) if d else 0)

def cases():
    w = [upper(3,0x80000000,0x37), I(4,3,31,5), I(5,3,0x41f,5),
         I(6,0,-1), I(0,6,123), I(7,0,5), I(8,6,1,3),
         I(9,6,0,2), R(10,7,6,0,0x20), upper(11,0x1000,0x17),
         0x0000000f, BREAK]
    vals = [(3,0x80000000),(4,1),(5,-1),(6,-1),(0,0),(7,5),(8,0),(9,1),(10,6),(11,0x1024),(0,0)]
    yield "directed_alu", w, [ret(w,i,*v) for i,v in enumerate(vals)], [], 3

    w = [I(1,0,0x400),I(2,0,-1),S(1,0,0,2),S(1,2,3,0),S(1,2,0,1),
         I(3,1,3,0,3),I(4,1,3,4,3),I(5,1,0,1,3),I(6,1,0,5,3),
         I(7,1,0,2,3),I(0,1,0,2,3),BREAK]
    vals = [(1,0x400),(2,-1),(0,0),(0,0),(0,0),(3,-1),(4,255),(5,-1),(6,65535),(7,0xff00ffff),(0,0)]
    yield "lanes_and_loads", w, [ret(w,i,*v) for i,v in enumerate(vals)], [(0x400,15,0),(0x400,8,0xff000000),(0x400,3,MASK)], 3

    # Backward conditional branch; taken branches suppress an illegal next word.
    w = [I(1,0,2),I(1,1,-1),B(1,0,-4,1),J(2,8),0xffffffff,
         I(3,0,33),I(4,3,0,0,0x67),0xffffffff,I(5,2,1),BREAK]
    expected = [(0,1,2),(1,1,1),(2,0,0),(1,1,0),(2,0,0),(3,2,16),
                (5,3,33),(6,4,28),(8,5,17)]
    yield "loop_jal_jalr",w,[ret(w,*row) for row in expected],[],3

    for f,first,second in [(0,1,1),(1,1,2),(4,-1,1),(5,1,-1),(6,1,-1),(7,-1,1)]:
        w=[I(1,0,first),I(2,0,second),B(1,2,8,f),0xffffffff,B(1,2,8,f^1),I(3,0,9),BREAK]
        yield f"branch_{f}",w,[ret(w,*row) for row in [(0,1,first),(1,2,second),(2,0,0),(4,0,0),(5,3,9)]],[],3

    for name, word, cause in [("illegal_opcode",0xffffffff,2),("illegal_shift",I(3,0,32,1),2),
      ("no_m_extension",R(6,0,0,0,1),2),("ecall",0x73,6),("jal_misaligned",J(4,2),1),
      ("jalr_misaligned",I(4,0,3,0,0x67),1),("branch_misaligned",B(0,0,2,0),1),
      ("misaligned_load",I(1,0,1,1,3),4),("misaligned_store",S(0,0,2,2),5),
      ("illegal_load_kind",I(1,0,0,3,3),2),("illegal_store_kind",S(0,0,0,4),2)]:
        w=[I(2,0,5),word,S(0,2,0,2),BREAK]
        yield name,w,[ret(w,0,2,5)],[],cause
    w=[B(0,0,2,1),BREAK]
    yield "untaken_misaligned_branch",w,[ret(w,0)],[],3

    for seed in (103, 719, 1725, 4117):
        g=random.Random(seed)
        reg=[0]*32
        w=[]; trace=[]
        for step in range(300):
            a=g.randrange(32); b=g.randrange(32); d=g.randrange(32); f=g.randrange(8)
            x,y=reg[a],reg[b]; imm=g.randint(-2048,2047); arithmetic=bool(g.randrange(2))
            alt=bool(g.randrange(2))
            if arithmetic:
                y=u32(imm)
                if f in (1,5):
                    imm=(imm&31)|(0x400 if f==5 and alt else 0)
                word=I(d,a,imm,f)
            else:
                word=R(d,a,b,f,0x20 if f in (0,5) and alt else 0)
            value=[x-y if alt and not arithmetic else x+y,x<<(y&31),
                   int(s32(x)<s32(y)),int(x<y),x^y,
                   (s32(x) if alt else x)>>(y&31),x|y,x&y][f]
            w.append(word)
            if d: reg[d]=u32(value)
            trace.append(ret(w,step,d,value))
        w.append(BREAK)
        yield f"seed_{seed}",w,trace,[],3

def main():
    parser=argparse.ArgumentParser()
    parser.add_argument("--vvp",default="vvp")
    parser.add_argument("--sim",default="build/river-tb")
    args=parser.parse_args()
    total=retired=stores_seen=stall_total=0
    with tempfile.TemporaryDirectory() as directory:
        image=pathlib.Path(directory)/"program.hex"
        for name,code,expected,stores,cause in cases():
            image.write_text("".join(f"{word:08x}\n" for word in code+[0]*(1024-len(code))))
            for period in (1,4):
                process=subprocess.run([args.vvp,args.sim,f"+image={image}","+seed=1",f"+period={period}"],
                                       text=True,capture_output=True,check=True,timeout=10)
                events=[line.split() for line in process.stdout.splitlines()]
                actual=[(int(p,16),int(w,16),int(e),int(d),int(v,16))
                        for tag,p,w,e,d,v in (l for l in events if l[0]=="RET")]
                transactions=[tuple(int(v,16) for v in l[1:]) for l in events if l[0]=="STORE"]
                stops=[tuple(map(int,l[1:])) for l in events if l[0]=="HALT"]
                assert actual==expected,(name,period,"retire",actual[:15],expected[:15])
                assert transactions==stores,(name,period,"stores",transactions,stores)
                assert len(stops)==1 and stops[0][0]==cause,(name,period,"halt",stops,cause)
                assert (stops[0][1]>0)==(period!=1),(name,period,"stalls",stops)
                total+=1; retired+=len(actual); stores_seen+=len(transactions); stall_total+=stops[0][1]
            print(f"PASS {name} (ready / backpressure)")
    print(f"PASS {total} runs; {retired} retire events; {stores_seen} stores; {stall_total} blocked bus cycles")

if __name__=="__main__":
    main()
