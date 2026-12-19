; Indianapolis 500 WHDLoad Slave V1.2
; Copyright (c) 2026 Timo Heimonen <timo.heimonen@proton.me>
; Licensed under the MIT License. See the LICENSE file for details.
;
; Key-toggleable 3rd-person chase camera (V key, rawkey $34, OPTIONS builds).
; Pure 68000 code included in interp.s right after interp/state.s so every
; G+ address stays within the 64 KiB game_refs reach.
;
; During driving frames (Practice, Qualifying, Race, including paused with P),
; chase_step updates an elastic spring-damped chase yaw per simulation step,
; and chase_apply offsets the camera snapshot behind and above the player car
; with wall clearance clamping. Demo and Instant Replay leave chase_active = 0.

CHASE_DIST      equ 132                 ; world units behind car centre
CHASE_HEIGHT    equ 23                  ; world units above eye height 15 (H=38)
CHASE_PITCH     equ -637                ; -3.5 degrees (horizon row ~54)
CHASE_DMIN      equ 64                  ; minimum pull-in distance at walls
CHASE_WALL_M    equ 12                  ; wall clearance margin (world units)
CHASE_PIT_LAT   equ 300                 ; pit wall lateral coordinate
CHASE_MAX_Z     equ 190                 ; strictly below $C8 (200) aerial cutoff
CHASE_MAX_PITCH equ $C80                ; strictly below $D48 matrix halving
CHASE_MAX_CARS  equ 14                  ; player (1) + 8 ahead + 5 behind
CHASE_RANGE     equ $7D0                ; track distance window (+/- 2000)
CHASE_NEAR      equ 200                 ; draw_cars near/far split threshold
CHASE_POS_REF   equ $1B12               ; fwd <-> obj countdown involution base

;============================================================================
; Chase camera state (all PC-relative inside interp.s).

prev_cyaw:      dc.w 0                  ; previous step spring chase yaw
cur_cyaw:       dc.w 0                  ; current step spring chase yaw
cyaw_valid:     dc.b 0                  ; 1 when prev/cur_cyaw are initialised
panel_is_chase: dc.b 0                  ; bits 0/1/2: BUF0/BUF1/BUF3 show chase panel
chase_active:   dc.b 0                  ; latched from cam_chase at write_snapshot
                even
chase_h:        dc.w 15                 ; camera height above road for tex_frame
ch_ppos:        ds.w 3                  ; saved player exact world x, y, z
ch_pfr:         ds.w 3                  ; saved player cam_fr[0..2] (1/256)
ch_pyaw:        dc.w 0                  ; saved player exact P_yaw
ch_cpos:        dc.w 0                  ; camera countdown track pos for car keys

ch_cand_n:      dc.w 0
ch_cand_key:    ds.w CHASE_MAX_CARS
ch_cand_ptr:    ds.l CHASE_MAX_CARS
ch_out_idx:     ds.b CHASE_MAX_CARS
                even

;============================================================================
; Spring-damped chase yaw update, called from interp_new_step after cur_cam
; is updated and valid is set (SOFTINT masked).
; D6.w = 1 if valid just transitioned to 1, else 0.

chase_step:
        lea cyaw_valid(pc),a0
        btst #0,cam_chase(pc)
        beq .snap
        btst #0,(a0)
        beq .snap
        tst.w d6
        bne .snap
        lea prev_cam(pc),a2
        lea cur_cam(pc),a3
        moveq #0,d0
        move.w $e(a3),d0                ; unsigned 0..39599
        moveq #0,d1
        move.w $e(a2),d1                ; unsigned 0..39599
        sub.l d1,d0                     ; wrapped track pos cut check (32-bit)
        cmp.l #TRACK_LEN/2,d0
        ble.s .tl1
        sub.l #TRACK_LEN,d0
.tl1:   cmp.l #-TRACK_LEN/2,d0
        bge.s .tl2
        add.l #TRACK_LEN,d0
.tl2:   tst.l d0
        bpl.s .ta
        neg.l d0
.ta:    cmp.l #CAR_SNAP,d0
        bhi .snap
        move.w 2(a3),d0
        sub.w 2(a2),d0
        bpl.s .xa
        neg.w d0
.xa:    cmp.w #CAM_SNAP,d0
        bhi .snap
        move.w 4(a3),d0
        sub.w 4(a2),d0
        bpl.s .ya
        neg.w d0
.ya:    cmp.w #CAM_SNAP,d0
        bhi .snap
        move.w 6(a3),d0
        sub.w 6(a2),d0
        bpl.s .za
        neg.w d0
.za:    cmp.w #CAM_Z_SNAP,d0
        bhi .snap
        ; Normal elastic spring step: 3/8 (37.5%) per 14.9 Hz step.
        move.w cur_cyaw(pc),d2
        move.w d2,prev_cyaw-cyaw_valid(a0)
        move.w 8(a3),d0                 ; target P_yaw
        sub.w d2,d0                     ; signed shortest-arc error (16-bit)
        beq.s .done_s
        move.w d0,d1
        bpl.s .eabs
        neg.w d1
.eabs:  cmp.w #8,d1                     ; tiny residual: snap cleanly
        bcs.s .snap_yaw
        move.w d0,d1
        add.w d0,d0                     ; 2 * err
        add.w d1,d0                     ; 3 * err
        ext.l d0
        asr.l #3,d0                     ; (3 * err) >> 3
        bne.s .add
        moveq #1,d0
        tst.w d1
        bpl.s .add
        moveq #-1,d0
.add:   add.w d2,d0
        bra.s .set
.snap_yaw:
        move.w 8(a3),d0                 ; target P_yaw (preserve prev_cyaw)
.set:   move.w d0,cur_cyaw-cyaw_valid(a0)
.done_s: rts
.snap:  lea cur_cam(pc),a3
        move.w 8(a3),d0
        move.w d0,prev_cyaw-cyaw_valid(a0)
        move.w d0,cur_cyaw-cyaw_valid(a0)
        st (a0)
        rts

