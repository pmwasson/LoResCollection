;-----------------------------------------------------------------------------
; Paul Wasson - 2026
;-----------------------------------------------------------------------------
; Nibble in Space: pads, people and radar (prototype)
;
;   Pads and people come from the level images (genMap.py), unpacked by
;   loadLevel: floorX0.. (floors 0 to padLast are pads), persHomeX..
;   A pad is a safe house: landing there refuels, sets the checkpoint and
;   lets everyone aboard run into the house at its right end.
;-----------------------------------------------------------------------------

SEATS               = 2             ; people aboard at once
PEOPLE              = 5

; floors after the pads
FLOOR_PIT           = MAX_PADS      ; the barrier under the ship at the start
FLOOR_EXIT          = MAX_PADS+1    ; the barrier at the exit, while closed

BARRIER_COLOR       = $DD           ; both digits
BARRIER_BOUNCE      = 90            ; speed down after hitting the exit
PIT_SPEED           = MAX_SPEED     ; speed up at the start of a cave
PAD_COLOR           = $CC           ; both digits
HOUSE_COLOR         = $FF
DOOR_COLOR          = $00

; ship in the view (screen pixels) and in the world
SHIP_VIEW_X         = PLAYER_XOFFSET - MAP_SCREEN_LEFT      ; 14: world x - worldX
SHIP_VIEW_Y         = 30 - MAP_SCREEN_TOP*2                 ; 22: world y - worldY
SHIP_FEET           = SHIP_VIEW_Y + 5                       ; row of its feet
VIEW_WIDTH          = MAP_SCREEN_RIGHT - MAP_SCREEN_LEFT
VIEW_HEIGHT         = MAP_LINES*2

; persState
PERSON_WAIT         = 0
PERSON_ABOARD       = 1
PERSON_OUT          = 2             ; on a pad, running to the house
PERSON_SAFE         = 3

WALK_TICKS          = 2             ; people ticks (1/30 s) per step
UNLOAD_TICKS        = 10            ; between people leaving the ship

RADAR_NEAR          = 45            ; distance in pixels (max + min/2)
RADAR_FAR           = 90            ; farther: no blip
RADAR_NONE          = 255
RADAR_STEP          = 4             ; frames per 1/16 turn
BLIP_BRIGHT         = 28            ; frames in color, then dim until..
BLIP_TIME           = 56            ;   (a turn is 64 frames)
SWEEP_COLOR         = $66
BLIP_DIM_COLOR      = $88

;-----------------------------------------------------------------------------
; plotPixel
;   Draw one screen pixel at plotCol, plotRow in plotColor (both digits)
;   Keeps X
;-----------------------------------------------------------------------------
.proc plotPixel
    lda         plotRow
    lsr
    tay
    ror         plotOdd                 ; bit 7 = bottom pixel
    lda         lineOffset,y
    sta         screenPtr0
    lda         linePage,y
    clc
    adc         drawPage
    sta         screenPtr1
    ldy         plotCol
    lda         plotColor
    eor         (screenPtr0),y
    bit         plotOdd
    bmi         :+
    and         #$0f
    eor         (screenPtr0),y
    sta         (screenPtr0),y
    rts
:
    and         #$f0
    eor         (screenPtr0),y
    sta         (screenPtr0),y
    rts
.endproc

;-----------------------------------------------------------------------------
; startPeople - everyone back home, for a new game
;-----------------------------------------------------------------------------
.proc startPeople
    ldx         #PEOPLE-1
loop:
    lda         persHomeX,x
    sta         persX,x
    lda         #PERSON_WAIT
    sta         persState,x
    lda         #RADAR_NONE
    sta         persDist,x
    dex
    bpl         loop
    lda         #0
    sta         aboard
    sta         safeCount
    sta         blipTimer
    sta         blipTimer+1
    rts
.endproc

;-----------------------------------------------------------------------------
; losePeople - after a crash: whoever was aboard is back where they were
;-----------------------------------------------------------------------------
.proc losePeople
    ldx         #PEOPLE-1
loop:
    lda         persState,x
    cmp         #PERSON_ABOARD
    bne         :+
    lda         persHomeX,x
    sta         persX,x
    lda         #PERSON_WAIT
    sta         persState,x
:
    dex
    bpl         loop
    lda         #0
    sta         aboard
    lda         #2                      ; both pages
    sta         miniDirty
    rts
.endproc

;-----------------------------------------------------------------------------
; findPad
;   Is the ship (just landed) standing on a pad? Sets onPad ($FF = no) and
;   the checkpoint
;-----------------------------------------------------------------------------
.proc findPad
    ldx         padLast
