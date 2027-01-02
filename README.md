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
  <a href="docs/reporting.md">Report a problem</a> ·
  <a href="docs/how-it-works.md">How it works</a> ·
  <a href="docs/building.md">Building</a> ·
  <a href="README.es.md">Español</a>
</p>

---

One Leon was never enough for that village. Player 1 plays the campaign as usual, and player 2 joins at any moment, as a second Leon or as Ada, Ashley or Luis, with their own camera, weapons, attaché case and health, while the screen splits in two.

<p align="center">
  <img src="docs/images/split-screen.webp" width="880" alt="Split-screen gameplay captured on PS5: player 2 joins as Luis, both players hold a pass against the villagers, and player 2 looks at something in their own case">
  <br><sub>Captured on a PS5 Pro while the mod was being made. Brightness raised: the console records HDR much darker than it looks on the television.</sub>
</p>

> [!WARNING]
> **This is an alpha, and it is out to collect reports.** Two people can play the first chapters, but it has not been through the whole campaign, and part of what is new has only been tried in a simulator. Use a save you can afford to lose, look at [what works](#status) first, and [tell us](docs/reporting.md) what does not.

## What this is

A runtime that loads into the running game, embeds Lua 5.4 and offers a scripting API modelled on [REFramework](https://github.com/praydog/REFramework), which does not exist on PS5. The co-op is an original script written on top of it.

## Features

- **Real split screen**, with a camera per player that stops at walls and sees as much as the one of the game
- **Join and leave at any moment** with the second controller
- **A full second player:** walk, run, quick turn, aim, shoot with recoil, reload, kick, finish enemies on the ground, open and burst doors, pick things up
- **Leon, Ada, Ashley or Luis** for player 2, each with their own proportions, while that character is loaded in that part of the game
- **Their own attaché case**, with the models and panels of the original, on their half of the screen and without stopping the game: move, turn, sort, equip, combine, craft, examine, put parts on, set the D-pad
- **Sharing what you carry:** ammunition, herbs, resources and grenades can be given to the other player, all of them or some, from either case
- **Their own interface**, made of the game's own elements: health, ammunition, D-pad, reticle, buttons over doors and items, the preview of what is at hand
- **Their own DualSense:** adaptive triggers, vibration and speaker for what player 2 does, and only that, and the light bar with their health
- **Down, not dead:** a player without health falls and the other one lifts them. The game ends when both are down
- **Your rules:** items and new weapons for both or for each one, tougher enemies with two players, aim assist for player 2, friendly fire, damage, infinite ammo
- **The boat, the mine cart and the water scooter** together: one screen, and both controllers count
- **Full-screen menus:** the map, the pause and the case of player 1 use the whole screen, then it splits again. Either controller can stop the game
- **Memory only:** no game file is modified; closing the game removes everything
- **Ready for reports:** mark a moment from the menu, and the log says what was going on. If the game goes down, it says where, and the part that was in use is left out the next time

<table>
  <tr>
    <td><img src="docs/images/chainsaw.jpg" alt="Both players aim: player 1 at the villagers, player 2 at the man with the chainsaw"></td>
    <td><img src="docs/images/characters.jpg" alt="Player 2 plays as Luis and sees player 1 aiming next to them"></td>
  </tr>
  <tr>
    <td><img src="docs/images/revive.jpg" alt="Player 1 lifts player 2, who is down"></td>
    <td><img src="docs/images/crafting.jpg" alt="Player 2 mixes herbs in their own case while player 1 keeps playing"></td>
  </tr>
  <tr>
    <td><img src="docs/images/ada.jpg" alt="Player 2 as Ada, with the preview of what an enemy left behind, while player 1 waits inside a house"></td>
    <td><img src="docs/images/menu.jpg" alt="The co-op menu on the half of player 2: friendly fire, items picked up, new weapons for both, enemies with two players, getting up alone"></td>
  </tr>
</table>

## Status

Each thing that has been seen working on a console has checks that look after it, so that a new version does not lose it: the whole list is in [docs/confirmed.md](docs/confirmed.md).

**Played on a console**

| Area | |
|---|---|
| Joining and leaving, split screen, cameras | At any moment, also next to walls and in narrow places |
| Moving, aiming, shooting | With recoil and reticle, and the gun follows the crosshair with the game's own numbers for each weapon |
| Doors | Opened, pushed and burst by player 2 |
| Fights | Stunning enemies, kicks and finishing moves with the button of the game, parrying with the timing of player 1, damage, falling and lifting each other |
| Picking things up | Ammunition, herbs, materials, grenades and knives are for whoever takes them. Weapons, treasures, keys and money go to player 1 |
| Case of player 2 | Moving, turning, sorting, equipping, loading guns, combining, crafting, herbs, parts, laser sight, D-pad |
| Giving things | Ammunition, herbs, resources and grenades, from either case to the other one |
| Interface of player 2 | Health, ammunition, also when it reloads, D-pad, buttons over things, with its own numbers |
| Second controller | Vibration, and the light with the health of player 2. The feel of the triggers is not confirmed. The controllers of PlayStation VR2 can be on |
| Ada, Ashley and Luis | With their own proportions, holding their pistol well, and changed in a moment without leaving |
| What is at hand | The preview of the game and the light over what enemies leave, on the half of player 2 |
| Co-op menu | Its five pages |
| Frame rate | 60 per second with two players on a PS5 Pro, measured in the first chapters |

**New in this version, only tried in a simulator so far.** Reports about these are worth the most, also the ones that say that it works:

| Area | |
|---|---|
| Rides | The boat, the mine cart and the water scooter: whole screen, both controllers count, and player 2 is back afterwards |
| Long guns | The left hand of player 2 is on the shotgun, the rifle and the rest of them, lowered, walking and aiming, as it is with player 1 |
| Scopes and iron sights | Player 2 looks along the gun. With a scope it has a picture of its own in the glass, sharp, and player 1 goes on seeing all of the rifle |
| Joining | Player 2 comes in away from the camera of player 1, so it is seen from its first moment |
| High Frame Rate on a PS5 Pro | It can stay on: the game does not close when player 2 joins |
| Dark places | Each player with their own lamp and their own soft light |
| Enemies | Breaking free of a grab with the sign of the game |
| Items | Original list of parts, and the question before throwing something away |
| Case of player 2 | There from the first time on any console, without player 1 opening theirs first |
| Ada | No second pistol at her hip while she has one in her hands |
| Options | Items and new weapons for both, tougher enemies, aim assist for player 2, getting up alone, stopping the game with either controller |
| Second controller | Its speaker |
| Player 2 | Quick turn, coming back after falling off the map, keeping what they carry in each save slot |

**Not confirmed, not measured or not there yet**

- The prologue, everything from chapter 3 on, bosses, long sessions, Separate Ways and The Mercenaries have not been played with two
- Ladders, chests and breaking free of a grab with player 2 are not confirmed
- The frame rate has not been measured on a base PS5. The report does it
- Motion aiming for player 2, and a screen split in top and bottom, are not there

## Requirements

| | |
|---|---|
| **Console** | A PS5 that can already run ELF payloads. Tested on a PS5 Pro with firmware 14.23, and reported to work on 10.20 |
| **Game** | Resident Evil 4 remake for PS5, in the supported build (see below). `PPSA07411` (Americas) is the one that has been tested. `PPSA07412` (Europe) is accepted if it is the same build, which nobody has confirmed yet |
| **Controllers** | Two, each one signed in with a different user (a guest is fine) |

The runtime uses fixed addresses, so it only works with known builds of the game. They are told apart by their type database:

| Build | State |
|---|---|
| **176506 types**, 1200830 methods | Works on console |

It checks the build before writing anything, reading data only, and on any other it exits without touching the game. Yours is another one? [Send its report](../../issues/new?template=2-game-version.yml): it says what is needed to add it.

> [!CAUTION]
> Do not remove the build check. Reading the code pages of an encrypted copy through physical memory can hang the whole console.

## Getting started

1. **Get the payload.** Take `re4coop.elf` from [Releases](../../releases), or [build it](docs/building.md).
2. **Open the game** with both controllers on, and stay in the main menu. With 0.1.0-alpha on a PS5 Pro, turn **High Frame Rate** off in its graphics options first, or the game closes when player 2 joins ([#1](../../issues/1)). From 0.1.1-alpha on it can stay as it is.
3. **Send `re4coop.elf`** to your ELF loader, usually on port 9021:
   ```sh
   nc -w 3 <console-ip> 9021 < re4coop.elf
   ```
4. **Wait for "Co-op 0.1.1 alpha is ready"** and load a save you can afford to lose. The number after `re4coop` in each message is the build that is running.
5. **Player 2 joins** by holding the **touchpad** and pressing **Options** on the second controller.

Repeat steps 2 to 5 each time you start the game. Its ray tracing option is turned off while there are two players, because two cameras cannot use it at once. On a PS5 Pro, High Frame Rate stays on, without the upscaler of the console (PSSR), which only works with the whole screen. Both are as they were when player 2 leaves.

`re4coop_test.elf` is the same, but player 2 comes with a rifle with its scope, a shotgun, a submachine gun and infinite ammo, to try things quickly. What player 2 carries is not saved with that one.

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
| Stop the game | Either | **Options** |

In the case of player 2:

| Buttons | |
|---|---|
| **Cross** | What can be done with the thing: use, equip, D-pad, craft, parts, examine, give, discard |
| **Square** | Move it. Dropped on another one, it is combined, stacked or exchanged with it. Ammunition dropped on its gun loads it, and a part is put on |
| **L1 / R1** | Turn what is being moved |
| **L3** | Sort everything |
| **Circle** | Back, or close |

To share ammunition, herbs, resources or grenades, either player opens their case, chooses the thing and then **Give to...**, with the name of the other one. **Left / right** on the D-pad change how many.

## Co-op menu

Hold **L3 + R3** for a second, on either controller. **L1 / R1** change the page and **Circle** closes it. The game goes on meanwhile. It is in English or Spanish, like the game.

| Page | Option | At first |
|---|---|---|
| **Play** | Player 2 joins or leaves; bring player 2 to player 1 | |
| | **Friendly fire:** the shots and blows of one player also hurt the other one | Off |
| | **Items picked up:** each their own, or what one takes the other one gets too | Each their own |
| | **New weapons for both:** what player 1 finds, buys or upgrades is for player 2 too, right away. So is a bigger case | On |
| | **Enemies with two players:** normal, tougher, or twice as tough | Normal |
| | **Getting up alone:** after 30 or 60 seconds down, or never | 30 s |
| **Player 2** | **Look:** like player 1, or a character that is loaded in that part of the game | Like player 1 |
| | **Infinite ammo:** off, for player 2 or for both | Off |
| | **Damage taken:** normal, half or none | Normal |
| | **Copy player 1's case:** everything they are carrying | |
| | **Supplies for both:** materials, ammunition, herbs and parts, as much as fits. What player 1 gets is saved with the game | |
| | **Join automatically** when a save is loaded | Off |
| **Controls** | Camera speed, aiming speed, invert vertical axis | 100 %, 100 %, off |
| | **Aim assist:** takes player 2's crosshair to a nearby enemy when they start to aim, and can stay on it. The stick always comes first | Like player 1 |
| | Vibration, trigger effect and speaker of the second controller | On |
| | Restore defaults | |
| **Help** | The buttons of player 2 | |
| **Report** | Mark this moment, where the report is and where to send it, version | |
| | **Debug messages:** the notices of the mod at the top of the screen. Problems are always shown | On |

The options are kept in `/data/re4core/data/coop_settings.json`.

## Reporting a problem

1. Something looks wrong? Open the co-op menu, page **Report**, and choose **Mark this moment**. The report will say what was going on right then.
2. Close the game and copy `/data/re4core/re4coop.txt` from the console, by FTP.
3. [Open an issue](../../issues/new/choose) and attach it, with what you saw. A picture or a video helps a lot.

The report has no names, accounts or network addresses in it. More, with what each file is, in [How to report a problem](docs/reporting.md).

## Troubleshooting

| Message | What to do |
|---|---|
| *RE4 is not open* | Open the game, wait for its main menu and send the payload again |
| *the game that is open (...) is not Resident Evil 4* | Close it and open RE4 |
| *this version of RE4 is not supported yet* | It is not the [supported build](#requirements). [Send its report](../../issues/new?template=2-game-version.yml) |
| *this is the right version of RE4, but not the supported executable* | The numbers match but the executable is a different one. Send the report as well |
| *the core is already loaded* | Close the game, open it again and send the payload once |
| *the last session ended in a crash* | It goes on as usual. [Open an issue](../../issues/new?template=1-problem.yml) with `/data/re4core/re4coop_crash.txt` |
| *... is left out this time: the game closed ...* | The last session ended while that part was in use, so this one goes without it, and the next one tries again. If it keeps happening, open an issue |
| *There is no second controller* | Turn it on and sign in with another user or a guest. The ones of PlayStation VR2 do not count |
| *Player 2 could not join* | Go on a little and try again |
| *Turn ray tracing off in the options of the game* | Do that in the graphics options, and join again. The same goes for *High Frame Rate* |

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

More in [How it works](docs/how-it-works.md). Want to help? [CONTRIBUTING.md](CONTRIBUTING.md).

## Credits

- **praydog** and contributors, for [REFramework](https://github.com/praydog/REFramework), whose API and data structures this follows
- **John Törnblom** and contributors, for [ps5-payload-sdk](https://github.com/ps5-payload-dev/sdk)
- **Lua.org, PUC-Rio**, for [Lua](https://www.lua.org/)

## License

[GPL-3.0](LICENSE). Third-party components keep their own licenses, listed in [THIRD_PARTY.md](THIRD_PARTY.md).

No game files are included. Unofficial fan project, not affiliated with or endorsed by Capcom or Sony Interactive Entertainment. Resident Evil is a trademark of Capcom. Screenshots belong to their respective owners. Use at your own risk.
