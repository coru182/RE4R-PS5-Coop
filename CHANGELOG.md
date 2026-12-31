# Changelog

`re4coop` shows its version when it starts. The numbers are the test versions that came before the first release.

## 0.1.0-alpha

The first version meant for everybody.

- Player 2 joins and leaves when it wants: hold the touchpad and press Options on the second controller. Until then the game is left as it is, with one player and the whole screen. Ray tracing comes back when player 2 leaves
- Co-op menu: hold both sticks for a second, on either controller. It has joining and leaving, bringing player 2 back, friendly fire, its look, infinite ammo for player 2 or for both, how much damage it takes, copying the case of player 1 again, supplies for both, joining automatically, the speed of its camera, and the vibration, triggers and speaker of the second controller. It is in English or Spanish, like the game, and what is chosen is kept
- The panel of the D-pad of player 2 no longer stays on the screen. The one of player 1 was asked to close in its place. Health, ammunition and D-pad of player 2 go away while its case is open
- Choosing a place of the D-pad in the case of player 2 is done with the panel of the game, with its animation. The menu of each thing, the lists of what can be made with it and of the parts that go with it, its name and description, and the line of buttons, are the ones of the game as well. R3 in the case goes back to the drawn ones
- Holding to craft has the bar and the sound of the game, and the text tells about what would be made. When it is done the cursor goes to it, and the list of parts closes once the change has been seen, both as in the case of player 1
- In the menu of a thing, what cannot be done now is passed over, as in the case of player 1
- The case of player 2 is made as soon as it joins, with its panels, and waits out of sight: it is there in the same frame the button is pressed, also the first time
- The case of player 2 stays open. The panels around it were counted by the game among its own open menus, those of player 1, so the screen went back to one player and the case closed by itself after a few seconds
- In the case of player 2, ammunition dropped on its gun goes into it, as when it is reloaded. What does not fit is left where it was, and a gun that is already full says so. A part dropped on a gun that it goes with is put on. In the original both only change places, and that is still what they do in the case of player 1
- With its case open, the right stick of player 2 no longer turns its camera
- The panel of the D-pad of the game is there from the first moment, in the middle of the half of player 2, and never together with the drawn one. The game stops the controller of each of these panels when it is closed, and only starts it again when it opens the panel itself: opened by the mod, they stayed in their first frame, out of sight. Now they do not stop. If one is not on the screen in less than a second, the drawn one takes its place and the other does not come later
- The name and the description of a thing are there every time the case is opened, not only the first one
- The lists of what can be made and of the parts are seen whole. What cuts their lines at the edges is inside what cuts the whole panel, and there the game looks the outer one up as if the half of player 2 were the whole screen: past half of where the panel ends nothing was seen. The outer one is put away while a list is on the screen, and the lists that fit without scrolling are not cut at all
- The options of a thing are left as the game has them. A test build that moved what cuts them made them invisible
- While player 2 examines something, the plates, the amounts and the cursor of its case are put away until it is done. The game shows them over everything else, so they were seen through what was being examined
- Health and ammunition of player 2 come and go as those of player 1 do, instead of a drawn ring that was always there while the game had its own put away
- Health, ammunition and knife of player 2 are its own numbers, no longer a copy of the ones of player 1. The game finds a case by the kind of character, which is the same for both, and keeps one count of the open panels for everybody: now the interface of player 2 finds its own case, and each player has a count of its own, so the ammunition of one does not come up when the other one aims
- The gun, the arms and the head of player 2 follow its crosshair. While somebody aims, the game asks the camera of that character how far the thing under the crosshair is, how high it looks and what it is looking at, and turns the arms, the gun and the head with that. Player 2 has no such camera, so its gun was held as if everything were touching it, and pointed to one side. Now its own camera answers, only while the game asks
- The camera of player 2 goes where the game puts the one of player 1, and sees as much: beside the shoulder and closer when aiming, with the numbers of each weapon, of walking, running and crouching, and with the field of view of the options. It was placed by eye before
- Coming back from a menu to the split screen no longer takes up to 34 ms in one frame: the interfaces that have to be put in their half are looked for a few at a time, the ones on the screen first
- The shots of player 2 also come out of the speaker of its own controller
- The picture, the name and the amount of what player 2 has at hand are beside its button, as for player 1. The game asks for that panel for both players, but player 2 had none of its own, so it came up on the half of player 1
- What enemies leave behind has its light on the half of player 2 as well, turned to its camera and as strong as its distance says. The game makes it for the camera of player 1 only
- The quick turn of player 2 (stick back and Circle) takes its camera with it, as the one of player 1: standing with the numbers that the game has for that turn, and running with its character going on the same way while the camera goes round. The button that puts the camera behind the character does it for player 2 as well. Before, only the body turned, or nothing at all when it was running
- Player 2 keeps what is its own. After a scene, a load, or leaving and joining again, its case has the same things in the same places, and with them the D-pad, the parts of its guns, what they had loaded and what it had in hand. Before, only the amounts came back. It is kept for each save slot, and for each character that the story makes player 1 be. After a death it goes back to what it had in the last save, like player 1. The weapons are still the ones of player 1, so a new one shows up in both cases
- In a dark place each player has their own lamp. The game tells whoever carries it that it is dark, but it keeps one of each kind of character: with two Leons only player 2 was told, about both lamps, and once player 2 had left nobody was. The soft light that goes with the camera of a player also works for player 2, and each one is only for its own half
- What player 2 throws away does not come back with the next copy of the case of player 1
- Putting a part on a gun in the case of player 2 works. The game was given the gun and the part the other way round, and did nothing
- A message says why when something can not be done: no second controller, somebody is down, there is no room to join
- What the mod writes on the screen is in Spanish when the game is
- The light of the second controller shows the health of player 2, with the colours of the game. The game has a component for that, which only looks at player 1. When the light of player 1 blinks because of the companion, both do
- The game no longer closes when player 2 changes its look or leaves. Its body stays for a few frames after it has been told to go, and in them it asked the interface of player 1 for a reticle, which the game showed when nobody was there any more. Now its case and its interface are put away first, and what the body asks for in those frames is not listened to
- The texts and the buttons around the case of player 2 keep their shape after a menu of player 1. What makes an interface fit in half a screen was not taken back from the ones that were closed when the whole screen returned, and was applied again on top the next time
- What darkens the screen behind the panel of the D-pad of player 2 reaches the edges of its half
- The camera of player 1 no longer stays still after player 2 leaves or changes its look. The body of player 2 asked for that camera once more while it went away, when it was no longer kept from it, and the camera was left following somebody who was not there. Now it is never given to it, and if the camera is ever left without anybody to follow it goes back to player 1
- Who player 2 looks like has its own height, and arms and legs of its own length. A look is drawn on the bones of player 1, and shorter characters came out stretched. Its bones are moved to where that character has them after the motion of each frame, and put back before the next one. Its camera is as high as the character is
- The look of Luis is Luis. The numbers of Ada and Luis as companions were changed over, so Ada came instead
- Friendly fire, in the co-op menu: the shots and blows of one player also hurt the other one. It is off until it is chosen
- A look that lacks a body, a head or hair of its own gets another of its pieces in their place: the game counts on the three of them, for instance to look through a scope
- Player 2 comes in where there is floor, at about the height of player 1, and with no wall between the two. It always came in at the right of player 1: next to a wall the game pushed it out to either side of it, and where there was nothing to stand on it fell for good. The places around player 1 are looked at in order, the floor under it and the way to it, and if none is good it comes in where player 1 stands. After that it is watched, and if it falls it is back in less than a second, somewhere else
- The blood around the screen is on the half of the player who is hurt. The panels of low health, of a hit and of being held of player 2 opened among those of player 1, and the flash that goes with them was always the one of its camera
- The look of player 2 changes in a moment, without leaving, also with the menu open. The game can change the clothes of somebody who is there, as it does in its menu of costumes, and that is what is used now. It left and came back before, which took more than five seconds. Leaving and coming back is still what it does if the other way fails, and it waits for what the game takes to let go of the last one, not a fixed time
- Supplies for both, in the co-op menu: each case gets what the recipes of the game take, a stack of ammunition for each gun in it, and herbs, as much as fits leaving some room to make things. Each one also gets up to two parts that go with its gun, once: a laser sight, for instance. What player 1 gets is saved with the game
- What player 2 picks up joins the stacks it already has, as for player 1. It took a new place every time
- The second controller works with the ones of PlayStation VR2 turned on. The game counts everything that is connected, so one of those took the place of the second controller and nobody could play with it. They are left out now, and with more than two controllers on, the one of player 2 is the one that is picked up
- Putting a part on a gun in the case of player 2, or taking it off, no longer closes the game. The game tells the camera of whoever has the gun how that gun shakes, without looking whether there is one, and player 2 has none
- Herbs, sprays and food heal player 2, from the case and by holding the button. How much each one gives was read from the wrong place, so none of them could be used
- Holding the button to heal uses the mixed herbs that also raise the limit of health when there is nothing else left. They were not counted, so it said that there was nothing to heal with. And it no longer writes how much it healed: the bar of health tells that, as for player 1
- What player 2 can kick, or finish on the floor, has the button of the game over it, on its half, instead of a drawn one. While player 2 aims, or is a little too far, it is the small mark that player 1 sees then
- Before player 2 throws something away, the question is the one of the game, with its yes and its no, starting from no. Only the text of the question could be seen before. It is on the half of player 2 and only listens to its controller
- Mixed herbs, and everything else that the game loads the first time it is shown, have their model in the case of player 2. The engine looks only once at whether the files of a model are there, when it is given to a piece: they were still being read then, so the piece was never drawn and a grey picture took its place. Now the piece is made again until they are there. What is being examined is not covered by that picture any more
- An original panel or list that has been seen working in a console is not left out when the game closes for another reason. The list of parts was missing for that: the game had closed while a part was being put on, and the list was open. Putting a part on leaves a note of its own now
- The laser of a gun of player 2 ends at what is under its crosshair, and the drawn crosshair stays away while there is a laser
- In the boat, the cart of the mine and the water scooter there is one place for whoever plays and one camera, so player 1 has the whole screen and player 2 comes back when the ride ends. Meanwhile the second controller counts as well: one can steer while the other one aims and throws. Player 2 used to be left on the shore, and was brought over the water again and again
- Player 2 looks through the scope of its rifle, and along the sights of a gun that has them. With the aim held its camera goes behind the gun, to the place the game has for that gun and that scope, and the glass shows what the small camera of its own gun sees. The stick is as much slower as the zoom asks, what is hit is what is in the middle of the glass, and getting the next round in is seen from over the shoulder, as for player 1. The body of each player is left out of its own half meanwhile, and only of that one. If both look at once and the game has a single picture for the two guns, player 1 keeps it, and player 2 aims over its shoulder until it is free
- A rifle with a scope in the hands of player 2 does not turn off the effect of the glass of player 1. The game has one for everybody, and whoever carried such a gun without looking through it turned it off in every frame
- Infinite ammo for player 2 is only for player 2. What it has comes from a copy of the case of player 1, where things keep their identifier, so the shotgun and the submachine gun of player 1 were taken for those of player 2, even after turning the option off
- The report of the last session is kept as `re4coop_prev.txt`, and sending the payload twice no longer erases the one that is being written
- Each frame takes less time. What wrote down, every few frames, how the interfaces of the game are made has done its job and is gone. The report now tells which parts of the mod take the longest, which is what is needed to go on making it lighter
- Texts that were there for testing are gone

