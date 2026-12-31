; LOWTIDE: an original exploration game for the Tiger Game.com. See docs/plan.md.
;
; Register use: r0-r9 are scratch in every routine; r10-r15 are kept unless a comment says so.
; Rooms, text and tables are in bank $21 (6000-7FFF); the art is DMA bank $24.
; All code is in bank $20 (4000-5FFF), mapped by the BIOS. `start` maps bank $21 at MMU3, and
; neither mapping changes after that.
;
; Flags after `cmp a, b`: c = a < b, nc or uge = a >= b (unsigned), z = equal. `mov` leaves
; the flags alone, which some branches below rely on.
; The BIOS calls, the DMA, the pad and the sound chip are described in the studio's
; docs/assembly.md.

        .title "LOWTIDE"
        .program_id SAVE_ID
        .chip 256K
        .entry entry
        .icon bank(sheet), 0, 192

SAVE_ID = $4C54
; --- interrupts and the BIOS
IE0_RUN = $00                   ; the LCD's vblank request is polled in IR0, never taken
IE1_RUN = $50                   ; Timer1 and the BIOS's clock timer
SVC_GATE = $20F1                ; BIOS system calls: see `save_game`
IRQ_TAIL = $2142                ; how a Timer1 handler returns: restores MMU2, then iret
RECORDS = $FC60                 ; the BIOS's ten save records, 64 bytes each: only read here
; --- the screen
ROOM_X = 4                      ; the room's left edge on the screen; its top is row 0
VRAM0 = $A000                   ; page 0; page 1 follows at $C000
DMC_OPAQUE = $83                ; copy from the art's bank, every pen
DMC_CLEAR = $82                 ; pen 0 of the source left out
; --- the map. C_ are tile codes, as in tools/world.py's CODES; P_ are picture numbers in the
; sheet, as drawn by tools/art.py. ROOM_W, ROOM_H and ACROSS are world.py's W, H and ACROSS.
ROOM_W = 12
ROOM_H = 8
ACROSS = 4                      ; rooms in a row of the map: a power of two, `look` masks with it
C_LOW = 2
C_CHANNEL = 3
C_RAFT = 4
C_GATE1 = 5
C_GATE2 = 6
C_CHARGE = 7
C_TURBINE = 8                   ; 8, 9, 10
C_TOOL = 11                     ; 11, 12, 13: wheel, fuse, crank
C_NOTE = 14
C_SEA = 17                      ; 15 pipe and 16 machine have no name: they only block
P_FLOOR = 0
P_SHALLOW = 3                   ; and 4: two frames
P_DEEP = 5                      ; and 6
P_RAFT_UP = 7
P_RAFT_DOWN = 8
P_GATE = 9
P_TURBINE = 11                  ; stopped; 12 and 13 turning
P_TOOL = 14                     ; 14, 15, 16: wheel, fuse, crank
P_TOCK = 32                     ; two frames for each `dir`
; --- play
ST_TITLE = 0
ST_PLAY = 1
ST_WIN = 2
BATTERY_FULL = 192              ; world.py's BATTERY; the HUD's bar shows a quarter of it
STEP_TICKS = 8                  ; at two pixels a tick (`slide`): one tile
        .if TEST_TIDE
TIDE_TICKS = 60
        .else
TIDE_TICKS = 600                ; ten seconds a stage: low, mid, high, mid.
                                ; tools/check.py's timings assume 600
        .endif
MSG_TICKS = 240
SWELL_TICKS = 64                ; the tide's noise: about a second. `sound_tick` works the level out
                                ; from it, so a longer swell is louder too: its peak is 1/16 of this
NONE = $FF

        .org $F400
ram_start:
state:      .ds 1
ticks:      .ds 1               ; counted by Timer1
done_ticks: .ds 1               ; the value of `ticks` the game has caught up with
due:        .ds 1               ; updates still to run before the next frame is drawn
back_page:  .ds 1               ; 0 or 1: the VRAM page being drawn, not shown
pad:        .ds 1               ; U D L R Menu Pause Sound A
pad_new:    .ds 1
pad2:       .ds 1               ; B C Power D, bit 7 touch
pad2_new:   .ds 1
touch_col:  .ds 1               ; 0-12, and row 0-9: cells of about 15 x 16 pixels
touch_row:  .ds 1
want:       .ds 1               ; direction asked for this tick, or NONE
act:        .ds 1               ; 1: use what Tock faces
room:       .ds 1
tx:         .ds 1               ; Tock's tile
ty:         .ds 1
px:         .ds 1               ; and his pixel place in the room
py:         .ds 1
dir:        .ds 1               ; 0 down, 1 up, 2 left, 3 right
step:       .ds 1               ; ticks left of a step
pause:      .ds 1               ; ticks before he can move, just into a room
in_x:       .ds 1               ; where he came into the room: always dry
in_y:       .ds 1
phase:      .ds 1               ; tide phase 0-3
tide:       .ds 1               ; 0 low, 1 mid, 2 high
tide_left:  .ds 2
tools:      .ds 1               ; bits 0-2
turbines:   .ds 1               ; bits 0-2: running
battery:    .ds 1               ; BATTERY_FULL down to 0
home_room:  .ds 1               ; the last charging point
home_x:     .ds 1
home_y:     .ds 1
aim_room:   .ds 1               ; `look`'s answer
aim_x:      .ds 1
aim_y:      .ds 1
message:    .ds 2               ; text shown, 0 for none
msg_left:   .ds 1
hud_left:   .ds 1               ; pages whose HUD is out of date
has_save:   .ds 1
clock:      .ds 1               ; drives the animation
cur_x:      .ds 1
cur_y:      .ds 1
beep_left:  .ds 1
noise_left: .ds 1
noise_swell: .ds 1              ; 1 if the last noise started was `swell`; stays 1 after it ends
song_at:    .ds 1
song_left:  .ds 1
buf:        .ds ROOM_W * ROOM_H
ram_end:

