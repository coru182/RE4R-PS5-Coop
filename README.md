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
  <img alt="Status: alpha" src="https://img.shields.io/badge/status-alpha-c98a1b">
</p>

<p align="center">
  <a href="#getting-started">Getting started</a> ·
  <a href="#controls">Controls</a> ·
  <a href="#co-op-menu">Co-op menu</a> ·
  <a href="docs/how-it-works.md">How it works</a> ·
  <a href="docs/building.md">Building</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="README.es.md">Español</a>
</p>

---

One Leon was never enough for that village. Player 1 plays the campaign as usual, and player 2 joins at any moment as a second Leon, with their own camera, weapons, attaché case and health, while the screen splits in two.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Split-screen gameplay captured on PS5: player 1 lifts player 2 and both fight on">
  <br><sub>Captured on a PS5 Pro. Brightness raised for readability.</sub>
</p>

> [!WARNING]
> **This is an alpha.** The first chapters can be played by two people, but it has not been through the whole campaign, and part of what is new in this version has only been tried in a simulator. Use a save you can afford to lose, and have a look at [what works](#status) first.

## What this is

A runtime that loads into the running game, embeds Lua 5.4 and offers a scripting API modelled on [REFramework](https://github.com/praydog/REFramework), which does not exist on PS5. The co-op is an original script written on top of it.

## Features

- **Real split screen**, with an independent camera per player that stops at walls
- **Join and leave at any moment** with the second controller
- **A full second player:** walk, run, aim, shoot with recoil, reload, kick, finish enemies on the ground, open and burst doors, pick things up
- **Their own attaché case**, with the models, plates and panels of the original, on their half of the screen and without stopping the game: move, turn, sort, equip, combine, craft, put parts on, set the D-pad. It stays as they left it after a scene and in each save
- **Their own interface**, made of the game's own elements: health, ammunition, D-pad, icons of doors and items, the preview of what is at hand, reticle
- **DualSense of player 2:** adaptive triggers, vibration and speaker for what player 2 does, and only that, and the light with their health
- **Down, not dead:** a player without health falls and the other one lifts them. The game ends when both are down
- **Co-op menu** in the game: damage, infinite ammo, looks, camera speed and more. In English and Spanish, following the language of the game
- **Full-screen menus:** the map, the pause and the case of player 1 use the whole screen, then it splits again
- **Memory only:** no game file is modified; closing the game removes everything
- **Crash report:** if the game goes down, the log says where, and the part that was in use is left out the next time

<table>
  <tr>
    <td colspan="2"><img src="docs/images/case-player2.jpg" alt="Player 2 moves a gun in their own case while player 1 keeps playing"></td>
  </tr>
  <tr>
    <td><img src="docs/images/lifting.jpg" alt="Player 1 lifts player 2"></td>
    <td><img src="docs/images/door-icon.jpg" alt="Player 2 sees the button over a door on its own half"></td>
  </tr>
  <tr>
    <td><img src="docs/images/case.jpg" alt="The case of player 1 on the whole screen"></td>
    <td><img src="docs/images/map.jpg" alt="The map on the whole screen"></td>
  </tr>
</table>

## Status

The list behind this table, with the checks that watch over each thing before a new version comes out, is in [docs/confirmed.md](docs/confirmed.md).

| Area | State |
|---|---|
| Second character, split screen, cameras | Works on console |
| Player 2 joining next to walls and in narrow places | Works on console. Coming back after a fall is new and not confirmed |
| Blood of low health on the half of whoever has it | New in 0.1.0-alpha, not yet tested on console |
| Moving, aiming, shooting, recoil, reticle | Works on console |
| Gun, arms, head and camera of player 2 following its crosshair, with the numbers the game has for each weapon | Works on console |
| Opening, pushing and bursting doors | Works on console |
| Damage, falling and lifting each other | Works on console |
| Kicks and finishing moves for player 2 | Works on console. The original button over the enemy, and its mark while aiming, are new and not confirmed |
| Player 2 picking things up | Works on console: ammunition, herbs, resources, grenades and knives are theirs. Weapons, treasures, keys and money go to player 1 |
| Case of player 2: opening at once, moving, turning, sorting, equipping, loading guns, setting the D-pad | Works on console |
| Case of player 2: combining, stacking, crafting | Works on console |
| Case of player 2: using herbs, parts of guns, laser sight | Works on console |
| Case of player 2: the original list of parts and the question before throwing something away | New in 0.1.0-alpha, not yet tested on console |
| Weapons with the D-pad, each player their own | Works on console |
| Health, ammunition, D-pad panel and icons of player 2, with its own numbers | Works on console |
| Quick turn of player 2 (stick back and Circle), with its camera | New in 0.1.0-alpha, not yet tested on console |
| Picture, name and amount of the item that player 2 has at hand; the light over what enemies leave behind, on its half | New in 0.1.0-alpha, not yet tested on console |
| Shots of player 2 as loud as the ones of player 1 | Works on console |
| Vibration for player 2, and none of it on controller 1 | Works on console |
| Light of controller 2 with the health of player 2 | Works on console |
| Adaptive triggers for player 2 | Set on console, feel not confirmed |
| Pause, map and case of player 1 on the whole screen | Works on console |
| Joining and leaving with the second controller at any moment, co-op menu | Works on console |
| Original panels around the case of player 2: name and description, buttons, options, D-pad | Works on console |
| Speaker of controller 2 | New in 0.1.0-alpha, not confirmed on console |
| Playing with the controllers of PlayStation VR2 turned on | Works on console. With more than two DualSense connected it is not confirmed |
| Player 2 looks like Ada, Ashley or Luis, each with their own proportions | Works on console, with the characters that are loaded in that part of the game. Changing it without leaving is new, not yet tested on console |
| Friendly fire | Works on console from player 2 to player 1; the other way round is not confirmed |
| What player 2 carries and how it is arranged, kept after scenes and for each save slot | New in 0.1.0-alpha, not yet tested on console |
| Healing by holding the button | Works on console |
| Stopping attacks with the knife, breaking free of a grab | Not confirmed on console |
| Ladders, chests and boxes for player 2 | Not confirmed on console |
| The boat, the mine cart and the water scooter: whole screen for player 1, both controllers count, and player 2 is back afterwards | New in 0.1.0-alpha, not yet tested on console |
| Scopes and iron sights for player 2: camera behind the gun, and its own picture in the glass | New in 0.1.0-alpha, not yet tested on console |
| Prologue, later chapters, bosses, long sessions, Separate Ways, The Mercenaries | Untested |

## Requirements

| | |
|---|---|
| **Console** | A PS5 that can already run ELF payloads. Tested on a PS5 Pro with firmware 14.23 |
| **Game** | Resident Evil 4 remake, `PPSA07411`, in the exact supported build |
| **Controllers** | Two, each one signed in with a different user (a guest is fine). The ones of PlayStation VR2 can be on, but nobody can play with them |

The runtime uses fixed addresses, so it only works with one build: a decrypted executable whose type database has **176506 types** and **1200830 methods**. This is checked before writing anything, reading data only.

> [!CAUTION]
> Do not remove the build check. Reading the code pages of an encrypted copy through physical memory can hang the whole console.

## Getting started

1. **Get the payload.** Take `re4coop.elf` from [Releases](../../releases), or [build it](docs/building.md).
2. **Open the game** with both controllers on, and stay in the main menu.
3. **Send `re4coop.elf`** to your ELF loader, usually on port 9021:
   ```sh
   nc -w 3 <console-ip> 9021 < re4coop.elf
   ```
4. **Wait for "Co-op 0.1.0 alpha is ready"** and load a save you can afford to lose.
5. **Player 2 joins** by holding the **touchpad** and pressing **Options** on the second controller.
6. The first time, **player 1 opens the case once**. That is how the mod learns what the case of player 2 has to look like; after that it is remembered.

Repeat steps 2 to 5 each time you start the game. The game's ray tracing option is turned off while there are two players, because two cameras cannot use it at once.

`re4coop_test.elf` is the same with a shotgun, a submachine gun and infinite ammo for player 2, to try things quickly. What player 2 carries is not saved with that one.

## Controls

Player 2 uses the game's own controls, plus:

| Action | Who | Buttons |
|---|---|---|
| Join or leave | Player 2 | Hold **touchpad**, press **Options** |
| Co-op menu | Either | Hold **L3 + R3** for one second |
| Come next to player 1 | Player 2 | Tap **L3 + R3** |
| Lift the other player | Either | Hold **Cross** next to them |
| Heal | Player 2 | Hold **Triangle** |
| Open or close their case | Player 2 | **Triangle** |

In the case of player 2:

| Buttons | |
|---|---|
| **Cross** | What can be done with the thing: use, equip, D-pad, craft, parts, examine, discard |
| **Square** | Move it. Dropped on another one, it is combined, stacked or exchanged with it. Ammunition dropped on its gun loads it, and a part is put on |
| **L1 / R1** | Turn what is being moved |
| **L3** | Sort everything |
| **R3** | Change between the panels of the game and simpler ones, in case something looks wrong |
| **Circle** | Back, or close |

## Co-op menu

**L1 / R1** change the page and **Circle** closes it. The game goes on meanwhile.

| Page | Option | At first |
|---|---|---|
| Play | Player 2 joins or leaves | |
| | Bring player 2 to player 1 | |
| | Friendly fire: the shots and blows of one player also hurt the other one | Off |
| Player 2 | Look: like player 1, or a character that is loaded in that part of the game | Like player 1 |
| | Infinite ammo: off, for player 2 or for both | Off |
| | Damage taken: normal, half or none | Normal |
| | Copy player 1's case: everything they are carrying, new weapons included | |
| | Supplies for both: materials, ammunition, herbs and parts for their guns, as much as fits. What player 1 gets is saved with the game | |
| | Join automatically when a save is loaded | Off |
| Controls | Camera speed, aiming speed, invert vertical axis | 100 %, 100 %, off |
| | Vibration, trigger effect and speaker of the second controller | On |
| | Restore defaults | |

The options are kept in `/data/re4core/data/coop_settings.json`.

## Troubleshooting

Every run writes a log to `/data/re4core/re4coop.txt`, and the one of the last session is kept next to it as `re4coop_prev.txt`. Start there, and attach it if you open an issue.

| Message | What to do |
|---|---|
| *supported version of RE4 not found* | Open the game and wait for the main menu before sending the payload. If it was open, it is not the [supported build](#requirements), or it is an encrypted copy |
| *the core is already loaded* | Close the game, open it again and send the payload once |
| *There is no second controller* | Turn it on and sign in with another user or a guest. The ones of PlayStation VR2 do not count |
| *Player 2 could not join* | Walk to a more open place and try again |
| *Turn ray tracing off in the options of the game* | Do that in the graphics options, and join again |
| *... is left out this time: the game closed while ...* | The last session ended while that part was in use, so this one goes without it. The next one tries again. If it keeps happening, open an issue |
| *the game crashed* | Open an issue and attach the log |

With more than two controllers on, player 2 is whoever presses **touchpad + Options**. If something is stuck, player 2 can leave and join again. To start from nothing, delete `/data/re4core/data` with the game closed: it holds the options and what player 2 carries, never your saves.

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