## 32

- Everything in the case of player 2 can be used. What can be done with a thing is now asked to the game, with the case and the thing of player 2, instead of worked out from a list, and is shown with its words and in its order: use, equip or put away, D-pad, craft, parts, examine, discard. Before, what was in the hand had nothing to offer, and neither had several others
- Combining works as in the case of player 1: what is being moved is dropped on another thing, and it is stacked, combined (after asking) or exchanged with it. What does not fit in the stack stays in the hand. Crafting has the list of recipes player 1 knows, with what is needed and what there is, and is done by holding the button
- All of it goes through the operations of the game's own case, tried on a copy first: either everything a step needs can be done, or nothing changes
- A place of the D-pad is chosen for a weapon or a grenade as in the original, parts can be put on and taken off, and things are examined with their model. With the weapon put away player 2 stays with its bare hands
- The limit of health that player 1 reaches with yellow herbs counts for player 2 as well
- Moving, turning, equipping and combining sound as in the case of player 1
- The shots of player 2 are as loud as the ones of player 1. The game listens from camera 1 and treats as the player's own only the shots of the first player of its list: the others get no echo of the place, come from a point, fade with the distance to camera 1 and are muffled by what stands in between. Now they pass for shots of that player while the game decides about them, and their distance is scaled to the one from camera 2. The same goes for the voice and the steps of player 2
- The report tells how the first shots of each player were treated, and where the sounds of the game come out, which is what is needed for the speaker of controller 2