loop:
    clc                                 ; the row under the feet
    lda         worldY0
    adc         #SHIP_FEET+1
    tay
    lda         worldY1
    adc         #0
    cmp         floorY1,x
    bne         next
    tya
    cmp         floorY0,x
    bne         next
    lda         worldX
    clc
    adc         #SHIP_VIEW_X+1          ; (one foot may be 1 pixel off)
    and         #MAP_COLUMNS-1
    cmp         floorX0,x
    bcc         next
    adc         #4-1                    ; (carry set)
    cmp         floorX1,x
    beq         found
    bcc         found
next:
    dex
    bpl         loop
    stx         onPad                   ; $FF
    rts
found:
    stx         onPad
    stx         lastPad
    lda         #UNLOAD_TICKS
    sta         unloadTimer
    rts
.endproc

;-----------------------------------------------------------------------------
; placeOnPad - put the ship on pad lastPad, fueled
;   $FF = no pad yet: flying up out of the pit
;-----------------------------------------------------------------------------
.proc placeOnPad
    ldx         lastPad
    stx         onPad
    bpl         :+
    ldx         #FLOOR_PIT
:
    sec
    lda         floorX0,x
    sbc         #SHIP_VIEW_X
    sta         worldX
    cpx         #FLOOR_PIT
    bne         :+
    lda         startX                  ; the middle of the pit
    sbc         #SHIP_VIEW_X            ; (carry set)
    sta         worldX
:
    lda         worldX
    and         #MAP_COLUMNS-1
    sta         worldX
    sec
    lda         floorY0,x
    sbc         #SHIP_FEET+1
    sta         worldY0
    lda         floorY1,x
    sbc         #0
    sta         worldY1
    lda         #0
    sta         posX
    sta         posY
    sta         vecX0
    sta         vecX1
    sta         vecY0
    sta         vecY1
    sta         gravityVec              ; landed
    sta         thrusting
    sta         collisionResult
    sta         crashTimer
    sta         strandTimer
    cpx         #FLOOR_PIT
    bne         :+
    lda         #GRAVITY                ; flying
    sta         gravityVec
    lda         #256-PIT_SPEED
    sta         vecY0
    lda         #$ff
    sta         vecY1
:
    lda         #2
    sta         miniDirty
    lda         #FUEL_LEVEL_MAX
    sta         fuelLevel
    jsr         updateFuel
    jmp         resetMap
.endproc

;-----------------------------------------------------------------------------
; openExit - everyone is safe: the barrier at the exit disappears
;-----------------------------------------------------------------------------
.proc openExit
    lda         #NO_FLOOR
    sta         floorY1+FLOOR_EXIT
    lda         #2                      ; see updateMap
    sta         refreshExit
    rts
.endproc

;-----------------------------------------------------------------------------
; atExit - carry set = the ship just hit the closed exit from below
;-----------------------------------------------------------------------------
.proc atExit
    lda         collisionResult
    and         #COLLISION_TOP
    beq         no
    sec
    lda         worldY0
    sbc         floorY0+FLOOR_EXIT
    tay
    lda         worldY1
    sbc         floorY1+FLOOR_EXIT      ; (NO_FLOOR when open)
    cmp         #$ff
    bne         no
    cpy         #256-SHIP_VIEW_Y-2
    bcc         no
    cpy         #256-SHIP_VIEW_Y+2
    bcs         no
    sec
    rts
no:
    clc
    rts
.endproc

;-----------------------------------------------------------------------------
; peopleTick (30 times a second)
;   While the ship is landed: people on the same floor run to it, and on a
;   pad those aboard get out and run into the house
;-----------------------------------------------------------------------------
.proc peopleTick

    clc
    lda         worldX
    adc         #SHIP_VIEW_X
    and         #MAP_COLUMNS-1
    sta         shipX

    dec         walkTimer
    beq         walkNow
    jmp         unload
walkNow:
    lda         #WALK_TICKS
    sta         walkTimer

    ldx         #PEOPLE-1
loop:
    lda         persState,x
    beq         waiting
    cmp         #PERSON_OUT
    beq         isOut
    jmp         next
isOut:

    ; run right, into the house
    inc         persX,x
    ldy         lastPad                 ; (the ship may have left)
    lda         floorX1,y
    sec
    sbc         #1                      ; its door
    cmp         persX,x
    beq         arrived
    bcc         isWaiting
    jmp         next
