# How it works

1. **Check.** The loader finds the running game and confirms, from data alone, that it is the supported build.
2. **Bridge.** A few instructions go into free space at the end of the code, and `GuiManager:onUpdate`, called once per frame, is diverted to them. The bridge asks the game for memory.
3. **Core.** The core (Lua, the type database reader and the API) is copied there, verified, and started from the game's own thread.
4. **Service.** The game never touches files. The loader stays outside, writes the report, saves settings and installs the hooks the scripts request.

## Type database v71

RE4 packs its type database differently from earlier RE Engine games:

| | v70 | v71 |
|---|---|---|
| Type entry | 0x50 bytes | 0x48 bytes |
| Method entry | 16 bytes, with an absolute address | 12 bytes, with a 32-bit distance |
| Type index | 18 bits | 19 bits |

Distances are measured from executable+0x6a10250.

## Calls

Functions are called through the game's own invocation wrappers, the ones the engine uses for its scripts. They know which register each argument uses and how results come back.

## Hooks

A hook replaces the first 6 bytes of a function with `jmp [pointer]`. The pointers live in the zeroed tail of the last data page and lead to the core's memory, so no space next to the code is needed. The displaced instructions are moved and their relative references rewritten; if an instruction is not recognised, the hook is refused. The compiler folds identical functions into one address, so each hook checks how many methods share it and filters by class.

Scripts get REFramework semantics: `pre` can change arguments or skip the call, `post` can change the result.

## Frame stages

The engine keeps a table with one entry per frame stage (`UpdateBehavior`, `LateUpdateBehavior`, `BeginRendering`...). The core replaces six of its pointers to run script callbacks at the right moment.

## Co-op