## 31

- The plates under the things, the amounts and marks on them, and the cursor of the case of player 2 are the ones of the game. They are interfaces that stand in the case like one more object, each with a component that fills it in. The first time player 1 opens its case, what they are and where the squares are for them is written down with the rest (a copy made by an earlier version does not have them, so it has to be opened again). The same three are then made for player 2, on the output of its camera, and told what is in its case and where. The game keeps one component of each kind, and goes on keeping the ones of player 1
- As in the case of player 1, the cursor goes from one thing to the next, changes while there is a menu or something is being moved, and is red where it does not fit. The plate and the amount go with what is moved
- R3 in the case of player 2 goes from the original plates, numbers and cursor to the drawn ones, and back
- If the game closes while they are being used, only they are left out the next time: the models stay

## 30

- The weapons of player 2 have recoil. With every shot the game asks the camera of whoever fired for a kick and a shake, and player 2 has no such camera, so its view never moved. Camera 2 now does both, with the numbers the game keeps for each weapon, its upgrades and its parts, and with the same steps: the view goes up along the curve of the weapon, what the curve does not undo stays in the aim, one shot after another climbs, and the stick can end it. The arms and the shots of player 2 follow the view as it is shown
- Explosions and anything else that shakes the world by distance is also felt on the half of player 2, and so are its own kicks and falls
- The lid of the case of player 2 opens. The joints of the model follow the ones of the object that holds it, and what they say of themselves is the closed case, which is what had been written down. The place is now taken from the joint that rules each one, and the lid opens little by little as the case comes up. With what version 29 wrote down it opens by a fixed angle until player 1 opens its case again
- Vectors passed by reference to a method of the game come back changed, and every parameter passed by reference is recognized, not only the ones that are for output
- The report compares the recoil of both players: the numbers of each shot and how many degrees each view went up. It also says what the plates, numbers and cursor of the case of the game are made of

