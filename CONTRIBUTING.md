# Helping

- **Play it and tell.** Reports are what this version is out for, also about what works: [how to send one](docs/reporting.md).
- **Another version of the game.** If yours is not supported, [send its report](../../issues/new?template=2-game-version.yml). If you can look at that executable yourself, [here](docs/building.md#supporting-another-build) is where the addresses are.
- **Another language.** The texts are in `ingame/coop.lua` and `ingame/menu.lua`, in English and Spanish next to each other. What the game shows by itself is already in its own language.
- **Code.** `make test` runs on any Linux in a minute, with no console and no files of the game, and has to pass. If a change touches something in [the list of what works](docs/confirmed.md), its checks have to pass too, and something new needs one of its own. [How it works](docs/how-it-works.md) tells the ideas, and [Building](docs/building.md) the tools.

Please keep files of the game, memory snapshots and scripts of other mods out of issues and pull requests. The co-op is an original script; ideas from other mods are welcome, their code is not.

What you send is published under the [GPL-3.0](LICENSE), like the rest.
