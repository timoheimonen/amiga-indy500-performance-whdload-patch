; Indianapolis 500 WHDLoad Slave V1.2
; Copyright (c) 2026 Timo Heimonen <timo.heimonen@proton.me>
; Licensed under the MIT License. See the LICENSE file for details.
;
; Game addresses and constants of the interpolated rendering.

F_LOOP_TOP      equ G+$C08D5E       ; move.w sim_step_counter,d0; beq.b self
F_REP_START     equ G+$C08E1E       ; jsr replay_frame_start
F_SNAPSHOT      equ G+$C08E50       ; move.w #5,d2 ... copy 6 longs
F_SNAPSHOT_END  equ G+$C08E66       ; clr.w sim_step_counter
F_CAR_LIST      equ G+$C08E76       ; jsr build_car_list
F_RENDER        equ G+$C08EA8       ; movem.w camera,d0-d5; jsr view_setup
F_MENU_CALL     equ G+$C091E8       ; jsr menu_handler (G_STATE bit 0)
G_SIM_DISABLE   equ G+$C093E6       ; mask SOFTINT
G_SIM_ENABLE    equ G+$C093F0
G_STEP_COUNTER  equ G+$C1243E       ; followed by the camera block
G_SNAPSHOT      equ G+$C093B2       ; render_camera_snapshot (24 bytes)
G_FRAME_FLAGS   equ G+$C093E3       ; bit 0: normal in-car frame
G_BUILD_CARS    equ G+$C28FAC       ; builds car_draw_list from the objects
G_CAR_OBJECTS   equ G+$C2B364       ; 33 objects of $56 bytes
G_REP_START     equ G+$C2F930       ; replay_frame_start
G_REP_CAM       equ G+$C2F26E       ; 10 words: step counter + camera
G_REP_BUILD     equ G+$C30CE0       ; builds car_draw_list from replay_objects
G_REP_OBJECTS   equ G+$C60328       ; up to 33 entries of $16 bytes
G_REP_COUNT     equ G+$C605FE       ; number of replay_objects
G_REP_CTRL      equ G+$C2F392       ; bit 0 pause, 1 half, 2 4x, 3 reverse
G_REP_HALF      equ G+$C2F393       ; toggles 0/1 in half speed replay
G_REP_VIEW      equ G+$C2F395       ; replay/demo camera view index
G_DEMO_VIEW     equ G+$C2F552       ; demo camera label index
G_FADE_MODE     equ G+$C2F4E3       ; non-zero during replay end wipe
G_DEBRIS_CLR    equ G+$C34FA2       ; clears debris (reverse replay)
G_MENU          equ G+$C331A8       ; menu handler
G_DIVIDER       equ G+$C1AF8E       ; sim_tick_divider, 4..1
G_REQUEST       equ G+$C1AFA3       ; sim_request, bit 0
G_TICKS_SINCE   equ G+$C1AF94       ; ticks_since_frame
G_DEMO          equ G+$C2F4E6       ; demo_mode, bit 0
G_MODE          equ G+$C1273A       ; bit 1: replay frame path, bit 2: panel
G_STATE         equ G+$C1273B       ; bit 0: menu open
F_FRAME_END     equ G+$C14180       ; btst.b #0,$C2F4E4.l
F_FRAME_END_RET equ G+$C091F8       ; return address from frame_loop
F_VBL_SWAP      equ G+$C13EB4       ; bclr.b #0,$C1AFA2.l; beq.b
F_TRANSITION    equ G+$C142D4       ; add.w d0,d0 x2; move.w #$10,$C1AF64.l
F_TRANSITION_CONT equ G+$C142E0
G_NO_SWAP       equ G+$C2F4E4       ; bit 0: frame_end does not swap
G_FE_TEXT       equ G+$C1320C       ; called by frame_end before the swap
G_FE_HUD        equ G+$C15648
G_SWAP          equ G+$C1AFA2       ; bit 0: swap at the next VBL
G_COCKPIT_SRC   equ G+$C1AF9E       ; cockpit picture to copy after the swap
G_FRONT         equ G+$C17414       ; draw_buffer_ptrs: front, back
G_BACK          equ G+$C17418
G_FRONT_COP     equ G+$C1741C       ; copper_list_ptrs: front, back
G_BACK_COP      equ G+$C17420
G_FADE_COUNT    equ G+$C1AF64
F_GAUGE_LOAD    equ G+$C32FC2       ; movea.l gauge_ptr,a0 (cockpit gauges)
F_GAUGE_INIT    equ G+$C32E88       ; move.l #gauges0,gauge_ptr
F_COCKPIT_DRAWN equ G+$C159A6       ; move.w #$100,$dff040: both cockpit loaders,
                                    ; after the picture went into the back buffer