isWaiting:
arrived:
    lda         #PERSON_SAFE
    sta         persState,x
    inc         safeCount
    stx         saveX
    ldx         #SOUND_SAFE
    lda         safeCount
    cmp         #PEOPLE
    bne         :+
    jsr         openExit
    ldx         #SOUND_WIN
:
    jsr         playSound
    ldx         saveX
    jmp         next

skip:
    jmp         next

waiting:
    lda         gravityVec              ; ship landed?
    bne         skip
    lda         aboard
    cmp         #SEATS
    bcs         skip
    sec                                 ; same floor (1 pixel off is fine)?
    lda         persY0,x
    sbc         worldY0
    tay
    lda         persY1,x
    sbc         worldY1
    bne         skip
    cpy         #SHIP_FEET-1
    bcc         skip
    cpy         #SHIP_FEET+2
    bcs         skip

    sec                                 ; under the ship?
    lda         persX,x
    sbc         shipX
    and         #MAP_COLUMNS-1
    cmp         #6
    bcc         board
    tay
    ; Which way? Their floor may cross the cave's edge (persMin > persMax), so
    ; compare columns from its left end
    lda         persMax,x
    jsr         fromMin
    sta         floorEnd
    lda         persX,x
    jsr         fromMin
    sta         persOffset
    lda         shipX
    jsr         fromMin
    cmp         floorEnd
    beq         onFloor
    bcs         shortWay
onFloor:
    cmp         persOffset
    bcs         goRight
    bcc         goLeft                  ; always
shortWay:                               ; the ship isn't on it (or 1 foot is)
    cpy         #MAP_COLUMNS/2
    bcc         goLeft
goRight:
    lda         persX,x
    cmp         persMax,x               ; if there's floor
    beq         next
    clc
    adc         #1
    and         #MAP_COLUMNS-1
    sta         persX,x
    jmp         next
goLeft:
    lda         persX,x
    cmp         persMin,x
    beq         next
    sec
    sbc         #1
    and         #MAP_COLUMNS-1
    sta         persX,x
    jmp         next
board:
    lda         #PERSON_ABOARD
    sta         persState,x
    inc         aboard
    lda         #2
    sta         miniDirty
    stx         saveX
    ldx         #SOUND_BOARD
    jsr         playSound
    ldx         saveX
next:
    dex
    bmi         everyoneDone
    jmp         loop
everyoneDone:

unload:
    lda         onPad
    bmi         done
    lda         aboard
    beq         done
    dec         unloadTimer
    bne         done
    lda         #UNLOAD_TICKS
    sta         unloadTimer
    ldx         #PEOPLE-1
:
    lda         persState,x
    cmp         #PERSON_ABOARD
    beq         :+
    dex
    bpl         :-
    rts
:
    lda         #PERSON_OUT
    sta         persState,x
    dec         aboard
    lda         shipX
    clc
    adc         #3
    sta         persX,x
done:
    rts

fromMin:                                ; A = columns right of persMin
    sec
    sbc         persMin,x
    and         #MAP_COLUMNS-1
    rts

floorEnd:       .byte   0
persOffset:     .byte   0

.endproc

;-----------------------------------------------------------------------------
; drawPeople
;   Everyone on screen; those waiting hop. Someone on a pad is drawn at the
;   pad's height
;-----------------------------------------------------------------------------
.proc drawPeople

    lda         familyColor
    sta         plotColor
    ldx         #PEOPLE-1
loop:
    lda         persState,x
    beq         waiting
    cmp         #PERSON_OUT
    bne         next

    ldy         lastPad
    sec
    lda         floorY0,y
    sbc         worldY0
    sta         plotRow
    lda         floorY1,y
    sbc         worldY1
    bne         next
    dec         plotRow
    jmp         column

waiting:
    sec
    lda         persY0,x
    sbc         worldY0
    sta         plotRow
    lda         persY1,x
    sbc         worldY1
    bne         next
    lda         time0                   ; hop, each at their own time
    lsr
    lsr
    clc
    adc         hopStart,x
    and         #%1111
    tay
    lda         plotRow
    sec
    sbc         hopHeight,y
    bcc         next                    ; above the view
    sta         plotRow

column:
    lda         plotRow
    cmp         #VIEW_HEIGHT
    bcs         next
    adc         #MAP_SCREEN_TOP*2       ; (carry clear)
    sta         plotRow
    sec
    lda         persX,x
    sbc         worldX
    and         #MAP_COLUMNS-1
    cmp         #VIEW_WIDTH
    bcs         next
    adc         #MAP_SCREEN_LEFT
    sta         plotCol
    jsr         plotPixel
