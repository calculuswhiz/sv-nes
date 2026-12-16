package nes

import "core:fmt"
import "core:testing"

// A read of $4016 or $4017 by `lda abs`: bits 5-7 are open bus, which holds the
// address's high byte, $40. Bit 0 is the button.
@(private = "file")
port_value :: proc(pressed: bool) -> u8 {
	return 0x41 if pressed else 0x40
}

// Reads all 8 buttons of a controller, then 2 more
@(private = "file")
read_all :: proc(p: ^Program, port: u16, held: Buttons) {
	for button in Button {
		lda(p, port, port_value(button in held), fmt.tprintf("$%04x: %v", port, button))
	}
	lda(p, port, 0x41, fmt.tprintf("$%04x: reads after the 8th return 1", port))
	lda(p, port, 0x41, fmt.tprintf("$%04x: and go on doing so", port))
}

@(test)
controllers :: proc(t: ^testing.T) {
	HELD_1 :: Buttons{.A, .Select, .Up, .Right}
	HELD_2 :: Buttons{.B, .Start, .Down, .Left}

	p: Program
	defer program_free(&p)
	poke(&p, 0x4016, 1)
	poke(&p, 0x4016, 0)
	read_all(&p, 0x4016, HELD_1)
	read_all(&p, 0x4017, HELD_2)

	// Strobing again starts over
	poke(&p, 0x4016, 1)
	poke(&p, 0x4016, 0)
	read_all(&p, 0x4016, HELD_1)

	run_program(t, &p, buttons = {HELD_1, HELD_2})
}

@(test)
controller_strobe_held :: proc(t: ^testing.T) {
	p: Program
	defer program_free(&p)
	poke(&p, 0x4016, 1)
	// While strobe is high, every read returns A
	lda(&p, 0x4016, 0x40, "strobe high: A")
	lda(&p, 0x4016, 0x40, "strobe high: still A")
	lda(&p, 0x4016, 0x40, "strobe high: still A, not B")
	poke(&p, 0x4016, 0)
	lda(&p, 0x4016, 0x40, "strobe low: A first")
	lda(&p, 0x4016, 0x41, "then B")

	run_program(t, &p, buttons = {{.B}, {}})
}

@(test)
controller_writes_to_4017_dont_strobe :: proc(t: ^testing.T) {
	p: Program
	defer program_free(&p)
	poke(&p, 0x4016, 1)
	poke(&p, 0x4016, 0)
	lda(&p, 0x4016, 0x41, "A")
	// $4017's writes go to the APU
	poke(&p, 0x4017, 1)
	lda(&p, 0x4016, 0x40, "B, not A again")

	run_program(t, &p, buttons = {{.A}, {}})
}

// The buttons are read when strobe falls, not when the CPU reads them
@(test)
controller_latches_on_strobe :: proc(t: ^testing.T) {
	p: Program
	defer program_free(&p)
	poke(&p, 0x4016, 1)
	poke(&p, 0x4016, 0)
	lda_any(&p, 0x4016)
	lda_any(&p, 0x4016)

	prg := make([]u8, 2 * PRG_BANK_SIZE)
	defer delete(prg)
	copy(prg, p.code[:])
	set_reset_vector(prg, PROGRAM_START)
	nes := power_on({prg = prg})
	defer power_off(&nes)

	press(&nes, 1, {.A})
	for _ in 0 ..< 4 do run_instruction(&nes)
	// Strobe is low now, so this doesn't reach the shift register
	press(&nes, 1, {.B})
	run_instruction(&nes)
	testing.expect_value(t, nes.p.dbg_A^, 0x41)
	run_instruction(&nes)
	testing.expect_value(t, nes.p.dbg_A^, 0x40)
}