;============================================================================
; Pure 68000 linear-interpolating sincos reading CH_COS_TABLE ($C0D2CA).
; D0.w = angle (65536 per turn) -> D2.w = cos, D1.w = sin (2.14).
; Preserves all other registers.

chase_sincos:
        movem.l d0/d3-d4/a0,-(sp)
        lea CH_COS_TABLE,a0
        moveq #63,d4
        and.w d0,d4                     ; 6-bit fraction
        lsr.w #6,d0
        add.w d0,d0
        bsr.s .ip
        move.w d3,d2                    ; cos
        add.w #$600,d0                  ; + 270 degrees
        bsr.s .ip
        move.w d3,d1                    ; sin
        movem.l (sp)+,d0/d3-d4/a0
        rts
.ip:    and.w #$7fe,d0
        move.w (a0,d0.w),d3
        move.w d0,d1
        addq.w #2,d1
        and.w #$7fe,d1
        move.w (a0,d1.w),d1
        sub.w d3,d1
        muls.w d4,d1
        add.w #32,d1
        asr.w #6,d1
        add.w d1,d3
        rts

;============================================================================
; Side-effect-free version of track_shape_at ($C0CAC0).
; Input:  D0.w = forward track_pos (0..39599), D1.w = track_lat (world units).
; Output: D0.w = track_dir, D1.w = road_bank, D2.w = road_z_above_0.
; Touches no game globals. Preserves A0-A3/D5-D7.

chase_track_shape:
        movem.l d3-d4/a0,-(sp)
        moveq #0,d2                     ; road_z_above_0
        moveq #0,d3                     ; road_bank
        moveq #0,d4                     ; track_dir
        cmp.w #$4d58,d0
        bcc.s .h2
        sub.w #$26ac,d0
        ble .flat
        sub.w #$f78,d0
        blt.s .t1
        sub.w #$7bc,d0
        bgt.s .t2
        move.w #$4000,d4
        bra .flat
.t1:    add.w #$f78,d0
        bra.s .turn
.t2:    move.w #$4000,d4
        bra.s .turn
.h2:    sub.w #$7404,d0
        bls.s .s3
        sub.w #$f78,d0
        blt.s .t3
        sub.w #$7bc,d0
        bgt.s .t4
        move.w #$c000,d4
        bra .flat
.s3:    move.w #$8000,d4
        bra .flat
.t3:    move.w #$8000,d4
        add.w #$f78,d0
        bra.s .turn
.t4:    move.w #$c000,d4
.turn:  move.w d0,d3
        add.w #$88,d3
        add.w d3,d3
        add.w d3,d3
        add.w d3,d4                     ; track_dir
        moveq #0,d3                     ; bank = 0 unless lat >= $D0
        sub.w #$d0,d1
        bmi.s .flat
        sub.w #$7bc,d0                  ; distance from turn midpoint
        bpl.s .mid
        neg.w d0
.mid:   move.w #$28d7,d2
        sub.w #$528,d0
        bgt.s .ends
        move.w #$680,d3                 ; 9.1 degrees
        bra.s .bk
.ends:  neg.w d0
        add.w #$294,d0
        lsr.w #3,d0
        and.w #$fffe,d0
        lea CH_BANK_TAB,a0
        move.w (a0,d0.w),d2
        move.w #$28be,d3
        mulu.w d2,d3
        swap d3
.bk:    cmp.w #$40,d1
        bgt.s .rz
        mulu.w d1,d3
        lsr.l #6,d3
.rz:    sub.w #$2c,d1
        bmi.s .no_rz
        mulu.w d2,d1
        swap d1
        move.w d1,d2
        bra.s .done
.no_rz: moveq #0,d2
.flat:
.done:  move.w d4,d0                    ; track_dir
        move.w d3,d1                    ; road_bank
        movem.l (sp)+,d3-d4/a0
        rts

;============================================================================
; Side-effect-free wall lateral limits from track position (avoids the AI
; scratch globals $C12492/$C12494).
; Input:  D0.w = forward track_pos (0..39599, unsigned).
; Output: D2.w = inner_wall, D3.w = outer_wall.
; Preserves all other registers.

chase_wall_limits:
        movem.l d0/a0,-(sp)
        cmp.w #$4d58,d0
        bcc.s .h2
        sub.w #$26ac,d0
        ble.s .str
        sub.w #$f78,d0
        blt.s .t13
        sub.w #$7bc,d0
        bgt.s .t24
.chute: moveq #$14,d2                   ; short chute: inner 20, outer 640
        move.w #$280,d3
        bra.s .done
.t13:   add.w #$f78,d0                  ; T1/T3: straight -> chute
        bra.s .tab
.h2:    sub.w #$7404,d0
        bls.s .str
        sub.w #$f78,d0
        blt.s .t13
        sub.w #$7bc,d0
        ble.s .chute
.t24:   neg.w d0                        ; T2/T4: chute -> straight (mirror)
        add.w #$f78,d0
.tab:   asr.w #3,d0                     ; index 0..494 (tables have 496 words)
        add.w d0,d0
        lea CH_INNER_TAB,a0
        move.w (a0,d0.w),d2
        lea CH_OUTER_TAB,a0
        move.w (a0,d0.w),d3
        bra.s .done
.str:   moveq #$14,d2                   ; main/back straight: inner 20, outer 580
        move.w #$244,d3
.done:  movem.l (sp)+,d0/a0
        rts

;============================================================================
; Apply 3rd-person chase camera offset at the end of driving write_snapshot.
; D7.w = alpha (0..256). Not called for demo/replay.
; Preserves D7.

chase_apply:
        movem.l d0-d7/a0-a3,-(sp)
        lea chase_active(pc),a3
        move.b cam_chase(pc),d0
        move.b d0,(a3)
        beq .out
