;-----------------------------------------------------------------------------
; Paul Wasson - 2024
;-----------------------------------------------------------------------------
; Lander
;-----------------------------------------------------------------------------
; Low res lander game
;-----------------------------------------------------------------------------

.include "defines.asm"
.include "macros.asm"

.segment "CODE"
.org    $2000

DEBUG                   =  0        ; 1 = count missed frames (vbl.asm)

; Zero page for decodeRow
rowPtr0                 :=  maskPtr0    ; tile row below mapPtr
rowPtr1                 :=  maskPtr1
tileCol                 :=  $1a
ringCol                 :=  $ec

MAP_SCREEN_LEFT         =  2
MAP_SCREEN_RIGHT        =  36
MAP_SCREEN_TOP          =  4        ; Must be /2
MAP_SCREEN_BOTTOM       =  22       ; Must be /2

; Speeds are in 1/256 pixel per frame (60 per second). Gravity and thrust are
; added every other frame (physicsTick)
; Speeds must stay below 1 pixel per frame: collisions back out 1 at a time
GRAVITY                 = 3
MAX_SPEED               = 110       ; up (it coasts on: slower = less overshoot)
MAX_SIDE                = 100       ; left and right
MAX_FALL                = 240
STRAND_TICKS            = 150       ; physics ticks without fuel (5 s)
BG_COLOR                = $77   ; open space (both digits)
DOT_COLOR               = $55   ; background dots: open space too (addDots)

COLLISION_MASK              =    %11111
COLLISION_TOP               =    %00001
COLLISION_LEFT              =    %00010
COLLISION_RIGHT             =    %00100
COLLISION_BOTTOM_LEFT       =    %10010
COLLISION_BOTTOM_RIGHT      =    %10100
COLLISION_BOTTOM_MID        =    %11000
COLLISION_BOTTOM_MID_MASK   = %11110111

.proc main

    ;----------------------------------
    ; Init game
    ;----------------------------------
    jsr         initMachine
    jsr         HOME        ; clear screen
    jsr         GR          ; set low-res graphics mode
    sta         MIXCLR

    lda         #0
    sta         drawPage

    lda         #$00
    jsr         clearMixedText

    lda         #4
    sta         drawPage

    lda         #0
    sta         bg0
    sta         bg1
    jsr         clearScreen

    lda         #$00
    jsr         clearMixedText

    ldx         #SOUND_WAKEUP
    jsr         playSound

    jsr         initOpenSpace
    jsr         startGame

    ;----------------------------------
    ; Main Loop
    ;----------------------------------
loop:
    ; Update
    ;---------------
    inc         time0
    lda         crashTimer
    beq         flying
    dec         crashTimer
    bne         :+
    jsr         placeOnPad          ; back at the checkpoint
:
    jmp         drawScreen
flying:
    lda         time0
    lsr
    bcs         :+
    jsr         physicsTick         ; 30 times a second
    jmp         move
:
    jsr         peopleTick          ; the other frames
move:

    ; update player Y
    clc
    lda         vecY0
    adc         posY
    sta         posY
    lda         vecY1
    adc         worldY0
    sta         worldY0
    lda         vecY1               ; sign extend
    adc         worldY1
    sta         worldY1

    ; update player X
    clc
    lda         vecX0
    adc         posX
    sta         posX
    lda         vecX1
    adc         worldX
    and         #MAP_COLUMNS-1          ; 0..127: the cave wraps around
    sta         worldX

    ; flown out of the top? On to the next cave
    lda         worldY1
    bpl         :+
    lda         worldY0
    cmp         #256-SHIP_FEET          ; its feet are above the map
    bcs         :+
    jsr         nextLevel
:

    ; Draw screen
    ;---------------
drawScreen:
    jsr         updateMap
    jsr         drawMap                     ; also reads the joystick

    lda         crashTimer
    beq         :+
    jsr         drawHouse
    jsr         drawPeople
    jsr         drawExplosion
    jmp         drawGauges
:

    ; check for collision after drawing map, but before any other drawing
    lda         #SHIP_COLOR                 ; default to normal color
    sta         shipColor
    ldx         vecY1                       ; too fast to land: yellow legs
    bmi         :+
    ldx         vecY0
    cpx         #LAND_SPEED+1
    bcc         :+
    lda         #SHIP_FAST_COLOR
:
    sta         legColor
    jsr         detectCollision
    and         #COLLISION_MASK             ; this isn't really needed, just being cautious
    sta         collisionResult
    beq         noCollision
    lda         #SHIP_HIT_COLOR
    sta         shipColor
    sta         legColor
    jsr         checkCrash
    bcc         bump
    jsr         startCrash
    jmp         noCollision
bump:
    jsr         atExit                      ; the closed exit is springy
    bcc         :+
    jsr         resolveCollision
    lda         #BARRIER_BOUNCE
    sta         vecY0
    lda         #0
    sta         vecY1
    ldx         #SOUND_BARRIER
    jsr         playSound
    jmp         noCollision
:
    ldx         #SOUND_BUMP
    jsr         playSound
    jsr         resolveCollision
noCollision:

    ; Draw foreground
    jsr         drawHouse
    jsr         drawPeople
    jsr         drawPlayer
    jsr         drawFlame
    jsr         radar
drawGauges:
    jsr         drawFuelGauge
    jsr         drawStatus
    jsr         drawMiniMap

    ; Show it
    ;---------------
    jsr         waitVBL             ; plays the sound
    lda         drawPage
    bne         showPage2
    sta         LOWSCR              ; page 1 is drawn: display it
    lda         #$04                ; update high screen
    sta         drawPage
    bne         getKey              ; always
showPage2:
    sta         HISCR
    lda         #$00                ; update low screen
    sta         drawPage

getKey:
    lda         KBD
    bpl         :+
    sta         KBDSTRB
    cmp         #KEY_ESC
    bne         :+
    jmp         monitor
:
    cmp         #KEY_RETURN         ; give up: back to the checkpoint
    bne         :+
    jsr         losePeople
    jsr         placeOnPad
:
    jmp         loop

.endproc

