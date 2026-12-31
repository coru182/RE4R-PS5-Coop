# Has something been lost? Runs every test, goes through what has been seen working on a console (docs/confirmed.md), and compares
# with the last version played on a console: what the script does in each test, step by step, and what it says in the sessions of
# the simulated game (tests/last_played.txt). Needs the programs of test-core and the same variables. With --quick, only the tests
# in Lua and their comparison. With --keep, what this version says is written down as the last one played.
import collections, os, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
here=os.path.dirname(os.path.abspath(__file__)); root=os.path.dirname(here); quick="--quick" in sys.argv
lua=sorted(f[5:-4] for f in os.listdir(here) if f.startswith("test_") and f.endswith(".lua"))
page=open(os.path.join(root,"docs","confirmed.md"),encoding="utf-8").read()
last=re.search(r"^Last version played on a console: (build \d+), commit (\w+)",page,re.M)
def git(*a): return subprocess.run(["git","-C",root,*a],capture_output=True,text=True)
def run(what,cwd=root,without=(),**env):
    r=subprocess.run(what,cwd=cwd,env={**{k:v for k,v in os.environ.items() if k not in without},**env},capture_output=True,text=True)
    return r.returncode,r.stdout+r.stderr
SAID=os.path.join(here,"last_played.txt")
def said(folder):                               # each kind of message, without its numbers, and in how many sessions it came
    all={}
    for f in os.listdir(folder):
        for l in open(os.path.join(folder,f),encoding="utf-8",errors="replace"):
            m=re.search(r"\[lua (\w+)\] (.*)",l)
            if not m or "ms in a frame" in l or "initial name" in l: continue
            t=re.sub(r"-?\d+(\.\d+)?","#",re.sub(r"0x[0-9a-fA-F]+","#",m[2]))
            all.setdefault((m[1]+" "+t)[:160],set()).add(f)
    return {k:len(v) for k,v in all.items()}
def steps(f):                                   # what was done between one check and the next
    all=[]
    for l in open(f,encoding="utf-8",errors="replace").read().split("\n"):
        if l.startswith("== "): all.append((l[3:],collections.Counter()))
        elif l: n,k=l.split("\t",1); all[-1][1][k]+=int(n)
    return all