.on:    lea G_SNAPSHOT,a1
        lea ch_ppos(pc),a0
        move.w 2(a1),(a0)+              ; save exact player world x, y, z
        move.w 4(a1),(a0)+
        move.w 6(a1),(a0)+
        lea cam_fr(pc),a2
        move.w (a2)+,(a0)+              ; save exact player cam_fr[0..2]
        move.w (a2)+,(a0)+
        move.w (a2)+,(a0)+
        move.w 8(a1),d0                 ; save exact player P_yaw
        move.w d0,(a0)+
        tst.b cyaw_valid-chase_active(a3)
        bne.s .hv
        move.w d0,prev_cyaw-chase_active(a3)
        move.w d0,cur_cyaw-chase_active(a3)
        st cyaw_valid-chase_active(a3)
.hv:    move.w prev_cyaw-chase_active(a3),d0
        move.w cur_cyaw-chase_active(a3),d1
        bsr lerp                        ; D0 = interpolated chase_yaw
        move.w d0,d6                    ; D6 = chase_yaw
        ; Relative angle to player track_dir for wall-aware lateral offset.
        sub.w $12(a1),d0                ; rel = chase_yaw - P_track_dir
        bsr chase_sincos                ; D2 = cr, D1 = sr (2.14)
        move.w d1,d4                    ; D4 = sr
        move.w d2,d5                    ; D5 = cr
        ; Wall lateral bounds from track tables (side-effect-free; $C12492/
        ; $C12494 are shared scratch globals overwritten by AI car code).
        move.w $e(a1),d0                ; P_track_pos
        move.w $10(a1),d1               ; P_track_lat
        bsr chase_wall_limits           ; D2 = inner_wall, D3 = outer_wall
        add.w #CHASE_WALL_M,d2          ; min_lat
        sub.w #CHASE_WALL_M,d3          ; max_lat
        cmp.w #$26ac,d0                 ; main straight: respect pit wall at 300
        bcc.s .npit
        cmp.w #CHASE_PIT_LAT,d1
        blt.s .trk
        cmp.w #CHASE_PIT_LAT+CHASE_WALL_M,d2
        bge.s .npit
        move.w #CHASE_PIT_LAT+CHASE_WALL_M,d2
        bra.s .npit
.trk:   cmp.w #CHASE_PIT_LAT-CHASE_WALL_M,d3
        ble.s .npit
        move.w #CHASE_PIT_LAT-CHASE_WALL_M,d3
.npit:  cmp.w d3,d2                     ; ensure min_lat <= max_lat
        ble.s .bok
        add.w d3,d2
        asr.w #1,d2
        move.w d2,d3
.bok:   move.w #CHASE_DIST,d0           ; start D = CHASE_DIST
        muls.w d4,d0                    ; CHASE_DIST * sr
        asr.l #8,d0
        asr.l #6,d0                     ; d_lat = (CHASE_DIST * sr) >> 14
        move.w d1,d7                    ; save P_track_lat temporarily in D7
        add.w d0,d1                     ; P_track_lat + d_lat
        move.w d0,-(sp)                 ; save d_lat_full
        move.w #CHASE_DIST,d0           ; D = CHASE_DIST (> 127: not moveq)
        cmp.w d2,d1
        bge.s .chkhi
        move.w (sp),d1                  ; d_lat_full < 0
        bge.s .dclamp
        neg.w d1                        ; |d_lat_full|
        move.w d7,d0
        sub.w d2,d0                     ; avail = P_track_lat - min_lat
        bpl.s .sc1
        moveq #0,d0
.sc1:   mulu.w #CHASE_DIST,d0
        divu.w d1,d0
        bra.s .dclamp
.chkhi: cmp.w d3,d1
        ble.s .dclamp
        move.w (sp),d1                  ; d_lat_full > 0
        ble.s .dclamp
        move.w d3,d0
        sub.w d7,d0                     ; avail = max_lat - P_track_lat
        bpl.s .sc2
        moveq #0,d0
.sc2:   mulu.w #CHASE_DIST,d0
        divu.w d1,d0
.dclamp:
        addq.l #2,sp                    ; pop d_lat_full
        cmp.w #CHASE_DMIN,d0
        bge.s .dhi
        moveq #CHASE_DMIN,d0
.dhi:   cmp.w #CHASE_DIST,d0
        ble.s .dok
        move.w #CHASE_DIST,d0
.dok:   ; D0 = final distance D, D4 = sr, D5 = cr, D7 = P_track_lat, D6 = chase_yaw
        move.w d0,d1
        muls.w d0,d4                    ; D * sr
        asr.l #8,d4
        asr.l #6,d4                     ; d_lat = (D * sr) >> 14
        add.w d4,d7                     ; cam_track_lat
        cmp.w d2,d7
        bge.s .clhi
        move.w d2,d7
.clhi:  cmp.w d3,d7
        ble.s .clok
        move.w d3,d7
.clok:  move.w d1,d4                    ; save final D in D4
        muls.w d1,d5                    ; D * cr
        asr.l #8,d5
        asr.l #7,d5                     ; (D * cr) >> 15
        neg.w d5                        ; d_pos = -((D * cr) >> 15)
        ext.l d5                        ; 32-bit wrap (TRACK_LEN = 39600 > 32767)
        moveq #0,d0
        move.w $e(a1),d0                ; unsigned 0..39599
        add.l d0,d5                     ; cam_track_pos
        bpl.s .pnn
        add.l #TRACK_LEN,d5
.pnn:   cmp.l #TRACK_LEN,d5
        blt.s .pin
        sub.l #TRACK_LEN,d5
.pin:   move.w d5,$e(a1)                ; snapshot cam_track_pos
        move.w d7,$10(a1)               ; snapshot cam_track_lat
        ; ch_cpos = ($1B12 - cam_track_pos) mod 39600 (object countdown key)
        moveq #0,d0
        move.w #CHASE_POS_REF,d0
        sub.l d5,d0
        bpl.s .cnn
        add.l #TRACK_LEN,d0