G_GAUGE_PTR     equ G+$C330F0       ; the state drawn next, then the other
G_GAUGE_PTR2    equ G+$C330F4
G_GAUGES0       equ G+$C32FE8       ; two gauge states of 11 items: type,
G_GAUGES1       equ G+$C3306C       ; new value, value drawn, rectangle
F_HUD_BAND      equ G+$C31002       ; jsr band_copy (front to back)
F_REP_BAND      equ G+$C2FA54       ; jsr band_copy (demo/replay HUD)
G_BAND_COPY     equ G+$C141F0
CIAA_TBLO       equ $BFE601
CIAA_TBHI       equ $BFE701

PLANE           equ $1F40           ; one bit plane of a draw buffer
BAND_LEN        equ 24*40           ; status band rows 0-23 of a plane
BUF0            equ $400            ; the game's draw buffers
BUF1            equ $8100
COPPER1         equ $630C4          ; their copper lists (hunk 4)
COPPER2         equ $630FC          ; 4 planes, colours 1-3, end: 48 bytes
BUF3            equ $20000          ; third buffer in chip memory the game
COPPER3         equ BUF3+4*PLANE    ; leaves unused in the WHDLoad layout

CAM_BYTES       equ 24
REP_CAM_WORDS   equ 10
CARS            equ 33
CAR_SIZE        equ $56
REP_SIZE        equ $16
TRACK_LEN       equ 39600
TICK            equ $2E6B           ; timer B period
GAUGE_SIZE      equ 11*12
CAM_SNAP        equ 2000            ; larger moves are cuts, not motion
CAM_Z_SNAP      equ 200             ; vertical jump: camera cut
CAR_SNAP        equ 1000

        ifd OPTIONS
F_MIRROR_CALL   equ G+$C09154       ; frame_loop (cockpit): jsr mirror_blit
F_GAUGES_CALL   equ G+$C310F2       ; HUD update: jsr gauges_upd ($C32EE0)
CH_MIRROR_BLIT  equ G+$C156CA       ; original mirror blits
CH_GAUGES_UPD   equ G+$C32EE0       ; original gauges update + draw
CH_COCKPIT_PIC  equ $6420C          ; chip RAM clean cockpit picture (NOT G+)
CH_FONT         equ G+$C19B98       ; 8 bytes/glyph, index = ascii - $1F
CH_DRAW_BACK    equ G+$C17418       ; back buffer pointer
CH_COS_TABLE    equ G+$C0D2CA       ; 1024 words, 2.14
CH_BANK_TAB     equ G+$C11E7A       ; track_shape_at bank table
CH_INNER_TAB    equ G+$C0F718       ; inner wall lateral limits table (496w)
CH_OUTER_TAB    equ G+$C0FAF8       ; outer wall lateral limits table (496w)
CH_CAR_DRAW_LIST equ G+$C2BE7A      ; car_draw_list header + 12-byte records
CH_SPEED        equ G+$C125C8       ; word: signed speed (MPH = (d0*$369)>>16)
CH_RPM          equ G+$C1263A       ; word: half-RPM (RPM = d0 * 2, idle 2000)
CH_GEAR         equ G+$C1264A       ; word: 0..3 -> '1'..'4'
CH_TEMP         equ G+$C1264C       ; word: degF = (d0>>5) - $1CB
CH_FUEL         equ G+$C12652       ; word: gal = (d0+$10)>>5; <= $A0 low fuel
CH_OIL_WARN     equ G+$C12674       ; byte: bit 0 = oil/engine warning
CH_CRUISE       equ G+$C12702       ; word: non-zero = cruise control active
CH_BOOST        equ G+$C12710       ; word: ((d0-$BFFF)>>11)+1 -> 1..9
CH_DAMAGE       equ G+$C12718       ; byte: bits 0-3 tyres, 4 engine, 5 stopped
        endif