; ================================================================= code
        .bank $20
        .org $4020
; The BIOS calls here with a message in r2: 0 is run, and every other one must return.
entry:  cmp r2, #0
        br z, start
        ret

; Set up the machine: bank $21 at MMU3, the 60 Hz Timer1 tick, clear RAM and both VRAM pages.
; Falls into `main`, which never returns.
start:  di
        mov MMU3, #bank(rooms)
        movw rr0, #tick_irq
        movw $0102, rr0         ; the BIOS's Timer1 vector, then the bank it maps for it
        mov $A6, #bank(tick_irq)
        mov TM1D, #81           ; the limit first: writing TM1C restarts the count
        mov TM1C, #$81          ; on, at about 60 Hz
        mov IE0, #IE0_RUN
        mov IE1, #IE1_RUN
        movw rr0, #ram_start
        clr r2
.clr:   mov (rr0)+, r2
        cmpw rr0, #ram_end
        br nz, .clr
        movw rr0, #VRAM0
.vram:  mov (rr0)+, r2
        cmpw rr0, #$E000
        br nz, .vram
        call sound_init
        call find_save
        bclr LCDC, #6           ; LCDC bit 6 is the page shown: show 0, draw on 1
        mov r0, #1
        mov back_page, r0
        ei

; Run `update` once for each tick since the last frame, 4 at most, then draw the back page,
; wait for vblank and show it: so a slow frame doesn't slow the game.
main:   mov r0, ticks
        mov r1, done_ticks
        mov r2, r0
        sub r2, r1
        br z, main
        cmp r2, #5
        br c, .run
        mov r2, #4              ; far behind: drop the rest
        mov r1, r0
        sub r1, r2
.run:   add r1, r2
        mov done_ticks, r1
        mov due, r2
.tick:  call update
        mov r0, due
        dec r0
        mov due, r0
        br nz, .tick
        call render
        call wait_vblank
        mov r0, back_page
        cmp r0, #0
        br z, .show0
        bset LCDC, #6
        clr r0
        br .flip
.show0: bclr LCDC, #6
        mov r0, #1
.flip:  mov back_page, r0
        br main

; Timer1's handler. The BIOS's stub has switched register banks, so this r0 isn't the game's.
tick_irq:
        mov r0, ticks
        inc r0
        mov ticks, r0
        jmp IRQ_TAIL

; Wait for the LCD's request (IR0 bit 0), but 2 ticks at most, so the game can't hang here.
wait_vblank:
        mov r1, ticks
        add r1, #2
        bclr IR0, #0
.w:     bbs IR0, #0, .done
        mov r0, ticks
        cmp r0, r1
        br nz, .w
.done:  ret

; ----------------------------------------------------------------- one tick
; One tick of the game: input, sound, then what `state` calls for.
update: call read_input
        call sound_tick
        call song_tick
        mov r0, clock
        inc r0
        mov clock, r0
        mov r0, state
        cmp r0, #ST_PLAY
        jmp z, play
        cmp r0, #ST_WIN
        br z, .win
        mov r0, pad2_new        ; the title: C begins again, A or a tap goes on
        bbs r0, #1, .new
        bbs r0, #7, .go
        mov r0, pad_new
        bbs r0, #7, .go
        ret
.go:    mov r0, has_save
        cmp r0, #0
        br z, .new
        call load_game
        call enter_game
        movw rr0, #m_back
        jmp say
.new:   jmp new_game
.win:   mov r0, pad_new
        bbs r0, #7, .title
        mov r0, pad2_new
        bbs r0, #7, .title
        ret
.title: clr r0
        mov state, r0
        mov r0, #2
        mov hud_left, r0
        ret

; Begin at START_X, START_Y of room 0 at low tide, with nothing carried or running. Falls
; through to enter_game.
new_game:
        clr r0
        mov room, r0
        mov home_room, r0
        mov tools, r0
        mov turbines, r0
        mov phase, r0
        mov r0, #START_X
        mov tx, r0
        mov home_x, r0
        mov r0, #START_Y
        mov ty, r0
        mov home_y, r0
; Start playing from room, tx, ty, phase, tools and turbines, with a full battery and a whole
; tide stage to go. `load_game` and new_game set those.
enter_game:
        mov r0, #ST_PLAY
        mov state, r0
        mov r0, #BATTERY_FULL
        mov battery, r0
        clr r0
        mov step, r0
        mov dir, r0
        movw rr0, #TIDE_TICKS
        movw tide_left, rr0
        call set_tide
        call load_room
        movw rr0, #m_start
        ; falls through

; Show message rr0.
say:    movw message, rr0
        mov r0, #MSG_TICKS
        mov msg_left, r0
; Have the HUD drawn again, on both pages.
hud_changed:
        mov r0, #2
        mov hud_left, r0
        ret

; tide = the level for `phase`. Uses r0, r2, r3.
set_tide:
        clr r2
        mov r3, phase
        mov r0, tide_levels(rr2)
        mov tide, r0
        br hud_changed

; Copy the room into buf, remember tx, ty as the way in, and fall through to put Tock there.
load_room:
        clr r2
        mov r3, room
        mult rr2, #ROOM_W * ROOM_H
        addw rr2, #rooms
        movw rr4, #buf
        mov r1, #ROOM_W * ROOM_H
