;-----------------------------------------------------------------------------
; Paul Wasson - 2024
;-----------------------------------------------------------------------------
; GR Lib
; Collection of lo-res graphic routines

shapeWidth          :=  $fc
shapeHeightBytes    :=  $fd
shapeOffset         :=  $ec

;-----------------------------------------------------------------------------
; Wait
;   Interruptable delay
;-----------------------------------------------------------------------------

.proc wait
    ; wait at most 3 miliseconds
    ; 231 * 13 =~ 3000
    ldx         #230
:
    lda         KBD             ; 4
    bmi         doneWait        ; 2 (not taken)
    nop                         ; 2
    dex                         ; 2
    bne         :-              ; 3 (taken)
doneWait:
    rts
.endproc

;-----------------------------------------------------------------------------
; Clear screen
;   Choose screen based on draw page
;   Set even bytes to bg0 and odd bytes to bg1
;-----------------------------------------------------------------------------
.proc clearScreen
    ldx         #120-1
    lda         drawPage
    beq         clear0

clear1:
    lda         bg1         ; odd
    sta         $800,x
    sta         $880,x
    sta         $900,x
    sta         $980,x
    sta         $A00,x
    sta         $A80,x
    sta         $B00,x
    sta         $B80,x
    dex
    lda         bg0         ; even
    sta         $800,x
    sta         $880,x
    sta         $900,x
    sta         $980,x
    sta         $A00,x
    sta         $A80,x
    sta         $B00,x
    sta         $B80,x
    dex
    bpl         clear1
    rts

clear0:
    lda         bg1         ; odd
    sta         $400,x
    sta         $480,x
    sta         $500,x
    sta         $580,x
    sta         $600,x
    sta         $680,x
    sta         $700,x
    sta         $780,x
    dex
    lda         bg0         ; even
    sta         $400,x
    sta         $480,x
    sta         $500,x
    sta         $580,x
    sta         $600,x
    sta         $680,x
    sta         $700,x
    sta         $780,x
    dex
    bpl         clear0
    rts

.endproc

;-----------------------------------------------------------------------------
; Clear mixed text
;   Writes the passed in value in A to the lower 4 lines on the page
;   pointed to by drawPage
;-----------------------------------------------------------------------------
.proc clearMixedText
    ldx         #40-1
    ldy         drawPage
    beq         clear0

clear1:
    sta         $0A50,x
    sta         $0AD0,x
    sta         $0B50,x
    sta         $0BD0,x
    dex
    bpl         clear1
    rts

clear0:
    sta         $0650,x
    sta         $06D0,x
    sta         $0750,x
    sta         $07D0,x
    dex
    bpl         clear0
    rts
.endproc

;-----------------------------------------------------------------------------
; Screen flip
;   Performs the following
;       swaps the current displaying page
;       set drawPage
;       copies the newly displaying page to other page for updating
;       reads paddles
;-----------------------------------------------------------------------------
.proc screenFlip

PADDLE_TAP_1        =   14
PADDLE_TAP_2        =   28
PADDLE_FINAL        =   120

    ; Start joystick read
    ldx         #0
    stx         paddleX
    stx         paddleY
    sta         GCRESET

    ; Switch page
    lda         #PADDLE_TAP_1
    sta         compare
    lda         PAGE2           ; bit 7 = page2 displayed
    bmi         switchTo1

    ; switch page 2
    bit         HISCR           ; display high screen
    lda         #$00            ; update low screen
    sta         drawPage

    ; copy page 2 to page 1
:                               ; loop = 9*8 + 9 = 81 cycles
    lda         $800,x          ; 4 cycles
    sta         $400,x          ; 5 cycles
    lda         $880,x
    sta         $480,x
    lda         $900,x
    sta         $500,x
    lda         $980,x
    sta         $580,x
    lda         $A00,x
    sta         $600,x
    lda         $A80,x
    sta         $680,x
    lda         $B00,x
    sta         $700,x
    lda         $B80,x
    sta         $780,x
    inx                         ; 2 cycles
    cpx         compare         ; 4 cycles
    bne         :-              ; 3 cycles (taken, not across pages)
    jsr         update
    bne         :-
    rts

switchTo1:
    bit         LOWSCR          ; display low screen
    lda         #$04            ; update high screen
    sta         drawPage

    ; copy page 1 to page 2
