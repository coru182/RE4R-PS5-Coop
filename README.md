<p align="center">
  <img src="docs/images/banner.jpg" alt="RE4R PS5 Co-op: two players, one couch, split screen">
</p>

<p align="center">
  <b>Local split-screen co-op for the Resident Evil 4 remake, running natively on PS5.</b><br>
  One console, two controllers, no PC in the middle.
</p>

<p align="center">
  <a href="LICENSE"><img alt="License: GPL-3.0" src="https://img.shields.io/badge/license-GPL--3.0-b3262b"></a>
  <img alt="Platform: PS5" src="https://img.shields.io/badge/platform-PS5-2b2d33">
  <img alt="Firmware tested: 14.23" src="https://img.shields.io/badge/firmware%20tested-14.23-2b2d33">
  <img alt="Status: in development" src="https://img.shields.io/badge/status-in%20development-c98a1b">
</p>

<p align="center">
  <a href="#trying-it">Trying it</a> ·
  <a href="#controls">Controls</a> ·
  <a href="docs/how-it-works.md">How it works</a> ·
  <a href="docs/building.md">Building</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="README.es.md">Español</a>
</p>

---

One Leon was never enough for that village. Player 1 plays the campaign as usual, and player 2 joins as a second Leon with their own camera, weapons and health while the screen splits in two.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Split-screen gameplay captured on PS5: player 1 lifts player 2 and both fight on">
  <br><sub>Captured on a PS5 Pro. Brightness raised for readability.</sub>
</p>

> [!WARNING]
> **Work in progress.** Two people can walk, shoot, open doors, fall and lift each other, but the newest parts, such as healing and saving what player 2 carries, are not tested on console yet. Use a save you can afford to lose.

## What this is

