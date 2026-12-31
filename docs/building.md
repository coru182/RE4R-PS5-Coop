# Building and testing

## Tests on a PC

Needs Linux (or WSL), GCC, Make and Python 3. No console, SDK or game files.

```sh
make test
```

## Payloads

Needs clang 18, lld, `llvm-objdump-18` and [ps5-payload-sdk](https://github.com/ps5-payload-dev/sdk). Firmware 14.23 needs SDK commit `dfcd88c` or newer; the build stops with an error if the SDK does not support it.

```sh
make payloads PS5_PAYLOAD_SDK=/opt/ps5-payload-sdk
```

`make re4coop_test.elf` builds the co-op with a rifle and its scope, a shotgun, a submachine gun and endless ammunition for player 2, to reach a fight and try things quickly.

| Payload | Purpose |
|---|---|
| `re4coop.elf` | The co-op. Stays with the game until it closes. Turns the game's ray tracing option off while there are two players |
| `re4lua.elf` | Self test of the runtime: reads, writes, hooks, drawing. Puts everything back and detaches |
| `re4dump.elf` | Read-only. Saves a snapshot of the type database to `/data/re4core/tdb_live.bin` |
| `re4hook.elf` | Hooks one harmless function for four seconds, counts its calls and restores it |

On an untested setup, run `re4dump.elf` first, then `re4hook.elf`, and only then the rest.

## Testing the in-game core

`make test-core` loads the same core binary that goes to the console into a simulated game, running real game functions on made-up objects. It needs files from your own copy of the game, which are never part of this repository:

| Variable | Contents |
|---|---|
| `EBOOT` | The decrypted executable |
| `LIVE` | `tdb_live.bin`, from `re4dump.elf` |
| `WRAPPERS` | The 10839 invocation wrapper pointers at executable+0xc7d48f0, relocated to base 0 |
| `FIXED`, `REAL`, `COOP` | Printed by `tests/sim_setup.py` |

```sh
make re4list && ./re4list tdb_live.bin > listing.txt
python3 tests/sim_setup.py listing.txt       # also writes tests/sim_types.h
make test-core WAIT=20 PS5_PAYLOAD_SDK=/opt/ps5-payload-sdk
```

What player 2's attaché case is built with comes in `ingame/case.json`: the case as it is when the game starts, and the things one has carried so far. A console learns the rest by itself, and its report tells what was not in that file. `python3 tests/case_data.py re4coop.txt ingame/case.json` adds it, so that the next version brings it.

## Before a new version

`make regression`, with the same variables, runs both sets of tests and then looks for anything that has been lost:

- [confirmed.md](confirmed.md) lists what has been seen working on a console, and the checks that look after each thing. A line whose check is missing or fails is reported as lost.
- What the script does in each test is compared, step by step, with the last version that was played on a console. A change that was meant for one thing and also touches another shows up here, even if no check fails.
- What it says in the simulated sessions is compared with what that version said (`tests/last_played.txt`).

After playing a version on a console, update the table and the line with that version in `confirmed.md`, and run `python3 tests/regression.py --keep`. `python3 tests/regression.py --quick` takes two seconds and needs neither the SDK nor the game.

## Supporting another build

The fixed addresses are in `payload/game_version.h`, `ingame/game.h`, `ingame/game.c` (`F_*`, `G_*`) and `ingame/hook.c` (`G_APP`, `TABLE`). Never bypass the build check: a wrong address will crash the game.