:
    lda         $400,x
    sta         $800,x
    lda         $480,x
    sta         $880,x
    lda         $500,x
    sta         $900,x
    lda         $580,x
    sta         $980,x
    lda         $600,x
    sta         $A00,x
    lda         $680,x
    sta         $A80,x
    lda         $700,x
    sta         $B00,x
    lda         $780,x
    sta         $B80,x
    inx                         ; 2 cycles
    cpx         compare         ; 4 cycles
    bne         :-              ; 3 cycles (taken, not across pages)
    jsr         update
    bne         :-
    rts

update:
    ; check if done
    cpx         #PADDLE_FINAL
    bne         :+
    lda         #0
    rts
:

    ; update joystick (two times)
    lda         GC0
    bpl         :+
    inc         paddleX
:
    lda         GC1
    bpl         :+
    inc         paddleY
:

    ; tap1 -> tap2
    cpx         #PADDLE_TAP_1
    bne         :+
    lda         #PADDLE_TAP_2
    sta         compare
    rts
:
    ; tap2 -> screen_right
    lda         #PADDLE_FINAL
    sta         compare
    rts

compare:        .byte   0

.endproc


;-----------------------------------------------------------------------------
; drawPattern
;   Draw a horizontal pattern starting at curX,curY
;       Y rounded to nearest row/2
;
;   Pass pre-define pattern in X
;-----------------------------------------------------------------------------
.proc drawPattern
    lda         curY
    lsr                         ; divide by 2
    tay
    lda         curX
    clc
    adc         lineOffset,y
    sta         screenPtr0
    lda         linePage,y
    adc         drawPage
    sta         screenPtr1

    ldy         #0
loop:
    lda         patternTable,x
    bne         :+
    rts                         ; all done
:
    sta         (screenPtr0),y
    inx
    iny
    bne         loop

.endproc

;-----------------------------------------------------------------------------
; drawDot
;   Draw pixel at curX, curY of color passed in by A
;-----------------------------------------------------------------------------
.proc drawDot
    sta         tempZP
    and         #$0f
    sta         color+0
    lda         tempZP
    and         #$f0
    sta         color+1
    lda         curY
    lsr                         ; divide by 2
    tay
    lda         curX
    clc
    adc         lineOffset,y
    sta         screenPtr0
    lda         linePage,y
    adc         drawPage
    sta         screenPtr1
    ldy         #0
    lda         curY
    and         #1
    tax
    lda         (screenPtr0),y
    and         mask,x
    ora         color,x
    sta         (screenPtr0),y
    rts

mask:           .byte   $f0,$0f
color:          .byte   $0e,$e0
.endProc

;-----------------------------------------------------------------------------
; getBG
;   return background byte at curX,curY
;-----------------------------------------------------------------------------
.proc getBG
    lda         curY
    lsr                         ; divide by 2
    tay
    lda         curX
    clc
    adc         lineOffset,y
    sta         screenPtr0
    lda         linePage,y
    adc         drawPage
    sta         screenPtr1
    ldy         #0
    lda         (screenPtr0),y
    rts
.endProc

;-----------------------------------------------------------------------------
; Set Screen Ptr
;   uses tempZP for Y (byte) and tileX for X.
;   doesn't change X register
;-----------------------------------------------------------------------------
.proc setScreenPtr
    ; calculate screen pointer
    ldy         tempZP          ; copy of tileY
    lda         tileX
    clc
    adc         lineOffset,y    ; + lineOffset
    sta         screenPtr0
    lda         linePage,y
    adc         drawPage        ; previous carry should be clear
    sta         screenPtr1
    rts
.endproc

;-----------------------------------------------------------------------------
; Draw shape -- draw lores shape starting at any x,y
;
;  tileX, tileY and tilePtr must be set before calling
;
;  tileX, tileY are pixel coordinates.
;
;  Each shape is defined twice: once starting at at even row and once starting
;  at an odd row.
;
;  Draw lores shape defined by
;  0         - width (pixels)
;  1         - height (pixels)
;  2         - offset to shifted data in bytes
;  3+        - data bytes starting on even row
;  3+offset+ - data bytes starting on odd row
;
;  Total size must be <= 256 bytes and all data on same page
;-----------------------------------------------------------------------------

