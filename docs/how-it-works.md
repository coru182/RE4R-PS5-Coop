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
- **The camera** of player 1 is protected: when player 2's head asks for the main camera controller, it gets none. Its movement and look directions are rewritten to follow camera 2.
- **The player list** is rebuilt by the game every frame, and its first entry is treated as the player. If player 2 lands there, both entries are swapped.
- **The split** gives each camera its own render output and half of the screen. Output 1 defines the game's main camera and carries its interfaces, so it stays with player 1. Cutscenes, shops and the inventory go back to full screen.
- **Ray tracing** has to be off: with two cameras, both passes update the same character skins at the same time.

## Drawing

Everything on screen is made of the game's own GUI elements: a small interface already in the scene is duplicated, emptied and filled with pooled rectangles, circles and texts.