.c:     mov r0, (rr2)+
        mov (rr4)+, r0
        dbnz r1, .c
        mov r0, tx
        mov in_x, r0
        mov r0, ty
        mov in_y, r0
; Put Tock's pixels on his tile (16 pixels a tile, so swap multiplies), and end any step.
place:  mov r0, tx
        swap r0
        mov px, r0
        mov r0, ty
        swap r0
        mov py, r0
        clr r0
        mov step, r0
        jmp hud_changed

; ----------------------------------------------------------------- play
; One tick of play: the message's time, the tide's clock, then Tock, mid-step or standing.
play:   mov r0, pad_new         ; Menu: back to the title; A there goes on from the save
        bbc r0, #4, .on
        clr r0
        mov state, r0
        ret
.on:    mov r0, msg_left
        cmp r0, #0
        br z, .tide
        dec r0
        mov msg_left, r0
        cmp r0, #0
        br z, .hush
        mov r0, pad2_new        ; B closes a message
        bbc r0, #0, .tide
.hush:  clr r0
        mov msg_left, r0
        clr r1
        movw message, rr0
        call hud_changed
.tide:  movw rr0, tide_left
        decw rr0
        movw tide_left, rr0
        br nz, .walk
        movw rr0, #TIDE_TICKS
        movw tide_left, rr0
        mov r0, phase
        inc r0
        and r0, #3
        mov phase, r0
        call set_tide
        call swell
        mov r0, step
        cmp r0, #0
        br nz, .walk            ; in mid-step: judged when it ends
        call afloat
.walk:  mov r0, step
        cmp r0, #0
        jmp z, idle
        dec r0
        mov step, r0
        call slide
        mov r0, step
        cmp r0, #0
        br z, arrive
        ret

; Move px, py two pixels toward dir.
slide:  mov r3, dir
        mov r0, px
        mov r1, py
        cmp r3, #1
        br c, .down
        br z, .up
        cmp r3, #2
        br z, .left
        add r0, #2
        br .put
.left:  sub r0, #2
        br .put
.up:    sub r1, #2
        br .put
.down:  add r1, #2
.put:   mov px, r0
        mov py, r1
        ret

; A step has ended: the water may take him, or he is on a charging point, which fills the
; battery, becomes home and saves, or the battery may be flat.
arrive: call afloat
        call here
        cmp r0, #C_CHARGE
        br z, .charge           ; first: he may get here on the last of the battery
        mov r0, battery
        cmp r0, #0
        br z, flat
        ret
.charge:
        mov r0, #BATTERY_FULL
        mov battery, r0
        mov r0, room
        mov home_room, r0
        mov r0, tx
        mov home_x, r0
        mov r0, ty
        mov home_y, r0
        call save_game
        movw rr0, #178
        call tone
        movw rr0, #m_charge
        jmp say

; The battery is flat: wake at the last charging point with a full one.
flat:   mov r0, home_room
        mov room, r0
        mov r0, home_x
        mov tx, r0
        mov r0, home_y
        mov ty, r0
        mov r0, #BATTERY_FULL
        mov battery, r0
        call load_room
        call splash
        movw rr0, #m_flat
        jmp say

; If the water has taken Tock's tile, carry him back to the way in, at a cost of 12 charge.
afloat: call here
        call resolve
        cmp r1, #2
        br z, .wash
        ret
.wash:  mov r0, in_x
        mov tx, r0
        mov r0, in_y
        mov ty, r0
        call place
        mov r0, battery
        sub r0, #12
        br ugt, .ok             ; not at 0 either: nothing here checks for a flat battery
        mov r0, #1
.ok:    mov battery, r0
        call splash
        movw rr0, #m_wash
        jmp say

; r0 = the code of Tock's tile.
here:   mov r0, tx
        mov r1, ty
; r0 = the code of tile r0, r1 of this room. Uses r2, r3.
tile_at:
        clr r2
        mov r3, r1
        mult rr2, #ROOM_W
        add r3, r0
        adc r2, #0
        mov r0, buf(rr2)
        ret

; r0 = a tile's code -> r0 = the picture it shows now, r1 = 0 dry, 1 shallow, 2 blocked.
; The rules tools/world.py's `passable` solves the map with: change both. Uses r2, r3.
; rr2 is the code all through, to index the tables with; .turbine and .tool make it 0-2.
resolve:
        clr r2
        mov r3, r0
        cmp r0, #C_LOW
        br c, .plain
        br z, .low
        cmp r0, #C_CHANNEL
        br z, .channel
        cmp r0, #C_RAFT
        br z, .raft
        cmp r0, #C_GATE1
        br z, .gate1
        cmp r0, #C_GATE2
        br z, .gate2
        cmp r0, #C_SEA
        br z, .deep
        cmp r0, #C_TURBINE
        br c, .plain
        cmp r0, #C_TOOL
        br c, .turbine
        cmp r0, #C_NOTE
        br c, .tool
.plain: mov r0, pictures(rr2)
        mov r1, blocks(rr2)
        ret
.low:   mov r1, tide
        cmp r1, #1
        br c, .plain
        br z, .shallow
.deep:  mov r0, #P_DEEP
        mov r1, #2
        br .ripple
.channel:
        mov r1, tide
        cmp r1, #0
        br nz, .deep
.shallow:
        mov r0, #P_SHALLOW
        mov r1, #1
.ripple:
        mov r3, clock           ; two frames, about three changes a second
        bbc r3, #4, .done
        inc r0
.done:  ret
.raft:  mov r1, tide
        cmp r1, #2
        br z, .up
        mov r0, #P_RAFT_DOWN
        mov r1, #2
        ret
