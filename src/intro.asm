;-----------------------------------------------------------------------------
; Paul Wasson - 2026
;-----------------------------------------------------------------------------
; Nibble in Space: the intro and title
;
;   jsr intro           once at the start, before the game
;
;   Nibble (the white dot) runs in, jumps into the ship and takes off, so you
;   know who the white dot in the windshield is. Any key or button skips it.
;
;   The scene (title, stars, ground) is drawn once and kept in introBuffer.
;   Each frame copies it to the page being drawn, then adds what moves. It's
;   a list of steps, each calling introFrame, so timing is easy to change.
;-----------------------------------------------------------------------------

introBuffer         := mapRing      ; 24 lines of 40 bytes: free until the game starts

INTRO_GROUND        = 40            ; first row of the ground
INTRO_SHIP_X        = 24
INTRO_SHIP_Y        = INTRO_GROUND-6
INTRO_STEP          = 3             ; frames per step of Nibble's path
INTRO_LIFT          = 3             ; added to the speed up each frame (1/256 row)
INTRO_HIDDEN        = $ff           ; introX when Nibble isn't outside

INTRO_TITLE_ROW1    = 3
INTRO_TITLE_ROW2    = 12
INTRO_TITLE_COLOR1  = $FF           ; both digits
INTRO_TITLE_COLOR2  = $66

; Copy the 24 lines of the buffer to or from a page
.macro IntroCopy page, toScreen
.local loop, done
    ldx         #39
loop:
    .repeat 24, I
    .if toScreen
    lda         introBuffer+I*40,x
    sta         page + (I .mod 8)*$80 + (I/8)*$28,x
    .else
    lda         page + (I .mod 8)*$80 + (I/8)*$28,x
    sta         introBuffer+I*40,x
    .endif
    .endrepeat
    dex
    bmi         done
    jmp         loop
done:
.endmacro

;-----------------------------------------------------------------------------
; intro
;-----------------------------------------------------------------------------
.proc intro

    tsx                                 ; a key or button leaves from anywhere
    stx         introStack
    jsr         introScene

    lda         #INTRO_HIDDEN
    sta         introX
    lda         #0
    sta         introAboard
    sta         introThrust
    sta         introArmed
    sta         introSpeed
    sta         introShipSub
    lda         #INTRO_SHIP_Y
    sta         introShipY
    sta         KBDSTRB

    ldx         #SOUND_WAKEUP
    jsr         playSound
    lda         #75                     ; the title and the empty ship
    jsr         introWait

    ldx         #0                      ; Nibble runs in
run:
    cpx         #INTRO_ROCK_HOP
    bne         :+
    jsr         hop
:
    jsr         step
    cpx         #INTRO_RUN_STEPS
    bne         run

    stx         introIndex              ; stops, looks at the ship...
    lda         #35
    jsr         introWait
    ldx         introIndex
    jsr         hop                     ; ...and jumps in
jump:
    jsr         step
    cpx         #INTRO_PATH_STEPS
    bne         jump

    lda         #INTRO_HIDDEN
    sta         introX
    inc         introAboard
    ldx         #SOUND_BOARD
    jsr         playSound
    lda         #50
    jsr         introWait

    inc         introThrust             ; the engine starts
    lda         #40
    jsr         introWait

lift:                                   ; up, faster and faster
    clc
    lda         introSpeed
    adc         #INTRO_LIFT
    bcs         :+                      ; (at most 1 row a frame)
    sta         introSpeed
:
    sec
    lda         introShipSub
    sbc         introSpeed
    sta         introShipSub
    bcs         :+
    dec         introShipY
:
    lda         #1
    jsr         introWait
    lda         introShipY
    cmp         #256-9                  ; ship and flame are off the top
    bne         lift

    lda         #0
    sta         introThrust
    lda         #30
    jsr         introWait
    jmp         introDone

hop:                                    ; keeps X
    stx         introIndex
    ldx         #SOUND_HOP
    jsr         playSound
    ldx         introIndex
    rts

step:                                   ; to step X of the path, X = the next
    lda         introPathX,x
    sta         introX
    lda         introPathY,x
    sta         introY
    inx
    stx         introIndex
    lda         #INTRO_STEP
    jsr         introWait
    ldx         introIndex
    rts

.endproc

;-----------------------------------------------------------------------------
; introWait - A = how many frames to show
;-----------------------------------------------------------------------------
.proc introWait
    sta         introCount
:
    jsr         introFrame
    dec         introCount
    bne         :-
    rts
.endproc

;-----------------------------------------------------------------------------
; introSkip - leave from anywhere. introDone - leave both pages black
;-----------------------------------------------------------------------------
.proc introSkip
    ldx         introStack
    txs
.endproc                                ; fall through

