;-----------------------------------------------------------------------------
; Paul Wasson - 2026
;-----------------------------------------------------------------------------
; VBL sync and sound (from Lo-Res Rescue)
;
;   jsr initMachine     once at the start (quitMachine before leaving)
;   jsr waitVBL         once a frame when drawing is done, then flip pages
;   jsr playSound       X = SOUND_*
;
; The sound plays in the time left at the end of each frame: waitVBL toggles
; the speaker while it waits, so sound never costs a frame. Same playSound
; calls as sound.asm: include one or the other (there is no updateSound).
;
; The including file defines DEBUG (1 = count missed frames).
; On a IIc something must read GCRESET every frame (it clears the VBL flag).
;-----------------------------------------------------------------------------

MACHINE_IIE         = 0         ; machineType values
MACHINE_IIC         = 1
MACHINE_IIGS        = 2
MACHINE_IIPLUS      = 3         ; II or II+ (no VBL: a timed wait)

IIPLUS_WAIT         = 8000      ; cycles (a frame is its work + this)
IIPLUS_SILENT_COST  = 11        ; a silent pass, in 5-cycle units
IIPLUS_PLAY_COST    = 16        ; a playing pass, beyond its pitch

IDROUTINE           := $FE1F    ; SEC, JSR: carry clear on a IIgs
ROMID_FBC0          := $FBC0    ; $00 = IIc
MACHID              := $BF98    ; ProDOS machine id (bit 7 = 0: II or II+)
SHADOW              := $C035    ; IIgs: bit 5 = don't shadow text page 2 (ROM 3)

;-----------------------------------------------------------------------------
; initMachine
;   IIgs: 1MHz (paddle taps are cycle counted), shadow text page 2 (ROM 3)
;   IIc:  let the VBL set its flag; the interrupt is masked, never taken
;-----------------------------------------------------------------------------
.proc initMachine

    lda         MACHID
    bmi         :+
    lda         #MACHINE_IIPLUS
    sta         machineType
    rts
:
    sec
    jsr         IDROUTINE
    bcs         notGS

    lda         #MACHINE_IIGS
    sta         machineType
    lda         CYAREG
    sta         savedSpeed
    and         #%01111111
    sta         CYAREG
    lda         SHADOW
    sta         savedShadow
    and         #%11011111
    sta         SHADOW
    rts

notGS:
    lda         ROMID_FBC0
    bne         done                ; IIe

    lda         #MACHINE_IIC
    sta         machineType
    sei
    sta         IOUDISOFF           ; enable access to IOU
    sta         ENVBL
    sta         IOUDISON
    bit         GCRESET             ; clear any pending VBL flag
done:
    rts

.endproc

;-----------------------------------------------------------------------------
; quitMachine - put back what initMachine changed
;-----------------------------------------------------------------------------
.proc quitMachine

    lda         machineType
    cmp         #MACHINE_IIGS
    beq         iigs
    cmp         #MACHINE_IIC
    bne         done
    sta         IOUDISOFF
    sta         DISVBL
    sta         IOUDISON
    bit         GCRESET
    cli
done:
    rts
iigs:
    lda         savedSpeed
    sta         CYAREG
    lda         savedShadow
    sta         SHADOW
    rts

.endproc

;-----------------------------------------------------------------------------
; waitVBL
;   Wait for the start of vertical blank, playing the sound meanwhile
;   IIe:  RDVBLBAR bit 7 is 0 during the blank
;   IIgs: RDVBLBAR bit 7 is 1 during the blank
;   IIc:  RDVBLBAR bit 7 is set at the blank, until GCRESET is read
;-----------------------------------------------------------------------------
.proc waitVBL

.if ::DEBUG
    jsr         checkFrameTime
.endif
    lda         machineType
    beq         iie
    cmp         #MACHINE_IIGS
    beq         iigs
    cmp         #MACHINE_IIPLUS
    beq         iiPlus

iic:
    jsr         soundStep
    lda         RDVBLBAR
    bpl         iic
    jmp         soundTick

iie:
    lda         RDVBLBAR
    bpl         iie                 ; already in blank: wait for the next one
:
    jsr         soundStep
    lda         RDVBLBAR
    bmi         :-
    jmp         soundTick

iigs:
    lda         RDVBLBAR
    bmi         iigs
:
    jsr         soundStep
    lda         RDVBLBAR
    bpl         :-
    jmp         soundTick

iiPlus:
    lda         #<(IIPLUS_WAIT/5)
    sta         plusWait0
    lda         #>(IIPLUS_WAIT/5)
    sta         plusWait1
plusLoop:
    jsr         soundStep
    lda         #IIPLUS_SILENT_COST
    ldx         soundActive
    beq         :+
    lda         soundPitch
    clc
    adc         #IIPLUS_PLAY_COST
:
    eor         #$ff                ; wait -= cost
    sec
    adc         plusWait0
    sta         plusWait0
    lda         plusWait1
    adc         #$ff
    sta         plusWait1
    bcs         plusLoop
    jmp         soundTick

.endproc