.cnn:   cmp.l #TRACK_LEN,d0
        blt.s .cin
        sub.l #TRACK_LEN,d0
.cin:   move.w d0,ch_cpos-chase_active(a3)
        ; World offset behind player along chase_yaw: (-D*cos, +D*sin)
        move.w d6,d0
        bsr chase_sincos                ; D2 = cos, D1 = sin (2.14)
        lea ch_ppos(pc),a0
        lea cam_fr(pc),a2
        ; cam_x_256 = (ch_ppos[0] << 8) + ch_pfr[0] - ((D * cos) >> 6)
        muls.w d4,d2
        asr.l #6,d2
        neg.l d2
        move.w (a0),d0
        ext.l d0
        asl.l #8,d0
        add.l d2,d0
        moveq #0,d2
        move.w ch_pfr-ch_ppos(a0),d2
        add.l d2,d0
        moveq #0,d2
        move.b d0,d2
        asr.l #8,d0
        move.w d0,2(a1)                 ; snapshot x
        move.w d2,(a2)                  ; cam_fr[0]
        move.w d0,6(a2)                 ; cam_fi[0]
        ; cam_y_256 = (ch_ppos[1] << 8) + ch_pfr[1] + ((D * sin) >> 6)
        muls.w d4,d1
        asr.l #6,d1
        move.w 2(a0),d0
        ext.l d0
        asl.l #8,d0
        add.l d1,d0
        moveq #0,d1
        move.w ch_pfr+2-ch_ppos(a0),d1
        add.l d1,d0
        moveq #0,d1
        move.b d0,d1
        asr.l #8,d0
        move.w d0,4(a1)                 ; snapshot y
        move.w d1,2(a2)                 ; cam_fr[1]
        move.w d0,8(a2)                 ; cam_fi[1]
        ; Road shape at camera position (side-effect-free).
        move.w d5,d0                    ; cam_track_pos
        move.w d7,d1                    ; cam_track_lat
        bsr chase_track_shape           ; D0 = cam_dir, D1 = cam_bank, D2 = road_z
        move.w d0,$12(a1)               ; snapshot cam_track_dir
        ; Camera height z = ch_ppos[2] + CHASE_HEIGHT, clamped [road_z+20, 190]
        move.w 4(a0),d3
        add.w #CHASE_HEIGHT,d3
        move.w ch_pfr+4-ch_ppos(a0),d4
        move.w d2,d5
        add.w #20,d5
        cmp.w d5,d3
        bge.s .zlo
        move.w d5,d3
        moveq #0,d4
.zlo:   cmp.w #CHASE_MAX_Z,d3
        ble.s .zhi
        move.w #CHASE_MAX_Z,d3
        moveq #0,d4
.zhi:   move.w d3,6(a1)                 ; snapshot z
        move.w d4,4(a2)                 ; cam_fr[2]
        move.w d3,10(a2)                ; cam_fi[2]
        sub.w d2,d3                     ; effective height above road
        cmp.w #15,d3
        bge.s .hok
        moveq #15,d3
.hok:   move.w d3,chase_h-chase_active(a3)
        ; Orientation: yaw = chase_yaw, bank projected into roll & pitch.
        move.w d6,8(a1)                 ; snapshot yaw
        sub.w d0,d6                     ; rel_cam = chase_yaw - cam_track_dir
        move.w d1,d5                    ; D5 = cam_bank
        move.w d6,d0
        bsr chase_sincos                ; D2 = cb, D1 = sb (2.14)
        neg.w d1                        ; -sb
        move.w d5,d0
        muls.w d2,d0                    ; roll = (cam_bank * cb) >> 14
        asr.l #8,d0
        asr.l #6,d0
        move.w d0,$c(a1)                ; snapshot roll
        move.w d5,d0
        muls.w d1,d0                    ; pitch = ((cam_bank * -sb) >> 14) + CHASE_PITCH
        asr.l #8,d0
        asr.l #6,d0
        add.w #CHASE_PITCH,d0
        cmp.w #-CHASE_MAX_PITCH,d0
        bge.s .plo
        move.w #-CHASE_MAX_PITCH,d0
.plo:   cmp.w #CHASE_MAX_PITCH,d0
        ble.s .phi
        move.w #CHASE_MAX_PITCH,d0
.phi:   move.w d0,$a(a1)                ; snapshot pitch
.out:   movem.l (sp)+,d0-d7/a0-a3
        rts

;============================================================================
; Build car_draw_list ($C2BE7A) relative to chase camera (ch_cpos), including
; car 0 (player), up to 8 ahead (+$44), and up to 5 behind (+$00).
; Guarantees draw_cars' exact 4-segment invariant:
;   1. key > 200   (descending, farthest first)
;   2. 0..200      (descending, farthest first - includes car 0)
;   3. key < -200  (ascending, farthest first)
;   4. -200..-1    (ascending, farthest first)

chase_build_cars:
        movem.l d0-d7/a0-a4,-(sp)
        lea ch_cand_n(pc),a3
        clr.w (a3)
        lea G_CAR_OBJECTS,a0
        move.w ch_cpos(pc),d5           ; camera countdown track pos
        ; Candidate 0: player car
        movea.l a0,a1
        bsr.s .add_cand
        ; Up to 8 cars ahead (+$44)
        movea.l a0,a1
        moveq #7,d6
.fwd:   movea.l $44(a1),a1
        cmpa.l a0,a1
        beq.s .bwd_s
        bsr.s .add_cand
        dbra d6,.fwd
.bwd_s: ; Up to 5 cars behind (+$00)
        movea.l a0,a1
        moveq #4,d6
.bwd:   movea.l (a1),a1
        cmpa.l a0,a1
        beq.s .emit
        bsr.s .add_cand
        dbra d6,.bwd