## 29

- The case of player 2 showed another case on top of it, closed, and none of its things. All the sizes of the case are in one model of 256 parts, and only the first 64 were written down as on or off. All of them are now, with the materials and all the joints. Player 1 has to open its case once more for it to be written down again
- The things of player 1 no longer appear in the case of player 2, and each thing is turned as in the original: the turn was put on the model and not on what holds it
- The case of player 2 is in focus: depth of field and motion blur of its half are off while it is open. The drawn case no longer shows up for a moment before it
- A gun that is in the slot of player 2 but not in its hands can be equipped from the case. In the test build that was the shotgun, which is now also in hand from the start
- The panel of the D-pad is opened for player 2 by the script, the way the game does it, without waiting for the watcher of the game

## 28

- The case of player 2 is made of the original models. The first time player 1 opens the case, its pieces, joints, lights and camera are written down (and kept in `re4coop_models.json`); a small copy is then placed close to camera 2, on the output of camera 2 only, with the models the game makes for each thing. Names, amounts and the cursor go on top. The drawn case stays as the way out: before that first look, if a model does not load, or if the game closed while it was being tried
- Equipping from the case of player 2 also puts the weapon in its hands: the inventory is told as the game does it, and then the player is asked to take what its slot has
- The panel of the D-pad shows for player 2. What happens in its case was told to the watcher outside of the moments in which its own interface is in place, so the panel was asked to the one of player 1
- The report describes the case of the game again: in 27 the look at it took its own note for a crash and stopped
- A script error when the game closed with no case in place

