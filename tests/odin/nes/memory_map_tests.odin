package nes

import "core:testing"

// Where a program of `prg` starts. Both 16K and 32K ones show their last 16K at
// $C000, and the vector in its last bytes.
set_reset_vector :: proc(prg: []u8, address: u16) {
	prg[len(prg) - 4] = u8(address)
	prg[len(prg) - 3] = u8(address >> 8)
}

// Runs the instruction being fetched, and returns A after it
@(private = "file")
step :: proc(nes: ^Nes) -> u8 {
	run_cycle(nes)
	for nes.p.dbg_sync^ == 0 do run_cycle(nes)
	return nes.p.dbg_A^
}

@(private = "file")
Step :: struct {
	code:     [3]u8,
	// A afterwards
	expected: u8,
	what:     string,
}

// Runs the steps from $8000. They're all 3 bytes long.
@(private = "file")
run_steps :: proc(t: ^testing.T, prg: []u8, steps: []Step, vcd_path: cstring) {
	for s, i in steps {
		code := s.code
		copy(prg[3 * i:], code[:])
	}
	set_reset_vector(prg, 0x8000)

	nes := power_on(prg, vcd_path)
	defer power_off(&nes)
	testing.expect_value(t, nes.p.dbg_PC^, 0x8000)
	for s in steps {
		got := step(&nes)
		testing.expectf(t, got == s.expected, "%s: expected A=$%02x, got $%02x", s.what, s.expected, got)
	}
}

@(test)
memory_map :: proc(t: ^testing.T) {
	prg := make([]u8, 2 * PRG_BANK_SIZE)
	defer delete(prg)
	prg[0x1000] = 0x11
	prg[0x5000] = 0x22

	run_steps(t, prg, {
		{{0xad, 0x00, 0x90}, 0x11, "lda $9000 reads the first 16K"},
		{{0x8d, 0x23, 0x01}, 0x11, "sta $0123"},
		{{0xad, 0x00, 0xd0}, 0x22, "lda $d000 reads the second 16K"},
		{{0xad, 0x23, 0x01}, 0x11, "lda $0123 reads the RAM"},
		{{0xad, 0x00, 0xd0}, 0x22, "lda $d000"},
		{{0xad, 0x23, 0x09}, 0x11, "lda $0923 mirrors $0123"},
		{{0xad, 0x00, 0xd0}, 0x22, "lda $d000"},
		{{0xad, 0x23, 0x11}, 0x11, "lda $1123 mirrors $0123"},
		{{0xad, 0x00, 0xd0}, 0x22, "lda $d000"},
		{{0x8d, 0x23, 0x19}, 0x22, "sta $1923"},
		{{0xad, 0x00, 0x90}, 0x11, "lda $9000"},
		{{0xad, 0x23, 0x01}, 0x22, "lda $0123 mirrors $1923"},
		{{0x8d, 0x00, 0x90}, 0x22, "sta $9000"},
		{{0xad, 0x00, 0x90}, 0x11, "lda $9000: the ROM ignores writes"},
		{{0xad, 0x23, 0x51}, 0x51, "lda $5123: open bus holds the address's high byte"},
	}, "./vcd_out/memory_map.vcd")
}

@(test)
nrom_16k_is_mirrored :: proc(t: ^testing.T) {
	prg := make([]u8, PRG_BANK_SIZE)
	defer delete(prg)
	prg[0x1000] = 0x33
	prg[0x1001] = 0x44

	run_steps(t, prg, {
		{{0xad, 0x00, 0x90}, 0x33, "lda $9000"},
		{{0xad, 0x01, 0xd0}, 0x44, "lda $d001 mirrors $9001"},
		{{0xad, 0x00, 0xd0}, 0x33, "lda $d000 mirrors $9000"},
	}, "./vcd_out/nrom_16k.vcd")
}
