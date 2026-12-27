import argparse
import sys
import os.path
from PIL import Image

# Colors that mean something, by the closest Apple II color. Anything else is
# rock
BACKGROUND = (0,0,0)
PAD        = (18,202,7)     # light green: a pad's floor, the house at its right end
PERSON     = (240,92,0)     # orange: someone to rescue, standing on the floor
BARRIER    = (206,212,19)   # yellow: a force field from wall to wall. The top one
                            #   is the exit, open when everyone is safe. One near
                            #   the bottom is the floor of the pit you start in
                            #   (without it you start on the lowest pad)
COLORS = [BACKGROUND, PAD, PERSON, BARRIER,
          (153,3,95), (202,19,254), (217,60,240), (66,4,225), (127,127,127), (255,133,225),
          (36,151,244), (170,162,255), (79,81,1), (81,245,149), (255,255,255)]
MIN_PAD    = 9              # the ship (6) and the house (3)
MIN_EXIT   = 8              # the ship and a little room
MAX_PADS   = 4
PEOPLE     = 5

# The sides of the cave wrap around: a gap in both side walls is a tunnel. Pads
# and the barriers can't cross the edge, but floors can.
#
# A level is unpacked to LEVEL_DATA: 3 pages of tables, then the map
LEVEL_DATA = 0x8000
LEVEL_END  = 0xBF00
FLOORS     = MAX_PADS+2     # pads, then the pit's floor and the exit
NO_FLOOR   = 0x7F           # high byte of the row of an unused one
MINI_LEFT  = 37             # mini map: screen columns 37-39

def closest(rgb):
    return min(COLORS, key=lambda c: sum((a-b)**2 for a,b in zip(c,rgb)))