## 27

- The game no longer closes when a thing in the case of player 2 is chosen. The lists of the case that the game gives out are made of copies that are gone at the end of the frame; the script kept using them. It now goes to the things themselves, and reads them again at every press
- Reading an object that no longer exists can not close the game anymore: the fault is caught and the object counts as missing. The report says how many times it happened
- Making a pile out of two no longer loses what was moved (it was added to a copy), and recipes show up: what a recipe needs is an array and was read as a list
- Vibration of controller 1: shells, hits and sparks of the shots of player 2 also count as its own
- When player 1 opens the case, the report describes how the game builds it: models, joints, lights and camera. It is what is needed to build another one for player 2

## 26

- The case of player 2 shows its things. The squares each one takes were read as a list and they are an array, so it always looked empty
- The case is smaller and laid out like the one of player 1: padded lid, tray lit from below, handle, and the name and description under it
- The reticle of player 2 still flickered. By the time it was asked for on the main thread, the game had often cleared that the player was aiming, and showed nothing. That is now put back for that moment, and the reticle stays while it is being asked for
- What player 2 does no longer reaches the controller of player 1: its sounds do not use the speaker, and its shots, wounds and steps do not make it vibrate. Requests for a sound get their numbers after being queued, which is why those of player 2 were never recognized
- The report tells how often the reticle was asked for and closed, and which objects make the sounds of player 2

## 25

- The case of player 2 opens in its own half and the game goes on, instead of asking the game for its inventory, which refused most of the time and stopped both players when it did not. It shows the real contents and the names, pictures and descriptions of the game, and lets player 2 equip, use, craft, discard, move, rotate and sort. A wound, a fall, a cutscene or a menu closes it
- The reticle of player 2 no longer flickers. The game asks for it every frame from whichever thread is free, and the requests from the other threads were dropped
- Fog that hangs in the air on the half of player 2: camera 2 was made without that component. If the game closes while it is tried, the next run leaves it out

## 24

- Vibration for player 2 when it shoots and when it is hurt, given to its controller directly. It stops if the vibration of the game is seen to arrive, and follows the option of the game

## 23

- Player 2 uses the interface of the game: health, ammunition, knife, the cross of weapon shortcuts, the button over things with the name of the item, the line that says what was picked up, the reticle and the warnings. The game keeps one controller for each kind of interface; a second set is made for player 2 and drawn on the output of its camera. What was drawn before stays for each piece until its original has been seen working. If the game closes while the set is being made, it is left out the next time
- Player 2 opens its own case with a short press of Triangle, in the inventory of the game and in full screen. Holding it still heals
- Player 2 can use ladders, chests, boxes, lockers and the places where one jumps or climbs
- Both halves have the same light. Camera 2 was missing settings such as automatic exposure and vignetting, and kept the color correction it had when it was made. Everything is now followed
- The report tells which way the vibration of the game comes: that of player 2 did not reach its controller in version 22

## 22