.proc drawShape

    ldy         #0
    lda         (tilePtr0),y
    sta         shapeWidth
    inc         tilePtr0

    lda         (tilePtr0),y
    sta         shapeHeight
    clc
    adc         #1
    lsr
    sta         shapeHeightBytes
    inc         tilePtr0

    lda         (tilePtr0),y
    sta         shapeOffset
    inc         tilePtr0

    lda         tileY
    eor         shapeHeight
    and         #1
    sta         shapeMaskLast

    ; setup even case, then overwrite if off
    lda         tileY
    lsr
    sta         tempZP
    bcc         even

    clc
    lda         shapeOffset
    adc         tilePtr0
    sta         tilePtr0

    ; first row -- mask upper pixel
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopFirst:
    lda         (screenPtr0),y
    and         #$0F            ; keep upper pixel
    sta         tempZP
    lda         (tilePtr0),y
    and         #$F0            ; use lower pixel
    ora         tempZP
    sta         (screenPtr0),y
    dey
    bpl         loopFirst

    lda         tilePtr0
    adc         shapeWidth
    sta         tilePtr0

    lda         tileY
    lsr
    sta         tempZP
    inc         tempZP

    dec         shapeHeightBytes    ; 1 row done
    bne         :+                  ; never equal, and never -2

even:
    lda         shapeMaskLast
    beq         :+
    dec         shapeHeightBytes
:
    ldx         shapeHeightBytes

loopY:
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopX:
    lda         (screenPtr0),y
    lda         (tilePtr0),y
    sta         (screenPtr0),y
    dey
    bpl         loopX

    lda         tilePtr0
    adc         shapeWidth
    sta         tilePtr0

    inc         tempZP          ; next line

    dex
    bne         loopY

    lda         shapeMaskLast
    bne         lastLine
    rts                         ; Done

lastLine:
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopLast:
    lda         (screenPtr0),y
    and         #$F0            ; keep lower pixel
    sta         tempZP
    lda         (tilePtr0),y
    and         #$0F            ; use upper pixel
    ora         tempZP
    sta         (screenPtr0),y
    dey
    bpl         loopLast

    rts

shapeHeight:        .byte       0
shapeMaskLast:      .byte       0

.endProc

;-----------------------------------------------------------------------------
; Erase shape -- fill shape size with background color at tileX, tileY
; (tilePtr not changed)
; Use BG0 for even rows
;     BG1 for odd rows
;     BG2 for both
;-----------------------------------------------------------------------------

.proc eraseShape

    ldy         #0
    lda         (tilePtr0),y
    sta         shapeWidth
    iny
    lda         (tilePtr0),y
    sta         shapeHeight

    lda         tileY
    lsr
    sta         tempZP
    bcc         even

    ; first row -- mask upper pixel
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopFirst:
    lda         (screenPtr0),y
    and         #$0F            ; keep upper pixel
    ora         bg1             ; lower background
    sta         (screenPtr0),y
    dey
    bpl         loopFirst
    dec         shapeHeight     ; 1 pixel row done
    inc         tempZP          ; next row

even:

loopY:
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopX:
    lda         bg2             ; background
    sta         (screenPtr0),y
    dey
    bpl         loopX
    inc         tempZP          ; next line

    dec         shapeHeight
    dec         shapeHeight     ; 2 pixel rows done
    lda         shapeHeight
    beq         done
    cmp         #1
    bne         loopY

    ; 1 row left
lastLine:
    jsr         setScreenPtr

    ldy         shapeWidth
    dey

loopLast:
    lda         (screenPtr0),y
    and         #$F0            ; keep lower pixel
    ora         bg0             ; upper background
    sta         (screenPtr0),y
    dey
    bpl         loopLast
done:
    rts

shapeHeight:        .byte       0

.endProc

;-----------------------------------------------------------------------------
; Draw Masked shape -- draw lores masked shape starting at any x,y
;
;   tileX, tileY, shapeWidth, shapeHeightBytes, shapeOffset, tilePtr
;       and maskPtr must be set before calling
;
;  tileX, tileY are pixel coordinates.
;
;  Each shape and mask is defined twice: once starting at at even row and once starting
;  at an odd row.  Mask data doesn't include 3-byte header.
;  Assumes mask handles even/odd rows.
;
;  Draw lores shape/mask defined by
;  0         - width (pixels) *
;  1         - height (pixels) -- must be / 2 *
;  2         - offset to shifted data in bytes *
;  3+        - data bytes starting on even row
;  3+offset+ - data bytes starting on odd row
;
;  * mask data doesn't include first 3 bytes
;
;  Total size must be <= 256 bytes and all data on same page
;-----------------------------------------------------------------------------

.proc drawMaskedShape

    ; check for odd
    lda         tileY
    lsr
    sta         tempZP
    bcc         :+              ; no carry = even

    ; update pointer to odd data
    clc
    lda         tilePtr0
    adc         shapeOffset
    sta         tilePtr0
    lda         maskPtr0
    adc         shapeOffset
    sta         maskPtr0