.emit:  lea CH_CAR_DRAW_LIST,a4
        move.w (a3),d7                  ; total candidates
        move.w d7,d0
        subq.w #1,d0
        move.w d0,(a4)+                 ; header: count - 1
        bmi.s .done
        lea ch_cand_key(pc),a0
        lea ch_cand_ptr(pc),a1
        ; Segment 1: key > 200, descending
        moveq #0,d4                     ; mode 0: > 200 desc
        bsr.s .emit_seg
        ; Segment 2: 0 <= key <= 200, descending
        moveq #1,d4
        bsr.s .emit_seg
        ; Segment 3: key < -200, ascending
        moveq #2,d4
        bsr.s .emit_seg
        ; Segment 4: -200 <= key < 0, ascending
        moveq #3,d4
        bsr.s .emit_seg
.done:  movem.l (sp)+,d0-d7/a0-a4
        rts

; Add A1 to candidates if key in [-$7D0, $7D0) and not already added.
.add_cand:
        move.w (a3),d2
        cmp.w #CHASE_MAX_CARS,d2
        bcc.s .acx
        move.w d5,d0                    ; key = wrap(ch_cpos - obj_pos)
        sub.w 6(a1),d0
        bcs.s .acn
        cmp.w #TRACK_LEN/2,d0
        bcs.s .acw
        sub.w #TRACK_LEN,d0
        bra.s .acw
.acn:   cmp.w #-TRACK_LEN/2,d0
        bcc.s .acw
        add.w #TRACK_LEN,d0
.acw:   cmp.w #-CHASE_RANGE,d0
        blt.s .acx
        cmp.w #CHASE_RANGE,d0
        bge.s .acx
        ; Duplicate check
        lea ch_cand_ptr(pc),a2
        move.w d2,d3
        subq.w #1,d3
        bmi.s .ins
.dup:   cmpa.l (a2)+,a1
        beq.s .acx
        dbra d3,.dup
.ins:   lea ch_cand_key(pc),a2
        move.w d2,d3
        add.w d3,d3
        move.w d0,(a2,d3.w)
        lea ch_cand_ptr(pc),a2
        add.w d3,d3
        move.l a1,(a2,d3.w)
        lea ch_out_idx(pc),a2
        clr.b (a2,d2.w)                 ; not emitted yet
        addq.w #1,d2
        move.w d2,(a3)
.acx:   rts

; Emit all candidates matching segment D4 in farthest-first order.
.emit_seg:
        lea ch_out_idx(pc),a2
.es_lp: moveq #-1,d2                    ; best index
        moveq #0,d1                     ; current index
        move.w d7,d0
        subq.w #1,d0
.es_sc: tst.b (a2,d1.w)
        bne.s .es_nx
        move.w d1,d3
        add.w d3,d3
        move.w (a0,d3.w),d3             ; key
        cmp.w #1,d4
        beq.s .s2
        bgt.s .s34
        ; Segment 1: key > 200, max key
        cmp.w #CHASE_NEAR,d3
        ble.s .es_nx
        tst.w d2
        bmi.s .take
        cmp.w d5,d3
        ble.s .es_nx
        bra.s .take
.s2:    ; Segment 2: 0 <= key <= 200, max key
        tst.w d3
        bmi.s .es_nx
        cmp.w #CHASE_NEAR,d3
        bgt.s .es_nx
        tst.w d2
        bmi.s .take
        cmp.w d5,d3
        ble.s .es_nx
        bra.s .take
.s34:   cmp.w #2,d4
        bne.s .s4
        ; Segment 3: key < -200, min key
        cmp.w #-CHASE_NEAR,d3
        bge.s .es_nx
        tst.w d2
        bmi.s .take
        cmp.w d5,d3
        bge.s .es_nx
        bra.s .take
.s4:    ; Segment 4: -200 <= key < 0, min key
        tst.w d3
        bpl.s .es_nx
        cmp.w #-CHASE_NEAR,d3
        blt.s .es_nx
        tst.w d2
        bmi.s .take
        cmp.w d5,d3
        bge.s .es_nx
.take:  move.w d1,d2
        move.w d3,d5                    ; best key
.es_nx: addq.w #1,d1
        dbra d0,.es_sc
        tst.w d2
        bmi.s .es_x
        st (a2,d2.w)
        move.w d5,(a4)+                 ; record +0: key
        add.w d2,d2
        add.w d2,d2
        movea.l (a1,d2.w),a2            ; obj_ptr
        move.l a2,(a4)+                 ; record +2: obj_ptr
        addq.l #6,a2
        move.w (a2)+,(a4)+              ; record +6: obj_pos
        move.w (a2)+,(a4)+              ; record +8: lat16
        move.w (a2)+,(a4)+              ; record +10: head
        lea ch_out_idx(pc),a2
        bra .es_lp
.es_x:  rts

;============================================================================
; Chase panel / cockpit buffer state constants (rows 148..199).

CH_PANEL_OFF    equ 148*40              ; $1720: byte offset of row 148
CH_PANEL_LONGS  equ 52*40/4             ; $208: 52 rows (2080 bytes) per plane
CH_ROW19        equ 19*8*40             ; $17C0: cell row 19 (px 152..159)
CH_ROW21        equ 21*8*40             ; $1A40: cell row 21 (px 168..175)
CH_ROW23        equ 23*8*40             ; $1CC0: cell row 23 (px 184..191)
CH_BAR_OFF      equ 153*40+5            ; $17ED: RPM bar row 153, col 5 (28 bytes)
CH_BAR_COLS     equ 28                  ; 224 px (56 half-bytes)
CH_BAR_HALF     equ CH_BAR_COLS*2       ; 56 half-bytes for 0..12000 RPM
CH_RPM_MAX      equ 12000
CH_RPM_RED      equ 10500
CH_TEMP_HOT     equ 230
CH_FUEL_LOW     equ $A0

; Driving palette indices ($C172A6, verified in hunk0.bin):
; 0 = $111 (near-black HUD bg), 8 = $445 (dark grey), 10 = $0A3 (green),
; 11 = $5CF (cyan), 12 = $F00 (red), 14 = $FC1 (yellow), 15 = $EED (white).
CH_COL_GREY     equ 8
CH_COL_GREEN    equ 10
CH_COL_CYAN     equ 11
CH_COL_RED      equ 12
CH_COL_YELLOW   equ 14
CH_COL_WHITE    equ 15

