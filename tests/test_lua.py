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
raise SystemExit(not ok)