.up:    mov r0, #P_RAFT_UP
        clr r1
        ret
.gate1: mov r1, turbines
        bbs r1, #0, .open
        br .shut
.gate2: mov r1, turbines
        bbs r1, #1, .open
.shut:  mov r0, #P_GATE
        mov r1, #2
        ret
.open:  clr r0
        clr r1
        ret
.turbine:
        sub r3, #C_TURBINE
        mov r1, bits(rr2)
        mov r3, turbines
        and r1, r3
        mov r0, #P_TURBINE
        br z, .stopped
        inc r0
        mov r3, clock
        bbc r3, #2, .stopped
        inc r0
.stopped:
        mov r1, #2
        ret
.tool:  sub r3, #C_TOOL
        mov r1, bits(rr2)
        mov r2, tools
        and r1, r2
        br nz, .open            ; taken: bare floor
        mov r0, r3
        add r0, #P_TOOL
        mov r1, #2
        ret

; ----------------------------------------------------------------- walking
; Standing still: turn the pad or the stylus into a step or a use. The costs of a step are in
; tools/world.py's `solve` too: change both.
idle:   mov r0, pause
        cmp r0, #0
        br z, .ready
        dec r0
        mov pause, r0
        ret
.ready: call read_wish
        mov r0, want
        cmp r0, #NONE
        br z, .act
        mov dir, r0
        call look               ; r0 = the code ahead, NONE off the map
        cmp r0, #NONE
        br z, .act
        call resolve            ; r1 = dry, shallow or blocked: .go needs it still
        cmp r1, #2
        br nz, .go
        mov r0, pad2_new        ; a new tap on something solid uses it
        bbc r0, #7, .act
        mov r0, #1
        mov act, r0
.act:   mov r0, act
        cmp r0, #0
        br z, .done
        jmp use
.done:  ret
.go:    mov r0, battery         ; dry ground costs 1, wading 3
        dec r0
        cmp r1, #0
        br z, .pay
        cmp r0, #2
        br uge, .wade
        mov r0, #2
.wade:  sub r0, #2
.pay:   mov battery, r0
        call hud_changed
        mov r0, aim_x           ; Tock's tile is the new one from here; `slide` catches up
        mov tx, r0
        mov r0, aim_y
        mov ty, r0
        mov r0, aim_room
        mov r1, room
        cmp r0, r1
        br nz, .leave
        mov r0, #STEP_TICKS
        mov step, r0
        ret
.leave: mov room, r0
        call load_room
        mov r0, #STEP_TICKS     ; or a button still held walks him on at once
        mov pause, r0
        mov r0, battery
        cmp r0, #0
        jmp z, flat
        ret

; The tile ahead of Tock -> aim_room, aim_x, aim_y and r0 = its code, or NONE off the map.
; tools/world.py's `step` finds the tile the same way: change both. Uses r1-r7.
look:   mov r5, room
        mov r0, tx
        mov r1, ty
        mov r3, dir
        cmp r3, #1
        br c, .down
        br z, .up
        cmp r3, #2
        br z, .left
        inc r0
        cmp r0, #ROOM_W
        br nz, .same
        clr r0
        inc r5
        mov r4, r5
        and r4, #ACROSS - 1
        br z, .off
        br .other
.left:  dec r0
        cmp r0, #NONE
        br nz, .same
        mov r0, #ROOM_W - 1
        mov r4, r5
        and r4, #ACROSS - 1
        br z, .off
        dec r5
        br .other
.up:    dec r1
        cmp r1, #NONE
        br nz, .same
        mov r1, #ROOM_H - 1
        sub r5, #ACROSS
        br c, .off
        br .other
.down:  inc r1
        cmp r1, #ROOM_H
        br nz, .same
        clr r1
        add r5, #ACROSS
        cmp r5, #ROOM_COUNT
        br nc, .off
.other: mov aim_room, r5
        mov aim_x, r0
        mov aim_y, r1
        clr r2                  ; the code from the next room's map
        mov r3, r1
        mult rr2, #ROOM_W
        add r3, r0
        adc r2, #0
        movw rr6, rr2
        clr r2
        mov r3, r5
        mult rr2, #ROOM_W * ROOM_H
        addw rr2, rr6
        mov r0, rooms(rr2)
        ret
.same:  mov aim_room, r5
        mov aim_x, r0
        mov aim_y, r1
        jmp tile_at
.off:   mov r0, #NONE
        ret

; Use, take or read what Tock faces. r4 = its code throughout. Tools and turbines pair up:
; bit n of `tools` starts turbine n. Taking a tool or starting a turbine saves the game.
use:    call look
        cmp r0, #NONE
        br z, .none
        mov r4, r0
        cmp r4, #C_CHANNEL
        br z, .deep
        cmp r4, #C_LOW
        br z, .deep
        cmp r4, #C_SEA
        br z, .deep
        cmp r4, #C_RAFT
        br z, .raft
        cmp r4, #C_GATE1
        br c, .none
        cmp r4, #C_CHARGE
        br c, .gate
        br z, .none
        cmp r4, #C_TOOL
        br c, .turbine
        cmp r4, #C_NOTE
        br c, .tool
        br z, .note
.none:  ret
.deep:  call resolve
        cmp r1, #2
        br nz, .none
        movw rr0, #m_deep
        jmp say
.raft:  mov r0, tide
        cmp r0, #2
        br z, .none
        movw rr0, #m_raft
        jmp say
.gate:  call resolve
        cmp r1, #2
        br nz, .none
        movw rr0, #m_gate
        jmp say