;============================================================================
; Map draw buffer address D2.l to panel_is_chase bit mask in D3.b:
; BUF0 -> 1, BUF1 -> 2, BUF3 -> 4, other -> 0. Z set when D3 == 0.

chase_buf_bit:
        moveq #1,d3
        cmp.l #BUF0,d2
        beq.s .ok
        moveq #2,d3
        cmp.l #BUF1,d2
        beq.s .ok
        moveq #4,d3
        cmp.l #BUF3,d2
        beq.s .ok
        moveq #0,d3
.ok:    tst.b d3
        rts

;============================================================================
; Clear G_BACK's bit in panel_is_chase (called from tb_end_frame .pic after
; copying the clean cockpit graphic into G_BACK). Preserves all registers.

chase_panel_clr_back:
        movem.l d2-d3/a0,-(sp)
        move.l CH_DRAW_BACK,d2
        bsr.s chase_buf_bit
        beq.s .x
        lea panel_is_chase(pc),a0
        not.b d3
        and.b d3,(a0)
.x:     movem.l (sp)+,d2-d3/a0
        rts

;============================================================================
; Wait until the blitter is idle.

ch_wait_blit:
        btst #6,$dff002
.bw:    btst #6,$dff002
        bne.s .bw
        rts

;============================================================================
; Replaces "jsr $C156CA" at F_MIRROR_CALL ($C09154).
; In 3rd-person mode: skips mirrors completely (chase_panel owns rows 148-199).
; In cockpit mode: if CH_DRAW_BACK still holds the chase telemetry panel
; (panel_is_chase bit is 1), restores the clean 52-row cockpit from chip
; CH_COCKPIT_PIC ($6420C), resets this buffer's gauge state so all 11 gauges
; redraw cleanly, clears its bit, then jumps to CH_MIRROR_BLIT so live mirrors
; blit straight onto the restored cockpit.

chase_mirrors:
        btst #0,chase_active(pc)
        beq.s .cockpit
        rts
.cockpit:
        movem.l d0-d3/a0-a1,-(sp)
        move.l CH_DRAW_BACK,d2
        bsr.s chase_buf_bit
        beq.s .go_mir
        lea panel_is_chase(pc),a1
        move.b (a1),d0
        and.b d3,d0
        beq.s .go_mir
        ; Restore 52 rows (148..199) from chip CH_COCKPIT_PIC across 4 planes.
        bsr.s ch_wait_blit
        lea CH_COCKPIT_PIC,a0
        movea.l d2,a1
        moveq #3,d0
.pl:    adda.w #CH_PANEL_OFF,a1
        move.w #CH_PANEL_LONGS-1,d1
.cp:    move.l (a0)+,(a1)+
        dbra d1,.cp
        dbra d0,.pl
        ; Reset gauge drawn-value states for this buffer so all 11 redraw.
        lea tb_vars(pc),a0
        tst.b TB_ON(a0)
        beq.s .g2
        bsr tb_gauges_clear
        bra.s .clr_bit
.g2:    movea.l G_GAUGE_PTR,a0
        moveq #10,d0
.gi:    move.w #$ffff,4(a0)
        lea 12(a0),a0
        dbra d0,.gi
.clr_bit:
        lea panel_is_chase(pc),a1
        not.b d3
        and.b d3,(a1)
.go_mir:
        movem.l (sp)+,d0-d3/a0-a1
        jmp CH_MIRROR_BLIT

;============================================================================
; Replaces "jsr $C32EE0" at F_GAUGES_CALL ($C310F2) inside $C30FF4.
; In cockpit mode: jumps straight to CH_GAUGES_UPD ($C32EE0) with zero overhead.
; In 3rd-person mode: once per buffer clears rows 148-199 to colour 0, draws
; the row-148 divider line in colour 8 and static yellow labels; every frame
; draws the RPM bar, numeric telemetry and warning/status badges directly into
; CH_DRAW_BACK using CH_FONT (never touches game text globals).

chase_panel:
        btst #0,chase_active(pc)
        bne.s .on
        jmp CH_GAUGES_UPD
.on:    movem.l d0-d7/a0-a3,-(sp)
        move.l CH_DRAW_BACK,d2
        movea.l d2,a3
        bsr chase_buf_bit
        beq.s .init
        lea panel_is_chase(pc),a1
        move.b (a1),d0
        and.b d3,d0
        bne.s .dyn
.init:  bsr ch_wait_blit
        ; Clear rows 148..199 across all 4 planes to colour 0.
        movea.l a3,a1
        moveq #0,d0
        moveq #3,d1
.cpl:   adda.w #CH_PANEL_OFF,a1
        move.w #CH_PANEL_LONGS-1,d2
.cz:    move.l d0,(a1)+
        dbra d2,.cz
        dbra d1,.cpl
        ; 1-pixel horizontal divider on row 148 in colour 8 (plane 3 = $FF).
        lea CH_PANEL_OFF+3*PLANE(a3),a1
        moveq #-1,d0
        moveq #9,d1
.div:   move.l d0,(a1)+
        dbra d1,.div
        ; Static yellow labels on rows y=19 and y=21.
        moveq #CH_COL_YELLOW,d0
        lea ch_s_rpm(pc),a0
        lea CH_ROW19+1(a3),a2
        bsr ch_puts
        lea ch_s_mph(pc),a0
        lea CH_ROW21+1(a3),a2
        bsr ch_puts
        lea ch_s_g(pc),a0
        lea CH_ROW21+10(a3),a2
        bsr ch_puts
        lea ch_s_fuel(pc),a0
        lea CH_ROW21+14(a3),a2
        bsr ch_puts
        lea ch_s_tmp(pc),a0
        lea CH_ROW21+24(a3),a2
        bsr ch_puts
        lea ch_s_bst(pc),a0
        lea CH_ROW21+33(a3),a2
        bsr ch_puts
        tst.b d3
        beq.s .dyn
        lea panel_is_chase(pc),a1
        or.b d3,(a1)