;-----------------------------------------------------------------------------
; Start game, or the next cave (after the last one: the first again)
;   Everyone waiting, the ship flying up out of the pit. A cave without a pit
;   (the first) starts on the lowest pad
;-----------------------------------------------------------------------------
.proc nextLevel
    ldx         #SOUND_WAKEUP
    jsr         playSoundOverride
    ldx         level
    inx
    cpx         #LEVEL_COUNT
    bcc         startLevel
.endproc                                ; fall through

.proc startGame
    ldx         #0
.endproc                                ; fall through

.proc startLevel                        ; X = level
    stx         level
    jsr         loadLevel
    lda         levelRock,x             ; colors
    sta         pairColor+3             ; both pixels rock
    eor         #BG_COLOR
    and         #$0f
    eor         #BG_COLOR
    sta         pairColor+1             ; top rock
    lda         pairColor+3
    eor         #BG_COLOR
    and         #$f0
    eor         #BG_COLOR
    sta         pairColor+2             ; bottom rock
    lda         levelFamily,x
    sta         familyColor
    and         #$0f
    sta         familyTop
    sta         seatLeft+1
    sta         seatLeft+2
    sta         seatRight+2
    jsr         initTilePairs
    jsr         startPeople
    lda         #0
    sta         refreshExit
    ldx         floorY1+FLOOR_PIT
    cpx         #NO_FLOOR
    beq         :+
    lda         #$ff                    ; there's a pit
:
    sta         lastPad
    jmp         placeOnPad
.endproc

; Colors of each cave, both digits the same. Not 5 or 7 for rock (openSpace)
levelRock:      .byte   $11, $88        ; magenta, brown
levelFamily:    .byte   $99, $BB        ; orange, pink
.assert * - levelFamily >= LEVEL_COUNT, error, "Colors needed for each level"

;-----------------------------------------------------------------------------
; loadLevel
;   Unpack level X to levelData (tiles, tables and map). Keeps X
;   LZ: see pack in genMap.py. ~1/5 s
;-----------------------------------------------------------------------------
.proc loadLevel
source              :=  maskPtr0
dest                :=  mapPtr0
from                :=  screenPtr0

    stx         saveLevel
    lda         levelPackLo,x
    sta         source
    lda         levelPackHi,x
    sta         source+1
    lda         levelEndPage,x
    sta         endPage
    lda         #<levelData
    sta         dest
    lda         #>levelData
    sta         dest+1
    ldy         #0
loop:
    lda         (source),y
    inc         source
    bne         :+
    inc         source+1
:
    tax
    bmi         match
    inx                                 ; literal: the next C+1 bytes
literal:
    lda         (source),y
    sta         (dest),y
    inc         source
    bne         :+
    inc         source+1
:
    inc         dest
    bne         :+
    inc         dest+1
:
    dex
    bne         literal
    beq         check                   ; always
match:                                  ; (C & $7F) + 2 bytes from before
    and         #$7f
    tax
    inx
    inx
    clc
    lda         (source),y              ; 256 - distance
    adc         dest
    sta         from
    lda         dest+1
    adc         #$ff
    sta         from+1
    inc         source
    bne         copy
    inc         source+1
copy:
    lda         (from),y
    sta         (dest),y
    inc         from
    bne         :+
    inc         from+1
:
    inc         dest
    bne         :+
    inc         dest+1
:
    dex
    bne         copy
check:
    lda         dest+1                  ; it ends at a page boundary
    cmp         endPage
    bne         loop
    ldx         saveLevel
    rts

saveLevel:      .byte   0
endPage:        .byte   0
.endproc

;-----------------------------------------------------------------------------
; Physics tick
;   Gravity (or refueling when landed) and thrust, every other frame
;   Sideways speed fades (about 1/2 s to halve) unless thrusting sideways
;-----------------------------------------------------------------------------
.proc physicsTick

    lda         #0
    sta         thrusting

    lda         gravityVec
    bne         :+
    lda         onPad               ; only pads have fuel
    bmi         doneGravity
    jsr         increaseFuel
    jmp         doneGravity
:
    clc
    adc         vecY0
    sta         vecY0
    bcc         doneGravity
    inc         vecY1
doneGravity:

    lda         fuelLevel
    bne         haveFuel
    inc         strandTimer         ; no fuel: time to glide to a pad, then
    lda         strandTimer         ;   give up (refueling clears it)
    cmp         #STRAND_TICKS
    bcc         slowSide
    jmp         startCrash
haveFuel:
    lda         #0
    sta         strandTimer
    lda         BUTTON0
    bpl         slowSide
    sta         thrusting           ; (not 0) draw the flame

    lda         #GRAVITY            ; heavier with people aboard
    clc
    adc         aboard
    sta         gravityVec
    lda         #$ff
    sta         onPad
    jsr         decreaseFuel

    ldx         paddleX             ; 0..6
    clc
    lda         vecX0
    adc         thrustX0,x
    sta         vecX0
    lda         vecX1
    adc         thrustX1,x
    sta         vecX1

    ldx         paddleY             ; 0..6
    lda         thrustY0,x
    cpx         #PADDLE_CENTER+1    ; hover: exactly against gravity
    bne         :+
    sec
    lda         #0
    sbc         gravityVec
:
    clc
    adc         vecY0
    sta         vecY0
    lda         vecY1
    adc         thrustY1,x
    sta         vecY1

    lda         paddleX
    cmp         #PADDLE_CENTER
    bne         limitSpeed

slowSide:                           ; speed -= speed/32 + 1, toward 0
    lda         vecX1
    bmi         slowLeft
    lda         vecX0
    beq         limitSpeed
    lsr
    lsr
    lsr
    lsr
    lsr
    eor         #$ff                ; vecX0 - A - 1
    clc
    adc         vecX0
    sta         vecX0
    jmp         limitSpeed
slowLeft:
    lda         vecX0
    eor         #$ff                ; -speed - 1
    lsr
    lsr
    lsr
    lsr
    lsr
    sec                             ; vecX0 + A + 1
    adc         vecX0
    sta         vecX0
    bcc         limitSpeed
    inc         vecX1               ; reached 0

limitSpeed:
    lda         vecX1
    bmi         leftward
    bne         :+
    lda         vecX0
    cmp         #MAX_SIDE+1
    bcc         doneX
:
    lda         #0
    sta         vecX1
    lda         #MAX_SIDE
    sta         vecX0
    bne         doneX               ; always