.if DEBUG
;-----------------------------------------------------------------------------
; checkFrameTime (debug build)
;   Count frames that didn't fit in missedFrames (stops at 255): already in
;   the blank (or the IIc's flag already set) when the drawing is done.
;   Needs frames whose work is longer than the blank (4,550 cycles)
;-----------------------------------------------------------------------------
.proc checkFrameTime
    lda         machineType
    cmp         #MACHINE_IIPLUS
    beq         done
    cmp         #MACHINE_IIE
    beq         iie
    lda         RDVBLBAR            ; IIc, IIgs
    bmi         missed
    rts
iie:
    lda         RDVBLBAR
    bmi         done
missed:
    inc         missedFrames
    bne         done
    dec         missedFrames
done:
    rts
.endproc

missedFrames:   .byte   0
.endif

;-----------------------------------------------------------------------------
; soundStep
;   If a sound is playing, wait half a period, then toggle the speaker (for
;   noise: toggle or not, at random). Clobbers A, X
;-----------------------------------------------------------------------------
.proc soundStep
    lda         soundActive
    beq         done
    ldx         soundPitch
:
    dex                             ; 5 cycles per count
    bne         :-
    bit         soundLength
    bvs         soft
    bpl         toggle
    lda         soundNoise          ; 8-bit LFSR
    asl
    bcc         :+
    eor         #$1D
:
    sta         soundNoise
    bcc         done
toggle:
    sta         SPEAKER
done:
    rts
soft:                               ; a pulse too short for the speaker to
    sta         SPEAKER             ;   move far: much quieter
    nop
    nop
    nop
    nop
    sta         SPEAKER
    rts
.endproc

;-----------------------------------------------------------------------------
; soundTick
;   Once a frame (from waitVBL): slide the pitch, go to the next step
;-----------------------------------------------------------------------------
.proc soundTick
    lda         soundActive
    beq         done
    lda         soundPitch
    clc
    adc         soundSlide
    sta         soundPitch
    dec         soundLength
    lda         soundLength
    and         #$3f                ; bit 7 = noise, bit 6 = soft
    beq         loadSoundStep
done:
    rts
.endproc

;-----------------------------------------------------------------------------
; playSound
;   Play sound X unless a higher priority one is playing (the same sound
;   starts over). playSoundOverride always plays it. Clobbers A, X
;-----------------------------------------------------------------------------
.proc playSound
    cpx         soundActive
    bcs         playSoundOverride
    rts
.endproc

.proc playSoundOverride
    stx         soundActive
    stx         soundIndex
    ; fall through
.endproc

.proc loadSoundStep
    ldx         soundIndex
    lda         soundTable,x
    beq         done                ; end: silent
    sta         soundLength
    lda         soundTable+1,x
    sta         soundPitch
    lda         soundTable+2,x
    sta         soundSlide
    inx
    inx
    inx
    stx         soundIndex
    rts
done:
    sta         soundActive
    rts
.endproc

;-----------------------------------------------------------------------------
; Sounds: steps of length, pitch, slide (length 0 = end)
;   length: frames (1/60 s, at most 63), + NOISE for noise, or + SOFT for a
;           quiet tone (an octave higher for the same pitch)
;   pitch:  half period = 5 * pitch + ~40 cycles. Keep it between 1 and 200
;           for the whole slide: waitVBL checks for the blank once per half
;           period, so a low sound makes the frame start late
;   slide:  added to the pitch every frame
; Table order is the priority (first = lowest)
;-----------------------------------------------------------------------------
NOISE           = $80
SOFT            = $40

SOUND_OFF       = soundOff    - soundTable
SOUND_PING      = soundPing   - soundTable
SOUND_ENGINE    = soundEngine - soundTable
SOUND_BUMP      = soundBump   - soundTable
SOUND_BARRIER   = soundBarrier - soundTable
SOUND_REFUEL    = soundRefuel - soundTable
SOUND_LAND      = soundLand   - soundTable
SOUND_CHARM     = soundCharm  - soundTable
SOUND_HOP       = soundHop    - soundTable
SOUND_BOARD     = soundBoard  - soundTable
SOUND_SAFE      = soundSafe   - soundTable
SOUND_DEAD      = soundDead   - soundTable
SOUND_WAKEUP    = soundWakeup - soundTable
SOUND_WIN       = soundWin    - soundTable
SOUND_CRASH     = soundCrash  - soundTable

soundTable:
soundOff:       .byte   0
soundPing:      .byte   SOFT+2,180,0,  0
soundEngine:    .byte   NOISE+4,60,4,  0
soundBump:      .byte   3,120,20,  0
soundBarrier:   .byte   3,50,15,  6,95,10,  0
soundRefuel:    .byte   3,180,0,  0                 ; (pitch: see increaseFuel)
soundLand:      .byte   NOISE+3,90,20,  4,150,12,  0
soundCharm:     .byte   5,95,0,  5,75,0,  5,63,0,  12,46,0,  0
soundHop:       .byte   9,110,248,  0                ; (248 = -8)
soundBoard:     .byte   4,110,250,  6,70,252,  0     ; (slides: 250 = -6)
soundSafe:      .byte   5,63,0,  5,50,0,  10,42,0,  0
soundDead:      .byte   10,80,2,  10,110,2,  30,140,2,  0
soundWakeup:    .byte   8,127,0,  8,95,0,  8,75,0,  16,63,0,  0
soundWin:       .byte   8,95,0,  8,75,0,  8,63,0,  12,46,0,  6,63,0,  30,46,0,  0
soundCrash:     .byte   NOISE+15,40,4,  NOISE+40,100,2,  0
.assert * - soundTable < 256, error, "soundTable is over 256 bytes"

;-----------------------------------------------------------------------------
; Globals
;-----------------------------------------------------------------------------
machineType:    .byte   MACHINE_IIE
savedSpeed:     .byte   0
savedShadow:    .byte   0
plusWait0:      .byte   0
plusWait1:      .byte   0
soundActive:    .byte   0           ; SOUND_* playing, 0 = none
soundIndex:     .byte   0           ; next step in soundTable
soundLength:    .byte   0           ; frames left in this step, bit 7 = noise
soundPitch:     .byte   1
soundSlide:     .byte   0
soundNoise:     .byte   1           ; never 0
