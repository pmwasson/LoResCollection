# LoResCollection: notes for Claude

A collection of Apple II lo-res (40x48) games in 6502 assembly (ca65 / cc65),
built on Windows onto one ProDOS disk. Active work is **lander**, which has
become **Nibble in Space** (a placeholder name), the sequel to Lo-Res Rescue (repo `HalfByteHero`,
next to this one; its CLAUDE.md has more on the shared techniques). The others
(robo, robo2, escape, and landscape = the disk's menu) are older: leave them
alone unless asked.

Lore: **Nibble** is a white pixel ("he"). He flies a ship to rescue his
friends' families, crashed in deep caves, and works his way UP: the exit at the
top of a cave leads to the pit at the bottom of the next.

## Working with the author

- An experienced Apple II 6502 programmer who plays each build in AppleWin.
  Claude can only test in the emulator script: say what was tested that way,
  and that sounds haven't been heard.
- For "should we / could we" questions: explain costs and catches, recommend
  one thing, and wait for a go-ahead before writing code.
- The author draws the caves. Never write to a level PNG they are editing; test
  on a copy.
- Commit and push only when asked. Then include an up to date
  `disk\lores.dsk` (no need to ask). AppleWin locks `build\lores.dsk` while it
  runs: don't close the author's game.
- **CRLF line endings** in every text file. Scripts that edit: `newline=''`,
  and convert once. MSYS `sed -i` strips the CR. Check with
  `git ls-files --eol` (`w/crlf`).

## Building and testing

- `src\build.bat`, run from `src`: converts images, assembles everything,
  builds the disk (`build\` and `disk\lores.dsk`) and opens AppleWin.
- Only lander, from `build\` (after `genMap.py` if a level changed):
  `cl65 -g -I ../src --asm-include-dir ../src -t apple2 -u __EXEHDR__
  ../src/lander.asm apple2.lib -o lander.apple2 -C ../src/start2000.cfg
  -Ln lander.lbl`
- `scripts\landerTime.py` runs the real binary in a 6502 emulator (IIe, VBL,
  paddles): cycles per frame, scripted input, screenshots. It skips the intro
  unless given `--intro`. `Lander` and `run` can be imported for tests that
  poke and peek variables by label.
- After changing anything that runs every frame, check the worst frame, not the
  average, with random input: the budget is 17,030 cycles, and only about 900
  were left at the last count.

## Lander source

- `src/lander.asm`: main loop, physics, map engine, ship, collisions, fuel,
  levels (`startLevel`, `loadLevel`).
- `src/people.asm`: pads, people, radar, mini map, exit, crash. `plotPixel`.
- `src/intro.asm`: title and intro, once at boot; a key or button skips it.
- `src/vbl.asm`: machine detection, VBL wait, sound (played while waiting for
  the VBL, so it costs no frame time). Sound table order = priority.
- `scripts/genMap.py`: level PNGs to packed level data
  (`build/landerMap.asm`, generated: don't edit).

### Frame

60 fps, two pages: move, `updateMap` (decode the rows that scroll in),
`drawMap` (copies the view; also times the joystick), `detectCollision`, then
everything else is drawn on top, `waitVBL`, flip. Collisions read the screen, so
nothing solid may be drawn before `detectCollision`, and nothing that isn't.
`openSpace` says which colors are open: 7 (sky) and 5 (background dots). Don't
use those for rock.

- `mapRing` holds decoded rows as finished color bytes. Things fixed to the map
  (pads, barriers, background dots) are added there in `decodeRow`, so they cost
  nothing to draw.
- Speeds must stay under 1 pixel per frame: collisions back out 1 at a time.
- Physics runs on even frames, people on odd ones.
- The cave wraps sideways: `worldX` is 0-127, and differences between columns
  need `and #MAP_COLUMNS-1`.

### Memory

| | |
|---|---|
| `$2000` | code, then the packed levels; must end before `$5A00` |
| `$5A00` | `openSpace`, `tilePairs` tables |
| `$6000-$7FFF` | `mapRing` (the intro keeps its scene here) |
| `$8000-$BEFF` | the unpacked level: tiles, `miniRow`, tables, map |

### Level PNGs

128 wide, a multiple of 32 high (at most 1,536). At most 64 different 4x4
tiles. Colors only mark what things are:

- black: open. Light green (18,202,7): a pad's floor, at least 9 wide with 6
  clear rows above, 1 to 4 pads, at least 40 rows apart; the house is at its
  right end.
- orange (240,92,0): a person standing on rock, exactly 5.
- yellow (206,212,19): a barrier from wall to wall, at least 8 wide. The top one
  is the exit, with an open shaft above it to the top edge. An optional one in
  the lower half is the pit's floor, where the ship starts; without it the ship
  starts on the lowest pad.
- anything else: rock.

`genMap.py` stops with a message when a rule is broken. To add a cave: add its
PNG to the `genMap.py` line in `build.bat`, and its colors to `levelRock` and
`levelFamily` in `lander.asm`.

### Design decisions (the author's)

- 2 seats; 5 people per cave. The exit opens only when all 5 are dropped at a
  pad. A crash puts those aboard back where they were.
- Friends are always on the mini map. The radar shows only while button 1 is
  held, with the same range everywhere.
- Walls and ceilings only bump; only landing too fast crashes. Only pads refuel.
- No sound for the radar sweep; no fanfare when starting with a full tank.

### Known gaps

- ROM 01 IIgs shows garbage on page 2 (Rescue has a fix to copy).
- No keyboard control or check for a missing joystick.
- `nibble_level2.png` is a stand-in: level 1 mirrored, with a pit.

## ca65 notes

- In a `.proc`, write global constants in `.if` / `.repeat` as `::NAME`.
- Zero page is only for the pointers in `src/defines.asm` and the two names at
  the top of `lander.asm`; game state goes in normal memory.