def readMarks(im):
    """Pads (x0,x1,y) and people (x,y,min,max), lowest first, the pit's floor
    (or None) and the exit (x0,x1,y), and the image with only rock (1) and
    background (0)"""
    rgb = im.convert('RGB')
    w,h = im.size
    kind = {c: closest(c) for _,c in rgb.getcolors(1<<24)}
    mark = [[kind[rgb.getpixel((x,y))] for x in range(w)] for y in range(h)]
    solid = Image.new('P', im.size)
    solid.putdata([0 if m in (BACKGROUND,PERSON,BARRIER) else 1 for row in mark for m in row])
    isRock = lambda x,y: solid.getpixel((x%w,y%h)) == 1
    pads,people,barriers = [],[],[]
    for y in reversed(range(h)):
        x = 0
        while x < w:
            if mark[y][x] == PAD:
                x0 = x
                while x < w and mark[y][x] == PAD:
                    x += 1
                if x-x0 < MIN_PAD:
                    sys.exit(f"pad at {x0},{y} is {x-x0} wide, less than {MIN_PAD}")
                if any(isRock(px,y-dy) for px in range(x0,x) for dy in range(1,7)):
                    sys.exit(f"pad at {x0},{y} needs 6 clear rows above it")
                pads.append((x0,x-1,y))
                continue
            if mark[y][x] == BARRIER:
                x0 = x
                while x < w and mark[y][x] == BARRIER:
                    x += 1
                if x-x0 < MIN_EXIT:
                    sys.exit(f"barrier at {x0},{y} is {x-x0} wide, less than {MIN_EXIT}")
                if not (isRock(x0-1,y) and isRock(x,y)):
                    sys.exit(f"barrier at {x0},{y} must reach the rock on both sides")
                barriers.append((x0,x-1,y))
                continue
            if mark[y][x] == PERSON:
                if not isRock(x,y+1):
                    sys.exit(f"person at {x},{y} isn't standing on anything")
                walk = lambda px: isRock(px,y+1) and not isRock(px,y)
                x0 = x1 = x             # (x1-x0: at most once around)
                while x1-x0 < w-1 and walk(x0-1):
                    x0 -= 1
                while x1-x0 < w-1 and walk(x1+1):
                    x1 += 1
                people.append((x,y,x0%w,x1%w))
            x += 1
    for a in pads:
        for b in pads:
            if a < b and abs(a[2]-b[2]) < 40:
                sys.exit(f"pads at {a} and {b} are too close: both could be on screen")
    if not 1 <= len(pads) <= MAX_PADS:
        sys.exit(f"{len(pads)} pads, there must be 1 to {MAX_PADS}")
    if len(people) != PEOPLE:
        sys.exit(f"{len(people)} people, there must be {PEOPLE}")
    if not barriers or barriers[-1][2] >= h//2:
        sys.exit("no exit: draw a yellow line across a shaft at the top")
    if len(barriers) > 2 or (len(barriers) == 2 and barriers[0][2] < h//2):
        sys.exit(f"too many yellow lines (one exit, one pit): {barriers}")
    exit = barriers[-1]
    pit = barriers[0] if len(barriers) == 2 else None
    if any(isRock(x,y) for x in range(exit[0],exit[1]+1) for y in range(exit[2])):
        sys.exit("the shaft above the exit must be open to the top of the map")
    if pit and any(isRock(x,pit[2]-dy) for x in range(pit[0],pit[1]+1) for dy in range(1,7)):
        sys.exit("the pit needs 6 clear rows above its yellow line")
    return pads,people,pit,exit,solid

def value4x4(im,x,y,bg=0):
    # Order:
    #   37BF
    #   26AE
    #   159D
    #   048C
    #
    #    .byte   %1111       ; ####
    #    .byte   %0111       ; ###_
    #    .byte   %0011       ; ##__
    #    .byte   %0001       ; #___
    #
    #   .byte %1111,%0111,%0011,%0001

    value = ""
    for dx in range(4):
        if (dx>0):
            value += ","
        value += "%"
        for dy in reversed(range(4)):
            if (im.getpixel((x+dx,y+dy)) == bg):
                value += "0"
            else:
                value += "1"
    return value


def tileByte(value):
    return bytes(int(v[1:],2) for v in value.split(","))

# Where each table is in the level data (asm names)
TABLES = [("floorX0",FLOORS), ("floorX1",FLOORS), ("floorY0",FLOORS), ("floorY1",FLOORS),
          ("persHomeX",PEOPLE), ("persY0",PEOPLE), ("persY1",PEOPLE),
          ("persMin",PEOPLE), ("persMax",PEOPLE),
          ("padLast",1), ("exitRow1",1), ("startX",1),
          ("floorMiniX",FLOORS), ("floorMiniY",FLOORS),
          ("persMiniX",PEOPLE), ("persMiniY",PEOPLE),
          ("mapPixels0",1), ("mapPixels1",1), ("mapEndPage",1)]

def levelData(filename):
    """The bytes of a level: tiles, miniRow, tables, map"""
    im = Image.open(filename)
    w,h = im.size
    if w != 128 or h % 32 or h > 1536:
        sys.exit(f"{w}x{h}: must be 128 wide, and a multiple of 32 high (the most is 1536)")
    pads,people,pit,exit,im = readMarks(im)

    # scan image for tiles and count how many of each
    tileCount = {}
    for y in range(0,h,4):
        for x in range(0,w,4):
            value = value4x4(im,x,y)
            tileCount[value] = tileCount.get(value,0) + 1
    if len(tileCount) > 64:
        sys.exit(f"{len(tileCount)} different tiles, the most is 64")
    tileIndex = {}
    tiles = b""
    for (value,count) in sorted(tileCount.items(), key=lambda item: item[1], reverse=True):
        tileIndex[value] = len(tiles)
        tiles += tileByte(value)

    # mini map screen row (8..43) for each 8 map rows. The ship can be below
    # the map, or above it (negative rows: the last entries)
    mini = [8 + y*36//h for y in range(0,h,8)]
    mini += [43]*(0xC0-len(mini)) + [8]*0x40

    miniX = lambda x: MINI_LEFT + (x >= 43) + (x >= 86)

    floors = pads + [None]*(MAX_PADS-len(pads)) + [pit,exit]
    end = LEVEL_DATA + 0x300 + w*h//16
    if end > LEVEL_END:
        sys.exit(f"the map is too high to fit")
    tables = {
        "floorX0": [f[0] if f else 0 for f in floors],
        "floorX1": [f[1] if f else 0 for f in floors],
        "floorY0": [f[2] & 255 if f else 0 for f in floors],
        "floorY1": [f[2] >> 8 if f else NO_FLOOR for f in floors],
        "persHomeX": [p[0] for p in people],
        "persY0": [p[1] & 255 for p in people],
        "persY1": [p[1] >> 8 for p in people],
        "persMin": [p[2] for p in people],
        "persMax": [p[3] for p in people],
        "floorMiniX": [miniX(f[0]) if f else 0 for f in floors],
        "floorMiniY": [mini[f[2]//8] if f else 0 for f in floors],
        "persMiniX": [miniX(p[0]) for p in people],
        "persMiniY": [mini[p[1]//8] for p in people],
        "padLast": [len(pads)-1],
        "exitRow1": [exit[2] >> 8],
        "startX": [(pit[0]+pit[1]+1)//2 - 3 if pit else 0],
        "mapPixels0": [h & 255], "mapPixels1": [h >> 8], "mapEndPage": [end >> 8],
    }
    data = b""
    for name,size in TABLES:
        assert len(tables[name]) == size
        data += bytes(tables[name])
    data = tiles.ljust(256,b"\0") + bytes(mini) + data.ljust(256,b"\0")
    for y in range(0,h,4):
        data += bytes(tileIndex[value4x4(im,x,y)] for x in range(0,w,4))
    return data,len(tiles)//4

# LZ, the same format as Lo-Res Rescue's packLevels.py: tokens, each starting
# with a control byte C
#   $00-$7F  literal: the next C+1 bytes
#   $80-$FF  match: (C & $7F) + 2 bytes from 1-256 bytes back; the next byte
#            is 256 - distance. May overlap what it writes
def pack(data):
    n = len(data)
    cost = [(0,0)]*(n+1)            # (bytes, tokens) to pack data[i:]
    choice = [None]*n               # (length, distance), 0 = literal
    for i in reversed(range(n)):
        longest = dist = 0
        for d in range(1,min(i,256)+1):
            k = 0
            while k < min(129,n-i) and data[i-d+k] == data[i+k]:
                k += 1
            if k > longest:
                longest,dist = k,d
        options = [(cost[i+k][0]+1+k, cost[i+k][1]+1, k, 0) for k in range(1,min(128,n-i)+1)]
        options += [(cost[i+k][0]+2, cost[i+k][1]+1, k, dist) for k in range(2,longest+1)]
        size,tokens,k,d = min(options)
        cost[i],choice[i] = (size,tokens),(k,d)
    out = bytearray()
    i = 0
    while i < n:
        k,d = choice[i]
        out += bytes([0x80|(k-2), 256-d]) if d else bytes([k-1]) + data[i:i+k]
        i += k
    return bytes(out)

def unpack(stream):
    out = bytearray()
    i = 0
    while i < len(stream):
        c = stream[i]
        if c < 0x80:
            out += stream[i+1:i+2+c]
            i += 2+c
        else:
            for _ in range((c & 0x7F)+2):
                out.append(out[stream[i+1]-256])
            i += 2
    return bytes(out)

def main():
    parser = argparse.ArgumentParser(   prog='genMap',
                                        description='Generate the levels for lander from images')
    parser.add_argument('filenames', nargs='+')     # an image for each level
    args = parser.parse_args()

    print("; Generated by genMap.py: edit the images instead")
    print(f"LEVEL_COUNT = {len(args.filenames)}")
    print(f"MAX_PADS = {MAX_PADS}")
    print(f"FLOORS = {FLOORS}")
    print(f"NO_FLOOR = {NO_FLOOR}")
    print("MAP_WIDTH = 32")
    print("; the unpacked level")
    print(f"levelData := ${LEVEL_DATA:04X}")
    print(f"mapTiles := ${LEVEL_DATA:04X}")
    print(f"miniRow := ${LEVEL_DATA+0x100:04X}")
    address = LEVEL_DATA+0x200
    for name,size in TABLES:
        print(f"{name} := ${address:04X}")
        address += size
    print(f"map := ${LEVEL_DATA+0x300:04X}")

    streams = []
    for filename in args.filenames:
        try:
            data,tiles = levelData(filename)
        except SystemExit as e:
            sys.exit(f"genMap: {filename}: {e}")
        stream = pack(data)
        assert unpack(stream) == data
        print(f"{filename}: {tiles} tiles, {len(data)} bytes packed to {len(stream)}", file=sys.stderr)
        streams.append((filename,stream,(LEVEL_DATA+len(data))>>8))

    n = range(len(streams))
    print("levelPackLo: .byte " + ",".join(f"<levelPack{i}" for i in n))
    print("levelPackHi: .byte " + ",".join(f">levelPack{i}" for i in n))
    print("levelEndPage: .byte " + ",".join(f"${s[2]:02X}" for s in streams))
    for i in n:
        filename,stream,_ = streams[i]
        print(f"levelPack{i}: ; {filename}, {len(stream)} bytes")
        for k in range(0,len(stream),16):
            print(".byte " + ",".join(f"${b:02X}" for b in stream[k:k+16]))

main()
