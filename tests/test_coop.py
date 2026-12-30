# Runs the co-op script inside the simulated game. Same variables as test_lua.py, plus COOP.
import subprocess, tempfile, os, shutil
from concurrent.futures import ThreadPoolExecutor
exe=os.path.join(os.path.dirname(os.path.abspath(__file__)),"..","re4coop_pc")
base=os.environ["COOP"]; assert base.endswith(":v0")
CASES=(("ok",base,("Player 2 is here","first shot of player 2: kick true, shake true, its own numbers false, as the game says it","kick of player 2, weapon 4000: up 3.","kick of player 1, weapon","(0 of movements, 1 of the world), up to 5.0 cm","view of player 2 after a shot: up 3.","requesting player 2: kind","ray tracing option: 0","controller 29 given to user 2: true","user 1 has 28 (1 devices), user 2 has 29 (1 devices)","screen split","player 2 opened a door","hit between players left out","player 2 hit: 700 to 400 by ","player 2 is down: no health left","player 2 is back on its feet (lifted by player 1), health 500/1000","health bar of player 2 on screen","ammunition of player 2: 7 / 21","player 2 pushed a door open",": stick, running ","door icon of player 2 at","player 2 is next to","camera 2: LDRPostProcess, ","camera 2: color correction, ","interfaces on output","early looks","commands ","interface 9 was already open","menu open: 53","menus closed","items copied: 2","pending weapons cleared: 2","inventory of player 2 kept apart: chainsaw.CsInventoryController","trigger: weapon","weapon handed over: 0","weapon handed over: 1","interface fitted to half a screen","interface given back","camera 2: walls on layer","camera 2: 0.","player 2 carries","inventory asked for: full screen before it appears, fov 40","case measured with fov 72.80","vibration given to player 2: a wound","vibration given to player 2: a shot","pointer, 0 nearby), 0 skipped"),("camera 2: 1.00 of the way back","early looks 0","commands 0","shots 0, sight 0, skipped 0; ")),
 ("ok",base[:-1]+"3",("turning ray tracing off","@Turn ray tracing off"),("screen split",)),
 ("fatal",base,("player 2 is down: deadly attack, kind 4","lifted by player 1","player 2 heals with player 1: ","player 2 started the death of the game","removing player 2: the game took it for dead"),()),
 ("first",base,("player 1 hit: ","player 1 is down: no health left","player 1 is back on its feet (lifted by player 2)","both players are down: the game ends","player 1 is left to die"),("player 1 is down: deadly",)),
 ("grab",base,("grab of player 2, frame ","player 2 is down: no health left","grab ended: the player is down","held player let go","grab of player 2 over after "),("back on its feet (lifted",)),
 ("melee",base,("player 2 may attack: type ","melee of player 2: ","melee: offered to player 2 ","player 2 picks up item 800 (Ammunition): 20 of 30, carries 41","player 2 picks up item 700 (Grenade): 0 of 10","items: player 2 took 1, 0 more for player 1","player 2 heals with item 800: +300, health 800"),()),
 ("mortal",base,("death of a hit held back: player 2","the game asks for its end (reserve): cause 47","player 2 is down: deadly attack, kind 0","lifted by player 1","it was player 2","the game asks for its end (reserve): cause 45","player 2 is down: deadly attack, kind 45","the arms of player 2 follow its camera","the game asks for its end (request): cause 45","removing player 2: a deadly attack does not let it go"),("goes on",)),
 ("sawn",base,("deadly grapple of the chainsaw on player 2 left out","player 2 is down: deadly attack, kind 45","lifted by player 1"),("asks for its end",)),
 ("cast",base,("costume of Ada: kind 380000, number 160198385, 1 files, found","costume of Ashley: none here","player 2 can look like: Ada","Player 2 will look like Ada","removing player 2: another character",", looking like Ada","costume of player 2: Ada","player 2 looks like Ada after","the game was saved in slot 3: case of player 2 saved too","the game loaded slot 3: player 2 has a case of its own there","case of player 2 as it was: 0 taken out, 30 put in, 0 without room"),()),
 ("fetch",base,("costume of Ada: kind 200032, number 160198385","Player 2 will look like Ada","costume of player 2: Ada"),("lua error",)),
 ("signs",base,("an animation for two ended after the other character was gone","warnings of player 2: found","player 2 is warned: parry 2, dodge nil, knife true"),()),
 ("feel",base[:-2]+"l54",("the interface of the game follows player 1","trigger of player 2, 1: power 0.50, rate 0.10, from 0.25 to 0.75","vibrations: of the game 0, recordings 0, triggers 2","sound of player 2: "),()),
 ("twin",base+","+os.environ["TWIN"],("second interface: health: chainsaw.VitalGuiControlBehavior","second interface: health: set up true, panels 1","watching player 2 with chainsaw.gui.HudGuiObserver","watching player 2 with chainsaw.gui.WeaponShortcutGuiObserver","second interface: icon of the game in use for player 2","ten seconds without trouble","the icon of player 2 is asked for with the second table","second interface: icon at","reticle asked for on the main thread","the panel of the D-pad is asked for, case there, direction ","weapon shortcuts: opened for direction","weapon shortcuts: 20 frames later","case of player 2: open, 10 x 7, 1 things","item 800 (Ammunition), kind 1, 2 x 1 at 4 3","case of player 2: closed, by its player"),("put away",)),
 ("ok",base+","+os.environ["FOG"],("camera 2: VolumetricFogControl, ","fog in the air, camera 1/camera 2: ","fog of player 2: ten seconds without trouble"),("fog of player 2 is left out",)),
 ("arms",base,("Co-op test 31 with weapons","test weapons: room made, kinds of item taken out: 0","test weapons: shotgun in the case, ammunition 7 of 9","test weapons: submachine gun in the case","equips 274995456","test weapons: the game sees endless ammunition","player 2 has weapon "),("did NOT fit",)),
 ("noplayer",base,("RESULT: done listening",),("requesting player 2","screen split")))
def one(c):
    with tempfile.TemporaryDirectory() as d:
        shutil.copy(os.environ["WRAPPERS"],d+"/wrappers.bin")
        return subprocess.run([exe.replace("re4coop_pc","re4arms_pc") if c[0]=="arms" else exe],env={**os.environ,"MODE":c[0],"OUT":d,"FIXED":c[1]},capture_output=True,text=True)
ok=True
with ThreadPoolExecutor(5) as p:
    # the change of costume waits several real seconds: it needs the machine for itself to get there before the end
    late=[c for c in CASES if c[0]=="cast"]; CASES=[c for c in CASES if c[0]!="cast"]
    done=list(p.map(one,CASES))+[one(c) for c in late]
    for (m,_,yes,no),r in zip(CASES+late,done):
        miss=[t for t in yes if t not in r.stdout]+["not "+t for t in no if t in r.stdout]+[l for l in r.stdout.split("\n") if "ERROR" in l or "CRASH" in l or "TOO OFTEN" in l or "UNIT VECTOR" in l or "WRONG CONTROLLER" in l or "FIRST IN" in l or "WRONG" in l or "NOT COPIED" in l or "WITHOUT CAMERA" in l][:6]
        g=r.returncode in (0,6) and not miss; ok&=g
        print("OK " if g else "FAIL","coop:",m,yes[0],*miss,sep=" ")
        if not g or os.environ.get("SHOW"): print(r.returncode,r.stdout[-14000:],r.stderr)
raise SystemExit(not ok)