leftward:
    cmp         #$ff
    bne         :+
    lda         vecX0
    cmp         #256-MAX_SIDE
    bcs         doneX
:
    lda         #$ff
    sta         vecX1
    lda         #256-MAX_SIDE
    sta         vecX0
doneX:

    lda         vecY1
    bmi         upward
    bne         :+
    lda         vecY0
    cmp         #MAX_FALL+1
    bcc         doneY
:
    lda         #0
    sta         vecY1
    lda         #MAX_FALL
    sta         vecY0
    rts
upward:
    cmp         #$ff
    bne         :+
    lda         vecY0
    cmp         #256-MAX_SPEED
    bcs         doneY
:
    lda         #$ff
    sta         vecY1
    lda         #256-MAX_SPEED
    sta         vecY0
doneY:
    rts

;                                             --V--
thrustX0:       .byte   256-7,  256-4,  256-2,  0,      2,  4,  7
thrustX1:       .byte   $ff,    $ff,    $ff,    0,      0,  0,  0
; Gravity adds 3 (+1 per person aboard): center climbs, one step down hovers
thrustY0:       .byte   256-15, 256-13, 256-11, 256-9,  256-3,  3,  6
thrustY1:       .byte   $ff,    $ff,    $ff,    $ff,    $ff,    0,  0

.endproc


;-----------------------------------------------------------------------------
; Map drawing
;
; Decoding tiles for the whole view every frame took ~1.8 frames. Instead the
; ring keeps the map rows around the view already decoded to screen bytes,
; and each frame only decodes the rows that scroll into view (1 per pixel
; moved up or down). drawMap then just copies.
;
; A screen byte is 2 pixels, so scrolling by 1 pixel needs different bytes.
; The ring has a line for every map pixel row y: the bytes of rows y (top
; pixel) and y+1. A view at an even y uses the even lines, an odd y the odd
; ones. Lines are 128 bytes, the full width of the map, so moving sideways
; costs nothing. Line y is at mapRing + (y mod 64) * 128.
;-----------------------------------------------------------------------------

MAP_COLUMNS         = MAP_WIDTH*4                           ; 128
MAP_LINES           = MAP_SCREEN_BOTTOM-MAP_SCREEN_TOP      ; screen bytes high
MAP_LAST_LINE       = MAP_LINES*2-2                         ; from the view's top

openSpace           := $5A00            ; 0 = open for each screen byte, see initOpenSpace
tilePairs           := $5B00            ; 5 pages, see initTilePairs
tilePair0           := tilePairs+$000   ; tile rows 0,1
tilePair1           := tilePairs+$100   ; tile rows 1,2
tilePair2           := tilePairs+$200   ; tile rows 2,3
tileTop3            := tilePairs+$300   ; tile row 3 as the top pixel
tileBottom0         := tilePairs+$400   ; tile row 0 as the bottom pixel
mapRing             := $6000            ; 64 lines of 128 bytes ($6000-$7FFF)

;-----------------------------------------------------------------------------
; initTilePairs
;   Screen bytes for each pair of rows of each tile column in mapTiles
;-----------------------------------------------------------------------------
.proc initTilePairs

    ldx         #0
loop:
    lda         mapTiles,x          ; bit 0 = top row
    and         #%0011
    tay
    lda         pairColor,y
    sta         tilePair0,x
    lda         mapTiles,x
    lsr
    and         #%0011
    tay
    lda         pairColor,y
    sta         tilePair1,x
    lda         mapTiles,x
    lsr
    lsr
    and         #%0011
    tay
    lda         pairColor,y
    sta         tilePair2,x
    lsr
    lsr
    lsr
    lsr
    sta         tileTop3,x
    lda         tilePair0,x
    asl
    asl
    asl
    asl
    sta         tileBottom0,x
    inx
    bne         loop
    rts

.endproc

;-----------------------------------------------------------------------------
; resetMap
;   Decode every line of the view. Call after setting worldY to a new place
;-----------------------------------------------------------------------------
.proc resetMap

    lda         worldY0
    sta         mapY0
    sta         rowY0
    lda         worldY1
    sta         mapY1
    sta         rowY1
    lda         #0
    sta         linesAbove
    sta         linesBelow
    lda         #MAP_LAST_LINE+1
    sta         count
loop:
    jsr         decodeRow
    inc         rowY0
    bne         :+
    inc         rowY1
:
    dec         count
    bne         loop
    rts

count:          .byte   0

.endproc

;-----------------------------------------------------------------------------
; updateMap
;   Move the decoded view (mapY) to worldY, a pixel at a time
;
;   A line takes ~2,300-3,700 cycles, and a bounce can move the view 2 pixels
;   in one frame. So a frame that didn't need to decode anything decodes a
;   line ahead, up to MAP_AHEAD above and below the view (linesAbove,
;   linesBelow). The most is 14: the ring has 64 lines, the view uses 35
;-----------------------------------------------------------------------------
MAP_AHEAD           = 6

.proc updateMap

    lda         #0
    sta         decoded
loop:
    sec
    lda         worldY0
    sbc         mapY0
    tax
    lda         worldY1
    sbc         mapY1
    bmi         up
    bne         down
    txa
    bne         down

    ; there: get a line ahead if there's time, first the way we're going
    lda         decoded
    bne         done
    lda         refreshExit
    beq         :+
    jmp         redoExit
:
    lda         vecY1
    bpl         belowFirst
    lda         linesAbove
    cmp         #MAP_AHEAD
    bcc         aheadAbove
    lda         linesBelow
    cmp         #MAP_AHEAD
    bcc         aheadBelow
done:
    rts
belowFirst:
    lda         linesBelow
    cmp         #MAP_AHEAD
    bcc         aheadBelow
    lda         linesAbove
    cmp         #MAP_AHEAD
    bcs         done
aheadAbove:
    inc         linesAbove
    jmp         decodeAbove
aheadBelow:
    inc         linesBelow
    jmp         decodeBelow

down:
    inc         mapY0
    bne         :+
    inc         mapY1
:
    lda         linesAbove
    cmp         #MAP_AHEAD
    bcs         :+
    inc         linesAbove
:
    lda         linesBelow
    beq         :+
    dec         linesBelow              ; already decoded
    jmp         loop
:
    jsr         decodeBelow
    jmp         loop

up:
    lda         mapY0
    bne         :+
    dec         mapY1