.note:  clr r2
        mov r3, room
        sll r3
        movw rr0, notes(rr2)
        jmp say
.tool:  clr r2
        mov r3, r4
        sub r3, #C_TOOL
        mov r0, bits(rr2)
        mov r1, tools
        mov r5, r1
        and r5, r0
        br nz, .none            ; taken already
        or r0, r1
        mov tools, r0
        push r3
        call save_game
        movw rr0, #237
        call tone
        pop r3
        clr r2
        sll r3
        movw rr0, took(rr2)
        jmp say
.turbine:
        clr r2
        mov r3, r4
        sub r3, #C_TURBINE
        mov r0, bits(rr2)
        mov r1, turbines
        mov r5, r1
        and r5, r0
        br nz, .runs
        mov r5, tools
        and r5, r0
        br z, .needs
        or r0, r1
        mov turbines, r0
        push r3
        call save_game
        call rumble
        pop r3
        mov r0, turbines
        cmp r0, #7
        br z, .won
        clr r2
        sll r3
        movw rr0, ran(rr2)
        jmp say
.needs: sll r3                  ; r2 is still 0
        movw rr0, needs(rr2)
        jmp say
.runs:  movw rr0, #m_runs
        jmp say
.won:   clr r0                  ; nothing to carry on: find_save says the same after power-off
        mov has_save, r0
        mov r0, #ST_WIN
        mov state, r0
        ret

; want, act from the pad, or from the stylus: toward the cell touched, along the longer way,
; or a use on Tock. At .set r0 is the direction, numbered as `dir`.
read_wish:
        clr r0
        mov act, r0
        mov r0, #NONE
        mov want, r0
        mov r1, pad_new
        bbc r1, #7, .pad
        mov r0, #1
        mov act, r0
.pad:   mov r1, pad
        clr r0
        bbs r1, #1, .set
        inc r0
        bbs r1, #0, .set
        inc r0
        bbs r1, #2, .set
        inc r0
        bbs r1, #3, .set
        mov r1, pad2
        bbs r1, #7, .touch
        ret
.set:   mov want, r0
        ret
.touch: mov r0, touch_row
        cmp r0, #ROOM_H
        br uge, .tap            ; the HUD: as A
        mov r1, ty
        sub r0, r1              ; r0 = rows away
        clr r2
        mov r3, touch_col       ; a column is about 15 pixels: its middle, as a tile
        mult rr2, #15
        add r3, #7 - ROOM_X
        swap r3
        and r3, #$0F
        mov r1, tx
        sub r3, r1              ; r3 = columns away
        mov r4, r0              ; r4, r5 = how far each way
        bbc r4, #7, .py
        neg r4
.py:    mov r5, r3
        bbc r5, #7, .px
        neg r5
.px:    mov r1, r4
        or r1, r5
        br z, .self
        cmp r5, r4
        br uge, .across
        mov r1, r0
        clr r0
        bbc r1, #7, .set
        inc r0
        br .set
.across:
        mov r0, #3
        bbc r3, #7, .set
        dec r0
        br .set
; A new tap on Tock himself in a doorway, a tile on the room's edge, walks him out by it.
.self:  mov r1, pad2_new
        bbc r1, #7, .no
        mov r0, #2
        mov r1, tx
        cmp r1, #0
        jmp z, .set
        inc r0
        cmp r1, #ROOM_W - 1
        jmp z, .set
        mov r0, #1
        mov r1, ty
        cmp r1, #0
        jmp z, .set
        dec r0
        cmp r1, #ROOM_H - 1
        jmp z, .set
.tap:   mov r1, pad2_new
        bbc r1, #7, .no
        mov r0, #1
        mov act, r0
.no:    ret

; ----------------------------------------------------------------- input
; pad, pad2 = the buttons held and bit 7 of pad2 the stylus; pad_new, pad2_new = those not
; held last tick. The ports read 0 for pressed, and P2 selects which buttons P0 shows.
read_input:
        mov P1, #$FF
        mov P2, #$7F
        mov r0, P0
        com r0
        mov r1, P1
        com r1
        and r1, #3
        mov P2, #$FF
        mov r2, P0
        com r2
        and r2, #3
        sll r2
        sll r2
        or r1, r2
        mov r3, pad
        com r3
        and r3, r0
        mov pad_new, r3
        mov pad, r0
        call read_touch
        cmp r0, #NONE
        br z, .up
        or r1, #$80
.up:    mov r3, pad2
        com r3
        and r3, r1
        mov pad2_new, r3
        mov pad2, r1
        ret

; Scan the 13 touch columns: r0 = the column touched or NONE, and touch_col, touch_row if
; one is. Rows 0-7 read on P0, 8 and 9 on P1. Keeps r1, which read_input needs.
read_touch:
        movw rr2, #touch_cols
        clr r7
.col:   mov r4, (rr2)+
        mov P1, r4
        mov r4, (rr2)+
        mov P2, r4
        mov r4, P0
        com r4
        cmp r4, #0
        br nz, .row
        mov r4, P1
        com r4
        and r4, #3
        cmp r4, #0
        br z, .next
        mov r0, #8
        br .bit
.row:   clr r0
.bit:   bbs r4, #0, .found
        srl r4
        inc r0
        br .bit
.found: mov touch_row, r0
        mov touch_col, r7
        mov r0, r7
        br .idle
.next:  inc r7
        cmp r7, #13
        br nz, .col
        mov r0, #NONE
.idle:  mov P2, #$FF            ; P2 first, or the next pad read sees a touch column
        mov P1, #$FF
        ret