.proc introDone
    lda         #0
    sta         bg0
    sta         bg1
    jsr         clearPage
clearPage:                              ; both pages: this runs twice
    jsr         clearScreen
    lda         #0
    jsr         clearMixedText
    lda         drawPage
    eor         #$04
    sta         drawPage
    rts
.endproc

;-----------------------------------------------------------------------------
; introFrame - draw a frame, show it and check for a key or button
;-----------------------------------------------------------------------------
.proc introFrame

    bit         GCRESET                 ; clears the IIc's VBL flag
    lda         drawPage
    beq         page1
    jmp         page2
page1:
    IntroCopy   $400, 1
    jmp         drawShip
page2:
    IntroCopy   $800, 1

drawShip:
    ldx         #INTRO_SHIP_PIXELS-1
shipLoop:
    lda         introShipColor,x
    sta         plotColor
    clc
    lda         introShipPY,x
    adc         introShipY
    cmp         #48                     ; above the screen
    bcs         :+
    sta         plotRow
    lda         introShipPX,x
    sta         plotCol
    jsr         plotPixel
:
    dex
    bpl         shipLoop

    lda         introAboard             ; Nibble in the windshield
    beq         outside
    ldx         #INTRO_SHIP_X+3
    lda         introShipY
    clc
    adc         #1
    jmp         drawNibble
outside:
    ldx         introX
    bmi         flame
    lda         introY
drawNibble:
    cmp         #48
    bcs         flame
    stx         plotCol
    sta         plotRow
    lda         #NIBBLE_COLOR
    sta         plotColor
    jsr         plotPixel

flame:
    lda         introThrust
    beq         show
    ldx         #SOUND_ENGINE
    jsr         playSound
    lda         time0                   ; a new shape every 4 frames
    and         #%100
    ora         #%11                    ; pixels 0-3, or 4-7
    tax
    ldy         #4
flameLoop:
    sty         introLoop
    lda         introFlameColor,x
    beq         :+
    sta         plotColor
    clc
    lda         introFlameY,x
    adc         introShipY
    cmp         #INTRO_GROUND
    bcs         :+
    sta         plotRow
    txa
    and         #1
    adc         #INTRO_SHIP_X+2         ; (carry clear)
    sta         plotCol
    jsr         plotPixel
:
    dex
    ldy         introLoop
    dey
    bne         flameLoop
    ; and 2 rows that don't change, next to the ship
    ldx         #3
baseLoop:
    clc
    lda         introShipY
    adc         #4
    cpx         #2                      ; 2, 3: the lower row
    bcc         :+
    adc         #0                      ; (carry set)
:
    cmp         #INTRO_GROUND
    bcs         :+
    sta         plotRow
    txa
    and         #1
    clc
    adc         #INTRO_SHIP_X+2
    sta         plotCol
    lda         #$DD
    sta         plotColor
    jsr         plotPixel
:
    dex
    bpl         baseLoop

show:
    jsr         waitVBL                 ; plays the sound
    inc         time0
    lda         drawPage
    bne         showPage2
    sta         LOWSCR
    lda         #$04
    sta         drawPage
    bne         keys                    ; always
showPage2:
    sta         HISCR
    lda         #$00
    sta         drawPage

keys:
    lda         KBD
    bpl         buttons
    sta         KBDSTRB
    cmp         #KEY_ESC
    bne         skip
    jmp         monitor
buttons:                                ; only one that was up first (a II+
    lda         BUTTON0                 ;   without a joystick reads as down)
    ora         BUTTON1
    bmi         :+
    lda         #1
    sta         introArmed
    rts
:
    lda         introArmed
    bne         skip
    rts
skip:
    jmp         introSkip

.endproc

;-----------------------------------------------------------------------------
; introScene - draw the title, stars and ground, and keep them in introBuffer
;   drawPage must be the hidden page 2
;-----------------------------------------------------------------------------
.proc introScene

    lda         #$04
    sta         drawPage
    lda         #0
    sta         bg0
    sta         bg1
    jsr         clearScreen
    lda         #$44                    ; ground: the last 4 lines
    jsr         clearMixedText
    ldx         #39
    lda         #$4C                    ; grass on top
:
    sta         $A50,x                  ; line 20
    dex
    bpl         :-

    ldx         #INTRO_STARS-1          ; stars, and the rock
starLoop:
    lda         introStarX,x
    sta         plotCol
    lda         introStarY,x
    sta         plotRow
    lda         introStarColor,x
    sta         plotColor
    jsr         plotPixel
    dex
    bpl         starLoop

    lda         #INTRO_TITLE_COLOR1
    sta         plotColor
    lda         #INTRO_TITLE_ROW1
    sta         plotRow
    ldx         #0                      ; byte of introTitle