:
    dec         mapY0
    lda         linesBelow
    cmp         #MAP_AHEAD
    bcs         :+
    inc         linesBelow
:
    lda         linesAbove
    beq         :+
    dec         linesAbove
    jmp         loop
:
    jsr         decodeAbove
    jmp         loop

decodeAbove:                            ; line mapY - linesAbove
    inc         decoded
    sec
    lda         mapY0
    sbc         linesAbove
    sta         rowY0
    lda         mapY1
    sbc         #0
    sta         rowY1
    jmp         decodeRow

decodeBelow:                            ; line mapY + MAP_LAST_LINE + linesBelow
    inc         decoded
    clc
    lda         linesBelow
    adc         #MAP_LAST_LINE
    adc         mapY0
    sta         rowY0
    lda         mapY1
    adc         #0
    sta         rowY1
    jmp         decodeRow

    ; the exit just opened: decode its 2 lines again if the ring has them
redoExit:
    dec         refreshExit
    sec
    lda         floorY0+FLOOR_EXIT
    sbc         refreshExit             ; 1 (the line above), then 0
    sta         rowY0
    lda         exitRow1
    sbc         #0
    sta         rowY1
    sec                                 ; lines from the first in the ring
    lda         rowY0
    sbc         mapY0
    tax
    lda         rowY1
    sbc         mapY1
    tay
    txa
    clc
    adc         linesAbove
    tax
    tya
    adc         #0
    bne         notInRing               ; above or far below
    lda         #MAP_LAST_LINE
    clc
    adc         linesAbove
    adc         linesBelow
    sta         decoded                 ; (any value)
    cpx         decoded
    beq         :+
    bcs         notInRing
:
    jmp         decodeRow
notInRing:
    rts

decoded:        .byte   0

.endproc

;-----------------------------------------------------------------------------
; decodeRow
;   Decode map pixel rows rowY and rowY+1 into their line in the ring
;   The sides wrap around: fly off one and you come in at the other.
;   Above the map its first tile row repeats, below it the last one: shafts
;   that reach the edge go on
;   ~2,200 cycles, ~3,700 if the rows are in different tiles
;-----------------------------------------------------------------------------
.proc decodeRow

    ; ring line
    lda         rowY0
    and         #63
    lsr                             ; carry = odd line
    ora         #>mapRing
    sta         store0+2
    sta         store1+2
    sta         store2+2
    sta         store3+2
    sta         storeB0+2
    sta         storeB1+2
    sta         storeB2+2
    sta         storeB3+2
    lda         #0
    ror
    sta         store0+1
    sta         storeB0+1
    ora         #1
    sta         store1+1
    sta         storeB1+1
    eor         #3
    sta         store2+1
    sta         storeB2+1
    ora         #1
    sta         store3+1
    sta         storeB3+1

    ; map row
    ldy         #MAP_WIDTH              ; to the tile row below
    lda         rowY1
    bmi         above
    lda         rowY0
    sta         mapPtr0
    cmp         mapPixels0
    lda         rowY1
    sbc         mapPixels1
    lda         rowY1
    bcc         inMap
    lda         mapPixels0              ; below: mapPixels - 4 + row mod 4
    sbc         #4                      ;   (carry set)
    sta         mapPtr0
    lda         mapPixels1
    sbc         #0
    tay
    lda         rowY0
    and         #%11
    ora         mapPtr0
    sta         mapPtr0
    tya
    ldy         #0
    beq         inMap                   ; always
above:
    lda         rowY0
    and         #%11
    sta         mapPtr0
    lda         #0
    tay
inMap:
    sty         tileRowStep

    ; mapPtr = map + (y / 4) * MAP_WIDTH
    asl
    asl
    asl
    sta         mapPtr1
    lda         mapPtr0
    and         #%11
    tax                             ; X = row in the tile
    lda         mapPtr0
    lsr
    lsr
    lsr
    lsr
    lsr
    ora         mapPtr1
    clc
    adc         #>map
    sta         mapPtr1
    lda         mapPtr0
    and         #%11100
    asl
    asl
    asl
    sta         mapPtr0

    ldy         #0
    sty         tileCol
    sty         ringCol

    cpx         #3
    beq         twoTiles

    ; both pixels in the same tile
    txa
    clc
    adc         #>tilePairs
    sta         load0+2
    sta         load1+2
    sta         load2+2
    sta         load3+2
loop:
    ldy         tileCol
    lda         (mapPtr0),y
    tax
    ldy         ringCol
load0:
    lda         tilePair0+0,x
store0:
    sta         mapRing+0,y
load1:
    lda         tilePair0+1,x
store1:
    sta         mapRing+1,y
load2:
    lda         tilePair0+2,x
store2:
    sta         mapRing+2,y
load3:
    lda         tilePair0+3,x
store3:
    sta         mapRing+3,y
    inc         tileCol
    tya
    clc
    adc         #4
    sta         ringCol
    bpl         loop                ; 128 columns
    jsr         addDots
    jmp         colorFloors

    ; last row of one tile, first row of the tile below
twoTiles:
    clc
    lda         mapPtr0
    adc         tileRowStep
    sta         rowPtr0
    lda         mapPtr1
    adc         #0
    sta         rowPtr1
    cmp         mapEndPage
    bne         loopB
    lda         mapPtr0             ; the last row again
    sta         rowPtr0
    lda         mapPtr1
    sta         rowPtr1
loopB:
    ldy         tileCol
    lda         (mapPtr0),y
    tax
    lda         (rowPtr0),y
    tay
    lda         tileTop3+0,x
    ora         tileBottom0+0,y
    sta         tempZP
    lda         tileTop3+1,x
    ora         tileBottom0+1,y
    sta         temp2ZP
    lda         tileTop3+2,x
    ora         tileBottom0+2,y
    sta         tileIdx
    lda         tileTop3+3,x
    ora         tileBottom0+3,y
    ldy         ringCol
storeB3:
    sta         mapRing+3,y
    lda         tempZP
storeB0:
    sta         mapRing+0,y
    lda         temp2ZP
storeB1:
    sta         mapRing+1,y
    lda         tileIdx
storeB2:
    sta         mapRing+2,y
    inc         tileCol
    tya
    clc
    adc         #4
    sta         ringCol
    bpl         loopB
    jmp         colorFloors