:

    ldx         shapeHeightBytes
loopY:
    jsr         setScreenPtr    ; assume carry cleared after call
    ldy         shapeWidth
    dey

loopX:
    lda         (screenPtr0),y
    and         (maskPtr0),y
    ora         (tilePtr0),y
    sta         (screenPtr0),y
    dey
    bpl         loopX

    lda         tilePtr0
    adc         shapeWidth
    sta         tilePtr0

    lda         maskPtr0
    adc         shapeWidth
    sta         maskPtr0

    inc         tempZP          ; next line

    dex
    bne         loopY

    rts                         ; Done

.endProc

;-----------------------------------------------------------------------------
; Draw Image (2B)
;
;   Draw a compress image where each pixel used 2 bits to index a color
;
;   tileX, tileY and tilePtr must be set before calling
;
;       tileX - pixel horizontal offet [0..40-width]
;       tileY - byte veritcal offset (pixel * 2) [0..24-height]
;
;   Image format (bytes):
;   0           - width: number pixels wide (must be multiple of 2)
;   1           - heigh: number of pixels high (must be multiple of 2)
;   2..N        - width*height bytes of data
;
;   Max size: width/2*height/2+2 <= 256
;       This is just under 32x32 pixels, so a large portion of the screen
;
;   For example, 20x20 pixels: 20/2*20/2+2 = 102 bytes
;-----------------------------------------------------------------------------

.proc drawImage2B

    ldy         #0
    lda         (tilePtr0),y
    sta         lastCol
    ldy         #1
    lda         (tilePtr0),y
    clc
    adc         tileY
    sta         lastRow

    lda         #2
    sta         dataIndex

    ; set screen pointer
    lda         tileY
    sta         tempZP          ; copy tileY

colLoop:
    jsr         setScreenPtr    ; set screenPtr

    lda         #0
    sta         screenOffset
rowLoop:
    ldy         dataIndex
    lda         (tilePtr0),y
    sta         pixelData

    ldy         screenOffset

    ; draw 2 bytes (4 pixels)
    jsr         drawByte
    jsr         drawByte

    inc         dataIndex
    inc         screenOffset
    inc         screenOffset
    lda         screenOffset
    cmp         lastCol
    bne         rowLoop

    inc         tempZP
    lda         tempZP
    cmp         lastRow
    bne         colLoop
    rts

drawByte:
    lda         pixelData
    and         #$f
    tax
    lda         color2B,x
    sta         (screenPtr0),y
    lsr         pixelData
    lsr         pixelData
    lsr         pixelData
    lsr         pixelData
    iny
    rts

lastCol:        .byte       0
lastRow:        .byte       0
width:          .byte       0
pixelData:      .byte       0
screenOffset:   .byte       0
dataIndex:      .byte       0

.endProc

;-----------------------------------------------------------------------------
; shiftBox - shift pixels in a box to the left
;   Parameters:
;       boxLeft      - first column to be updated
;       boxRight     - last column to copy, this column is not changed
;       boxTop       - top row (1 byte / 2 pixels) range 0..23
;       boxBottom    -                             range 1..24
;-----------------------------------------------------------------------------
.proc shiftBox

    lda         boxTop
    sta         tempZP
    lda         #0
    sta         tileX

rowLoop:
    jsr         setScreenPtr
    ldy         boxLeft
columnLoop:
    iny
    lda         (screenPtr0),y
    dey
    sta         (screenPtr0),y
    iny
    cpy         boxRight
    bne         columnLoop

    inc         tempZP
    lda         tempZP
    cmp         boxBottom
    bcc         rowLoop
    rts

.endproc

boxLeft:        .byte   0
boxRight:       .byte   39
boxTop:         .byte   20
boxBottom:      .byte   24

;-----------------------------------------------------------------------------
; Read Joystick
;   Read both paddles in a constant time routine
;   Range is $00 .. $6B (107) since sampled less often than PREAD
;   Range measured on AppleWin, but assumed similar to real HW.
;-----------------------------------------------------------------------------
PADDLE_MAX      = $6B
.align 64               ; For timing, make sure branches don't cross pages

.proc readJoystick

    lda         #0
    sta         paddleX
    sta         paddleY
    sta         GCRESET
    ldx         #PADDLE_MAX

loop:
    lda         GC0
    bpl         done0
    inc         paddleX
read1:
    lda         GC1         ; 4 cycles
    bpl         done1       ; 2 cycles (+1 for taken)
    inc         paddleY     ; 6 cycle
