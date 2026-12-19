; Indianapolis 500 WHDLoad Slave V1.2
; Copyright (c) 2026 Timo Heimonen <timo.heimonen@proton.me>
; Licensed under the MIT License. See the LICENSE file for details.
;
; Frames between simulation steps: the frame loop hooks, the blend factor from
; the time since the last step and the blended camera and cars.

; Replaces the busy wait for a simulation step. Returns to the step handling
; when a step happened, otherwise renders an interpolated frame or waits.

interp_loop_top:
        tst.w G_STEP_COUNTER
        bne .step
        movem.l d0-d7/a0-a3,-(sp)
        lea valid(pc),a0
        btst #0,G_STATE                 ; menu open
        bne .invalid
        btst #2,G_MODE                  ; cockpit or panel reload pending
        bne .invalid
        btst #0,G_DEMO
        bne.s .rep_chk
        btst #1,G_MODE
        bne.s .rep_mode
        cmpi.b #1,(a0)
        bne.s .wait
        jsr G_SIM_DISABLE
        bsr get_alpha
        bsr write_snapshot
        ifd OPTIONS
        bsr chase_apply
        endif
        move.b #1,G_FRAME_FLAGS
        bsr cars_body
        jsr G_SIM_ENABLE
        movem.l (sp)+,d0-d7/a0-a3
        move.l #F_RENDER,(sp)
        rts
.rep_mode:
        tst.b G_FADE_MODE               ; replay end wipe
        bne.s .invalid
.rep_chk:
        cmpi.b #2,(a0)
        bne.s .wait
        ifd OPTIONS
        clr.b chase_active-valid(a0)
        endif
        jsr G_SIM_DISABLE
        bsr get_rep_alpha
        bsr write_snapshot
        clr.b G_FRAME_FLAGS
        bsr rep_cars_body
        jsr G_SIM_ENABLE
        movem.l (sp)+,d0-d7/a0-a3
        move.l #F_RENDER,(sp)
        rts
.invalid:
        clr.b (a0)
.wait:  movem.l (sp)+,d0-d7/a0-a3
        move.l #F_LOOP_TOP,(sp)
        rts
.step:  move.w G_STEP_COUNTER,d0        ; as the original for the code after it
        rts

;============================================================================
; Replaces the snapshot copy of a new step (SOFTINT masked): keep the previous
; and the new camera block and car positions, then write the blended snapshot.

interp_new_step:
        movem.l d0-d7/a0-a3,-(sp)
        lea prev_cam(pc),a0
        lea cur_cam(pc),a1
        moveq #CAM_BYTES/2-1,d0
.c1:    move.w (a1)+,(a0)+
        dbra d0,.c1
        lea G_STEP_COUNTER,a0
        lea cur_cam(pc),a1
        moveq #CAM_BYTES/2-1,d0
.c2:    move.w (a0)+,(a1)+
        dbra d0,.c2
        lea prev_cars(pc),a0
        lea cur_cars(pc),a1
        move.w #CARS*3-1,d0
.c3:    move.w (a1)+,(a0)+
        dbra d0,.c3
        lea G_CAR_OBJECTS+6,a0
        lea cur_cars(pc),a1
        moveq #CARS-1,d0
.c4:    move.w (a0),(a1)+
        move.l 2(a0),(a1)+
        lea CAR_SIZE(a0),a0
        dbra d0,.c4
        lea valid(pc),a0
        ifd OPTIONS
        moveq #0,d6                     ; D6 = 1 if valid just transitioned to 1
        endif
        cmpi.b #1,(a0)
        beq.s .ok
        ifd OPTIONS
        moveq #1,d6
        endif
        move.b #1,(a0)
        lea cur_cam(pc),a0              ; first step: no motion yet
        lea prev_cam(pc),a1
        moveq #CAM_BYTES/2-1,d0
.c5:    move.w (a0)+,(a1)+
        dbra d0,.c5
        lea cur_cars(pc),a0
        lea prev_cars(pc),a1
        move.w #CARS*3-1,d0
.c6:    move.w (a0)+,(a1)+
        dbra d0,.c6
.ok:    ifd OPTIONS
        bsr chase_step
        endif
        bsr get_alpha
        bsr write_snapshot
        ifd OPTIONS
        bsr chase_apply
        endif
        movem.l (sp)+,d0-d7/a0-a3
        rts

;============================================================================
; Replaces "jsr replay_frame_start" of a demo or replay step (SOFTINT masked).