- The D-pad of each player changes its own weapons, and the list of shortcuts on the half of player 1 follows player 1 again. The game looks for the player of its interface by the kind of character and keeps the last one that matches, which was player 2
- Adaptive triggers for player 2: the game works them out for the first player only; the same step is now done for player 2 with its own weapon and controller
- Vibration for player 2: what its weapons and body cause goes to its controller, not to the one of player 1. The speaker of the controller is still missing
- The room asked for an item of player 2 can no longer be mixed up with a question about the case of player 1 made at the same time
- The report describes the pieces of the interface of the game the first times they are shown, to use them on the half of player 2

## 21

- Fixed a crash of the game when player 2 was removed in the middle of an animation for two, such as the killing move of the chainsaw: when it ended, the game read the lists of a character that was already gone
- When the chainsaw kills player 1 while player 2 is down, the game ends as it should. It was taken for a hit on player 2, which was then removed
- Player 2 sees when an attack can be stopped with the knife or dodged, in its half. The game warned it, but drew the button for the whole screen
- Kicks and finishing moves are offered to player 2 for the enemies its camera sees in reach, not only for the ones in front of its body, and it turns to the enemy when the button is pressed
- Test build: the weapons of player 2 really do not run out. The game answers with copies when asked for what is in the case, and the mark was put on those

## 20

- Test build (`make re4coop_test.elf`): the same co-op, where player 2 also carries a shotgun and a submachine gun and never runs out of ammunition. Player 1 and the saves are not touched
- The chainsaw enemy no longer stays frozen after it takes a player down. Its killing move is an animation for two without a way out; it is now left out before it starts, the player falls and the enemy goes on. The same goes for player 1 while player 2 can still lift it
- The camera of player 1 no longer stays stuck after its death. The game could lose its own request to end when another enemy got in the way; after 12 seconds it is now asked for again. The look of player 2 cannot be changed while somebody is down, held or was just attacked, because player 1 is alone for a moment
- Player 2 can look like Ada, Ashley or Luis: it keeps the moves, weapons and case of player 1, and takes the meshes from the costume of the other one, which the campaign already has. It replaces the attempt of 19, whose files are not in the campaign. The choice is remembered
- What player 2 carries is saved with each slot of the game, and comes back when that slot is loaded
- Player 2 heals by holding the triangle: it uses the item of its case that wastes the least. Without any, it still recovers what player 1 does

## 19

- Ada can be player 2 in the campaign, first attempt: the campaign does not list her, so her files are added to its list when both sticks are held for 2 seconds. Nothing changes for who does not ask for another character

## 18

- The knife of player 2 shows its picture in the panel, instead of a white box. The numbers of its ammunition have the size of the ones of player 1
- The chainsaw on player 2 really does not end the game: player 2 fell, but the end was asked for again seconds later, once it was back on its feet

## 17

- Everything drawn on the half of player 2 is visible again: panel, buttons and icons. In 16 it was built on an interface of a cutscene that the game never shows. The panel no longer paints a white and a black square over the one of player 1 either
- Player 2 has a reticle in the middle of its half, like the one of the game: it opens when walking and after a shot
- The arms of player 2 follow its camera up and down. The game reads the height from the camera of the character, player 2 has none, and the gun always stayed level
- Kicks for player 2: the game also asks for a third mark that only enemies near player 1 had. The report now says why a stunned enemy is refused
- The chainsaw and other deadly attacks on player 2 make it fall instead of ending the game. The attack always kills the first player of the list, whoever it hits; it now looks at who was hit
- Hooks read `ref` and `out` numbers correctly: they were taken for plain numbers

## 16

- Player 2 has the same panel as player 1: health ring, weapon, ammunition in the gun and in its case, and knife with its durability. It replaces the bar and the plain number
- A deadly hit on player 2 no longer ends the game. The game turns off its own protection after each hit, so a second hit in the same moment killed for real; the protection is now set again at every hit, a death that still comes through turns into a fall, and requests to end the game are checked against who actually died. The report says who asked for the end and why
- Player 2 can close the full-screen window of a new item
- Player 2 can be another character: holding both sticks for 2 seconds goes to the next one loaded in that part of the game. The report lists them. By default it is still the same as player 1

