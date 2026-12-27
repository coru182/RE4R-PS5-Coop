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

## Drawing

Everything on screen is made of the game's own GUI elements: a small interface already in the scene is duplicated, emptied and filled with pooled rectangles, circles and texts.