; ----------------------------------------------------------------- drawing
; Copy r2 x r3 pixels from the sheet at r8, r9 to r0, r1 of the back page, with DMC = r7.
; The DMA's x runs down the screen, so its X registers take our y. Changes r2-r4 only.
blit:   mov DMBR, #bank(sheet) / 2
        mov DMY1, r8
        mov DMX1, r9
        dec r2
        mov DMDY, r2
        dec r3
        mov DMDX, r3
        mov DMY2, r0
        mov DMX2, r1
        mov DMPL, #$E4          ; every pen as it is
        mov r4, back_page
        sll r4
        mov DMVP, r4
        di                      ; sleep until the DMA is done, and let nothing else wake us
        mov IE0, #$80
        clr IE1
        mov DMC, r7
        halt
        bclr IR0, #7
        mov IE1, #IE1_RUN
        mov IE0, #IE0_RUN
        ei
        ret

; Draw the 16 x 16 picture r5 at r0, r1, with DMC = r7. The sheet has 16 to a row.
picture:
        mov r8, r5
        swap r8
        and r8, #$F0
        mov r9, r5
        and r9, #$F0
        mov r2, #16
        mov r3, #16
        br blit

; Blank r3 strips of 32 rows of the back page from row r1 down: the sheet's blank part is
; only 48 rows deep. Moves r10, r11.
blank:  mov r10, r1
        mov r11, r3
.strip: clr r0
        call .half
        mov r0, #100
        call .half
        add r10, #32
        dec r11
        br nz, .strip
        ret
.half:  mov r1, r10
        mov r8, #128
        mov r9, #144
        mov r2, #100
        mov r3, #32
        mov r7, #DMC_OPAQUE
        jmp blit

; Write the text at rr10, up to a 0, from cur_x, cur_y; | starts a new line at x 4. Moves
; rr10. The font is at y 128 of the sheet from the space on, 32 to a row, 8 pixels apart, and
; has no lower case. A space only moves on, so the ground must be blank already.
write:  mov r5, @rr10
        incw rr10
        cmp r5, #0
        br z, .done
        cmp r5, #'|'
        br z, .line
        cmp r5, #' '
        br z, .space
        sub r5, #32
        mov r8, r5
        and r8, #31
        sll r8
        sll r8
        sll r8
        mov r9, #128
        cmp r5, #32
        br c, .put
        mov r9, #136
.put:   mov r0, cur_x
        mov r1, cur_y
        mov r2, #6
        mov r3, #8
        mov r7, #DMC_OPAQUE
        call blit
.space: mov r0, cur_x
        add r0, #6
        mov cur_x, r0
        br write
.line:  mov r0, #4
        mov cur_x, r0
        mov r0, cur_y
        add r0, #8
        mov cur_y, r0
        br write
.done:  ret

; Write the text at rr10 at r0, r1.
write_at:
        mov cur_x, r0
        mov cur_y, r1
        br write

; Draw the back page. The draw_ routines use r10-r15 freely: nothing above them keeps any.
render: mov r0, state
        cmp r0, #ST_PLAY
        br z, draw_play
        jmp draw_card

; The room, Tock over it, and the HUD if it has changed.
draw_play:
        clr r12                 ; r12, r13 = tile x, y; rr14 = the tile
        clr r13
        movw rr14, #buf
.tile:  mov r0, @rr14
        incw rr14
        call resolve
        mov r5, r0
        mov r0, r12
        swap r0
        add r0, #ROOM_X
        mov r1, r13
        swap r1
        mov r7, #DMC_OPAQUE
        call picture
        inc r12
        cmp r12, #ROOM_W
        br nz, .tile
        clr r12
        inc r13
        cmp r13, #ROOM_H
        br nz, .tile
        mov r5, dir             ; Tock, his treads turning as he goes
        sll r5
        add r5, #P_TOCK
        mov r0, step
        bbc r0, #2, .still
        inc r5
.still: mov r0, px
        add r0, #ROOM_X
        mov r1, py
        mov r7, #DMC_CLEAR
        call picture
        mov r0, hud_left
        cmp r0, #0
        br nz, draw_hud
        ret

; Rows 128-159: the battery, the tide, the tools, and the message or the room's name. Comes
; from draw_play with r0 = hud_left.
draw_hud:
        dec r0
        mov hud_left, r0
        mov r1, #128
        mov r3, #1
        call blank
        mov r0, #4              ; the battery: a grey bar with the charge over it
        mov r1, #131
        mov r2, #50
        mov r3, #8
        mov r8, #64
        mov r9, #144
        mov r7, #DMC_OPAQUE
        call blit
        mov r2, battery         ; a quarter of it, in pixels; r7 is still DMC_OPAQUE
        srl r2
        srl r2
        br z, .tide
        mov r0, #5
        mov r1, #132
        mov r3, #6
        clr r8
        mov r9, #144
        call blit
.tide:  clr r2                  ; the tide's stage, and which way it is going
        mov r3, phase
        sll r3
        movw rr10, stages(rr2)
        mov r0, #64
        mov r1, #131
        call write_at
        clr r12                 ; the tools carried
.tool:  clr r2
        mov r3, r12
        mov r0, bits(rr2)
        mov r1, tools
        and r0, r1
        br z, .next
        mov r5, r12
        add r5, #P_TOOL
        mov r0, r12
        swap r0
        add r0, #148
        mov r1, #128
        mov r7, #DMC_CLEAR
        call picture
.next:  inc r12
        cmp r12, #3
        br nz, .tool
        movw rr10, message
        cmpw rr10, #0
        br nz, .say
        clr r2                  ; nothing to say: the room's name
        mov r3, room
        sll r3
        movw rr10, room_names(rr2)
