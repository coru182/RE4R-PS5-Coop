# What has been seen working on a console

This is the list a new version is held against. Everything in the first table has been played on a PS5, and each line names
the checks that watch over it. `make regression` runs all the tests, goes through this list line by line, and then compares
what the script does in every test with what the last version played on a console did, call by call. A new version is not
published if a line is lost, or if something is done differently that was not meant to be.

Last version played on a console: build 14, commit 317262a

What was found broken in it, so what is done differently there is meant to be: enemies that only player 2 had close were treated
as far away ones, so a shot in the head or in a leg never left them open to a kick; the right moment to stop an attack was
measured from player 1; the weapon was away from the hands of Ada and Ashley; the hook gun at the hip of Ada looked like the
pistol she had in her hands; the light over the things of player 2 flickered, because the game moves several at once on
different threads; and camera 2 jumped for a moment when it looked up or down at some angles.

| What | Seen in | Checked by |
|---|---|---|
| Two characters at once, each with its own controller | before 0.1.0 | coop: player 2 is here: 1; coop: user 1 has 28 (1 devices), user 2 has 29 (1 devices) |
| The screen is split, and whole again when it ends | before 0.1.0 | coop: screen split; coop: full screen; coop: interface given back |
| Player 2 joins and leaves with the touchpad and Options | build 1 | coop: player 2 joins: 2; coop: removing player 2: it left; coop: player 2 leaves |
| The options menu, with L3 and R3, for either player | build 1 | menu: both sticks for a second: open for that player; menu: player 2 can open it too; menu: Circle closes it, and the press does not reach the game; coop: menu of the co-op opened by player 2 |
| Pause, map and case of player 1 on the whole screen | before 0.1.0 | coop: inventory asked for: full screen before it appears; coop: menus closed; shape: after it, what was being seen is right in the first frame |
| Each player has its own things | before 0.1.0 | coop: inventory of player 2 kept apart: chainsaw.CsInventoryController; coop: items copied: 2 |
| Player 2 shoots, with the recoil and the shake of player 1 | before 0.1.0 | coop: first shot of player 2: kick true, shake true; kick: it goes up as many degrees as the weapon says; kick: one of player 2, the view of player 2 |
| The gun, the arms and the head of player 2 follow its crosshair | build 7 | aim: so what is measured is what is under its crosshair; aim: the camera of player 1 is as it was; aim: situation 6: the same place and field of view as the camera of the game; coop: the arms of player 2 measure from |
| The crosshair of player 2 is the one of the game and does not blink | before 0.1.0 | coop: reticle asked for on the main thread; leave: the one of player 2 is noted and shown by its own interface |
| The camera of player 2 stops at the walls | before 0.1.0 | coop: camera 2: walls on layer; coop: camera 2: 1.00 of the way back |
| Doors: opened, pushed and kicked by player 2 | before 0.1.0 | coop: player 2 opened a door; coop: player 2 pushed a door open; coop: door icon of player 2 at |
| Damage, falling, and getting up with the help of the other one | before 0.1.0 | coop: player 2 is back on its feet (lifted by player 1); coop: player 1 is back on its feet (lifted by player 2); coop: both players are down: the game ends |
| Grabs, deadly attacks and the chainsaw do not break the game | before 0.1.0 | coop: grab ended: the player is down; coop: deadly grapple of the chainsaw on player 2 left out; coop: player 2 is down: deadly attack, kind 45 |
| Kicks and finishing moves of player 2 | before 0.1.0 | coop: melee: offered to player 2; coop: melee of player 2: |
| Player 2 picks up ammunition, herbs and resources | before 0.1.0 | coop: player 2 picks up item 800 (Ammunition): 20 of 30, carries 41; coop: items: player 2 took 1, 0 more for player 1 |
| Health, ammunition and knife of player 2 on its half, with its own numbers | build 7 | twin: player 1 aims: its own ammunition, and nothing for player 2; twin: player 2 aims: the other way around; twin: with its own ammunition; coop: second interface: health: set up true, panels 1 |
| Texts and icons keep their shape on both halves | build 4 | shape: nothing is corrected twice; shape: and never twice; shape: one that is closed is given back what it had, too |
| Weapons with the D-pad, and the panel of the game that shows them | build 1 | coop: the panel of the D-pad is asked for, case there, direction; coop: weapon shortcuts: opened for direction |
| The case of player 2 is there at once and stays open | build 2 | models: it is there in the same frame in which it is opened; models: nothing else is done while it waits; models: when it closes it goes back to wait, and the focus is back |
| The case is as big and in the same place whatever the camera does | build 7 | models: with a field of view of 22.6 the case is as big and in the same place; models: with a field of view of 49.0 the case is as big and in the same place; models: it is as wide as intended |
| Its cursor, its plates and its numbers | build 2 | models: the cells of item 1 are where they are drawn; case: with the interfaces of the game there are no drawn plates, numbers or cursor |
| Things are moved and put somewhere else | build 2 | case: and it goes where it fits; case: they change places: the other one is in the hand; case: it does not go over two |
| Weapons are equipped and put away from the case | build 2 | case: back in the hand, asking again if it has to; case: and out of the hand; coop: weapon handed over: 1 |
| Ammunition dropped on its gun loads it | build 3 | case: goes in, and nothing is left of the box; case: only what fits: the rest is left where it was; case: told to the game as when it is reloaded |
| The options of each thing, whole and beside it | builds 1 to 5 and 8, lost in 6 and 7 | panels: the options to the right of it: whole, and nothing of them is touched; panels: the options to its left: whole, and nothing of them is touched; panels: back in the options, the mask of the panel is the one of the game; case: the options are the ones of the game |
| Register Shortcut with the panel of the game | build 4 | panels: by its eight places; panels: what darkens the screen behind it is found among the rest, and reaches the edges; case: registered, and it is seen there before it closes |
| Name, description and buttons under the case | build 3 | panels: seen working; panels: also if the game puts it as it was; case: what is under the cursor is what the panel of the game tells about |
| A thing is examined, and nothing of the case is seen through it | build 7 | models: as big as there is room for; models: and it turns around itself; case: but not over what is examined |
| Nothing in the case closes the game | build 1 | case: options of Gunpowder: Craft, Examine, Discard; case: a wound closes it; case: a list that is not as expected is left out |
| The light of controller 2 tells the health of player 2 | build 4 | leave: unhurt: the end of the scale; leave: in danger: the low part of the scale; leave: when player 2 leaves, the console has it back |
| What player 2 does is not felt in controller 1 | before 0.1.0 | coop: vibration given to player 2: a shot; sound: controller 1 still does not shake with it |
| Shots of player 2 as loud as the ones of player 1 | before 0.1.0 | sound: it fades like the gun of player 1; sound: a shot of player 1 is left as it is |
| Player 2 looks like Ada, Ashley or Luis, each with its own proportions | build 5 | bones: standing, each bone is where she was drawn with it; bones: before the next frame everything is as the game left it; coop: player 2 looks like Ada after |
| Changing its look, or leaving, does not close the game | build 4 | leave: it leaves in order: case, things, scope, lights, interface, triggers, bones; leave: and player 1 is not bothered; coop: removing player 2: another character |
| The camera of player 1 goes on following it when player 2 leaves | build 5 | leave: player 2 does not get it while it is being made; leave: nor when it leaves and its body goes away; leave: a camera that follows nobody goes back to player 1 |
| The players do not hurt each other unless they choose to | build 5 | leave: the players do not hurt each other; leave: unless they choose to; coop: hit between players left out |
| Fog and light on the half of player 2 | before 0.1.0 | coop: fog of player 2: ten seconds without trouble; coop: camera 2: color correction, |
| Player 2 comes in where there is floor, with no wall in between | build 9 | place: a wall at that side:; place: no floor at that side:; place: a bridge with nothing at the sides:; place: stairs:; coop: player 2 is here: 1 |
| Supplies for both | build 9 | supply: both get things, and are told; supply: with room left to make them; supply: with little room it stops while there is still some; supply: asking again does not give more |
| The list of recipes, whole | build 9 | panels: the recipes, from the first frame: every line whole, also what shows for how long the button is held; panels: with more recipes than what fits |
| Making things with player 2, and mixing its herbs | build 9 | case: held: takes the materials and gives the result; case: with what it takes |
| With the controllers of PlayStation VR2 turned on, player 2 has the other DualSense | build 10 | pads: with the ones of the headset in the middle, the second one is the other DualSense; pads: the headset is turned off: nothing changes; pads: the headset first; coop: controller 30 given to user 2: true |
| Parts are put on a gun of player 2 and taken off it | build 10 | coop: a part was put on the gun of player 2; coop: gets an empty one for that; case: put on, and it is seen there; case: taken off; case: it closed: only this session goes without them |
| The laser of its gun ends at what is under its crosshair | build 10 | coop: the laser of player 2 ends at what is under its crosshair |
| Herbs of player 2 heal it, from the case and holding the button | build 10 | case: a herb can be used; case: that one, and it heals; herbs: 400 are missing: the smallest one that is enough; coop: player 2 heals with item 800: +300, health 800 |
| Its look changes at once, without leaving | build 14 | look: with the menu closed it looks like Ada in; look: it changes with the menu open; look: several in a row: the last one stays; look: it cannot change there: it leaves and comes back; coop: player 2 changes without leaving |
| The picture and the name of what player 2 has at hand, on its half | build 14 | preview: it is on the half of player 2; preview: over the item, as its camera sees it; preview: each player beside a different one: each half with its own; preview: a door has a button and no preview |
| The five pages of the menu | build 14 | pages: half a screen, Spanish: five pages, and everything has a text and its place |