titleRow:
    lda         #0
    sta         plotCol
titleByte:
    lda         introTitle,x
    sta         introBits
    lda         #8
    sta         introCount
titleBit:
    asl         introBits
    bcc         :+
    jsr         plotPixel
:
    inc         plotCol
    dec         introCount
    bne         titleBit
    inx
    lda         plotCol
    cmp         #40
    bne         titleByte
    inc         plotRow
    cpx         #7*5                    ; the second line
    bne         :+
    lda         #INTRO_TITLE_ROW2
    sta         plotRow
    lda         #INTRO_TITLE_COLOR2
    sta         plotColor
:
    cpx         #14*5
    bne         titleRow

    IntroCopy   $800, 0
    rts

.endproc

; ship, from its top left. The seats are gray, and so is the empty windshield
introShipPX:    .byte   INTRO_SHIP_X+2, INTRO_SHIP_X+3, INTRO_SHIP_X+2, INTRO_SHIP_X+3
                .byte   INTRO_SHIP_X+1, INTRO_SHIP_X+2, INTRO_SHIP_X+3, INTRO_SHIP_X+4
                .byte   INTRO_SHIP_X+1, INTRO_SHIP_X+2, INTRO_SHIP_X+3, INTRO_SHIP_X+4
                .byte   INTRO_SHIP_X+0, INTRO_SHIP_X+5, INTRO_SHIP_X+0, INTRO_SHIP_X+5
INTRO_SHIP_PIXELS   = * - introShipPX
introShipPY:    .byte   0,0,1,1, 2,2,2,2, 3,3,3,3, 4,4,5,5
introShipColor: .byte   SHIP_COLOR, SHIP_COLOR, SHIP_COLOR, SEAT_COLOR
                .byte   SHIP_COLOR, SEAT_COLOR, SEAT_COLOR, SHIP_COLOR
                .res    8, SHIP_COLOR

; flame tip: 2 shapes of 2x2 pixels (0 = none), left and right
introFlameY:    .byte   6,6,7,7,  6,6,7,7
introFlameColor:.byte   $99,$99,$00,$00,  $DD,$99,$99,$99

introStarX:     .byte   1,8,14,20,27,38,36,4,13,33,1,38,18,30,9,10,11,10
INTRO_STARS         = * - introStarX
introStarY:     .byte   1,22,1,24,1,2,23,27,30,31,20,34,20,27,39,39,39,38
introStarColor: .res    14, $55
                .res    4, $33            ; the rock (violet: brown looked like poo)

; Nibble's path: a step every INTRO_STEP frames
introPathX:     .byte   0,1,2,3,4,5,6,7,8,8,9,10,11,12,12,13,13,14,15,16,17,18,19
INTRO_RUN_STEPS     = * - introPathX
                .byte   20,20,21,21,22,22,23,24,25,26,27,27,27
INTRO_PATH_STEPS    = * - introPathX
introPathY:     .byte   39,39,39,39,39,39,39,39,38,37,36,35,35,36,37,38,39,39,39,39,39,39,39
                .byte   38,37,36,35,34,33,32,31,31,31,32,33,34
INTRO_ROCK_HOP      = 8             ; the step where he hops over the rock

introTitle:                             ; 40 pixels a row, 7 rows a line
    .byte       %00000010,%01011101,%11001110,%01000011,%11000000
    .byte       %00000011,%01001001,%00101001,%01000010,%00000000
    .byte       %00000011,%01001001,%00101001,%01000010,%00000000
    .byte       %00000010,%11001001,%11001110,%01000011,%10000000
    .byte       %00000010,%11001001,%00101001,%01000010,%00000000
    .byte       %00000010,%01001001,%00101001,%01000010,%00000000
    .byte       %00000010,%01011101,%11001110,%01111011,%11000000

    .byte       %00111010,%01000011,%10111000,%11000111,%01111000
    .byte       %00010011,%01000100,%00100101,%00101000,%01000000
    .byte       %00010011,%01000100,%00100101,%00101000,%01000000
    .byte       %00010010,%11000011,%00111001,%11101000,%01110000
    .byte       %00010010,%11000000,%10100001,%00101000,%01000000
    .byte       %00010010,%01000000,%10100001,%00101000,%01000000
    .byte       %00111010,%01000111,%00100001,%00100111,%01111000

introStack:     .byte   0
introX:         .byte   0
introY:         .byte   0
introShipY:     .byte   0
introShipSub:   .byte   0
introSpeed:     .byte   0
introAboard:    .byte   0
introThrust:    .byte   0
introArmed:     .byte   0
introIndex:     .byte   0
introCount:     .byte   0
introLoop:      .byte   0
introBits:      .byte   0