.dyn:   ; RPM bar (rows 153..158, cols 5..32) + numeric RPM (y=19, x=34..38).
        ; CH_RPM holds RPM / 2 (gauges_upd at $C32F14 doubles it with add.w d0,d0).
        move.w CH_RPM,d6
        bpl.s .rpm_ok
        moveq #0,d6
.rpm_ok:
        add.w d6,d6                     ; true RPM (unsigned, 0..65534)
        move.w d6,d0
        bsr ch_draw_rpm_bar
        move.w d6,d0
        moveq #5,d5
        moveq #CH_COL_WHITE,d6
        cmp.w #CH_RPM_RED,d0
        bcs.s .rpm_col
        moveq #CH_COL_RED,d6
.rpm_col:
        lea CH_ROW19+34(a3),a2
        bsr ch_put_num
        ; MPH (y=21, x=5..7): (speed * $369) >> 16 when speed >= 0, else 0.
        move.w CH_SPEED,d7
        moveq #0,d0
        tst.w d7
        bmi.s .mph_ok
        move.w d7,d0
        mulu.w #$369,d0
        swap d0
        cmp.w #999,d0
        ble.s .mph_ok
        move.w #999,d0
.mph_ok:
        moveq #3,d5
        moveq #CH_COL_WHITE,d6
        lea CH_ROW21+5(a3),a2
        bsr ch_put_num
        ; Gear (y=21, x=12): 'R' if speed < 0, else '1'..'4' (clamped '1'..'9').
        moveq #'R',d0
        tst.w d7
        bmi.s .gear_c
        move.w CH_GEAR,d0
        add.w #'1',d0
        cmp.w #'1',d0
        bge.s .g_hi
        moveq #'1',d0
.g_hi:  cmp.w #'9',d0
        ble.s .gear_c
        moveq #'9',d0
.gear_c:
        move.b d0,d5
        moveq #CH_COL_CYAN,d0
        bsr ch_col_masks
        move.b d5,d0
        lea CH_ROW21+12(a3),a2
        bsr ch_putc
        ; Fuel (y=21, x=19..20): (fuel + $10) >> 5, red if raw fuel <= $A0.
        move.w CH_FUEL,d7
        move.w d7,d0
        add.w #$10,d0
        lsr.w #5,d0
        cmp.w #99,d0
        ble.s .f_ok
        moveq #99,d0
.f_ok:  moveq #CH_COL_WHITE,d6
        cmp.w #CH_FUEL_LOW,d7
        bhi.s .f_col
        moveq #CH_COL_RED,d6
.f_col: moveq #2,d5
        lea CH_ROW21+19(a3),a2
        bsr ch_put_num
        ; Temp (y=21, x=28..30): (temp >> 5) - $1CB, clamped >= 0, red >= 230.
        move.w CH_TEMP,d0
        lsr.w #5,d0
        sub.w #$1cb,d0
        bpl.s .t_pos
        moveq #0,d0
.t_pos: cmp.w #999,d0
        ble.s .t_ok
        move.w #999,d0
.t_ok:  moveq #CH_COL_WHITE,d6
        cmp.w #CH_TEMP_HOT,d0
        blt.s .t_col
        moveq #CH_COL_RED,d6
.t_col: moveq #3,d5
        lea CH_ROW21+28(a3),a2
        bsr ch_put_num
        ; Boost (y=21, x=37): ((boost - $BFFF) >> 11) + 1, clamped 1..9.
        move.w CH_BOOST,d0
        sub.w #$bfff,d0
        bcc.s .b_calc
        moveq #1,d0
        bra.s .b_ok
.b_calc:
        lsr.w #8,d0
        lsr.w #3,d0
        addq.w #1,d0
        cmp.w #9,d0
        ble.s .b_ok
        moveq #9,d0
.b_ok:  moveq #1,d5
        moveq #CH_COL_WHITE,d6
        lea CH_ROW21+37(a3),a2
        bsr ch_put_num
        ; Row y=23 status and warning badges (blanked with spaces when inactive).
        ; CRUISE (x=1..6, green)
        lea ch_s_cruise(pc),a0
        moveq #CH_COL_GREEN,d0
        tst.w CH_CRUISE
        bne.s .b_cr
        lea ch_s_sp8+2(pc),a0
.b_cr:  lea CH_ROW23+1(a3),a2
        bsr ch_puts
        ; LOW FUEL (x=9..16, red) - D7 still holds raw CH_FUEL.
        lea ch_s_lowf(pc),a0
        moveq #CH_COL_RED,d0
        cmp.w #CH_FUEL_LOW,d7
        bls.s .b_lf
        lea ch_s_sp8(pc),a0
.b_lf:  lea CH_ROW23+9(a3),a2
        bsr ch_puts
        ; OIL (x=19..21, red)
        lea ch_s_oil(pc),a0
        moveq #CH_COL_RED,d0
        btst #0,CH_OIL_WARN
        bne.s .b_oil
        lea ch_s_sp8+5(pc),a0
.b_oil: lea CH_ROW23+19(a3),a2
        bsr ch_puts
        ; TIRE (x=24..27, red)
        move.b CH_DAMAGE,d7
        lea ch_s_tire(pc),a0
        moveq #CH_COL_RED,d0
        move.b d7,d1
        and.b #$0f,d1
        bne.s .b_tir
        lea ch_s_sp8+4(pc),a0
.b_tir: lea CH_ROW23+24(a3),a2
        bsr ch_puts
        ; ENGINE (x=30..35, red)
        lea ch_s_eng(pc),a0
        moveq #CH_COL_RED,d0
        and.b #$30,d7
        bne.s .b_eng
        lea ch_s_sp8+2(pc),a0
