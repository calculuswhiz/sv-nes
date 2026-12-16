package nes

// Tiny programs for tests, written instruction by instruction, with what A
// should hold after some of them

import "core:testing"

PROGRAM_START :: 0x8000

@(private = "file")
Instruction :: struct {
	// A afterwards, if it's checked
	expect: Maybe(u8),
	what:   string,
}

Program :: struct {
	code:         [dynamic]u8,
	instructions: [dynamic]Instruction,
}

program_free :: proc(p: ^Program) {
	delete(p.code)
	delete(p.instructions)
}

@(private = "file")
emit :: proc(p: ^Program, bytes: []u8, expect: Maybe(u8) = nil, what := "") {
	append(&p.code, ..bytes)
	append(&p.instructions, Instruction{expect, what})
}

// The address the next instruction will have
here :: proc(p: ^Program) -> u16 {
	return u16(PROGRAM_START + len(p.code))
}

lda_imm :: proc(p: ^Program, value: u8) {
	emit(p, {0xa9, value})
}

sta :: proc(p: ^Program, address: u16) {
	emit(p, {0x8d, u8(address), u8(address >> 8)})
}

// LDA from address, and check what it read
lda :: proc(p: ^Program, address: u16, expected: u8, what: string) {
	emit(p, {0xad, u8(address), u8(address >> 8)}, expected, what)
}

// LDA from address, without checking
lda_any :: proc(p: ^Program, address: u16) {
	emit(p, {0xad, u8(address), u8(address >> 8)})
}

jmp :: proc(p: ^Program, address: u16) {
	emit(p, {0x4c, u8(address), u8(address >> 8)})
}

// Stores value at address
poke :: proc(p: ^Program, address: u16, value: u8) {
	lda_imm(p, value)
	sta(p, address)
}

// Points the PPU's VRAM address at address
set_vram_address :: proc(p: ^Program, address: u16) {
	poke(p, 0x2006, u8(address >> 8))
	poke(p, 0x2006, u8(address))
}

// Reads PPU memory through $2007, throwing away the read that only fills its
// buffer, and checks what it got
peek_vram :: proc(p: ^Program, address: u16, expected: u8, what: string) {
	set_vram_address(p, address)
	lda_any(p, 0x2007)
	lda(p, 0x2007, expected, what)
}

// Runs the program from $8000 in a cartridge with this CHR and mirroring, and
// these buttons held, one instruction at a time, and checks A where it should
run_program :: proc(
	t: ^testing.T,
	p: ^Program,
	chr: []u8 = nil,
	vertical_mirroring := false,
	buttons: [2]Buttons = {},
	vcd_path: cstring = nil,
) {
	prg := make([]u8, 2 * PRG_BANK_SIZE)
	defer delete(prg)
	copy(prg, p.code[:])
	set_reset_vector(prg, PROGRAM_START)

	nes := power_on({prg = prg, chr = chr, vertical_mirroring = vertical_mirroring}, vcd_path)
	defer power_off(&nes)
	press(&nes, 1, buttons[0])
	press(&nes, 2, buttons[1])
	testing.expect_value(t, nes.p.dbg_PC^, PROGRAM_START)
	for instruction in p.instructions {
		run_instruction(&nes)
		if expected, checked := instruction.expect.?; checked {
			got := nes.p.dbg_A^
			testing.expectf(t, got == expected, "%s: expected $%02x, got $%02x", instruction.what, expected, got)
		}
	}
}