interp_rep_step:
        move.w G_STEP_COUNTER,G_REP_CAM
        clr.w G_STEP_COUNTER
        movem.l d0-d7/a0-a3,-(sp)
        lea valid(pc),a0
        cmpi.b #2,(a0)
        bne.s .cap
        btst #0,G_DEMO
        bne.s .cap
        btst #1,G_REP_CTRL              ; half speed (pause + fwd/rev)
        beq.s .cap
        tst.b G_REP_HALF                ; 1: repeated frame (second half)
        beq.s .cap
        cmpi.b #1,rep_half-valid(a0)
        bne.s .cap
        move.b G_REP_VIEW,d0
        cmp.b rep_view-valid(a0),d0
        bne.s .cap
        move.b #3,rep_half-valid(a0)    ; alpha 128..256 on same prev/cur
        bra .run
.cap:   lea prev_cam(pc),a0
        lea cur_cam(pc),a1
        moveq #CAM_BYTES/2-1,d0
.rc1:   move.w (a1)+,(a0)+
        dbra d0,.rc1
        lea G_REP_CAM,a0
        lea cur_cam(pc),a1
        moveq #REP_CAM_WORDS-1,d0
.rc2:   move.w (a0)+,(a1)+
        dbra d0,.rc2
        clr.l (a1)                      ; no steering/wheels in replay/demo
        lea prev_cars(pc),a0
        lea cur_cars(pc),a1
        move.w #CARS*3-1,d0
.rc3:   move.w (a1)+,(a0)+
        dbra d0,.rc3
        move.w G_REP_COUNT,d0
        ble.s .rcd
        cmp.w #CARS,d0
        bls.s .rcn
        moveq #CARS,d0
.rcn:   subq.w #1,d0
        lea G_REP_OBJECTS,a0
        lea cur_cars(pc),a1
.rc4:   move.w $10(a0),(a1)+
        move.l $12(a0),(a1)+
        lea REP_SIZE(a0),a0
        dbra d0,.rc4
.rcd:   lea valid(pc),a0
        ifd OPTIONS
        clr.b chase_active-valid(a0)
        clr.b cyaw_valid-valid(a0)
        endif
        clr.b rep_half-valid(a0)
        move.b G_REP_VIEW,d1
        move.b G_DEMO_VIEW,d2
        cmpi.b #2,(a0)
        bne.s .first
        moveq #0,d0
        cmp.b rep_view-valid(a0),d1
        beq.s .v1
        moveq #1,d0
.v1:    btst #0,G_DEMO
        beq.s .v2
        cmp.b rep_dview-valid(a0),d2
        beq.s .v2
        moveq #1,d0
.v2:    move.b d1,rep_view-valid(a0)
        move.b d2,rep_dview-valid(a0)
        tst.w d0
        bne.s .cut                      ; camera view changed: snap camera
        btst #0,G_DEMO
        bne.s .run
        btst #1,G_REP_CTRL              ; half speed: first half (0..128)
        beq.s .run
        tst.b G_REP_HALF
        bne.s .run
        move.b #1,rep_half-valid(a0)
        bra.s .run
.first: move.b #2,(a0)
        move.b d1,rep_view-valid(a0)
        move.b d2,rep_dview-valid(a0)
        lea cur_cars(pc),a0
        lea prev_cars(pc),a1
        move.w #CARS*3-1,d0
.rc6:   move.w (a0)+,(a1)+
        dbra d0,.rc6
.cut:   lea cur_cam(pc),a0
        lea prev_cam(pc),a1
        moveq #CAM_BYTES/2-1,d0
.rc5:   move.w (a0)+,(a1)+
        dbra d0,.rc5
.run:   bsr get_rep_alpha
        bsr write_snapshot
        bsr rep_cars_body
        btst #3,G_REP_CTRL
        beq.s .nr
        jsr G_DEBRIS_CLR
.nr:    movem.l (sp)+,d0-d7/a0-a3
        rts

; Alpha for demo/replay: scales 0..256 across both steps in half-speed replay.
get_rep_alpha:
        bsr get_alpha
        lea rep_half(pc),a0
        move.b (a0),d0
        beq.s .x
        lsr.w #1,d7
        btst #1,d0
        beq.s .x
        addi.w #128,d7
.x:     rts

; As cars_body for G_REP_OBJECTS (demo and replay).
rep_cars_body:
        lea car_fr(pc),a0
        moveq #CARS-1,d6
.clr:   sf (a0)+
        dbra d6,.clr
        move.w G_REP_COUNT,d6
        ble .only
        cmp.w #CARS,d6
        bls.s .cnt
        moveq #CARS,d6
.cnt:   move.w d6,-(sp)
        subq.w #1,d6
        lea G_REP_OBJECTS,a0
        lea saved_cars(pc),a1
        lea prev_cars(pc),a2
        lea cur_cars(pc),a3
