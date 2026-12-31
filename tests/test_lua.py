# Runs the real core inside a simulated game. Needs EBOOT, LIVE, WRAPPERS, FIXED and REAL: see docs/building.md
import subprocess, tempfile, os, shutil
from concurrent.futures import ThreadPoolExecutor
exe=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","re4lua_pc")
CASES=(("ok",0,"OK. Lua, reads"),("blow",0,"350 damage, health 1200 -> 850"),("nomem",3,"has no free memory"),("lowmem",5,"too little memory"),("other",1,"Nothing was modified"),("original",1,"Nothing was modified"),("dirty",1,"already loaded"),("nofunc",1,"missing 'strtod'"),("exception",7,"raised an exception"),("noplayer",6,"no player appeared"))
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
raise SystemExit(not ok)