next:
    dex
    bpl         loop
    rts

hopHeight:      .byte   0,1,2,2,1,0,0,0,0,0,0,0,0,0,0,0
hopStart:       .byte   0,5,11,3,8

.endproc

;-----------------------------------------------------------------------------
; drawHouse
;   The safe house at the right end of a pad. Drawn over the map after the
;   collision check, so the ship can't hit it
;       #
;      ###
;      # #
;-----------------------------------------------------------------------------
.proc drawHouse
    ldx         padLast
loop:
    sec
    lda         floorY0,x
    sbc         worldY0
    sta         top
    lda         floorY1,x
    sbc         worldY1
    bne         next
    lda         top
    cmp         #3
    bcc         next
    cmp         #VIEW_HEIGHT+1
    bcs         next
    adc         #MAP_SCREEN_TOP*2-3     ; (carry clear)
    sta         top
    sec
    lda         floorX1,x
    sbc         #2
    sec
    sbc         worldX
    and         #MAP_COLUMNS-1
    cmp         #VIEW_WIDTH-2
    bcs         next
    adc         #MAP_SCREEN_LEFT        ; (carry clear)
    sta         left
    jmp         draw                    ; pads are never on screen together
next:
    dex
    bpl         loop
    rts

draw:
    ldx         #HOUSE_PIXELS-1
:
    clc
    lda         houseX,x
    adc         left
    sta         plotCol
    lda         houseY,x
    adc         top
    sta         plotRow
    lda         houseColor,x
    sta         plotColor
    jsr         plotPixel
    dex
    bpl         :-
    rts

houseX:         .byte   1,  0,  1,  2,  0,  1,  2
HOUSE_PIXELS    = * - houseX
houseY:         .byte   0,  1,  1,  1,  2,  2,  2
houseColor:     .byte   PAD_COLOR, PAD_COLOR, PAD_COLOR, PAD_COLOR
                .byte   HOUSE_COLOR, DOOR_COLOR, HOUSE_COLOR
top:            .byte   0
left:           .byte   0
.endproc

;-----------------------------------------------------------------------------
; colorFloors
;   Called at the end of decodeRow: color the pads' floors and the barriers
;   (background in the map) in the ring line just decoded (map rows rowY and rowY+1), so they cost nothing to draw
;-----------------------------------------------------------------------------
.proc colorFloors
    ldx         #FLOORS-1
loop:
    sec
    lda         floorY0,x
    sbc         rowY0
    tay
    lda         floorY1,x
    sbc         rowY1
    bne         next
    lda         #$0f                    ; pad on the top pixel
    cpy         #0
    beq         color
    lda         #$f0
    dey
    beq         color
next:
    dex
    bpl         loop
    rts

color:
    sta         mask
    and         floorColor,x
    sta         bits
    lda         rowY0                   ; the ring line
    and         #63
    lsr
    ora         #>mapRing
    sta         screenPtr1
    lda         #0
    ror
    sta         screenPtr0
    lda         mask
    eor         #$ff
    sta         mask
    ldy         floorX1,x
:
    lda         (screenPtr0),y
    and         mask
    ora         bits
    sta         (screenPtr0),y
    tya
    dey
    cmp         floorX0,x
    bne         :-
    rts

floorColor:     .byte   PAD_COLOR, PAD_COLOR, PAD_COLOR, PAD_COLOR
                .byte   BARRIER_COLOR, BARRIER_COLOR
.assert * - floorColor = FLOORS, error, "floorColor needs a color for each floor"
mask:           .byte   0
bits:           .byte   0
.endproc

;-----------------------------------------------------------------------------
; radar
;   Once a frame. Only shown while button 1 is held, and only if someone is
;   still waiting (a crash puts those aboard back)
;-----------------------------------------------------------------------------
.proc radar
    lda         BUTTON1
    bpl         off
    ldx         #PEOPLE-1
:
    lda         persState,x                 ; PERSON_WAIT = 0
    beq         on
    dex
    bpl         :-
off:
    lda         #0
    sta         blipTimer
    sta         blipTimer+1
    lda         #RADAR_NONE                 ; nothing old when it comes back
    ldx         #PEOPLE-1
:
    sta         persDist,x
    dex
    bpl         :-
    rts
on:
    jsr         radarScan
    jsr         radarSweep
    jmp         drawRadar
.endproc

