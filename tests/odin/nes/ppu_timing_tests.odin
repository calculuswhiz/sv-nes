package nes

import "core:fmt"
import "core:testing"

@(private = "file")
NORMAL_FRAME :: SCANLINES_PER_FRAME * DOTS_PER_SCANLINE
@(private = "file")
VBLANK_SCANLINE :: 241

// A program that does `setup`, then runs `loop` over and over. Its NMI handler
// is at $9000 and only returns.
@(private = "file")
NMI_HANDLER :: 0x9000

@(private = "file")
power_on_looping :: proc(setup: []u8, loop: []u8) -> Nes {
	prg := make([]u8, 2 * PRG_BANK_SIZE)
	defer delete(prg)
	copy(prg, setup)
	loop_start := PROGRAM_START + len(setup)
	copy(prg[len(setup):], loop)
	jump := [?]u8{0x4c, u8(loop_start), u8(loop_start >> 8)}
	copy(prg[len(setup) + len(loop):], jump[:])
	// rti
	prg[NMI_HANDLER - PROGRAM_START] = 0x40
	set_reset_vector(prg, PROGRAM_START)
	set_nmi_vector(prg, NMI_HANDLER)
	return power_on({prg = prg})
}

// Runs whole frames, and returns how many dots each took
@(private = "file")
frame_lengths :: proc(nes: ^Nes, $N: int) -> (lengths: [N]int) {
	for nes.p.dbg_scanline^ != 0 || nes.p.dbg_dot^ != 0 do run_dot(nes)
	for &length in lengths {
		start := nes.dots
		run_dot(nes)
		for nes.p.dbg_scanline^ != 0 || nes.p.dbg_dot^ != 0 do run_dot(nes)
		length = nes.dots - start
	}
	return
}

@(test)
frame_length :: proc(t: ^testing.T) {
	nes := power_on_looping({}, {})
	defer power_off(&nes)
	testing.expect_value(t, frame_lengths(&nes, 3), [3]int{NORMAL_FRAME, NORMAL_FRAME, NORMAL_FRAME})
}

@(test)
odd_frames_are_shorter_when_rendering :: proc(t: ^testing.T) {
	// lda #$08, sta $2001: draw the background
	nes := power_on_looping({0xa9, 0x08, 0x8d, 0x01, 0x20}, {})
	defer power_off(&nes)
	lengths := frame_lengths(&nes, 4)
	testing.expectf(
		t,
		lengths == {NORMAL_FRAME - 1, NORMAL_FRAME, NORMAL_FRAME - 1, NORMAL_FRAME} ||
		lengths == {NORMAL_FRAME, NORMAL_FRAME - 1, NORMAL_FRAME, NORMAL_FRAME - 1},
		"expected every other frame to be a dot short, got %v",
		lengths,
	)
}

// Dots from the start of vblank (dot 1 of line 241) to the start of a cycle
@(private = "file")
dots_into_vblank :: proc(nes: ^Nes) -> int {
	return (nes.cycle_scanline - VBLANK_SCANLINE) * DOTS_PER_SCANLINE + nes.cycle_dot - 1
}

@(test)
vblank_flag :: proc(t: ^testing.T) {
	// lda $2002, over and over: a read every 7 cycles
	nes := power_on_looping({}, {0xad, 0x02, 0x20})
	defer power_off(&nes)

	FRAMES :: 4
	set_reads := 0
	end := nes.dots + (FRAMES + 1) * NORMAL_FRAME
	for set_reads < FRAMES && nes.dots < end {
		run_cycle(&nes)
		if nes.p.dbg_rw^ == 0 || nes.p.dbg_address^ != 0x2002 do continue
		if nes.p.dbg_data^ & 0x80 == 0 do continue
		set_reads += 1
		// The read happens a dot after the cycle starts, and reads every 21 dots
		since := dots_into_vblank(&nes) + 1
		testing.expectf(
			t,
			since >= 0 && since < 21,
			"a read saw vblank %d dots after it started (%d, %d)",
			since,
			nes.cycle_scanline,
			nes.cycle_dot,
		)
	}
	testing.expectf(t, set_reads == FRAMES, "saw vblank in %d reads, in %d frames", set_reads, FRAMES)
}

// When the NMI handler fetches its first opcode, as dots into vblank
@(private = "file")
nmi_times :: proc(nes: ^Nes, frames: int) -> [dynamic]int {
	times: [dynamic]int
	end := nes.dots + frames * NORMAL_FRAME
	for nes.dots < end {
		run_cycle(nes)
		if nes.p.dbg_sync^ == 1 && nes.p.dbg_PC^ == NMI_HANDLER {
			append(&times, dots_into_vblank(nes))
		}
	}
	return times
}

@(test)
nmi :: proc(t: ^testing.T) {
	// lda #$80, sta $2000: NMI on
	nes := power_on_looping({0xa9, 0x80, 0x8d, 0x00, 0x20}, {})
	defer power_off(&nes)

	FRAMES :: 4
	times := nmi_times(&nes, FRAMES)
	defer delete(times)
	testing.expectf(t, len(times) == FRAMES, "%d NMIs in %d frames", len(times), FRAMES)
	// The CPU finishes a JMP (3 cycles), then pushes for 7, so it reaches the
	// handler within about 10 cycles
	for since in times {
		testing.expectf(t, since > 0 && since <= 11 * DOTS_PER_CPU_CYCLE, "NMI handler %d dots into vblank", since)
	}
}

@(test)
no_nmi_when_disabled :: proc(t: ^testing.T) {
	nes := power_on_looping({}, {})
	defer power_off(&nes)
	times := nmi_times(&nes, 3)
	defer delete(times)
	testing.expectf(t, len(times) == 0, "NMIs with NMI off: %v", fmt.tprint(times[:]))
}