.say:   mov r0, #4
        mov r1, #144
        jmp write_at

; The title and the ending: the logo or the last words over a moving sea.
draw_card:
        clr r1
        mov r3, #4
        call blank
        clr r12
.sea:   mov r0, r12
        swap r0
        mov r13, r0
        mov r1, #128
        call .wave
        mov r0, r13
        mov r1, #144
        call .wave
        inc r12
        cmp r12, #13
        br nz, .sea
        mov r0, state
        cmp r0, #ST_WIN
        br z, .win
        mov r0, #14             ; the logo
        mov r1, #24
        mov r2, #172
        mov r3, #40
        mov r8, #64
        mov r9, #192
        mov r7, #DMC_OPAQUE
        call blit
        mov r5, #P_TOCK
        mov r0, clock
        bbc r0, #5, .tock
        inc r5
.tock:  mov r0, #92
        mov r1, #72
        mov r7, #DMC_CLEAR
        call picture
        movw rr10, #t_new
        mov r0, has_save
        cmp r0, #0
        br z, .words
        movw rr10, #t_go_on
.words: mov r0, #4
        mov r1, #100
        jmp write_at
.win:   movw rr10, #t_win
        mov r0, #4
        mov r1, #32
        jmp write_at
.wave:  mov r5, #P_DEEP
        mov r2, clock
        bbc r2, #4, .w0
        inc r5
.w0:    cmp r0, #192            ; the last column is only 8 pixels wide
        mov r7, #DMC_OPAQUE
        jmp nz, picture
        mov r8, r5
        swap r8
        and r8, #$F0
        clr r9
        mov r2, #8
        mov r3, #16
        jmp blit

; ----------------------------------------------------------------- sound
; Sound off, and `wave` into both tone channels. SG0W0 and SG1W0 are registers, $60 and $70.
sound_init:
        clr SGC
        clr r2
        mov r3, #SG0W0
        call .fill
        clr r2
        mov r3, #SG1W0
.fill:  movw rr0, #wave
        mov r4, #16
.w:     mov r5, (rr0)+
        mov (rr2)+, r5
        dbnz r4, .w
        ret

; A short tone with time constant rr0, on channel 0: 5 MHz / (32 x (rr0 - 1)) Hz.
tone:   bclr SGC, #0
        mov SG0TH, r0
        mov SG0TL, r1
        mov SG0L, #22
        bset SGC, #0
        bset SGC, #7
        mov r0, #10
        mov beep_left, r0
        ret

; The tide turning: a soft, low noise that swells and fades. It starts silent, and `sound_tick`
; sets its level from then on. It plays at every stage of the tide, so it stays quieter than the
; tune, and is left out if another noise is playing. `splash` and `rumble` do cut it short.
swell:  mov r0, noise_left
        cmp r0, #0
        br z, .quiet
        ret
.quiet: movw rr0, #$0280
        mov r2, #SWELL_TICKS
        clr r3
        call noise
        mov r0, #1              ; after the call: `noise` clears it
        mov noise_swell, r0
        ret

; The two sudden noises: Tock washed back or his battery flat, and a turbine starting. rumble
; falls through to `noise`.
splash: movw rr0, #$0060
        mov r2, #14
        mov r3, #12
        br noise
rumble: movw rr0, #$0300
        mov r2, #50
        mov r3, #18
; Noise on channel 2 for r2 ticks, with time constant rr0 (higher is lower in pitch) and level
; r3, 0-31. The level stays as it is unless the caller then sets noise_swell.
noise:  bclr SGC, #2
        clr r4
        mov noise_swell, r4
        mov SG2TH, r0
        mov SG2TL, r1
        mov SG2L, r3
        bset SGC, #2
        bset SGC, #7
        mov noise_left, r2
        ret

; Count the tone and the noise down, switch each off at its end, and set a swell's level.
sound_tick:
        mov r0, beep_left
        cmp r0, #0
        br z, .noise
        dec r0
        mov beep_left, r0
        br nz, .noise
        bclr SGC, #0
.noise: mov r0, noise_left
        cmp r0, #0
        br z, .done
        dec r0
        mov noise_left, r0
        br nz, .level
        bclr SGC, #2
        ret
.level: mov r1, noise_swell     ; 0: not a swell, so its level stays as it is
        cmp r1, #0
        br z, .done
        ; The level is an eighth of the ticks since the start or to the end, whichever is
        ; fewer: 0 up to 4, and back.
        cmp r0, #SWELL_TICKS / 2
        br c, .fall
        mov r1, #SWELL_TICKS
        sub r1, r0
        mov r0, r1
.fall:  srl r0
        srl r0
        srl r0
        mov SG2L, r0
.done:  ret

; The tune on channel 1: pairs of a note (0 = rest) and its length in ticks.
song_tick:
        mov r0, song_left
        cmp r0, #0
        br z, .next
        dec r0
        mov song_left, r0
        ret
.next:  clr r2
        mov r3, song_at
        mov r0, song(rr2)
        cmp r0, #NONE
        br nz, .play
        clr r3
        mov r0, song
.play:  mov r1, song + 1(rr2)
        mov song_left, r1
        mov r1, r3
        add r1, #2
        mov song_at, r1
        bclr SGC, #1
        cmp r0, #0
        br z, .rest
        clr r2
        mov r3, r0
        dec r3
        sll r3
        movw rr0, pitches(rr2)
        mov SG1TH, r0
        mov SG1TL, r1
        mov SG1L, #9
        bset SGC, #1
        bset SGC, #7
.rest:  ret

