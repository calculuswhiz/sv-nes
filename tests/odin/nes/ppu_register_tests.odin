package nes

import "core:testing"

@(test)
ppu_registers :: proc(t: ^testing.T) {
	chr := make([]u8, CHR_SIZE)
	defer delete(chr)
	chr[0x0010] = 0x66

	p: Program
	defer program_free(&p)

	set_vram_address(&p, 0x2000)
	poke(&p, 0x2007, 0x11)
	poke(&p, 0x2007, 0x22)
	set_vram_address(&p, 0x2000)
	lda(&p, 0x2007, 0x00, "the first $2007 read returns the buffer")
	lda(&p, 0x2007, 0x11, "the second returns $2000")
	lda(&p, 0x2007, 0x22, "the third returns $2001")

	// Vertical mirroring
	peek_vram(&p, 0x2800, 0x11, "$2800 mirrors $2000")
	set_vram_address(&p, 0x2400)
	poke(&p, 0x2007, 0x33)
	peek_vram(&p, 0x2000, 0x11, "$2400 isn't $2000")
	peek_vram(&p, 0x2c00, 0x33, "$2c00 mirrors $2400")
	peek_vram(&p, 0x3400, 0x33, "$3400 mirrors $2400")

	peek_vram(&p, 0x0010, 0x66, "$0010 is in the cartridge's CHR")

	// Palette reads don't go through the buffer, and $3F10 is $3F00
	set_vram_address(&p, 0x3f10)
	poke(&p, 0x2007, 0x2a)
	set_vram_address(&p, 0x3f00)
	lda(&p, 0x2007, 0x2a, "palette reads come at once, and $3f00 is $3f10")
	set_vram_address(&p, 0x3f01)
	poke(&p, 0x2007, 0xff)
	set_vram_address(&p, 0x3f01)
	lda(&p, 0x2007, 0x3f, "palette entries have 6 bits")

	// Writes to $2007 go up by 32 when PPUCTRL says
	poke(&p, 0x2000, 0x04)
	set_vram_address(&p, 0x2003)
	poke(&p, 0x2007, 0x44)
	poke(&p, 0x2007, 0x55)
	poke(&p, 0x2000, 0x00)
	peek_vram(&p, 0x2023, 0x55, "with PPUCTRL bit 2, $2007 goes up by 32")

	// Reading $2002 resets which $2006 write is next
	poke(&p, 0x2006, 0x21)
	lda_any(&p, 0x2002)
	peek_vram(&p, 0x2000, 0x11, "reading $2002 resets the $2006 latch")

	poke(&p, 0x2003, 0x01)
	poke(&p, 0x2004, 0x77)
	poke(&p, 0x2004, 0xff)
	poke(&p, 0x2003, 0x01)
	lda(&p, 0x2004, 0x77, "$2004 reads the OAM")
	poke(&p, 0x2003, 0x02)
	lda(&p, 0x2004, 0xe3, "$2004 writes go up the OAM, and sprites' byte 2 has no bits 2-4")

	poke(&p, 0x2003, 0x5a)
	lda(&p, 0x2000, 0x5a, "write-only registers read the last value written")
	lda(&p, 0x200b, 0x5a, "$2000-$2007 repeat every 8 bytes")

	run_program(t, &p, chr, vertical_mirroring = true, vcd_path = "./vcd_out/ppu_registers.vcd")
}

@(test)
horizontal_mirroring :: proc(t: ^testing.T) {
	p: Program
	defer program_free(&p)

	set_vram_address(&p, 0x2000)
	poke(&p, 0x2007, 0x11)
	set_vram_address(&p, 0x2800)
	poke(&p, 0x2007, 0x22)
	peek_vram(&p, 0x2400, 0x11, "$2400 mirrors $2000")
	peek_vram(&p, 0x2c00, 0x22, "$2c00 mirrors $2800")
	peek_vram(&p, 0x2000, 0x11, "$2800 isn't $2000")

	run_program(t, &p)
}