## 15

- Player 2 can pick up loose items with the button and the icon it already uses for doors. Ammunition, herbs, resources, grenades and knives go to its own case, as many as fit; weapons, treasures, money and keys go to player 1. The game reserves each item for whoever asked first, so nothing is taken twice, and an item behind a wall is not offered
- Bringing player 2 back with both sticks no longer replaces its case once it has picked something up

## 14

- Player 2 can kick stunned enemies and finish those on the floor, with the button (R2) over the enemy on its own half. The game only looked for them among the enemies player 1 sees, and ranked them with a camera player 2 does not have; the search is now done with the camera of player 2, and nothing is offered through a wall

## 13

- A fallen player is lifted by holding the button next to it for 2 seconds. Being close was enough before, and players lifted each other without meaning to
- Ammunition of player 2 on its half, in the gun and in its case

## 12

- An enemy lets go of a player that falls while it is held; before, the grab went on without end, because the game waits for a death that no longer comes. When an enemy holds player 2, the button to break free is shown on its own half instead of the one of player 1, and both are kept where the grab began: on console they slid together across the map. A fallen player is reached from 3 metres

## 11

- Player 1 falls too, and player 2 lifts it, with the same times. The game only ends when both are down. Traps and falls still kill player 1, because nobody could reach it, and so does everything while player 2 is down or has no controller

## 10

- Player 2 takes damage and has a health bar. Its health stops at 1, so the death of the game, which ends the game for both, never runs for it: it falls, and gets up with half its health when player 1 stays close for 2.5 seconds, or by itself with a quarter after 30. What player 1 heals is healed for both until player 2 can use its own items. The players do not hurt each other

## 9

- Player 2 opens doors by pushing them with the left stick, and bursts them open when running into them, like player 1. The game waits for the stick on most doors, not for a button, and only the button had been given to player 2; it still works. The icon of player 2 has the size and the look of the one of player 1

## 8

- After closing a menu the icons are corrected in the first frame instead of over the next second. Player 2 sees the button over doors on its half and opens them with its own controller. The game keeps a list of interactions for each player but filed player 2 with the allies, found no button for it and drew no icon without a camera. Only doors for now: picking things up and using keys would go through the inventory of player 1

## 7

- The case and the map get the whole screen when they are asked for, instead of once they are open. For a few frames they were drawn inside one half, and the game measured the narrow field of view of that half to place the case, which stayed at half its size. The field of view and the shape of the picture now change together with the region

## 6

- Icons and text keep their proportions in split screen. The engine fits the interface to the whole output, so half a screen squeezed it to half its width; the scale tables of each interface are corrected while the screen is split. Player 2 has its gun in hand from the start, without having to change weapons first. Camera 2 stops at walls and at player 1

## 5

- The game files each inventory under the kind of character, so the one of player 2 replaced the one of player 1 and opening the case could freeze the game; it is now kept apart. The gun of player 2 no longer clicks without firing: loading its case a second time left nothing equipped. Player 2 comes back by itself when it is left behind, and both sticks also fill its case again

## 4

- Menus, map and case use the whole screen. Player 2 gets a copy of what player 1 carries, and its shots go where camera 2 looks

## 3

- Player 2 walks with its own controller. On PS5 the game reads the first controller for every character, whatever user it asks for. Camera 2 now has the same field of view and color grading as camera 1, and each half has its own label

## 2

- Fixed a crash the moment the second character received its controller. The body asked a component that had not started yet where to look

## 1

- First version of the co-op: second character, second controller and split screen

## Runtime

- Type database v71 support: 19-bit indices, 12-byte methods, functions stored as distances
- Lua runtime working inside the game: calls, fields, hooks, drawing and frame stages
- Hooks through a pointer, so they no longer need free space next to the code
- Build check that reads data only, before anything is written
- `re4lua`, a self test that puts everything back and detaches