finish:
    dex
    bne         loop
    rts

done0:                      ; +1 cycle for taken branch
    nop                     ; +2
    jmp         read1       ; +3 = 6 (same as inc above)
done1:
    nop
    jmp         finish

.endproc

paddleX:        .byte       0
paddleY:        .byte       0

;-----------------------------------------------------------------------------
; Lookup Tables
;-----------------------------------------------------------------------------
.align 256

PATTERN_LINE_LEFT       = patternTable0 - patternTable
PATTERN_LINE_MIDDLE     = patternTable1 - patternTable
PATTERN_LINE_RIGHT      = patternTable2 - patternTable
PATTERN_SIDE            = patternTable3 - patternTable
PATTERN_SIDE_TEXT       = patternTable4 - patternTable
PATTERN_GRAY_BRICK      = patternTable5 - patternTable
PATTERN_BLUE_BRICK      = patternTable6 - patternTable

patternTable:
patternTable0:  .byte   $f5,$ff,$00                 ; line left
patternTable1:  .byte   $ff,$ff,$ff,$ff,$00         ; line middle
patternTable2:  .byte   $ff,$f5,$00                 ; line right
patternTable3:  .byte   $ff,$ff,$00                 ; side
patternTable4:  .byte   $20,$20,$00                 ; side (text)
patternTable5:  .byte   $88,$58,$58,$58,$00         ; gray brick
patternTable6:  .byte   $26,$62,$26,$62,$00         ; blue brick

lineOffset:
    .byte   <$0400      ; 0
    .byte   <$0480      ; 1
    .byte   <$0500      ; 2
    .byte   <$0580      ; 3
    .byte   <$0600      ; 4
    .byte   <$0680      ; 5
    .byte   <$0700      ; 6
    .byte   <$0780      ; 7
    .byte   <$0428      ; 8
    .byte   <$04A8      ; 9
    .byte   <$0528      ; 10
    .byte   <$05A8      ; 11
    .byte   <$0628      ; 12
    .byte   <$06A8      ; 13
    .byte   <$0728      ; 14
    .byte   <$07A8      ; 15
    .byte   <$0450      ; 16
    .byte   <$04D0      ; 17
    .byte   <$0550      ; 18
    .byte   <$05D0      ; 19
    .byte   <$0650      ; 20
    .byte   <$06D0      ; 21
    .byte   <$0750      ; 22
    .byte   <$07D0      ; 23

linePage:
    .byte   >$0400      ; 0
    .byte   >$0480      ; 1
    .byte   >$0500      ; 2
    .byte   >$0580      ; 3
    .byte   >$0600      ; 4
    .byte   >$0680      ; 5
    .byte   >$0700      ; 6
    .byte   >$0780      ; 7
    .byte   >$0428      ; 8
    .byte   >$04A8      ; 9
    .byte   >$0528      ; 10
    .byte   >$05A8      ; 11
    .byte   >$0628      ; 12
    .byte   >$06A8      ; 13
    .byte   >$0728      ; 14
    .byte   >$07A8      ; 15
    .byte   >$0450      ; 16
    .byte   >$04D0      ; 17
    .byte   >$0550      ; 18
    .byte   >$05D0      ; 19
    .byte   >$0650      ; 20
    .byte   >$06D0      ; 21
    .byte   >$0750      ; 22
    .byte   >$07D0      ; 23


COLOR_2B_0 = 0      ; black
COLOR_2B_1 = 5      ; gray
COLOR_2B_2 = 9      ; orange
COLOR_2B_3 = 15     ; white

color2B:
    .byte   COLOR_2B_0*16+COLOR_2B_0,COLOR_2B_0*16+COLOR_2B_1,COLOR_2B_0*16+COLOR_2B_2,COLOR_2B_0*16+COLOR_2B_3
    .byte   COLOR_2B_1*16+COLOR_2B_0,COLOR_2B_1*16+COLOR_2B_1,COLOR_2B_1*16+COLOR_2B_2,COLOR_2B_1*16+COLOR_2B_3
    .byte   COLOR_2B_2*16+COLOR_2B_0,COLOR_2B_2*16+COLOR_2B_1,COLOR_2B_2*16+COLOR_2B_2,COLOR_2B_2*16+COLOR_2B_3
    .byte   COLOR_2B_3*16+COLOR_2B_0,COLOR_2B_3*16+COLOR_2B_1,COLOR_2B_3*16+COLOR_2B_2,COLOR_2B_3*16+COLOR_2B_3