def this(): return "build %s, commit %s"%(re.search(r'C\.BUILD = "[^"]*", (\d+)',open(os.path.join(root,"ingame","coop.lua"),encoding="utf-8").read())[1],git("rev-parse","--short","HEAD").stdout.strip())
bad=[]
with tempfile.TemporaryDirectory() as d, ThreadPoolExecutor(4) as p:
    old=os.path.join(d,"old"); os.makedirs(old+"/ingame"); os.symlink(here,old+"/tests")
    before=last and git("cat-file","-e",last[2]).returncode==0
    if before:
        for f in git("ls-tree","--name-only",last[2],"ingame/").stdout.split():
            if f.endswith(".lua"): open(os.path.join(old,f),"w",encoding="utf-8").write(git("show",last[2]+":"+f).stdout)
    def one(t,cwd,k): return run([os.path.join(root,"run_lua"),"tests/watch.lua"],cwd,TEST="tests/test_%s.lua"%t,OUT="%s/%s_%s"%(d,k,t))
    new={t:p.submit(one,t,root,"new") for t in lua}
    was={t:p.submit(one,t,old,"old") for t in lua} if before else {}
    new={t:f.result() for t,f in new.items()}; was={t:f.result() for t,f in was.items()}
    rest={} if quick else {t:p.submit(run,[sys.executable,os.path.join(here,"test_%s.py"%t)],root,() if t=="lua" else ("EBOOT","LIVE","FIXED","REAL","COOP","WRAPPERS","OUT")) for t in ("core","hook","lua")}
    rest={t:f.result() for t,f in rest.items()}
    if not quick: os.makedirs(d+"/sessions"); rest["coop"]=run([sys.executable,os.path.join(here,"test_coop.py")],SAVE=d+"/sessions")      # it uses the whole machine
    print("1. The tests")
    for t,(c,o) in {**new,**rest}.items():
        n=len(re.findall(r"^(?:ok|OK) ",o,re.M))
        print("   %-6s %-7s %d checks"%("ok" if c==0 else "FAILED",t,n))
        if c: bad.append("test "+t); print("\n".join("          "+l[:200] for l in o.split("\n") if l and not re.match("ok|OK",l))[:1500])
    text={t:"\n".join(l for l in o.split("\n") if l.startswith("ok")) for t,(c,o) in new.items()}
    text["coop"]=open(os.path.join(here,"test_coop.py"),encoding="utf-8").read(); text["start"]=open(os.path.join(here,"test_lua.py"),encoding="utf-8").read()
    fine={t:c==0 for t,(c,o) in {**new,**rest}.items()}; fine["start"]=fine.get("lua")
    lost=0; rows=0
    for title,part in (("2. What has been seen working on a console",page.split("## Not seen")[0]),("3. What has not been seen on a console yet",page.split("## Not seen")[1])):
        print(title)
        for l in part.split("\n"):
            c=[x.strip() for x in l.strip().strip("|").split("|")]
            if not l.startswith("|") or c[0] in("What","---"): continue
            miss=[]
            for x in c[-1].split("; "):
                t,_,w=x.partition(": "); w=w.strip()
                if quick and t in("coop","start"): continue
                if t not in text or w not in text[t] and not(w=="all right" and fine.get(t)): miss.append("no longer checked: "+x)
                elif not fine.get(t): miss.append("test %s fails"%t)
            rows+=1
            if miss: lost+=1; bad.append(c[0])
            print("   %-6s %s%s"%("LOST" if miss else "ok",c[0],": "+"; ".join(sorted(set(miss))) if miss else ""))
    print("4. The same steps with %s, the last one played on a console"%last[1] if before else "4. There is nothing to compare with")
    for t in was:
        a,b=steps("%s/old_%s"%(d,t)),steps("%s/new_%s"%(d,t)); told=0; same=0; other=[]
        for (w,x),(_,y) in zip(a,b):
            if x==y: same+=1
            else: other.append((w,x,y))
        print("   %-7s %d of %d steps the same%s"%(t,same,len(b),"" if len(a)==len(b) else "; the old one stops at step %d: %s"%(len(a)+1,(re.findall(r"^(?:FAIL|ERROR) (.*)",was[t][1],re.M) or ["?"])[0][:140])))
        for w,x,y in other[:12]:
            q=["-%d %s"%(x[k]-y[k],k) for k in x if x[k]>y[k]]+["+%d %s"%(y[k]-x[k],k) for k in y if y[k]>x[k]]
            print("           different, up to \"%s\": %s%s"%(w[:90],", ".join(s[:90] for s in q[:4]),", and %d more"%(len(q)-4) if len(q)>4 else ""))
        if len(other)>12: print("           and %d more"%(len(other)-12))
    if not quick:
        b=said(d+"/sessions"); lines=open(SAID,encoding="utf-8").read().split("\n") if os.path.exists(SAID) else [""]
        a={k:int(n) for n,k in (l.split("\t",1) for l in lines[1:] if l)}
        gone=[k for k in a if k not in b and a[k]>1]; came=[k for k in b if k not in a and b[k]>1]
        print("5. What it says in %d sessions of the simulated game, next to %s"%(len(os.listdir(d+"/sessions")),lines[0] or "nothing"))
        print("   %d kinds of message, %d of %d as before"%(len(b),sum(k in b for k in a),len(a)))
        for h,l in (("no longer said",gone),("new",came)):
            for k in l[:20]: print("           %s: %s"%(h,k[:150]))
        if "--keep" in sys.argv:
            with open(SAID,"w",encoding="utf-8") as f: f.write(this()+"\n"+"".join("%d\t%s\n"%(b[k],k) for k in sorted(b)))
print("RESULT: %s"%("%d things to look at: %s"%(len(bad),"; ".join(bad)) if bad else "nothing has been lost (%d lines)"%rows))
raise SystemExit(bool(bad))