A runtime that loads into the running game, embeds Lua 5.4 and offers a scripting API modelled on [REFramework](https://github.com/praydog/REFramework), which does not exist on PS5. The co-op is an original script written on top of it.

## Features

- **Real split screen**, with an independent camera per player that stops at walls
- **Second controller** as a full player: walk, run, aim, shoot, reload
- **Own case and ammunition** for player 2, copied from what player 1 carries
- **Doors for both**: open them, push them slowly or burst through
- **Down, not dead:** a player without health falls and the other one lifts it. The game ends when both are down
- **Full-screen menus:** case, map and pause use the whole screen, then it splits again
- **Interface in proportion:** the game's icons and text are not squeezed into each half
- **Memory only:** no game file is modified; closing the game removes everything
- **Crash report:** if the game goes down, the log says where

<table>
  <tr>
    <td><img src="docs/images/lifting.jpg" alt="Player 1 lifts player 2"></td>
    <td><img src="docs/images/door-icon.jpg" alt="Player 2 sees the button over a door on its own half"></td>
  </tr>
  <tr>
    <td><img src="docs/images/case.jpg" alt="The attache case on the whole screen"></td>
    <td><img src="docs/images/map.jpg" alt="The map on the whole screen"></td>
  </tr>
</table>

## Status

| Area | State |
|---|---|
| Second character, split screen, cameras | Works on console |
| Moving, aiming, shooting | Works on console |
| Pause menu, map and case in full screen | Works on console |
| Icons and text in proportion | Works on console |
| Player 2 opening, pushing and bursting doors | Works on console |
| Damage, falling and being lifted, both players | Works on console |
| An enemy lets go of a player that falls while held | Works on console |
| Player 2 picking up items | Works on console |
| Finishing moves for player 2 | Works on console |
| Lifting by holding the button | Version 13, not yet tested on console |
| Player 2 breaking free of a grab | Not yet tested on console |
| The game ending with both players down | Not yet tested on console |
| Kicks for player 2 | Works on console; easier from version 21, not yet tested on console |
| Warning to stop an attack with the knife, for player 2 | Shown on console |
| Each player changing weapons with its own D-pad | Works on console |
| Ladders, chests and boxes for player 2 | From version 23, not yet tested on console |
| Interface of the game on the half of player 2 | Works on console |
| Case of player 2 in its own half, without stopping the game | Works on console: moving, turning, sorting, equipping |
| Case of player 2 with the original models, plates, numbers and cursor | Works on console; player 1 has to open its case once |
| Every option of a thing in the case of player 2: D-pad, parts, examine, discard, put away | From version 32, not yet tested on console |
| Combining, stacking, exchanging and crafting in the case of player 2 | From version 32, not yet tested on console |
| Panel of the D-pad for player 2 | Works on console |
| Recoil and shake of the weapons of player 2 | Works on console |
| Shots of player 2 as loud as the ones of player 1 | From version 32, not yet tested on console |
| Fog on the half of player 2 | Works on console |
| Same light and color on both halves | From version 23, not yet tested on console |
| Adaptive triggers for player 2 | Set on console, feel not confirmed |
| Vibration for player 2: shots and wounds | Shots work on console |
| Sounds and vibration of player 2 kept away from controller 1 | Works on console |
| Speaker of the controller for player 2 | Missing |
| Reticle of player 2, and arms that follow its camera | Works on console |
| Panel of player 2 with health, weapon and ammunition | Works on console |
| Deadly hits on player 2 not ending the game | Works on console; the chainsaw enemy goes on. A crash that could follow is fixed in version 21, not yet tested on console |
| Player 2 looks like Ada, Ashley or Luis | From version 20, not yet tested on console |
| Saving the case of player 2, and its own healing | From version 20, not yet tested on console |
| Scopes for player 2 | Missing |
| Bosses, long sessions, later chapters | Untested |

## Requirements

| | |
|---|---|
| **Console** | A PS5 that can already run ELF payloads. Tested on a PS5 Pro with firmware 14.23 |
| **Game** | Resident Evil 4 remake, `PPSA07411`, in the exact supported build |
| **Controllers** | Two |

The runtime uses fixed addresses, so it only works with one build: a decrypted executable whose type database has **176506 types** and **1200830 methods**. This is checked before writing anything, reading data only.

> [!CAUTION]
> Do not remove the build check. Reading the code pages of an encrypted copy through physical memory can hang the whole console.

## Trying it

1. **Build** `re4coop.elf` ([instructions](docs/building.md)). There are no releases yet.
2. **Open the game** with both controllers on, and stay in the main menu.
3. **Send `re4coop.elf`** to your ELF loader, usually on port 9021:
   ```sh
   nc -w 3 <console-ip> 9021 < re4coop.elf
   ```
4. **Load a save** you can afford to lose. Player 2 appears next to player 1 and the screen splits.

The game's ray tracing option is turned off, because two cameras cannot use it at once. Repeat steps 2 to 4 each time you start the game.

## Controls

Player 2 uses the game's own controls, plus:

| Action | Who | Buttons |
|---|---|---|
| Bring player 2 next to player 1 and, until it has picked something up, fill its case again | Player 2 | **L3 + R3** |
| Change how player 2 looks | Player 2 | Hold **L3 + R3** for 2 seconds |
| Heal | Player 2 | Hold **Triangle** |
| Open or close its case | Player 2 | Press **Triangle** |
| In the case | Player 2 | **Cross** options, **Square** move (dropping a thing on another one combines, stacks or exchanges them), **L1 / R1** rotate, **L3** sort, **R3** original or drawn numbers and cursor, **Circle** close |
| Lift the other player | Either | Hold **Cross** next to it |

## Troubleshooting

Every run writes a log to `/data/re4core/re4coop.txt`. If something fails, open an issue and attach it.

## Repository layout

| Path | Contents |
|---|---|
| `core/` | Type database reader and Lua API |
| `ingame/` | Code that runs inside the game: calls, hooks, drawing, C runtime, scripts |
| `payload/` | PS5 programs: the loader and two diagnostic tools |
| `host/` | PC tools: run a script against the type database, list its contents |
| `tests/` | Test suite and simulated game |
| `third_party/lua/` | Lua 5.4.7 |

More in [How it works](docs/how-it-works.md).

## Credits

- **praydog** and contributors, for [REFramework](https://github.com/praydog/REFramework), whose API and data structures this follows
- **John Törnblom** and contributors, for [ps5-payload-sdk](https://github.com/ps5-payload-dev/sdk)
- **Lua.org, PUC-Rio**, for [Lua](https://www.lua.org/)

## License

[GPL-3.0](LICENSE). Third-party components keep their own licenses, listed in [THIRD_PARTY.md](THIRD_PARTY.md).

No game files are included. Unofficial fan project, not affiliated with or endorsed by Capcom or Sony Interactive Entertainment. Resident Evil is a trademark of Capcom. Screenshots belong to their respective owners. Use at your own risk.