;-----------------------------------------------------------------------------
; radarScan
;   Update one person's distance and direction (persDist, persDir), a
;   different one each frame. Only people waiting off screen, in range, count
;   Directions: 0 = right, 4 = down, 8 = left, 12 = up (clockwise). Lo-res
;   pixels are 1.75 times wider than high, so the angle allows for that
;-----------------------------------------------------------------------------
.proc radarScan

    ldx         scanPerson
    dex
    bpl         :+
    ldx         #PEOPLE-1
:
    stx         scanPerson

    lda         persState,x
    beq         :+
none:
    lda         #RADAR_NONE
    sta         persDist,x
    rts
:
    ldy         #0                      ; quadrant: bit 0 = left, bit 1 = up

    clc                                 ; across, from the middle of the ship
    lda         worldX
    adc         #SHIP_VIEW_X+3
    sta         across
    sec
    lda         persX,x
    sbc         across
    and         #MAP_COLUMNS-1          ; the short way around
    cmp         #MAP_COLUMNS/2
    bcc         :+
    eor         #MAP_COLUMNS-1
    clc
    adc         #1
    ldy         #1
:
    sta         across

    sec                                 ; down
    lda         persY0,x
    sbc         worldY0
    sta         down
    lda         persY1,x
    sbc         worldY1
    sta         downHi
    sec
    lda         down
    sbc         #SHIP_VIEW_Y+3
    sta         down
    lda         downHi
    sbc         #0
    beq         isBelow
    cmp         #$ff
    bne         none                    ; too far
    lda         down
    beq         none                    ; (-256)
    eor         #$ff
    clc
    adc         #1
    sta         down
    iny
    iny
    cmp         #SHIP_VIEW_Y+4          ; on screen?
    bcs         distance
    bcc         rowsVisible             ; always
isBelow:
    lda         down
    cmp         #VIEW_HEIGHT-SHIP_VIEW_Y-3
    bcs         distance
rowsVisible:
    sec
    lda         persX,x
    sbc         worldX
    and         #MAP_COLUMNS-1
    cmp         #VIEW_WIDTH
    bcs         distance
    jmp         none                    ; on screen: no blip

