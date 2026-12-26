import argparse
import sys
import os.path
from PIL import Image

# Colors that mean something, by the closest Apple II color. Anything else is
# rock
BACKGROUND = (0,0,0)
PAD        = (18,202,7)     # light green: a pad's floor, the house at its right end
PERSON     = (240,92,0)     # orange: someone to rescue, standing on the floor
COLORS = [BACKGROUND, PAD, PERSON,
          (153,3,95), (202,19,254), (217,60,240), (66,4,225), (127,127,127), (255,133,225),
          (36,151,244), (170,162,255), (79,81,1), (206,212,19), (81,245,149), (255,255,255)]
MIN_PAD    = 9              # the ship (6) and the house (3)

def closest(rgb):
    return min(COLORS, key=lambda c: sum((a-b)**2 for a,b in zip(c,rgb)))

def readMarks(im):
    """Pads (x0,x1,y) and people (x,y,min,max), lowest first, and the image
    with only rock (1) and background (0)"""
    rgb = im.convert('RGB')
    w,h = im.size
    kind = {c: closest(c) for _,c in rgb.getcolors(1<<24)}
    mark = [[kind[rgb.getpixel((x,y))] for x in range(w)] for y in range(h)]
    solid = Image.new('P', im.size)
    solid.putdata([0 if m in (BACKGROUND,PERSON) else 1 for row in mark for m in row])
    isRock = lambda x,y: solid.getpixel((x%w,y%h)) == 1
    pads,people = [],[]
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
            if mark[y][x] == PERSON:
                if not isRock(x,y+1):
                    sys.exit(f"person at {x},{y} isn't standing on anything")
                walk = lambda px: isRock(px,y+1) and not isRock(px,y)
                x0 = x1 = x
                while x0 > 0 and walk(x0-1):
                    x0 -= 1
                while x1 < w-1 and walk(x1+1):
                    x1 += 1
                people.append((x,y,x0,x1))
            x += 1
    for a in pads:
        for b in pads:
            if a < b and abs(a[2]-b[2]) < 40:
                sys.exit(f"pads at {a} and {b} are too close: both could be on screen")
    return pads,people,solid

def table(name, values):
    print(f"{name}: .byte " + ",".join(str(v) for v in values))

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


def main():
    parser = argparse.ArgumentParser(   prog='genMap',
                                        description='Generate a map for lander from an image')
    parser.add_argument('filename')     # image file
    args = parser.parse_args()

    im = Image.open(args.filename)
    print(f"; {args.filename} {im.format} {im.size} {im.mode}")
    pads,people,im = readMarks(im)


    # scan image for tiles and count how many of each
    tileCount = {}
    for y in range(0,im.size[1],4):
        for x in range(0,im.size[0],4):
            value = value4x4(im,x,y)
            if (tileCount.get(value) is None):
                tileCount[value] = 1
            else:
                tileCount[value] += 1

    print(f"MAP_WIDTH = {im.size[0]>>2}")
    print(f"MAP_HEIGHT = {im.size[1]>>2}")
    print(".align 256")
    print("mapTiles:")
    index = 0
    tileIndex = {}
    for (value,count) in sorted(tileCount.items(), key=lambda item: item[1], reverse=True):
        print(f".byte {value} ; ${index:02X} freq={count}")
        tileIndex[value] = index
        index += 4
    if index > 256:
        sys.exit(f"{index//4} different tiles, the most is 64")

    print(".align 256")
    print("map:")
    for y in range(0,im.size[1],4):
        print(".byte ",end="")
        for x in range(0,im.size[0],4):
            value = value4x4(im,x,y)
            if (x>0):
                print(",",end="")
            print(f"${tileIndex[value]:02X}",end="")
        print()

    print("; mini map: screen row (8..43) for each 8 map rows")
    table("miniRow", [8 + y*36//im.size[1] for y in range(0,im.size[1],8)])

    print("; pads and people, lowest first")
    print(f"PAD_COUNT = {len(pads)}")
    print(f"PERSON_COUNT = {len(people)}")
    if pads:
        table("padX0", [p[0] for p in pads])
        table("padX1", [p[1] for p in pads])
        table("padY0", [p[2] & 255 for p in pads])
        table("padY1", [p[2] >> 8 for p in pads])
    if people:
        table("persHomeX", [p[0] for p in people])
        table("persY0",    [p[1] & 255 for p in people])
        table("persY1",    [p[1] >> 8 for p in people])
        table("persMin",   [p[2] for p in people])
        table("persMax",   [p[3] for p in people])

main()
