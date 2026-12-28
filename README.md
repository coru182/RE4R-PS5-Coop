<h1 align="center">RE4R PS5 Co-op</h1>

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

> [!WARNING]
> **Not playable yet.** On console the second character appears, the screen splits and each player walks with their own controller. The second player shoots with its own ammunition.

## What this is

A runtime that loads into the running game, embeds Lua 5.4 and offers a scripting API modelled on [REFramework](https://github.com/praydog/REFramework), which does not exist on PS5. The co-op is an original script written on top of it. Nothing is written to the game's files: closing the game removes everything.

## Status

| Area | State |
|---|---|
| Type database v71 reader | Works on console |
| Lua inside the game, calling functions, reading and writing fields | Works on console, 0.16 ms per frame |
| Function hooks | Works on console |
| On-screen drawing with the game's own GUI | Works on console |
| Second character, split screen | Works on console |
| Second controller, movement and camera | Works on console |
| Full-screen pause menu, map and case | Works on console |
| Separate inventory and shooting for player 2 | Works on console |
| Icons and text in proportion in split screen | Works on console |
| Camera 2 stops at walls | Works on console |
| Case and map at full size from the first frame | Works on console |
| Icons with the right shape as soon as a menu closes | Works on console |
| Player 2 sees and opens doors | Works on console |
| Player 2 pushes doors with the stick and bursts them open running | Works on console |
| Player 2 takes damage, falls and is lifted by player 1 | Works on console |
| Player 1 falls and is lifted by player 2 | Works on console |
| The game ends with both players down | Not yet tested on console |
| An enemy lets go of a player that falls while held | Works on console |
| Player 2 breaks free of a grab with its own button | Not yet tested on console |
| Lifting by holding the button | Version 13, not yet tested on console |
| Ammunition of player 2 on screen | Version 13, not yet tested on console |

## Requirements

| | |
|---|---|
| **Console** | A PS5 that can already run ELF payloads. Tested on a PS5 Pro with firmware 14.23 |
| **Game** | Resident Evil 4 remake, `PPSA07411`, in the exact supported build |
| **Controllers** | Two |

The runtime uses fixed addresses, so it only works with one build: a decrypted executable whose type database has **176506 types** and **1200830 methods**. This is checked before writing anything, reading data only.

> [!CAUTION]
> Do not remove the build check. Reading the code pages of an encrypted copy through physical memory can hang the whole console.

## Trying the self test

1. Open the game and stay in the main menu.
2. Build `re4lua.elf` ([instructions](docs/building.md)) and send it to your ELF loader, usually on port 9021.
3. Load a save you can afford to lose. A sign appears for 60 seconds, then everything is put back.
4. The report is in `/data/re4core/re4lua.txt`.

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

Unofficial fan project, not affiliated with or endorsed by Capcom or Sony Interactive Entertainment. Resident Evil is a trademark of Capcom. Use at your own risk.