.car:   move.w $10(a0),(a1)+
        move.l $12(a0),(a1)+
        move.w $10(a0),d0
        cmp.w (a3),d0
        bne.s .next
        move.l $12(a0),d0
        cmp.l 2(a3),d0
        bne.s .next
        move.w (a2),d0
        move.w (a3),d1
        bsr lerp_track
        bcs.s .next
        move.w d0,$10(a0)
        move.l 8(a0),d5                 ; offset in replay frame = car_idx * 6
        cmp.l #CARS*6,d5
        bcc.s .nf
        divu.w #6,d5
        move.l a1,-(sp)
        lea car_fr(pc),a1
        move.b d4,(a1,d5.w)
        movea.l (sp)+,a1
.nf:    move.w 2(a2),d0                 ; lateral
        move.w 2(a3),d1
        bsr lerp
        move.w d0,$12(a0)
        move.w 4(a2),d0                 ; heading
        move.w 4(a3),d1
        bsr lerp
        move.w d0,$14(a0)
.next:  lea REP_SIZE(a0),a0
        addq.l #6,a2
        addq.l #6,a3
        dbra d6,.car
        movem.l d6-d7/a0-a3,-(sp)
        jsr G_REP_BUILD
        movem.l (sp)+,d6-d7/a0-a3
        move.w (sp)+,d6
        subq.w #1,d6
        lea G_REP_OBJECTS,a0
        lea saved_cars(pc),a1
.back:  move.w (a1)+,$10(a0)
        move.l (a1)+,$12(a0)
        lea REP_SIZE(a0),a0
        dbra d6,.back
        rts
.only:  jsr G_REP_BUILD
        rts

;============================================================================
; Replaces "jsr build_car_list" of a new step (SOFTINT masked).

interp_cars:
        movem.l d0-d7/a0-a3,-(sp)
        bsr get_alpha
        bsr cars_body
        movem.l (sp)+,d0-d7/a0-a3
        rts

; D7: alpha. Writes blended positions into the car objects, builds the draw
; list, and puts the real values back. A car whose real values differ from the
; last captured state was moved outside the simulation step and is not blended.
; car_fr: the rest of each blended track position in 1/256 (0 when not
; blended), for the exact cars of the AGA view (car_proj).
cars_body:
        lea car_fr(pc),a0
        moveq #CARS-1,d6
.clr:   sf (a0)+
        dbra d6,.clr
        lea G_CAR_OBJECTS+6,a0
        lea saved_cars(pc),a1
        lea prev_cars(pc),a2
        lea cur_cars(pc),a3
        moveq #CARS-1,d6
.car:   move.w (a0),(a1)+
        move.l 2(a0),(a1)+
        move.w (a0),d0
        cmp.w (a3),d0
        bne.s .next
        move.l 2(a0),d0
        cmp.l 2(a3),d0
        bne.s .next
        move.w (a2),d0                  ; position along the track
        move.w (a3),d1
        bsr lerp_track
        bcs.s .next
        move.w d0,(a0)
        moveq #CARS-1,d5                ; its fraction
        sub.w d6,d5
        move.l a1,-(sp)
        lea car_fr(pc),a1
        move.b d4,(a1,d5.w)
        movea.l (sp)+,a1
        move.w 2(a2),d0                 ; lateral
        move.w 2(a3),d1
        bsr lerp
        move.w d0,2(a0)
        move.w 4(a2),d0                 ; heading
        move.w 4(a3),d1
        bsr lerp
        move.w d0,4(a0)
.next:  lea CAR_SIZE(a0),a0
        addq.l #6,a2
        addq.l #6,a3
        dbra d6,.car
        movem.l d6-d7/a0-a3,-(sp)
        ifd OPTIONS
        btst #0,chase_active(pc)
        beq.s .orig_cars
        bsr chase_build_cars
        bra.s .done_cars
.orig_cars:
        endif
        jsr G_BUILD_CARS
.done_cars:
        movem.l (sp)+,d6-d7/a0-a3
        lea G_CAR_OBJECTS+6,a0
        lea saved_cars(pc),a1
        moveq #CARS-1,d6
.back:  move.w (a1)+,(a0)
        move.l (a1)+,2(a0)
        lea CAR_SIZE(a0),a0
        dbra d6,.back
        rts

;============================================================================
; D7 = alpha, 0-256: the time since the last step request in 1/256 of a step,
; or 256 while the requested step has not run yet. When frames take less than
; 4 ticks, irq2 runs every step itself at the 4th tick (the request stays set
; and ticks_since_frame restarts at 0); frame_end starts a step only when
; ticks_since_frame has reached 4.

get_alpha:
        move.w #256,d7
        btst #0,G_REQUEST               ; a request that frame_end will turn
        beq.s .read                     ; into a step: the step has not run
        cmpi.w #4,G_TICKS_SINCE
        bhs.s .done