.endproc

;-----------------------------------------------------------------------------
; addDots
;   Called by decodeRow: gray dots on open space in the ring line just
;   decoded, so you can see which way you're moving. One every 32 columns on
;   every 4th map row, at a different place on each (dotColumn): there are
;   always about 9 in an open view. They scroll with the cave, cost nothing
;   to draw, and the ship flies over them (openSpace)
;
;   Dots are on map rows 1, 5, 9...: decodeRow's quicker lines
;-----------------------------------------------------------------------------
.proc addDots
    lda         rowY0
    and         #%11
    beq         bottom                  ; the line is map rows y, y+1
    cmp         #1
    beq         top
    rts
top:
    lda         #$0f
    bne         :+                      ; always
bottom:
    lda         #$f0
:
    sta         mask
    lda         rowY0
    lsr
    lsr
    and         #%1111
    tax
    ldy         dotColumn,x
    lda         rowY0                   ; the ring line
    and         #63
    lsr
    ora         #>mapRing
    sta         screenPtr1
    lda         #0
    ror
    sta         screenPtr0
loop:
    lda         (screenPtr0),y
    eor         #BG_COLOR
    and         mask
    bne         :+                      ; not open
    lda         #BG_COLOR ^ DOT_COLOR
    and         mask
    eor         (screenPtr0),y
    sta         (screenPtr0),y
:
    tya
    clc
    adc         #32
    tay
    bpl         loop
    rts

dotColumn:      .byte   5, 20, 30, 11, 25, 2, 16, 28, 8, 22, 0, 14, 31, 18, 6, 26
mask:           .byte   0
.endproc

;-----------------------------------------------------------------------------
; initOpenSpace
;   openSpace,x = 0 if both pixels of screen byte x are background or dots,
;   for collisions
;-----------------------------------------------------------------------------
.proc initOpenSpace
    ldx         #0
loop:
    txa
    and         #$0f
    cmp         #BG_COLOR & $0f
    beq         topOpen
    cmp         #DOT_COLOR & $0f
    bne         solid
topOpen:
    txa
    and         #$f0
    cmp         #BG_COLOR & $f0
    beq         open
    cmp         #DOT_COLOR & $f0
    beq         open
solid:
    lda         #1
    bne         store                   ; always
open:
    lda         #0
store:
    sta         openSpace,x
    inx
    bne         loop
    rts
.endproc

