"""Synthetic TDB 71 (RE4's version): core and simulated console reader."""
import struct, subprocess, tempfile, os, sys
P=struct.pack; H=os.path.dirname(os.path.abspath(__file__)); R=os.path.join(H,'..')
def build(ns="chainsaw", enc=False):
    pool=bytearray(b"\0"); off={}
    def s(x):
        if x not in off: off[x]=len(pool); pool.extend(x.encode()+b"\0")
        return off[x]
    BIG=300000                                   # forces all 19 bits to be used
    T=[("","",0,0,[],[],0),("Object","System",0,0,[("ToString",[],1)],[],0),("InputSystem",ns,1,0,[("update",[],1),("getPad",[4],1)],[("_Pad",4,0x10),("_Mode",BIG,0x18)],0),
       ("Nested","",2,2,[],[],0),("Int32","System",1,0,[],[],0),("RuntimeType","System",1,0,[],[],0),("List`1","System",1,0,[],[],1),("CharacterManager",ns,1,0,[],[],0)]
    T+=[("T","fill",1,0,[],[],0)]*(BIG-len(T))+[("High",ns,1,0,[("far",[BIG],BIG)],[("_x",4,0x3FFFFF0)],0)]
    M=[("",[],0)];F=[("",0,0)];ti=[];ty=[];by=bytearray(16);g=len(by);by+=P("<II",5|1<<19,BIG);cache={}
    for i,(n,nn,p,d,ms,fs,gen) in enumerate(T):
        m0,f0=(len(M) if ms else 0),(len(F) if fs else 0);M+=ms;F+=fs
        k=(n,nn,len(ms),len(fs))
        if k not in cache: cache[k]=len(ti);ti.append(P("<IIIIQHHHxx",s(n),s(nn),0,0,len(fs)<<33,len(ms),0,0).ljust(0x30,b"\0"))
        ty.append(P("<QQIIIIQIIQQQ",i|p<<19|d<<38,cache[k]<<38,0,0x20,0,0,m0<<22|f0<<44,0,1<<26,(g<<26 if gen else 0),0,0))
    tps=sorted({t for _,a,r in M for t in a+[r]}|{0});pid={t:i for i,t in enumerate(tps)}
    pa=b"".join(P("<HHII",0,0,0,t) for t in tps);me=mi=b""
    for i,(n,ps,r) in enumerate(M):
        o=len(by); me+=P("<IIi",(i and next(j for j,x in enumerate(T) if any(m is M[i] for m in x[4])))|(o&0x1FFF)<<19,i|(o>>13)<<19,-0x1000*i)
        mi+=P("<HhHHI",0,0,0,0,s(n)); by+=P("<HHI",len(ps),0,pid[r])+b"".join(P("<I",pid[x]) for x in ps)
    fe=b"".join(P("<Q",(i and next(j for j,x in enumerate(T) if any(f is F[i] for f in x[5])))|i<<19|t<<38) for i,(n,t,o) in enumerate(F))
    fi=b"".join(P("<HHII",0,0x10<<1,o,s(n)|15<<28) for n,t,o in F)
    t=0x100; img=bytearray(0x300); img[t:t+8]=b"TDB\0"+P("<I",71)
    for o,v in ((0xC,len(T)),(0x10,len(M)),(0x14,len(F)),(0x18,len(ti)),(0x1C,len(F)),(0x20,len(M)),(0x30,len(tps)),(0x50,len(pool)),(0x54,len(by))): img[t+o:t+o+4]=P("<I",v)
    for o,b in ((0x60,b"".join(ty)),(0x68,b"".join(ti)),(0x70,me),(0x78,mi),(0x80,fe),(0x88,fi),(0xA8,pa),(0xD0,bytes(pool)+bytes(20000)),(0xD8,by)):
        while len(img)%16: img.append(0)
        img[t+o:t+o+8]=P("<Q",len(img)-t); img.extend(b)
    img[t+0x50:t+0x54]=P("<I",len(pool)+20000)
    code=bytes(range(256))*16*4                           # segment 0: code, must never be read
    eh=bytearray(64);eh[:4]=b"\x7fELF";eh[0x20:0x28]=P("<Q",64);eh[0x36:0x3A]=P("<HH",56,2)
    sh=bytearray(0x20);sh[:4]=b"\x54\x14\xf5\xee";sh[0x18:0x1A]=P("<H",2); e=2 if enc else 0
    hdr=bytes(sh)+P("<4Q",0x800|e,0x1000,0x4000,0x4000)+P("<4Q",0x800|e|1<<20,0x5000,len(img),len(img))+bytes(eh)
    hdr+=P("<IIQQQQQQ",1,1,0,0,0,0x4000,0x4000,16)+P("<IIQQQQQQ",1,6,0x4000,0x4000,0,len(img),len(img),16)
    return hdr.ljust(0x1000,b"\0")+code+bytes(img)
LUA='''local function eq(a,b) if a~=b then error("expected "..tostring(b)..", got "..tostring(a),2) end end
local T=sdk.find_type_definition("chainsaw.InputSystem") eq(T:get_parent_type():get_name(),"Object")
eq(sdk.find_type_definition("chainsaw.InputSystem.Nested"):get_declaring_type(),T)
eq(#T:get_methods(),2) eq(T:get_method("getPad(System.Int32)"):get_return_type():get_full_name(),"System.Object")
eq(T:get_field("_Pad"):get_offset_from_base(),0x10) eq(T:get_field("_Mode"):get_type():get_full_name(),"chainsaw.High") eq(#T:get_fields(),2)
eq(T:get_field("_Pad"):is_static(),true)
local A=sdk.find_type_definition("chainsaw.High") local m=A:get_method("far") eq(m:get_declaring_type(),A)
eq(m:get_param_types()[1],A) eq(m:get_return_type(),A) eq(A:get_field("_x"):get_offset_from_base(),0x3FFFFF0)
assert(sdk.find_type_definition("System.List`1<chainsaw.High>"),"generic") log.info("TDB71 GOOD")
'''
ok=True
def check(n,r,rc,txt):
    global ok; g=r.returncode==rc and txt in r.stdout; ok&=g; print("OK " if g else "FAIL",n)
    if not g: print(r.returncode,r.stdout[-3000:],r.stderr[-2000:])
with tempfile.TemporaryDirectory() as d:
    w=lambda n,b:open(d+"/"+n,"wb").write(b)
    w("e.bin",build());w("o.bin",build("other"));w("c.bin",build(enc=True));w("a.lua",LUA.encode())
    run=lambda a,**e:subprocess.run(a,capture_output=True,text=True,env={**os.environ,**e})
    host=lambda f:run([R+"/re4host","-n","2","-d",d,"-o",d+"/o.txt",d+"/"+f,d+"/a.lua"])
    check("core, eboot",host("e.bin"),0,"TDB71 GOOD")
    for n,e in (("direct",{}),("no base",{"NOBASE":"1"}),("absolute pointers",{"ABSOLUTE":"1"})):
        check("reader, "+n,run([R+"/re4dump_pc"],EBOOT=d+"/e.bin",OUT=d,**e),0,"RESULT: OK")
        check("  snapshot "+n,host("tdb_live.bin"),0,"TDB71 GOOD")
    check("reader, another game",run([R+"/re4dump_pc"],EBOOT=d+"/o.bin",OUT=d),1,"not RE4")
    check("reader, no game",run([R+"/re4dump_pc"],OUT=d),1,"not found")
raise SystemExit(not ok)