## Not seen on a console yet

These have tests too, but nobody has told how they go in the real game.

| What | Checked by |
|---|---|
| Enemies close to player 2 and far from player 1 are as lively as any other, and a shot in the head or in a leg leaves them open to a kick | eyes: what camera 2 sees counts as seen: head and legs are told apart; eyes: a shot of player 2 in a leg brings it to its knees; eyes: it moves in every frame, and it and player 2 wear the model of up close; eyes: it has its turn against player 2, looks for a way to player 2; eyes: player 1 is not offered a kick to somebody it does not see; eyes: without player 2 everything is as the game has it |
| With many things going on at the same time, what is of one player is never taken for the other one's | eyes: a crowd of 12 moved at the same time; sound: nor when both players fire at the same moment; kick: and an explosion on another thread in the middle of a shot of player 1 is felt all the same; leave: nor with both hit at the same moment; preview: several are moved at the same time, each in a thread |
| The warning of an attack is there as long for player 2 as for player 1, with its own right moment | sign: against player 2, that says its right moment: the same, frame by frame; sign: against player 2, whose right moment is being near: the same, frame by frame; sign: both in reach: each has its own; sign: the same times for both, that is stopped in time |
| What to press to break free of a grab, with the panel of the game and on the half of whoever is held | grab: who is held sees the same in its half, player 1 or player 2, in every frame and with every press; grab: and nothing shows in the half of the other; grab: until the one of the game has been seen working, the drawn one is there |
| Ada and Ashley hold the weapon in the palm, with the left hand where it goes | bones: a pistol: the weapon is in the palm; bones: a shotgun: the left hand holds it where the motion says; bones: a long rifle: the hands of player 1 are there |
| Ada has one pistol, not two | hip: with a pistol in her hands it is not at her hip; hip: a shotgun: at her hip; hip: nothing in her hands: at her hip |
| The case of player 2 on a console where nobody has opened it yet | models: with it, the case is there from the first time; models: for a bigger case there is the drawn one; models: until player 1 opens its own |
| If it falls, it is back at once | place: it falls: it is brought back to another place; place: it jumps down four metres on purpose; place: both go down together in a lift |
| The blood of low health on the half of whoever has it | twin: player 2 has little health: the blood is on its half; twin: a hit to player 2 is noted; twin: a hit to player 1 shows at once, on the other half |
| What player 2 picks up joins the piles it has | supply: what player 2 picks up joins what it had |
| The list of parts of a gun, with the panel of the game | panels: the parts too; case: put on, and it is seen there; panels: what is changed from a list has a note of its own; panels: and then the list is not to blame |
| Holding the button also uses the herbs that raise the limit, the last ones, and writes nothing | herbs: only the one that raises the limit is left: it is the one; herbs: it heals, and the limit of both goes up, as when it is used in the case; herbs: the one that raises the limit is the last one to go; herbs: without a word: the bar of the game is what says it |
| What player 2 can kick or finish has the icon of the game, or its mark while it aims or is far | melee: an enemy to kick: the button of the game over it, and nothing drawn here:; melee: player 2 aims at it: the mark of the game, without the button:; melee: it stops aiming: the button is back; melee: too far to be kicked: the mark; melee: player 1 has its own enemy, on its half |
| Mixed herbs with their model, and no picture over what is examined | models: and the models that the game has not loaded come up as well; models: with their files, in their place; models: its picture is only there when it takes too long |
| A controller turned off and on again is still the one of the same player | pads: on again, it is the same one with another number; pads: both off, and the one of player 2 comes back first; pads: and player 1 gets back the one it had |
| Any other controller can become the one of player 2 | pads: somebody asks to come in with the third: it does; pads: nobody has it in their hands; pads: the other one cannot take its place while it is played |
| Throwing things away, asking with the question of the game | case: with a yes and a no, and it starts from no; case: the question of the game, with its own text, and no is lit; case: up: yes, and it sounds by itself; panels: the question is on the screen; panels: it closes, still without touching them, and now the note goes away |
| Supplies: parts that go with the gun of each one | supply: player 1: two parts that go with its gun; supply: player 2: two parts that go with its gun; supply: nor another part to whoever throws it away |
| A closing of the game leaves out only what had never been seen working | panels: only one that has never been seen is suspected, and only while it is on the screen:; panels: from then on there is nothing to note |
| Player 1 hurting player 2, if they choose to | leave: unless they choose to |
| The right stick does not move the camera while the case is open | case: both sticks do nothing here |
| The light over what enemies leave behind, on the half of player 2 | preview: player 2 comes in: it sees them too; preview: the ones of player 2 are turned to its own; preview: somebody takes one and it is not there any more; preview: the game puts them away for a scene; preview: the game closed just after the first one |
| The quick turn of player 2 takes its camera with it | spin: a quick turn: camera 2 goes round to where the stick points; spin: the one of player 1 is left to the game; coop: camera 2 turns by itself: a quick turn while running, ; coop: a quick turn of player 2 while it runs: camera 2 goes round to where it runs |
| The speaker of controller 2 | sound: then the shots of each one come out of its own controller; sound: then it is, once: the listener that the game keeps for its user; coop: the speaker of controller 2 is on: listener 3, device 1001, number 77 |
| In the boat, the mine cart and the water scooter player 1 has the whole screen, both controllers count, and player 2 is back afterwards | ride: player 1 gets on the boat: one screen; ride: what the second controller does counts for player 1; ride: but not to open the map, the pause or the case:; ride: on foot again: the screen can be split; coop: removing player 2: player 1 rides something; coop: THE SECOND CONTROLLER COUNTS FOR PLAYER 1; coop: the ride is over and player 2 is back: 1 |
| Player 2 looks through the scope of its rifle, and along the sights of a gun | scope: with the sights of the gun it goes where the game would put it, without jumping; scope: and sees as much as the game would; scope: with a scope it goes behind the glass; scope: the body of the rifle is not in front of the glass, which is on; scope: and slower with all of it; scope: a shot goes to what is in the middle of the glass: the game does it; scope: getting the next round in is seen from over the shoulder, with the rifle and the body back; scope: if the game closed while trying, it is said and left out, once |
| Both players with a scope: one never takes the glass or its effect from the other | scope: there is one picture for both: player 1 keeps it, with its effect; scope: player 2 aims over its shoulder meanwhile, with a crosshair of ours; scope: a rifle in the hands of player 2 does not take the effect of the glass from player 1; scope: with a picture for each both look at once; scope: player 1 lowers its rifle and player 2 has the glass; scope: player 1 is as the game had it |
| In a dark place the lamp of each player goes on for whoever carries it, and player 1 has it as always after player 2 leaves | lamp: player 1 goes into the dark: only its lamp goes on; lamp: player 1 comes out: the one of player 2 stays on; lamp: and it still works without player 2; lamp: loaded in a dark place: nothing changes; coop: the lamps of the two players: each owner was told in time,  |
| The soft light that goes with a camera: also with camera 2, and each one only on its half | lamp: with it, it is at camera 2; lamp: the lights of player 1 are not for half 2 nor for its glass; lamp: and the ones of player 2 not for half 1; lamp: player 2 leaves: the lights of player 1 are as they were; coop: the soft light of player 2 was on and with camera 2 in all frames |
| Infinite ammo is only for whom it was chosen | endless: and those of player 1, which are the same ones, are as they were; endless: turned off, nobody has it any more; endless: for both |
| What one player picks up, for the other one as well | both: for both: as much for player 2, and it is announced on its half; both: what player 2 picks up is for player 1 too, with the line of the game; both: not treasure, money nor weapons; both: each their own: what player 1 picks up is only for player 1; coop: item 800 for both: 20 of 20 |
| New weapons and upgrades of player 1, for player 2 as well | both: a new weapon of player 1: player 2 has a copy, and it is announced; both: player 2 has the same levels, and they are its own; both: a bigger case of player 1; both: thrown away, it does not come back; both: repaired at the merchant, both are; both: only if they want to |
| Tougher enemies while there are two players | both: twice as tough: half of the health, and whoever looks at the hit later sees the one it was; both: a hit that is the last one stays so; both: only enemies; coop: enemies take more to fall |
| Getting up alone, sooner, later or never | both: down and alone: up after 30 s; both: or 60; both: or never |
| Aim assist for player 2, with its option | assist: on the chest in a tenth of a second; assist: the stick stops it halfway; assist: not the one behind a wall; assist: it stays on one that walks; assist: as player 1; assist: off: nothing moves |
| Either controller stops the game, and both count in its menu | ride: the button of the pause of the second controller is added to what player 1 presses; coop: player 2 asks for the pause |
| Marking a moment | pages: the report says when, and what was going on; pages: each one has its number |
| What is said when it cannot start, and the report of a session that ended in a crash | start: this version of RE4 is not supported yet; start: this is the right version of RE4, but not the supported executable; start: RE4 is not open. Open it, wait for its main menu; start: is not Resident Evil 4; start: ended in a crash. Its report is |
| What player 2 keeps between one time and the next | coop: case of player 2 as it was: 0 taken out, 30 put in, 0 without room; keep: all right |