;-----------------------------------------------------------------------------
; drawMap
;   Copy the view from the ring to the page being drawn (drawPage), and read
;   the joystick on the way: the paddle timers are started here and checked
;   at 6 columns (see paddleTap), so reading costs almost nothing and is done
;   every frame. Sets paddleX and paddleY to 0..6
;-----------------------------------------------------------------------------
.macro DrawMapBody page
    ; point each line's load at its ring line
    lda         mapY0
    and         #63
    lsr                             ; carry = odd line
    tax
    lda         #0
    ror
    sta         ringFirst           ; low byte of the line: $00 or $80
    eor         #$80
    sta         ringEnd             ; just past its last column
    .repeat ::MAP_LINES, I
    lda         ringPage+I,x
    sta         .ident(.sprintf("line%d", I))+2
    .endrepeat

    lda         worldX
    and         #$7f
    ora         ringFirst
    tay

    ldx         #0
    stx         paddleX
    stx         paddleY
    stx         tapIndex
    lda         tapColumns
    sta         tapColumn
    ldx         #MAP_SCREEN_LEFT
    bit         GCRESET             ; start the paddle timers (and clear the
                                    ;   IIc's VBL flag)
loop:                               ; 182 cycles a column
    .repeat ::MAP_LINES, I
    .ident(.sprintf("line%d", I)):
    lda         mapRing,y
    sta         page + ((I+::MAP_SCREEN_TOP) .mod 8)*$80 + ((I+::MAP_SCREEN_TOP)/8)*$28,x
    .endrepeat
    iny
    cpy         ringEnd
    bne         :+
    ldy         ringFirst           ; wrap around the map
:
    inx
    cpx         tapColumn
    beq         :+
    jmp         loop
:
    cpx         #MAP_SCREEN_RIGHT
    beq         :+
    jsr         paddleTap
    jmp         loop
:
    rts
.endmacro

.proc drawMap
    lda         drawPage
    beq         drawMap1
    jmp         drawMap2
.endproc

.proc drawMap1
    DrawMapBody $400
.endproc

.proc drawMap2
    DrawMapBody $800
.endproc

;-----------------------------------------------------------------------------
; paddleTap
;   Count the taps each paddle timer is still running at. Keeps X and Y
;   Paddle value (0..255) at each tap: ~35, 70, 110, 165, 200, 240
;-----------------------------------------------------------------------------
.proc paddleTap
    lda         GC0
    bpl         :+
    inc         paddleX
:
    lda         GC1
    bpl         :+
    inc         paddleY
:
    stx         saveX
    inc         tapIndex
    ldx         tapIndex
    lda         tapColumns,x
    sta         tapColumn
    ldx         saveX
    rts

saveX:          .byte   0
.endproc

tapColumns:     .byte   MAP_SCREEN_LEFT+2, MAP_SCREEN_LEFT+4, MAP_SCREEN_LEFT+6
                .byte   MAP_SCREEN_LEFT+9, MAP_SCREEN_LEFT+11, MAP_SCREEN_LEFT+13
                .byte   MAP_SCREEN_RIGHT

ringPage:                           ; page of ring lines 0,2,4.. (and 1,3,5..)
    .repeat 32+MAP_LINES, I
    .byte       >mapRing + (I .mod 32)
    .endrepeat

mapY0:          .byte   0           ; worldY of the decoded view
mapY1:          .byte   0
linesAbove:     .byte   0           ; decoded lines outside the view
linesBelow:     .byte   0
rowY0:          .byte   0           ; decodeRow's row
rowY1:          .byte   0
tileRowStep:    .byte   0
refreshExit:    .byte   0           ; exit lines to decode again (openExit)
level:          .byte   0
ringFirst:      .byte   0
ringEnd:        .byte   0
tapIndex:       .byte   0
tapColumn:      .byte   0

;-----------------------------------------------------------------------------
; Draw Player
;   Uses hardcoded fixed locations for faster render
;-----------------------------------------------------------------------------

PLAYER_XOFFSET  = 16
PLAYER_ROW0_0   = $7A8 + PLAYER_XOFFSET     ; 15 (30)
PLAYER_ROW1_0   = $450 + PLAYER_XOFFSET     ; 16 (32)
PLAYER_ROW2_0   = $4D0 + PLAYER_XOFFSET     ; 17 (34)
PLAYER_ROW3_0   = $550 + PLAYER_XOFFSET     ; 18 (36)
PLAYER_ROW0_1   = $400 + PLAYER_ROW0_0
PLAYER_ROW1_1   = $400 + PLAYER_ROW1_0
PLAYER_ROW2_1   = $400 + PLAYER_ROW2_0
PLAYER_ROW3_1   = $400 + PLAYER_ROW3_0

; Colors, both digits the same
SHIP_COLOR      = $22                       ; dark blue
SHIP_FAST_COLOR = $DD                       ; legs, when too fast to land
SHIP_HIT_COLOR  = $DD
NIBBLE_COLOR    = $FF
SEAT_COLOR      = $55                       ; an empty seat

PADDLE_CENTER   = 3                         ; paddleX, paddleY: 0..6

;   ##    n = Nibble (on the side he steers to), 1 and 2 = the seats: gray
;   #n        when empty, the family's color when someone's aboard
;  #12#
;  ####
; #    #
; #    #

.assert SEATS = 2, error, "drawPlayer draws 2 seats"

.macro ShipBody page
    lda         shipColor
    sta         PLAYER_ROW1_0+page+1
    sta         PLAYER_ROW1_0+page+4
    lda         domeLeft
    sta         PLAYER_ROW0_0+page+2
    lda         domeRight
    sta         PLAYER_ROW0_0+page+3
    lda         seat1
    sta         PLAYER_ROW1_0+page+2
    lda         seat2
    sta         PLAYER_ROW1_0+page+3
    lda         legColor
    sta         PLAYER_ROW2_0+page+0
    sta         PLAYER_ROW2_0+page+5
    rts
.endmacro

; by how many are aboard
; (0: the family's color, see startLevel)
seatLeft:       .byte   SEAT_COLOR & $0f, 0,                0
seatRight:      .byte   SEAT_COLOR & $0f, SEAT_COLOR & $0f, 0

.proc drawPlayer

    lda         paddleX                     ; Nibble looks where he steers
    cmp         #PADDLE_CENTER
    beq         :+
    lda         #0
    rol                                     ; 1 = right
    sta         nibbleSide
:
    lda         shipColor
    sta         domeLeft
    sta         domeRight
    and         #$0f                        ; bottom pixel of the dome
    ora         #NIBBLE_COLOR & $f0
    ldx         nibbleSide
    sta         domeLeft,x

    lda         shipColor                   ; seats: top pixels
    and         #$f0
    sta         seat2
    ldx         aboard
    lda         seat2
    ora         seatLeft,x
    sta         seat1
    lda         seat2
    ora         seatRight,x
    sta         seat2

    lda         drawPage
    bne         draw1
draw0:
    ShipBody    0
draw1:
    ShipBody    $400

domeLeft:       .byte   0
domeRight:      .byte   0                   ; must follow domeLeft
seat1:          .byte   0
seat2:          .byte   0
nibbleSide:     .byte   1

.endproc

;-----------------------------------------------------------------------------
; Draw flame
;   While thrusting, a flickering flame between the legs, its tip pointing
;   away from the way the stick pushes. Thrusting down: out of the top.
;   Only drawn over the background, so it never covers the ground.
;   Call after detectCollision, which reads the screen
;-----------------------------------------------------------------------------

FLAME_ROW_TOP   = $728 + PLAYER_XOFFSET     ; 14 (28)
FLAME_ROW0      = PLAYER_ROW2_0             ; 17 (34)
FLAME_ROW1      = PLAYER_ROW3_0             ; 18 (36)

.macro FlameByte addr                       ; flameColor = colors; X kept
.local skip
    ldy         addr,x
    lda         openSpace,y
    bne         skip
    lda         flameColor
    sta         addr,x
skip:
.endmacro

.macro FlameBody page
.local below, tip
    lda         paddleY
    cmp         #PADDLE_CENTER+2            ; pushing down?
    bcc         below
    lda         flameTop,x
    sta         flameColor
    ldx         #2
    FlameByte   FLAME_ROW_TOP+page
    inx
    FlameByte   FLAME_ROW_TOP+page
    rts
below:
    lda         flameBase,x
    sta         flameColor
    lda         flameTip,x
    pha
    ldx         #2
    FlameByte   FLAME_ROW0+page
    inx
    FlameByte   FLAME_ROW0+page
    pla
    sta         flameColor
    ldx         paddleX
    lda         flameLean,x
    tax
    FlameByte   FLAME_ROW1+page
    inx
    FlameByte   FLAME_ROW1+page
    rts
.endmacro

.proc drawFlame

    lda         thrusting
    bne         :+
    rts
:
    lda         time0                       ; a new shape every 4 frames
    lsr
    lsr
    and         #%11
    tax
    lda         drawPage
    beq         draw0
    jmp         draw1

draw0:
    FlameBody   0
draw1:
    FlameBody   $400

; low digit = top pixel. $D yellow, $9 orange, $7 background
flameBase:      .byte       $9D, $DD, $9D, $DD
flameTip:       .byte       $77, $79, $99, $79
flameTop:       .byte       $D7, $D9, $97, $D9
flameColor:     .byte       0
flameLean:      .byte       3, 3, 2, 2, 2, 1, 1     ; tip's left column

.endproc

;-----------------------------------------------------------------------------
; detectCollision
;   Try to make non-collision quick as is the normal case
;-----------------------------------------------------------------------------

.proc detectCollision

    lda         #0              ; result
    ldy         drawPage
    beq         collision0
    jmp         collision1

collision0:
    ldx         PLAYER_ROW0_0+2
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_TOP
:
    ldx         PLAYER_ROW0_0+3
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_TOP
:
    ldx         PLAYER_ROW1_0+1
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_LEFT
:
    ; skipping middle of ship
    ldx         PLAYER_ROW1_0+4
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_RIGHT
:
    ldx         PLAYER_ROW2_0+0
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_LEFT
:
    ldx         PLAYER_ROW2_0+5
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_RIGHT
:
    ; for bottom mid, should check all 4 location, but just check 2 middle are clear
    ; This is done by ORing +2 and the ANDing +3 if not set.
    ; This could result in BOTTOM being set without right/left or mid, which can
    ; still be interpreted as bottom middle
    ldx         PLAYER_ROW2_0+2
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_MID
:
    ldx         PLAYER_ROW2_0+3
    ldy         openSpace,x
    bne         :+
    and         #COLLISION_BOTTOM_MID_MASK
:
    rts

collision1:
    ldx         PLAYER_ROW0_1+2
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_TOP
:
    ldx         PLAYER_ROW0_1+3
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_TOP
:
    ldx         PLAYER_ROW1_1+1
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_LEFT
:
    ; skipping middle of ship
    ldx         PLAYER_ROW1_1+4
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_RIGHT
:
    ldx         PLAYER_ROW2_1+0
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_LEFT
:
    ldx         PLAYER_ROW2_1+5
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_RIGHT
:
    ldx         PLAYER_ROW2_1+2
    ldy         openSpace,x
    beq         :+
    ora         #COLLISION_BOTTOM_MID
:
    ldx         PLAYER_ROW2_1+3
    ldy         openSpace,x
    bne         :+
    and         #COLLISION_BOTTOM_MID_MASK
:
    rts

.endproc

;-----------------------------------------------------------------------------
; Resolve Collision
;-----------------------------------------------------------------------------

.proc resolveCollision
    ldy         #0
    ldx         collisionResult
    lda         collisionResultTable,x
    ror
    bcc         :+
    ; Clear VX
    sty         vecX0
    sty         vecX1
:
    ror
    bcc         :+
    ; Clear VY
    sty         vecY0
    sty         vecY1
:
    ror
    bcc         :+
    ; Move down
    inc         worldY0
    bne         down
    inc         worldY1
down:
    sty         posY
:
    ror
    bcc         :+
    ; Move right
    ldx         worldX
    inx
    jsr         setWorldX
    sty         posX
:
    ror
    bcc         :+
    ; Move left
    ldx         worldX
    dex
    jsr         setWorldX
    sty         posX
:
    ror
    bcc         :+
    ; Move up
    ldx         worldY0
    bne         up
    dec         worldY1
up:
    dec         worldY0
    sty         posY
:
    ror
    bcc         :+
    ; Land
    sty         gravityVec
    ldx         #SOUND_LAND
    jsr         playSound
    jmp         findPad
:
    rts

setWorldX:                              ; X, wrapped. Keeps A and carry
    pha
    txa
    and         #MAP_COLUMNS-1
    sta         worldX
    pla
    rts

.endproc


;-----------------------------------------------------------------------------
; Update Fuel
;-----------------------------------------------------------------------------

FUEL_COLOR_EMPTY        = $00
FUEL_COLOR_GOOD         = $44
FUEL_COLOR_WARN         = $DD
FUEL_COLOR_LOW          = $99
FUEL_MAX_CONSUMPTION    = 13        ; physics ticks per unit of fuel

FUEL_LEVEL_MAX          = 39

.proc increaseFuel
    lda         fuelLevel
    cmp         #FUEL_LEVEL_MAX
    bcc         :+
    rts
:
    inc         fuelLevel
    lda         fuelLevel
    cmp         #FUEL_LEVEL_MAX
    bne         :+
    ldx         #SOUND_CHARM
    jsr         playSound
    jmp         updateFuel
:
    ldx         #SOUND_REFUEL
    jsr         playSound
    lda         soundActive
    cmp         #SOUND_REFUEL
    bne         :+
    lda         fuelLevel                   ; pitch rises as the tank fills
    asl
    adc         fuelLevel                   ; (carry clear)
    eor         #$ff
    adc         #180+1                      ; 180 - 3 * fuelLevel
    sta         soundPitch
:
    jmp         updateFuel
.endproc

.proc decreaseFuel

    lda         fuelLevel
    bne         :+
    rts                                 ; already empty
:
    ldx         #SOUND_ENGINE
    jsr         playSound

    inc         consumption
    lda         consumption
    cmp         #FUEL_MAX_CONSUMPTION
    bcs         :+
    rts
:
    lda         #0
    sta         consumption
    ldx         fuelLevel
    lda         #FUEL_COLOR_EMPTY
    sta         fuelColor,x
    dex
    stx         fuelLevel
    bne         :+
    ldx         #SOUND_DEAD
    jsr         playSound
    rts                                 ; hit empty
:
    jmp         updateFuel

consumption:    .byte       0

.endproc

.proc updateFuel
    ldx         fuelLevel
    lda         fuelStatusColor,x
fuelLoop:
    sta         fuelColor,x
    dex
    bne         fuelLoop
    rts

; 40 values
fuelStatusColor:
    .byte       FUEL_COLOR_LOW,  FUEL_COLOR_LOW,  FUEL_COLOR_LOW,  FUEL_COLOR_LOW,  FUEL_COLOR_LOW,  FUEL_COLOR_LOW,  FUEL_COLOR_LOW
    .byte       FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN, FUEL_COLOR_WARN
    .byte       FUEL_COLOR_WARN, FUEL_COLOR_WARN
    .byte       FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD
    .byte       FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD
    .byte       FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD, FUEL_COLOR_GOOD

.endProc

;-----------------------------------------------------------------------------
; Draw Fuel Gauge
;   Uses hardcoded fixed locations for faster render
;-----------------------------------------------------------------------------

.proc drawFuelGauge

FUEL_XLEFT      = 1
FUEL_XRIGHT     = 39    ; increment by 2
FUEL_ROW0_0     = $400                      ; 0 (0)
FUEL_ROW1_0     = $480                      ; 1 (2)
FUEL_ROW2_0     = $500                      ; 2 (4)
FUEL_ROW0_1     = $400 + FUEL_ROW0_0
FUEL_ROW1_1     = $400 + FUEL_ROW1_0
FUEL_ROW2_1     = $400 + FUEL_ROW2_0

    ldx         #FUEL_XLEFT
    lda         drawPage
    bne         draw1

draw0:
    lda         fuelColor,x
    sta         FUEL_ROW0_0,x
    sta         FUEL_ROW1_0,x
    sta         FUEL_ROW2_0,x
    inx
    inx
    cpx         #FUEL_XRIGHT
    bne         draw0
    rts

draw1:
    lda         fuelColor,x
    sta         FUEL_ROW0_1,x
    sta         FUEL_ROW1_1,x
    sta         FUEL_ROW2_1,x
    inx
    inx
    cpx         #FUEL_XRIGHT
    bne         draw1
    rts

.endProc


;-----------------------------------------------------------------------------
; Monitor
;
;  Exit to monitor
;-----------------------------------------------------------------------------
.proc monitor
    jsr         quitMachine
    jsr         TEXT

    ; Set ctrl-y vector
    lda         #$4c        ; JMP
    sta         $3f8
    lda         #<quit
    sta         $3f9
    lda         #>quit
    sta         $3fa

    jsr    inlinePrint
    .byte       13
    StringCR "Enter ctrl-y to quit to ProDos"

    ;bit     TXTSET
    jmp     MONZ        ; enter monitor

.endproc

;-----------------------------------------------------------------------------
; Quit
;
;   Exit to ProDos
;-----------------------------------------------------------------------------
.proc quit

    sta         LOWSCR          ; page 1
    sta         TXTSET          ; text mode

    jsr         MLI
    .byte       CMD_QUIT
    .word       quitParams


quitParams:
    .byte       4               ; 4 parameters
    .byte       0               ; 0 is the only quit type
    .word       0               ; Reserved pointer for future use (what future?)
    .byte       0               ; Reserved byte for future use (what future?)
    .word       0               ; Reserved pointer for future use (what future?)

.endproc

;-----------------------------------------------------------------------------
; Libraries
;-----------------------------------------------------------------------------

.include "inline_print.asm"
.include "grlib.asm"
.include "vbl.asm"
.include "people.asm"

;-----------------------------------------------------------------------------
; Globals
;-----------------------------------------------------------------------------
time0:              .byte   0
worldX:             .byte   0   ; view's left column, 0..127
worldY0:            .byte   0   ; view's top row (signed 16-bit)
worldY1:            .byte   0
posX:               .byte   0   ; sub pixel
posY:               .byte   0   ; sub pixel
vecX0:              .byte   0
vecX1:              .byte   0   ; should only be 00 or FF (max value +/-1)
vecY0:              .byte   0
vecY1:              .byte   0
collisionResult:    .byte   0
fuelLevel:          .byte   FUEL_LEVEL_MAX
gravityVec:         .byte   GRAVITY
thrusting:          .byte   0           ; not 0: engine on (physicsTick)

shipColor:          .byte   SHIP_COLOR
legColor:           .byte   SHIP_COLOR

; define for width of screen (40), but only read relevant ones
fuelColor:      .res    40

.align 256

RESULT_CLEAR_VX         =   %0000001
RESULT_CLEAR_VY         =   %0000010
RESULT_MOVE_DOWN        =   %0000100
RESULT_MOVE_RIGHT       =   %0001000
RESULT_MOVE_LEFT        =   %0010000
RESULT_MOVE_UP          =   %0100000
RESULT_SET_LAND         =   %1000000

RESULT_LEFT             = RESULT_CLEAR_VX | RESULT_MOVE_LEFT
RESULT_RIGHT            = RESULT_CLEAR_VX | RESULT_MOVE_RIGHT
RESULT_DOWN             = RESULT_CLEAR_VY | RESULT_MOVE_DOWN
RESULT_UP               = RESULT_CLEAR_VY | RESULT_MOVE_UP
RESULT_DOWN_RIGHT       = RESULT_DOWN     | RESULT_RIGHT
RESULT_DOWN_LEFT        = RESULT_DOWN     | RESULT_LEFT
RESULT_UP_RIGHT         = RESULT_UP       | RESULT_RIGHT
RESULT_UP_LEFT          = RESULT_UP       | RESULT_LEFT
RESULT_ALL_LEFT         = RESULT_CLEAR_VY | RESULT_LEFT
RESULT_ALL_RIGHT        = RESULT_CLEAR_VY | RESULT_RIGHT
RESULT_ALL_DOWN         = RESULT_CLEAR_VX | RESULT_DOWN
RESULT_ALL_UP           = RESULT_CLEAR_VX | RESULT_UP
RESULT_ALL_STOP         = RESULT_CLEAR_VX | RESULT_CLEAR_VY
RESULT_LAND             = RESULT_SET_LAND | RESULT_ALL_UP

;32 bytes
; bit pattern = bottom mid right left top
collisionResultTable:                                                                   ; * = illegal
    .byte   0,              RESULT_DOWN,        RESULT_RIGHT,       RESULT_DOWN_RIGHT   ; 00000  00001  00010  00011
    .byte   RESULT_LEFT,    RESULT_DOWN_LEFT,   RESULT_ALL_UP,      RESULT_ALL_DOWN     ; 00100  00101  00110  00111
    .byte   0,              RESULT_DOWN,        RESULT_RIGHT,       RESULT_DOWN_RIGHT   ; 01000* 01001* 01010* 01011*
    .byte   RESULT_LEFT,    RESULT_DOWN_LEFT,   RESULT_ALL_UP,      RESULT_ALL_DOWN     ; 01100* 01101* 01110* 01111*
    .byte   RESULT_UP,      RESULT_ALL_STOP,    RESULT_UP_RIGHT,    RESULT_ALL_RIGHT    ; 10000  10001  10010  10011
    .byte   RESULT_UP_LEFT, RESULT_ALL_LEFT,    RESULT_UP,          RESULT_ALL_STOP     ; 10100  10101  10110  10111
    .byte   RESULT_UP,      RESULT_ALL_STOP,    RESULT_UP_RIGHT,    RESULT_ALL_RIGHT    ; 11000  11001  11010  11011
    .byte   RESULT_UP_LEFT, RESULT_ALL_LEFT,    RESULT_LAND,        RESULT_ALL_STOP     ; 11100  11101  11110  11111


; Color bytes of 2 pixels, bit 0 = top pixel, bit 1 = bottom pixel
; (see startLevel)
pairColor:          .byte   BG_COLOR, 0, 0, 0

.include "..\build\landerMap.asm"

.assert * <= openSpace, error, "Code and levels run into openSpace"
