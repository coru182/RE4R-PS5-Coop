# Runs the real core inside a simulated game. Needs EBOOT, LIVE, WRAPPERS, FIXED and REAL: see docs/building.md
import subprocess, tempfile, os, shutil
from concurrent.futures import ThreadPoolExecutor
exe=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","re4lua_pc")
CASES=(("ok",0,"OK. Lua, reads"),("blow",0,"350 damage, health 1200 -> 850"),("nomem",3,"has no free memory"),("lowmem",5,"too little memory"),("other",1,"this version of RE4 is not supported yet (176507 types, and it needs the one with 176506)"),("moved",1,"this version of RE4 is not supported yet (170000 types"),("original",1,"this is the right version of RE4, but not the supported executable"),("closed",1,"RE4 is not open. Open it, wait for its main menu"),("another",1,"the game that is open (PPSA01234) is not Resident Evil 4"),("dirty",1,"already loaded"),("nofunc",1,"missing 'strtod'"),("exception",7,"raised an exception"),("noplayer",6,"no player appeared"))
def one(c):
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(d+"/mod"); open(d+"/mod/a.lua","w").write("__short = 5"); shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin")
        return subprocess.run([exe],env={**os.environ,"MODE":c[0],"OUT":d},capture_output=True,text=True)
ok=True
with ThreadPoolExecutor(4) as p:
    for (m,rc,txt),r in zip(CASES,p.map(one,CASES)):
        g=r.returncode==rc and txt in r.stdout and "RELEASED TOO OFTEN" not in r.stdout and "unavailable" not in r.stdout; ok&=g; print("OK " if g else "FAIL","lua:",m)
        if not g: print(r.returncode,r.stdout[-3000:],r.stderr)
# the report of the last time is kept, but not one that did not get to start; and the one of a session that is open is not touched
for mode,old,want in (("nofunc","x"*9000,(True,True)),("nofunc","x"*100,(False,True)),("dirty","x"*9000,(False,False)),("dirty",None,(False,None))):
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(d+"/mod"); shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin")
        if old: open(d+"/re4lua.txt","w").write(old)
        subprocess.run([exe],env={**os.environ,"MODE":mode,"OUT":d},capture_output=True,text=True)
        rd=lambda n: open(d+"/"+n).read() if os.path.exists(d+"/"+n) else None
        kept,now=rd("re4lua_prev.txt"),rd("re4lua.txt")
        g=(kept==old and old is not None)==want[0] and (kept is None)==(not want[0]) and (now is None if want[1] is None else (now!=old and "RESULT" in now)==want[1]) and not rd("re4lua_new.txt")
        ok&=g; print("OK " if g else "FAIL","report:",mode,"with one of",len(old or ""),"bytes before")
# the one of a session that ended in a crash gets another name, once, and later ones leave it there
with tempfile.TemporaryDirectory() as d:
    os.mkdir(d+"/mod"); shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin"); old="x"*9000+"\nCRASH: signal 11, address 0x0\n"; open(d+"/re4lua.txt","w").write(old)
    out=[subprocess.run([exe],env={**os.environ,"MODE":m,"OUT":d},capture_output=True,text=True).stdout for m in ("dirty","nofunc","nofunc")]
    told=["ended in a crash. Its report is re4lua_crash.txt" in o for o in out]
    g=told==[False,True,False] and open(d+"/re4lua_crash.txt").read()==old; ok&=g; print("OK " if g else "FAIL","report: after a crash",told)
# with the messages of the co-op off, the payload only shows what stops it from working
for m,off,want in (("other",False,2),("other",True,1),("nofunc",False,2),("nofunc",True,1)):
    with tempfile.TemporaryDirectory() as d:
        os.mkdir(d+"/mod"); open(d+"/mod/a.lua","w").write("__short = 5"); shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin"); os.mkdir(d+"/data")
        open(d+"/data/coop_settings.json","w").write('{"messages": false, "alone": 30}' if off else '{"alone":30,"messages":true}')
        o=subprocess.run([exe],env={**os.environ,"MODE":m,"OUT":d},capture_output=True,text=True).stdout; told=[l for l in o.split("\n") if l.startswith("[notify]")]
        g=len(told)==want and "starting" not in told[-1] and ("starting" in told[0])!=off; ok&=g; print("OK " if g else "FAIL","messages:",m,"off" if off else "on",len(told),"shown")
# one that grows too long stops there, except for errors, marks with what comes after them, and how it ended
with tempfile.TemporaryDirectory() as d:
    os.mkdir(d+"/mod"); shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin")
    open(d+"/mod/a.lua","w").write("""__short = 5
local function some(a, b) for i = a, b do log.info("line " .. i .. string.rep(" .", 25)) end end
some(1, 900) log.info("ERROR something: it broke") some(901, 1000) log.info("MARK 1, at frame 3") some(1001, 1200) log.info("ERROR something else: it broke too")""")
    subprocess.run([exe.replace("re4lua_pc","re4full_pc")],env={**os.environ,"MODE":"ok","OUT":d},capture_output=True,text=True)
    t=open(d+"/re4lua.txt").read(); n=[int(l.split("line ")[1].split()[0]) for l in t.split("\n") if "] line " in l]
    g=t.count("the report is full")==1 and n[0]==1 and 200<n.index(1001)<400 and n[n.index(1001):]==list(range(1001,1060)) and "ERROR something: it broke" in t and "ERROR something else" in t and "MARK 1" in t and "RESULT: OK" in t and len(t)<40000
    ok&=g; print("OK " if g else "FAIL","report: a full one,",len(n),"lines of 1200 and",len(t),"bytes")
raise SystemExit(not ok)
