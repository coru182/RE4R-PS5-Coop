# How to report a problem

This is an alpha, and reports are what it is out for. A good one takes two minutes: what you saw, and one file.

## 1. Mark the moment

As soon as something looks wrong, hold **L3 + R3** for a second, go to the page **Report** and choose **Mark this moment**. The report then says what was going on right then: where both players were, what they had in their hands, what was on the screen and which options were on. Mark as many as you want; each one gets a number.

If the game closed by itself there is nothing to mark. The report already says where it was.

## 2. Get the file

Close the game first, and copy the report from the console with any FTP client. The FTP server is a payload too; if you can send this one, you surely have one at hand.

| File, in `/data/re4core/` | What it is |
|---|---|
| `re4coop.txt` | The last session, or the one that is open now. **This is the one to send** |
| `re4coop_crash.txt` | The last session that ended in a crash. It appears the next time the payload is sent, and later sessions do not touch it. Send it when the game closed by itself and you have played again since |
| `re4coop_prev.txt` | The session before the last one, in case you started again too soon |

It is plain text, and you can read it before sending it. It has the version of the game and the firmware, the options of the game and of the co-op, what the mod did, and, after a crash, where the game was. **It has no names, no accounts and no network addresses.**

## 3. Tell what you saw

[Open an issue](../../../issues/new/choose) and drag the file into it. What helps the most:

- **Where:** the chapter and the place
- **What each player was doing** just before
- **Whether it happens again**, and whether it goes away when player 2 leaves and joins
- **A picture or a video.** The console writes the name of whoever takes it over the picture for a moment: wait until it is gone, or cut it out

One issue for each problem, please, even if one file tells about several.

## It works? That helps too

Much of what is [new in this version](../README.md#status) has only been tried in a simulator. If you were in the boat, looked through a scope or went into a dark place with two players and all was well, say so in an issue, with the report. That is how a line moves to the [list of what works](confirmed.md), and from then on it is looked after in every new version.

## The game is another version

When it is not the [supported build](../README.md#requirements), nothing in the game is touched, and `re4coop.txt` says which one it is. Send it with the form for [game versions](../../../issues/new?template=2-game-version.yml). Adding a build means finding again a few hundred addresses in that executable, so it takes somebody who has it; [Supporting another build](building.md#supporting-another-build) says where they are.

## Please do not send

Files of the game: the executable, `.pak` files, or `tdb_live.bin`. They cannot be published here, and an issue with them will be edited.