distance:                               ; max + min/2
    lda         across
    cmp         down
    bcc         :+
    lda         down
    lsr
    adc         across                  ; (lsr's carry: rounds up)
    jmp         haveDistance
:
    lsr
    adc         down
haveDistance:
    bcc         noCarry
    jmp         none
noCarry:
    cmp         #RADAR_FAR+1
    bcc         inRange
    jmp         none
inRange:
    sta         persDist,x

    ; angle 0..4 = nearest 1/16 turn: compare down with across * 3/8, 9/8,
    ; 5/2 and 9 (across and down are at most RADAR_FAR here)
    sty         quadrant
    lda         across
    lsr
    lsr
    lsr
    sta         eighth
    lsr         across                  ; across/2
    lda         across
    lsr                                 ; /4
    clc
    adc         eighth
    ldy         #0
    cmp         down
    bcs         haveAngle
    iny
    lda         across
    asl
    adc         eighth                  ; (carry clear)
    cmp         down
    bcs         haveAngle
    iny
    lda         across
    asl
    asl
    adc         across                  ; 5 * across/2 (at most 225)
    cmp         down
    bcs         haveAngle
    iny
    lda         across
    cmp         #7                      ; 9 * 14 is beyond RADAR_FAR
    bcs         haveAngle
    asl
    asl
    asl
    adc         across
    asl                                 ; 18 * across/2
    cmp         down
    bcs         haveAngle
    iny
haveAngle:
    tya
    ldy         quadrant
    beq         store                   ; right, down: angle
    dey
    beq         downLeft
    dey
    beq         upRight
    clc                                 ; left, up: 8 + angle
    adc         #8
    bne         store                   ; always
downLeft:
    eor         #$ff                    ; 8 - angle
    clc
    adc         #9
    bne         store                   ; always
upRight:
    eor         #$ff                    ; 16 - angle
    clc
    adc         #17
    and         #%1111
store:
    sta         persDir,x
    rts

across:         .byte   0
down:           .byte   0
downHi:         .byte   0
eighth:         .byte   0
quadrant:       .byte   0
.endproc

;-----------------------------------------------------------------------------
; radarSweep
;   Every RADAR_STEP frames turn the sweep 1/16. If one of the 2 closest
;   people is in that direction, light a blip there and ping
;-----------------------------------------------------------------------------
.proc radarSweep

    dec         sweepTimer
    beq         :+
    rts
:
    lda         #RADAR_STEP
    sta         sweepTimer
    ldx         sweepDir
    inx
    txa
    and         #%1111
    sta         sweepDir

    ; X = closest, Y = second closest ($FF = none)
    lda         #RADAR_NONE
    sta         first
    sta         second
    ldx         #$ff
    stx         firstPerson
    stx         secondPerson
    ldx         #PEOPLE-1
loop:
    lda         persDist,x
    cmp         first
    bcs         notFirst
    ldy         first
    sty         second
    ldy         firstPerson
    sty         secondPerson
    sta         first
    stx         firstPerson
    bcc         next                    ; always
notFirst:
    cmp         second
    bcs         next
    sta         second
    stx         secondPerson
next:
    dex
    bpl         loop

    ldy         #1
    ldx         secondPerson
    jsr         light
    ldy         #0
    ldx         firstPerson

light:                                  ; blip Y for person X
    bmi         done
    lda         persDir,x
    cmp         sweepDir
    bne         done
    sta         blipDir,y
    lda         #BLIP_TIME
    sta         blipTimer,y
    lda         persDist,x
    cmp         #RADAR_NEAR+1
    lda         #0                      ; inner ring
    bcc         :+
    lda         #16                     ; outer ring
:
    ora         blipDir,y
    sta         blipDir,y
    ldx         #SOUND_PING
    jmp         playSound
done:
    rts

first:          .byte   0
second:         .byte   0
firstPerson:    .byte   0
secondPerson:   .byte   0
.endproc

;-----------------------------------------------------------------------------
; drawRadar - the sweeping dot (on the outer ring) and the blips
;-----------------------------------------------------------------------------
.proc drawRadar
    lda         #SWEEP_COLOR
    sta         plotColor
    lda         sweepDir
    ora         #16
    tax
    jsr         plotRing

    ldx         #1
loop:
    lda         blipTimer,x
    beq         next
    dec         blipTimer,x
    ldy         familyColor
    cmp         #BLIP_TIME-BLIP_BRIGHT
    bcs         :+
    ldy         #BLIP_DIM_COLOR
:
    sty         plotColor
    stx         saveX
    lda         blipDir,x
    tax
    jsr         plotRing
    ldx         saveX
next:
    dex
    bpl         loop
    rts

plotRing:
    lda         ringX,x
    sta         plotCol
    lda         ringY,x
    sta         plotRow
    jmp         plotPixel

; screen pixels: inner ring, then outer. The middle is (18.5, 32.5)
ringX:          .byte   24, 24, 22, 21, 19, 16, 15, 13, 13, 13, 15, 16, 18, 21, 22, 24
                .byte   27, 26, 25, 22, 19, 15, 12, 11, 10, 11, 12, 15, 18, 22, 25, 26
ringY:          .byte   33, 36, 39, 40, 41, 40, 39, 36, 32, 29, 26, 25, 24, 25, 26, 29
                .byte   33, 37, 40, 42, 43, 42, 40, 37, 32, 28, 25, 22, 21, 22, 25, 28
.endproc

;-----------------------------------------------------------------------------
; drawStatus
;   One dot per person below the view: gray = still out there, blinking =
;   aboard, their color = safe. All blink when everyone is safe
;-----------------------------------------------------------------------------
STATUS_LINE         = $750 + 16             ; text row 22

.proc drawStatus
    ldx         #PEOPLE-1
loop:
    lda         persState,x
    cmp         #PERSON_ABOARD
    beq         blink
    cmp         #PERSON_WAIT
    beq         out
    lda         safeCount
    cmp         #PEOPLE
    bne         on
blink:
    lda         time0
    and         #%1000
    bne         on
out:
    lda         #$05
    bne         draw                        ; always
on:
    lda         familyTop
draw:
    ldy         statusColumn,x
    pha
    lda         drawPage
    bne         :+
    pla
    sta         STATUS_LINE,y
    dex
    bpl         loop
    rts
:
    pla
    sta         STATUS_LINE+$400,y
    dex
    bpl         loop
    rts

statusColumn:   .byte   0,2,4,6,8
.endproc

;-----------------------------------------------------------------------------
; drawMiniMap
;   The whole cave in the margin right of the view, 3 columns by 36 rows:
;   the ship (blinking), the pads, the people still waiting, and the exit
;   (blinking) once it's open. Only redrawn when something changes. miniRow
;   (genMap.py) is the screen row for each 8 map rows
;-----------------------------------------------------------------------------
MINI_LEFT           = 37

.proc drawMiniMap

    clc                                     ; middle of the ship
    lda         worldY0
    adc         #SHIP_VIEW_Y+3
    tay
    lda         worldY1
    adc         #0
    jsr         rowFor
    cmp         miniShipRow
    beq         :+
    sta         miniShipRow
    lda         #2
    sta         miniDirty
:
    clc
    lda         worldX
    adc         #SHIP_VIEW_X+3
    and         #MAP_COLUMNS-1
    jsr         columnFor
    cmp         miniShipCol
    beq         :+
    sta         miniShipCol
    lda         #2
    sta         miniDirty
:
    lda         time0
    and         #%10000
    cmp         miniBlink
    beq         :+
    sta         miniBlink
    lda         #2
    sta         miniDirty
:
    lda         miniDirty
    bne         :+
    rts
:
    dec         miniDirty

    lda         #0                          ; clear it
    ldx         drawPage
    beq         usePage1
    jmp         clear2
usePage1:
    .repeat ::MAP_LINES, I
    .repeat 3, C
    sta         $400 + ((I+::MAP_SCREEN_TOP) .mod 8)*$80 + ((I+::MAP_SCREEN_TOP)/8)*$28 + ::MINI_LEFT + C
    .endrepeat
    .endrepeat
    jmp         pads
clear2:
    .repeat ::MAP_LINES, I
    .repeat 3, C
    sta         $800 + ((I+::MAP_SCREEN_TOP) .mod 8)*$80 + ((I+::MAP_SCREEN_TOP)/8)*$28 + ::MINI_LEFT + C
    .endrepeat
    .endrepeat

pads:
    lda         #PAD_COLOR
    sta         plotColor
    ldx         padLast
:
    lda         floorMiniY,x
    sta         plotRow
    lda         floorMiniX,x
    sta         plotCol
    jsr         plotPixel
    dex
    bpl         :-

    lda         familyColor
    sta         plotColor
    ldx         #PEOPLE-1
people:
    lda         persState,x
    bne         next                        ; aboard or safe
    lda         persMiniY,x
    sta         plotRow
    lda         persMiniX,x
    sta         plotCol
    jsr         plotPixel
next:
    dex
    bpl         people

    lda         miniBlink
    beq         exitDot                     ; the ship and the exit take turns
    lda         #$ff
    sta         plotColor
    lda         miniShipRow
    sta         plotRow
    lda         miniShipCol
    sta         plotCol
    jmp         plotPixel
exitDot:
    lda         safeCount
    cmp         #PEOPLE
    bne         :+
    lda         #BARRIER_COLOR
    sta         plotColor
    lda         floorMiniY+FLOOR_EXIT
    sta         plotRow
    lda         floorMiniX+FLOOR_EXIT
    sta         plotCol
    jmp         plotPixel
:
    rts

rowFor:                                     ; Y, A = map row (low, high)
    asl
    asl
    asl
    asl
    asl
    sta         rowBits
    tya
    lsr
    lsr
    lsr
    ora         rowBits
    tay
    lda         miniRow,y
    rts

columnFor:                                  ; A = map column. Keeps X
    cmp         #43
    bcs         :+
    lda         #MINI_LEFT
    rts
:
    cmp         #86
    lda         #MINI_LEFT+1
    adc         #0
    rts

rowBits:        .byte   0
.endproc

;-----------------------------------------------------------------------------
; checkCrash
;   Called with collisionResult set, before the collision changes the speed.
;   Carry set = hit too hard
;-----------------------------------------------------------------------------
LAND_SPEED          = 150           ; 1/256 pixel per frame: down, both feet
WALLS_CRASH         = 0             ; 0: walls and ceilings only bump (easy cave)
CRASH_SIDE          = 90            ;   sideways (the most is MAX_SIDE)
CRASH_UP            = 95            ;   into the ceiling (the most: MAX_SPEED)

.proc checkCrash
    lda         collisionResult
    and         #%10000                     ; feet
    beq         notFeet
    lda         collisionResult
    and         #%01000                     ; the middle too
    bne         feet
    lda         collisionResult
    and         #COLLISION_LEFT | COLLISION_RIGHT
    cmp         #COLLISION_LEFT | COLLISION_RIGHT
    bne         notFeet                     ; one foot: slides off
feet:
    lda         vecY1
    bmi         notFeet
    bne         crash
    lda         vecY0
    cmp         #LAND_SPEED+1
    bcs         crash
notFeet:
.if ::WALLS_CRASH
    lda         collisionResult
    and         #COLLISION_TOP
    beq         notTop
    lda         vecY1
    bpl         notTop
    lda         vecY0
    cmp         #256-CRASH_UP
    bcc         crash
notTop:
    lda         collisionResult
    and         #COLLISION_LEFT
    beq         notLeft
    lda         vecX1
    bpl         notLeft
    lda         vecX0
    cmp         #256-CRASH_SIDE
    bcc         crash
notLeft:
    lda         collisionResult
    and         #COLLISION_RIGHT
    beq         safe
    lda         vecX1
    bmi         safe
    lda         vecX0
    cmp         #CRASH_SIDE+1
    bcs         crash
safe:
.endif
    clc
    rts
crash:
    sec                                     ; the barrier in the pit is soft
    lda         floorY0+FLOOR_PIT
    sbc         worldY0
    tay
    lda         floorY1+FLOOR_PIT
    sbc         worldY1
    bne         hard
    cpy         #SHIP_FEET-1
    bcc         hard
    cpy         #SHIP_FEET+2
    bcs         hard
    clc
    rts
hard:
    sec
    rts
.endproc

;-----------------------------------------------------------------------------
; startCrash - stop the ship and blow it up; the main loop then restarts it
;-----------------------------------------------------------------------------
CRASH_TIME          = 60            ; frames

.proc startCrash
    lda         #CRASH_TIME
    sta         crashTimer
    lda         #0
    sta         vecX0
    sta         vecX1
    sta         vecY0
    sta         vecY1
    sta         thrusting
    lda         #GRAVITY                    ; not landed
    sta         gravityVec
    lda         #$ff
    sta         onPad
    jsr         losePeople
    ldx         #SOUND_CRASH
    jmp         playSoundOverride
.endproc

;-----------------------------------------------------------------------------
; drawExplosion - 8 sparks flying out, and 8 slower ones
;-----------------------------------------------------------------------------
.proc drawExplosion
    lda         #CRASH_TIME
    sec
    sbc         crashTimer
    lsr
    lsr
    sta         size                        ; 0..14
    tax
    lda         sparkColor,x
    beq         done
    sta         plotColor
    jsr         sparks
    lsr         size
sparks:
    ldx         #7
loop:
    ldy         #18
    lda         sparkX,x
    jsr         offset
    cmp         #MAP_SCREEN_LEFT
    bcc         next
    cmp         #MAP_SCREEN_RIGHT
    bcs         next
    sta         plotCol
    ldy         #32
    lda         sparkY,x
    jsr         offset
    cmp         #MAP_SCREEN_TOP*2
    bcc         next
    cmp         #MAP_SCREEN_BOTTOM*2
    bcs         next
    sta         plotRow
    jsr         plotPixel
next:
    dex
    bpl         loop
done:
    rts

offset:                                     ; A = Y + size * sign of A
    sty         middle
    tay
    beq         still
    bmi         minus
    lda         middle
    clc
    adc         size
    rts
minus:
    lda         middle
    sec
    sbc         size
    rts
still:
    lda         middle
    rts

middle:         .byte   0
size:           .byte   0
sparkX:         .byte   1, 1, 0, $ff, $ff, $ff, 0, 1
sparkY:         .byte   0, 1, 1, 1, 0, $ff, $ff, $ff
sparkColor:     .byte   $FF, $FF, $DD, $DD, $DD, $99, $99, $99, $99, $11, $11, $11, 0, 0, 0, 0
.endproc

;-----------------------------------------------------------------------------
; Globals
;-----------------------------------------------------------------------------
persState:      .res    PEOPLE
persX:          .res    PEOPLE
persDist:       .res    PEOPLE
persDir:        .res    PEOPLE
miniDirty:      .byte   2           ; pages where the mini map must be redrawn
miniShipRow:    .byte   0
miniShipCol:    .byte   0
miniBlink:      .byte   0
aboard:         .byte   0
safeCount:      .byte   0
onPad:          .byte   $ff         ; pad the ship stands on, $FF = none
lastPad:        .byte   0           ; checkpoint
crashTimer:     .byte   0           ; frames until the ship is back
strandTimer:    .byte   0
shipX:          .byte   0
walkTimer:      .byte   1
unloadTimer:    .byte   1
scanPerson:     .byte   0
sweepTimer:     .byte   1
sweepDir:       .byte   0
blipDir:        .byte   0, 0        ; 0..15, +16 = outer ring
blipTimer:      .byte   0, 0
plotCol:        .byte   0
plotRow:        .byte   0
plotColor:      .byte   0
plotOdd:        .byte   0
saveX:          .byte   0
familyColor:    .byte   0           ; this cave's family, both digits
familyTop:      .byte   0           ; only the top pixel
