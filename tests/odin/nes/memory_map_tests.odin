package nes

import "core:testing"

@(test)
memory_map :: proc(t: ^testing.T) {
	p: Program
	defer program_free(&p)

	// The program's own bytes tell the two 16K halves apart: $8002 is the
	// high byte of this first instruction's operand, and the second 16K is
	// empty
	lda(&p, 0x8002, 0x80, "lda $8002 reads the first 16K")
	lda(&p, 0xc002, 0x00, "lda $c002 reads the second 16K")

	poke(&p, 0x0123, 0x11)
	lda(&p, 0x0123, 0x11, "lda $0123 reads the RAM")
	lda(&p, 0x0923, 0x11, "lda $0923 mirrors $0123")
	lda(&p, 0x1123, 0x11, "lda $1123 mirrors $0123")
	poke(&p, 0x1923, 0x22)
	lda(&p, 0x0123, 0x22, "lda $0123 mirrors $1923")

	poke(&p, 0x8002, 0x33)
	lda(&p, 0x8002, 0x80, "lda $8002: the ROM ignores writes")

	poke(&p, 0x6000, 0x44)
	poke(&p, 0x7fff, 0x55)
	lda(&p, 0x6000, 0x44, "lda $6000 reads the cartridge's RAM")
	lda(&p, 0x7fff, 0x55, "lda $7fff reads the cartridge's RAM")

	lda(&p, 0x5123, 0x51, "lda $5123: open bus holds the address's high byte")

	run_program(t, &p, vcd_path = "./vcd_out/memory_map.vcd")
}

@(test)
nrom_16k_is_mirrored :: proc(t: ^testing.T) {
	prg := make([]u8, PRG_BANK_SIZE)
	defer delete(prg)
	prg[0x1000] = 0x33
	// lda $d000
	code := [?]u8{0xad, 0x00, 0xd0}
	copy(prg, code[:])
	set_reset_vector(prg, 0x8000)

	nes := power_on({prg = prg})
	defer power_off(&nes)
	testing.expect_value(t, nes.p.dbg_PC^, 0x8000)
	run_instruction(&nes)
	testing.expect_value(t, nes.p.dbg_A^, 0x33)
}