.read:  move.w G_DIVIDER,d1
        move.b CIAA_TBHI,d3
        move.b CIAA_TBLO,d2
        cmp.b CIAA_TBHI,d3
        bne.s .read                     ; high byte changed: read again
        cmp.w G_DIVIDER,d1
        bne.s .read                     ; a tick came in between
        lsl.w #8,d3
        move.b d2,d3
        moveq #0,d2
        move.w d3,d2                    ; timer B count
        moveq #4,d3
        sub.w d1,d3
        bmi.s .done
        mulu.w #TICK,d3                 ; whole ticks
        move.l #TICK,d4
        sub.l d2,d4                     ; part of the current tick
        bmi.s .whole
        add.l d4,d3
.whole: divu.w #(4*TICK+255)/256,d3
        bvs.s .done
        cmp.w d7,d3
        bhi.s .done
        move.w d3,d7
.done:  rts

; Write the blended camera block to render_camera_snapshot. D7: alpha.
; The fractions of the blended x, y and height go to cam_fr (1/256 unit,
; 0 when not blended) with the whole values they belong to (cam_fi).
write_snapshot:
        lea cur_cam(pc),a0
        lea G_SNAPSHOT,a1
        moveq #CAM_BYTES/2-1,d0
.copy:  move.w (a0)+,(a1)+
        dbra d0,.copy
        lea cam_fr(pc),a0
        clr.l (a0)+
        clr.w (a0)
        lea prev_cam(pc),a2
        lea cur_cam(pc),a3
        lea G_SNAPSHOT,a1
        move.w $e(a2),d0                ; track position: a cut when it jumps
        move.w $e(a3),d1
        bsr lerp_track
        bcs.s .done
        move.w d0,$e(a1)
        move.w 2(a3),d0                 ; x and y: a cut when they jump
        sub.w 2(a2),d0
        bsr.s abs_d0
        cmp.w #CAM_SNAP,d0
        bhi.s .cut
        move.w 4(a3),d0
        sub.w 4(a2),d0
        bsr.s abs_d0
        cmp.w #CAM_SNAP,d0
        bhi.s .cut
        move.w 6(a3),d0                 ; height: a cut when it jumps
        sub.w 6(a2),d0
        bsr.s abs_d0
        cmp.w #CAM_Z_SNAP,d0
        bhi.s .cut
        lea cam_fr-2(pc),a0
        moveq #2,d5                     ; x, y, height, yaw, pitch, roll,
.word:  cmp.w #$e,d5                    ; lateral, track direction, steering
        beq.s .skip
        move.w (a2,d5.w),d0
        move.w (a3,d5.w),d1
        bsr.s lerp
        move.w d0,(a1,d5.w)
        cmp.w #8,d5
        bcc.s .skip
        move.w d2,(a0,d5.w)             ; x, y, height: the fraction
        move.w d0,6(a0,d5.w)
.skip:  addq.w #2,d5
        cmp.w #$16,d5
        bne.s .word
.done:  rts
.cut:   move.w $e(a3),$e(a1)
        rts

abs_d0: tst.w d0
        bpl.s .p
        neg.w d0
.p:     rts

; D0 = prev, D1 = cur, D7 = alpha: D0 = prev + (cur - prev) * alpha / 256
; rounded down, D2 = the rest in 1/256. Angles wrap correctly through the
; 16 bit difference.
lerp:   sub.w d0,d1
        muls.w d7,d1
        moveq #0,d2
        move.b d1,d2
        asr.l #8,d1
        add.w d1,d0
        rts

; As lerp for positions along the track (0..TRACK_LEN-1, wrapping), D4 = the
; rest in 1/256. Carry set when the move is too large to be motion (D0
; unchanged then).
lerp_track:
        moveq #0,d2
        move.w d1,d2
        moveq #0,d3
        move.w d0,d3
        sub.l d3,d2                     ; cur - prev
        cmp.l #TRACK_LEN/2,d2
        ble.s .lo
        sub.l #TRACK_LEN,d2
.lo:    cmp.l #-TRACK_LEN/2,d2
        bge.s .ok
        add.l #TRACK_LEN,d2
.ok:    move.l d2,d4
        bpl.s .pos
        neg.l d4
.pos:   cmp.l #CAR_SNAP,d4
        bhi.s .cut
        muls.w d7,d2
        moveq #0,d4
        move.b d2,d4
        asr.l #8,d2
        add.l d3,d2
        bpl.s .nn
        add.l #TRACK_LEN,d2
.nn:    cmp.l #TRACK_LEN,d2
        blt.s .in
        sub.l #TRACK_LEN,d2
.in:    move.w d2,d0
        andi.b #$fe,ccr
        rts
.cut:   move.w d1,d0
        ori.b #1,ccr
        rts