- **Player 2** is a second playable character requested from the game's own `CharacterManager`, with its own context id, and assigned to the second control slot, so it reads the second controller natively.
- **Controllers.** The game gives each one that is connected to the first of its four users that has none, whatever it is, and player 1 plays with the first DualSense of those. The mod looks at what each one is, leaves out the ones of PlayStation VR2, and gives the second user the best of the rest: the one it had, then one of another user of the console. A controller that is turned off and on again comes back with another number and is known by its user of the console. While nobody has touched the one of player 2, any other one that is picked up takes its place; after that it has to ask, with the buttons for joining, once the one in use has been quiet for half a minute.
- **Where player 2 comes in.** Up to sixteen places around player 1 are looked at, from the nearest ones at its sides to the ones behind and ahead. One is good if a ray with the game's own filter for the ground finds floor at about the height of player 1, there and at four points around it, and three more rays with the filter for walls, at the height of the knees, the waist and the head, get there without touching anything. If none is good it comes in where player 1 stands. Then its height is watched: going down fast without touching the ground, while player 1 does not, means that it is falling, and it is placed again somewhere else.
- **The camera** of player 1 is protected: when player 2's head asks for the main camera controller, it gets none. It asks again when its body goes away, so this also holds while it leaves; and a camera that is left without anybody to follow is given back to player 1. Its movement and look directions are rewritten to follow camera 2.
- **Aiming.** For each weapon the game keeps small corrections for the arms, which depend on how far the thing under the crosshair is and on how high the view is, and it asks the camera controller of the character for both; the head asks it where to look. Player 2 has no such controller, on purpose: it would take the view away from player 1. For the moment in which the game asks, it gets a copy of the one of player 1, in memory of the mod, with the place, the direction and the lens of camera 2. Nothing of the game keeps it. The laser of a gun is measured the same way.
- **Parts of a gun.** When one is put on or taken off, the game goes through everything that shows it: the model, the motions, the scope, the reticle and the way the gun shakes the camera of its owner. For that last one it does not look whether there is a camera. Of all the places in the game that read the camera of a character, it was the only one that player 2 can get to without that check. For that moment player 2 has an empty one, which the game takes for a camera that is gone.
- **Where camera 2 goes** comes from the same table the game uses for camera 1: for what the character is doing and the weapon in its hands, the bone it follows, how far from it, and the field of view. If the table has nothing for a situation, or something that makes no sense, a fixed place behind the shoulder is used.
- **Turns that the camera makes by itself.** For each thing a character may be doing the game has a list of turns of its camera: towards where, how far, in how long and with which curve. The camera controller of player 1 follows it, and player 2 has none, so its camera is turned by the mod, with the same numbers and the same formula, for the quick turn. While running it is another way: the action itself asks the camera to go round to where the character runs, and only if the camera says yes does the character go on the same way until the stick moves. There the answer for player 2 is given by its own camera.
- **The player list** is rebuilt by the game every frame, and its first entry is treated as the player. If player 2 lands there, both entries are swapped.
- **The split** gives each camera its own render output and half of the screen. Output 1 defines the game's main camera and carries its interfaces, so it stays with player 1. Cutscenes, shops and the inventory go back to full screen.
- **The interface of player 2** is made of the game's own components. A second one of each kind is made on the output of camera 2; while it runs, what the game keeps as its only one is changed for it and put back right after, so each one follows its own player. The menu of a thing in the case is not on the screen but in the world, turned to camera 1: it is put next to the thing again in every frame, for camera 2. The game keeps count of the interfaces that are open, which is how it knows that there is a menu and stops or goes to full screen; the ones of player 2 around its case are left out of that count. The object that controls an interface is stopped by the game when that interface is closed, along with everything that hangs from it, and is started again only by the request that opens it for player 1; for the ones of player 2 the mark that allows it is taken away. What an interface is cut with at its edges is placed for the whole screen, so in a half it falls over the contents: those pieces are made wide enough to stay out of the way. That same interface has the lists of what can be made and of the parts, which the game fills from the case of player 2. Each interface, and each of those lists, leaves a note on the disk until it has been seen working: if the game closes meanwhile, the next time only that one is left out and the script draws it.
- **Two of everything.** The game finds the case of a player by its kind of character and counts the open panels of each kind for everybody, and both players are the same character. So the panels of player 2 stay out of that count and have one of their own, and while something is done for player 2 whoever asks for a case gets its own. The game runs its interface from any thread: what it asks for player 2 meanwhile is noted, and done at the end of the updates of the frame, when nothing else is running. Panels that open the moment health changes, from the thread that did the damage, are put off to the end of the frame and opened on the half of the player they belong to.
- **Fitting in half a screen.** The engine fits each interface to its output and not to the part of it that is drawn. Each one keeps two tables with the scale for every way of fitting; they are corrected while the screen is split, and given back as they were when it is not. The engine never makes one side twice the other, and the correction always does, so an entry that has it is never corrected again. The masks that cut the lines of a list need something else. The game draws each mask into a picture of its own kind, and what is under it looks at the innermost one, in the right place. But a mask that is inside another one looks the outer one up as if the half were the whole screen, at twice its distance from the edge of the half. So the outer one is put away while a list is shown, and what is only under one mask is left alone.
- **Leaving.** The game takes a few frames to remove a character. Before it is asked to, the case and the interface of player 2 are put away, and what its body asks of the interface of player 1 in those frames is left out.
- **Looks.** Player 2 is always the character of player 1, and what changes is the costume it is made with. The pieces of a costume follow the bones of the body by name, so another character would get the length of the arms and legs of player 1. For each bone that both have, the place it has in the skeleton of the piece is taken as the one it should have. After the motion of each frame the bones of the body are moved there, keeping what the motion had added in proportion to the height of the character, and before the next frame they are put back, so the motions are never mixed with it. When the look changes while player 2 is there, the game is asked to change its clothes, as from its own menu of costumes; the number of the costume is the same for every character, so the one it wears is forgotten first, or nothing would happen.
- **The light of controller 2** gets the colour that the game's own component gives for the health of player 2, asked right after controller 1 gets its own.
- **The case of player 2** is a small copy of the original placed close to camera 2. The first time player 1 opens the case, its pieces, joints, lights and camera are written down to build it. From then on it is made as soon as player 2 joins, a few pieces in each frame, and waits below the world until it is asked for. What is done in it goes through the operations of the game's own case, tried on a copy first.
- **What hangs from a thing.** The button over a door and the picture and name of an item are panels on the screen that the game puts where camera 1 sees the thing. For the moment in which one of player 2 is being placed, it is told that the thing is at the point that camera 1 sees in the same spot in which camera 2 sees the real one; once camera 2 is in its place for that frame, the panel is put exactly over it. The light over what enemies leave behind is another kind: a panel in the world that the game opens once for each thing, for camera 1. The ones that are open there are looked at every few frames, and each thing is asked to open another one with the second table in place, or to close it.
- **What player 2 keeps.** The game does not save a second case, and makes player 2 again after every scene. Each time, its case is filled with a copy of the one of player 1, and then what was its own is put back: amounts, places, parts, loaded rounds, D-pad and what was in hand. That is noted every few seconds, when player 2 leaves and when the game saves, for each slot, in `/data/re4core/data/re4coop_case.json`. A weapon keeps its identifier for good, which is how the mod knows that the notes belong to the game being played. Continuing after a death loads the last save, so player 2 goes back to what it had then, like player 1.
- **Supplies.** The table of recipes of the game says what each one takes. What is not the result of another recipe is given to both players, each thing made in the way the shop of the game makes what it sells, and put in with the function that joins the stacks.
- **The menu** is `ingame/menu.lua`, drawn by the script and independent of the game: what it offers is a table in `ingame/coop.lua`.
- **Ray tracing** has to be off: with two cameras, both passes update the same character skins at the same time.

## When something goes wrong

Each part that could close the game leaves a note on the disk before it is used for the first time, and removes it once it has worked for a while. If the game closes in between, the note is still there the next time and that part is left out for a session, with a message that says so. The rest goes on without it: the case, for instance, has a drawn version of everything.

Errors of the game that a script causes come back to it as Lua errors. The ones that do end the game are written to the log, with the registers and the script that was running.

## Drawing

Everything on screen is made of the game's own GUI elements: a small interface already in the scene is duplicated, emptied and filled with pooled rectangles, circles and texts.
