import argparse
import sys
import os.path
from PIL import Image

def scanColors(im):
    colorIndex = {}
    for y in range(0,im.size[1]):
        for x in range(0,im.size[0]):
            colorIndex[im.getpixel((x,y))] = 0
    assert len(colorIndex) < 5, f"Too many colors: {len(colorIndex)}"

    index = 0
    for c in sorted(colorIndex):
        colorIndex[c]=index
        index+=1
    return(colorIndex)

def processImage(im,ix,iy,iw,ih,colorIndex):
    assert iw%2==0, f"width not multiple of 2: {iw}"
    assert ih%2==0, f"height not multiple of 2: {ih}"
    outputText = f"; Extracting image from ({ix},{iy}) of size ({iw},{ih})\n"
    crop = im.copy().crop((ix,iy,ix+iw,iy+ih))

    # output width and height
    outputText += f".byte {iw} ; width\n"
    outputText += f".byte {ih>>1} ; height\n"

    # go through pixels in 2x2 chunks
    for y in range(0,crop.size[1],2):
        outputText += f".byte "
        for x in range(0,crop.size[0],2):
            data =  colorIndex[crop.getpixel((x+0,y+0))]
            data += colorIndex[crop.getpixel((x+0,y+1))] << 2
            data += colorIndex[crop.getpixel((x+1,y+0))] << 4
            data += colorIndex[crop.getpixel((x+1,y+1))] << 6
            outputText += f"${data:02X}"
            if (x < crop.size[0]-2):
                outputText += ", "
        outputText += f"  ; row {y}\n"

    return outputText

def main():
    parser = argparse.ArgumentParser(   prog='extractImage2B',
                                        description='extracts a lores compress image')
    parser.add_argument('input_file')     # image file
    parser.add_argument('output_file')    # image file
    parser.add_argument('-ix',   '--start_x', default=0)
    parser.add_argument('-iy',   '--start_y', default=0)
    parser.add_argument('-iw',   '--width')
    parser.add_argument('-ih',   '--height')
    parser.add_argument('-rx',   '--repeat_x', default=1)
    parser.add_argument('-ry',   '--repeat_y', default=1)
    args = parser.parse_args()

    im = Image.open(args.input_file)
    outputText = f"; {args.input_file} {im.format} {im.size} {im.mode}\n"

    ix=int(args.start_x)
    iy=int(args.start_y)
    iw=im.size[0]
    ih=im.size[1]
    if (args.width is not None):
        iw = int(args.width)
    if (args.height is not None):
        ih = int(args.height)
    rx=int(args.repeat_x)
    ry=int(args.repeat_y)

    colorIndex = scanColors(im)
    outputText += f"; colors: {sorted(colorIndex)}\n"


    for y in range(ry):
        for x in range(rx):
            outputText += processImage(im,ix+iw*x,iy+ih*y,iw,ih,colorIndex)

    with open(args.output_file,"w") as outputFile:
        outputFile.write(outputText)

main()
