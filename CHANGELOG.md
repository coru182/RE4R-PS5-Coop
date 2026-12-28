# Changelog

## Unreleased

- Type database v71 support: 19-bit indices, 12-byte methods, functions stored as distances
- Lua runtime working inside the game: calls, fields, hooks, drawing and frame stages
- Hooks through a pointer, so they no longer need free space next to the code
- Build check that reads data only, before anything is written
- `re4coop`, first version of the co-op: second character, second controller and split screen
- `re4coop` 2: fixed a crash the moment the second character received its controller. The body asked a component that had not started yet where to look
- `re4coop` 3: player 2 walks with its own controller. On PS5 the game reads the first controller for every character, whatever user it asks for. Camera 2 now has the same field of view and color grading as camera 1, and each half has its own label
- `re4coop` 4: menus, map and case use the whole screen. Player 2 gets a copy of what player 1 carries, and its shots go where camera 2 looks
- `re4coop` 5: the game files each inventory under the kind of character, so the one of player 2 replaced the one of player 1 and opening the case could freeze the game; it is now kept apart. The gun of player 2 no longer clicks without firing: loading its case a second time left nothing equipped. Player 2 comes back by itself when it is left behind, and both sticks also fill its case again
- `re4coop` 6: icons and text keep their proportions in split screen. The engine fits the interface to the whole output, so half a screen squeezed it to half its width; the scale tables of each interface are corrected while the screen is split. Player 2 has its gun in hand from the start, without having to change weapons first. Camera 2 stops at walls and at player 1
- `re4coop` 7: the case and the map get the whole screen when they are asked for, instead of once they are open. For a few frames they were drawn inside one half, and the game measured the narrow field of view of that half to place the case, which stayed at half its size. The field of view and the shape of the picture now change together with the region
- `re4coop` 8: after closing a menu the icons are corrected in the first frame instead of over the next second. Player 2 sees the button over doors on its half and opens them with its own controller. The game keeps a list of interactions for each player but filed player 2 with the allies, found no button for it and drew no icon without a camera. Only doors for now: picking things up and using keys would go through the inventory of player 1
- `re4coop` 9: player 2 opens doors by pushing them with the left stick, and bursts them open when running into them, like player 1. The game waits for the stick on most doors, not for a button, and only the button had been given to player 2; it still works. The icon of player 2 has the size and the look of the one of player 1
- `re4coop` 10: player 2 takes damage and has a health bar. Its health stops at 1, so the death of the game, which ends the game for both, never runs for it: it falls, and gets up with half its health when player 1 stays close for 2.5 seconds, or by itself with a quarter after 30. What player 1 heals is healed for both until player 2 can use its own items. The players do not hurt each other
- `re4coop` 11: player 1 falls too, and player 2 lifts it, with the same times. The game only ends when both are down. Traps and falls still kill player 1, because nobody could reach it, and so does everything while player 2 is down or has no controller
- `re4coop` 12: an enemy lets go of a player that falls while it is held; before, the grab went on without end, because the game waits for a death that no longer comes. When an enemy holds player 2, the button to break free is shown on its own half instead of the one of player 1, and both are kept where the grab began: on console they slid together across the map. A fallen player is reached from 3 metres
- `re4coop` 13: a fallen player is lifted by holding the button next to it for 2 seconds. Being close was enough before, and players lifted each other without meaning to
- `re4coop` 13: ammunition of player 2 on its half, in the gun and in its case
- `re4lua`, a self test that puts everything back and detaches
