import subprocess, tempfile, os
from concurrent.futures import ThreadPoolExecutor
exe=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","re4hook_pc")
CASES=(("ok",0,"WORKS (method 1). GuiManager"),("second",0,"WORKS (method 1). MessageManager"),("none",6,"no function"),("dataonly",3,"but code is not"),("perm",0,"method 2). Gui"),("kernel",0,"method 3). Gui"),("codekernel",0,"method 3). Gui"),("silent",2,"no method"),("other",1,"Nothing was modified"),("original",1,"Nothing was modified"),("busy",2,"is not free"))
def one(c):
    with tempfile.TemporaryDirectory() as d: return subprocess.run([exe],env={"MODE":c[0],"OUT":d},capture_output=True,text=True)
ok=True
with ThreadPoolExecutor(12) as p:
    for (m,rc,txt),r in zip(CASES,p.map(one,CASES)):
        g=r.returncode==rc and txt in r.stdout; ok&=g; print("OK " if g else "FAIL","hook:",m)
        if not g: print(r.returncode,r.stdout,r.stderr)
raise SystemExit(not ok)