.b_eng: lea CH_ROW23+30(a3),a2
        bsr ch_puts
        movem.l (sp)+,d0-d7/a0-a3
        rts

;============================================================================
; Draw horizontal RPM bar (pixel rows 153..158, cols 5..32) in A3.
; D0.w = RPM (unsigned, clamped to CH_RPM_MAX = 12000).
; Colours: track=8 (p3), green=10 (p1+p3), yellow=14 (p1+p2+p3), red=12 (p2+p3).
; Plane 0 is always $00 and plane 3 is always $FF for all 4 bar colours.

ch_draw_rpm_bar:
        movem.l d0-d7/a1-a2,-(sp)
        cmp.w #CH_RPM_MAX,d0
        bls.s .cl
        move.w #CH_RPM_MAX,d0
.cl:    mulu.w #CH_BAR_HALF,d0
        divu.w #CH_RPM_MAX,d0           ; D0.w = 0..56 half-bytes
        move.w d0,d5
        lea CH_BAR_OFF(a3),a2
        moveq #0,d7                     ; col 0..27
.col:   move.w d7,d0
        add.w d0,d0
        addq.w #2,d0                    ; right half-byte index + 1
        cmp.w d5,d0
        ble.s .full
        subq.w #1,d0                    ; left half-byte index + 1
        cmp.w d5,d0
        beq.s .half
        moveq #0,d4                     ; unfilled track
        bra.s .band
.full:  moveq #-1,d4                    ; full byte ($FF)
        bra.s .band
.half:  move.b #$f0,d4                  ; left 4 pixels filled
.band:  cmp.w #18,d7
        bcc.s .y_r
        move.b d4,d1                    ; green (10): p1=mask, p2=0
        moveq #0,d2
        bra.s .wr
.y_r:   cmp.w #23,d7
        bcc.s .red
        move.b d4,d1                    ; yellow (14): p1=mask, p2=mask
        move.b d4,d2
        bra.s .wr
.red:   moveq #0,d1                     ; red (12): p1=0, p2=mask
        move.b d4,d2
.wr:    move.w #5,d6                    ; 6 pixel rows (153..158)
        movea.l a2,a1
.r:     clr.b (a1)
        move.b d1,PLANE(a1)
        move.b d2,2*PLANE(a1)
        st 3*PLANE(a1)
        lea 40(a1),a1
        dbra d6,.r
        addq.l #1,a2
        addq.w #1,d7
        cmp.w #CH_BAR_COLS,d7
        bcs.s .col
        movem.l (sp)+,d0-d7/a1-a2
        rts

;============================================================================
; Colour index D0.w (0..15) -> opaque byte masks D1.b..D4.b (0 or $FF).

ch_col_masks:
        btst #0,d0
        sne d1
        btst #1,d0
        sne d2
        btst #2,d0
        sne d3
        btst #3,d0
        sne d4
        rts

;============================================================================
; Draw single opaque 8x8 glyph D0.b at plane-0 address A2 with plane masks
; D1.b..D4.b. Advances A2 by 1. Preserves D1-D5/D7/A0/A3-A6 (D6 used as temp).

ch_putc:
        movem.l d0/d5-d6/a1-a2,-(sp)
        and.w #$ff,d0
        sub.w #$1f,d0
        lsl.w #3,d0
        lea CH_FONT,a1
        adda.w d0,a1
        moveq #7,d5
.row:   move.b (a1)+,d0
        move.b d0,d6
        and.b d1,d6
        move.b d6,(a2)
        move.b d0,d6
        and.b d2,d6
        move.b d6,PLANE(a2)
        move.b d0,d6
        and.b d3,d6
        move.b d6,2*PLANE(a2)
        and.b d4,d0
        move.b d0,3*PLANE(a2)
        lea 40(a2),a2
        dbra d5,.row
        movem.l (sp)+,d0/d5-d6/a1-a2
        addq.l #1,a2
        rts

;============================================================================
; Draw NUL-terminated string A0 at plane-0 address A2, colour D0.w.
; Preserves all registers.

ch_puts:
        movem.l d0-d6/a0-a2,-(sp)
        bsr.s ch_col_masks
.lp:    move.b (a0)+,d0
        beq.s .x
        bsr.s ch_putc
        bra.s .lp
.x:     movem.l (sp)+,d0-d6/a0-a2
        rts

;============================================================================
; Draw right-aligned unsigned word D0.w, width D5.w (1..5), colour D6.w
; starting at leftmost cell A2 (plane 0). Preserves all registers.

ch_put_num:
        movem.l d0-d7/a1-a2,-(sp)
        move.w d0,d7
        move.w d6,d0
        bsr ch_col_masks
        subq.w #1,d5
        adda.w d5,a2
        move.w d5,d6
.dig:   cmp.w d6,d5
        beq.s .emit
        tst.w d7
        bne.s .emit
        moveq #' ',d0
        bra.s .draw
.emit:  moveq #0,d0
        move.w d7,d0
        divu.w #10,d0
        move.w d0,d7
        swap d0
        add.b #'0',d0
.draw:  bsr ch_putc
        subq.l #2,a2
        dbra d5,.dig
        movem.l (sp)+,d0-d7/a1-a2
        rts

;============================================================================
; Telemetry labels and warning badges (NUL-terminated uppercase ASCII).

ch_s_rpm:       dc.b 'RPM',0
ch_s_mph:       dc.b 'MPH',0
ch_s_g:         dc.b 'G',0
ch_s_fuel:      dc.b 'FUEL',0
ch_s_tmp:       dc.b 'TMP',0
ch_s_bst:       dc.b 'BST',0
ch_s_cruise:    dc.b 'CRUISE',0
ch_s_lowf:      dc.b 'LOW FUEL',0
ch_s_oil:       dc.b 'OIL',0
ch_s_tire:      dc.b 'TIRE',0
ch_s_eng:       dc.b 'ENGINE',0
ch_s_sp8:       dc.b '        ',0
                even