; ----------------------------------------------------------------- saving
; Our record's data: 'L', home room, x, y, tide phase, tools, turbines, checksum.
SAVE_LEN = 7

; has_save = 1 and rr2 = the data, if there is a good record of a game not yet won. The BIOS call would make one.
find_save:
        clr r0
        mov has_save, r0
        movw rr2, #RECORDS
        mov r7, #10
.rec:   movw rr0, @rr2
        cmpw rr0, #SAVE_ID
        br z, .found
        addw rr2, #64
        dbnz r7, .rec
        ret
.found: addw rr2, #3
        mov r0, @rr2
        cmp r0, #'L'
        br nz, .bad
        call save_sum
        mov r1, SAVE_LEN(rr2)
        cmp r0, r1
        br nz, .bad
        mov r0, 6(rr2)          ; all three turbines: that game is over
        cmp r0, #7
        br z, .bad
        mov r0, #1
        mov has_save, r0
.bad:   ret

; r0 = the checksum of the data at rr2. Uses r1, rr4, r6.
save_sum:
        movw rr4, rr2
        mov r0, #$A5
        mov r6, #SAVE_LEN
.s:     mov r1, (rr4)+
        add r0, r1
        dbnz r6, .s
        ret

; Set the game from the save: only call it with has_save set. Tock starts at home. The
; offsets here and in save_game are those of the list above.
load_game:
        call find_save
        mov r0, 1(rr2)
        mov room, r0
        mov home_room, r0
        mov r0, 2(rr2)
        mov tx, r0
        mov home_x, r0
        mov r0, 3(rr2)
        mov ty, r0
        mov home_y, r0
        mov r0, 4(rr2)
        mov phase, r0
        mov r0, 5(rr2)
        mov tools, r0
        mov r0, 6(rr2)
        mov turbines, r0
        ret

; Save the game: home, not where Tock is. BIOS service $4C finds or makes our record from the
; id in rr0 and returns rr0 = its data. It may change any register, so r10-r15 are pushed.
save_game:
        pushw rr10
        pushw rr12
        pushw rr14
        movw rr0, #SAVE_ID
        clr r2
        call .svc
        movw rr2, rr0
        popw rr14
        popw rr12
        popw rr10
        mov r0, #'L'
        mov @rr2, r0
        mov r0, home_room
        mov 1(rr2), r0
        mov r0, home_x
        mov 2(rr2), r0
        mov r0, home_y
        mov 3(rr2), r0
        mov r0, phase
        mov 4(rr2), r0
        mov r0, tools
        mov 5(rr2), r0
        mov r0, turbines
        mov 6(rr2), r0
        call save_sum
        mov SAVE_LEN(rr2), r0
        mov r0, #1
        mov has_save, r0
        ret
.svc:   pushw rr6               ; the gate pops this, and returns to .svc's caller
        mov r7, #$4C
        jmp SVC_GATE

; ================================================================= data
        .bank $21
        .org $6000
        .include "world.s"
; the tide by phase: tools/world.py's TIDES
tide_levels: .db 0, 1, 2, 1
bits:   .db 1, 2, 4
; `resolve`'s picture and 0 dry, 1 shallow, 2 blocked, by tile code. Read for the codes that
; never change, and for low floor (2) at low tide; the code works out the others.
pictures: .db 0, 1, 2, 3, 7, 9, 9, 10, 11, 11, 11, 14, 15, 16, 17, 18, 19, 5
blocks: .db 0, 2, 0, 1, 2, 2, 2, 0, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2
; by phase
stages: .dw s_low, s_rise, s_high, s_fall
s_low:  .db "TIDE LOW", 0
s_rise: .db "TIDE MID >", 0
s_high: .db "TIDE HIGH", 0
s_fall: .db "TIDE MID <", 0
; messages by tool or turbine 0-2; the last turbine to start wins, whichever it is
took:   .dw m_wheel, m_fuse, m_crank
needs:  .dw m_need1, m_need2, m_need3
ran:    .dw m_run1, m_run2, m_runs
t_new:  .db "        A OR TAP TO WAKE TOCK", 0
t_go_on: .db "        A OR TAP TO CARRY ON|        C TO START AGAIN", 0
t_win:  .db "     ALL THREE TURBINES TURN.||  ACROSS THE FLATS, ONE BY ONE,|  THE TOWN LIGHTS COME BACK ON.||"
        .db "  TOCK PARKS BY THE WINDOW AND|  WATCHES THE TIDE GO OUT.", 0
; P1, P2 to select each touch column: one bit low
touch_cols:
        .db $FB, $FF, $F7, $FF, $EF, $FF, $DF, $FF, $BF, $FF, $7F, $FF
        .db $FF, $FE, $FF, $FD, $FF, $FB, $FF, $F7, $FF, $EF, $FF, $DF, $FF, $BF
; 32 steps of 4 bits, the low half of each byte first: a triangle
wave:   .db $10, $32, $54, $76, $98, $BA, $DC, $FE, $EF, $CD, $AB, $89, $67, $45, $23, $01
; time constants for D3 F3 G3 A3 C4 D4 F4
pitches: .dw 1065, 896, 798, 711, 598, 533, 448
; notes 1-7 of `pitches`: see song_tick
song:   .db 1, 40, 3, 40, 4, 80, 0, 20, 6, 40, 5, 40, 4, 60, 0, 40
        .db 2, 40, 4, 40, 3, 80, 0, 20, 5, 40, 3, 40, 1, 90, 0, 90, NONE

        .bank $24
        .org $4000
; bank $24 is even, as the DMA needs: DMBR counts pairs of banks. Drawn by tools/art.py
sheet:  .incbin "sheet.bin"
