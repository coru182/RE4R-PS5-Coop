# Changelog

The version and the build are on the screen when the payload starts, and at the top of the co-op menu.

## 0.1.1-alpha

- On a PS5 Pro with High Frame Rate on, the game closed when player 2 joined ([#1](https://github.com/coru182/RE4R-PS5-Coop/issues/1)). That option uses the upscaler of the console (PSSR), which only works with the whole screen. Now it is left out while the screen is split, as the game itself does when it opens the case. High Frame Rate stays on, and player 1 gets PSSR back when player 2 leaves. Only tried in a simulator so far
- If ray tracing is turned on in the options of the game while two people are playing, it is turned off again before the screen is split

## 0.1.0-alpha

The first public version. What has been played on a console and what has only been tried in a simulator is told apart in the [status](README.md#status).

**Playing together**

- Player 2 joins and leaves at any moment. Until then the game is as it always was: one player, the whole screen, ray tracing if it was on
- A camera, an interface, a case and a controller for each player, with the game's own pieces
- Player 2 as Leon, Ada, Ashley or Luis
- Falling and lifting each other, instead of dying at once
- Giving ammunition, herbs, resources and grenades to the other player, from either case
- The boat, the mine cart and the water scooter with one screen and both controllers
- Scopes, iron sights, lamps, item previews and quick turn for player 2 as well

**Options**, in a menu inside the game, in English and Spanish

- Items picked up, new weapons, upgrades and a bigger case: for both or for each one
- Tougher enemies while there are two players, friendly fire, damage taken, infinite ammo, how long whoever is down takes to get up alone
- Supplies for both, copying the case of player 1, joining automatically
- Aim assist for player 2: like player 1, off, on, or on and following
- Speed of the camera of player 2; vibration, triggers and speaker of the second controller

**When something goes wrong**

- *Mark this moment* in the menu: the report says what was going on
- Every message on the screen begins with the build that is running, and the ones that only tell how things are going can be turned off
- The report of a session that ended in a crash is kept apart, in `re4coop_crash.txt`
- Whatever was in use when the game closed is left out the next time, and it says so
- With a version of the game that is not supported nothing is touched, and the report says which one it is

**Known limits**

- Only one build of the game: the one with 176506 types
- Weapons, treasures, keys and money are picked up for player 1, who is the one with the save
- Scenes, shops and the map are seen on the whole screen, by both
- Ray tracing is off while there are two players
- On a PS5 Pro with High Frame Rate on in the options of the game, it closes when player 2 joins. Solved in 0.1.1-alpha
- Player 2 has no motion aiming
- The characters for player 2 are the ones that the game has loaded in that place

The versions before this one were only for testing. What each one changed is in the history of the repository.
