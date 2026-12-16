package nes

/*
Runs Kevin Horton's nestest ROM on the whole NES and compares it with the log of
a known good emulator (Nintendulator) before every instruction: PC, A, X, Y, P,
S, the PPU's scanline and dot, and the cycle count so far.

`make nestest` downloads the ROM and the log and runs this. They aren't ours, so
they aren't in the repo, and this test is skipped until they're downloaded.

The ROM starts at $C000 here instead of at its reset vector. That runs every
test without a PPU or a controller, and is what the log did.
*/

import "core:fmt"
import "core:log"
import "core:os"
import "core:slice"
import "core:strings"
import "core:testing"

@(private = "file")
ROM_PATH :: "./sv-6502/obj_dir/nestest.nes"
@(private = "file")
LOG_PATH :: "./sv-6502/obj_dir/nestest.log"
@(private = "file")
AUTOMATION_START :: 0xc000
// The log counts the 7 cycles of the 6502's reset
@(private = "file")
RESET_CYCLES :: 7
@(private = "file")
MAX_INSTRUCTION_CYCLES :: 16

@(test)
nestest :: proc(t: ^testing.T) {
	if !os.exists(ROM_PATH) || !os.exists(LOG_PATH) {
		log.warn("nestest SKIPPED: run `make nestest` to download it")
		return
	}
	rom, rom_err := os.read_entire_file(ROM_PATH, context.allocator)
	defer delete(rom)
	reference, log_err := os.read_entire_file(LOG_PATH, context.allocator)
	defer delete(reference)
	if rom_err != nil || log_err != nil {
		testing.expectf(t, false, "can't read nestest: %v, %v", rom_err, log_err)
		return
	}
	cart, ok := ines_cartridge(rom)
	if !testing.expect(t, ok, "nestest.nes isn't an NROM cartridge") do return

	prg := slice.clone(cart.prg)
	defer delete(prg)
	set_reset_vector(prg, AUTOMATION_START)
	cart.prg = prg

	nes := power_on(cart)
	defer power_off(&nes)
	first_dot := nes.dots

	// What the ROM last wrote to $02 and $03: the number of the last official
	// and unofficial test that failed. nestest.txt lists them.
	errors: [2]u8
	lines := 0
	previous := "(reset)"
	text := string(reference)
	for line in strings.split_lines_iterator(&text) {
		if line == "" do continue
		lines += 1

		expected, parsed := log_state(line)
		if !parsed {
			testing.expectf(t, false, "%s:%d: can't parse `%s`", LOG_PATH, lines, line)
			return
		}
		got := fmt.tprintf(
			"%04X A:%02X X:%02X Y:%02X P:%02X SP:%02X PPU:%3d,%3d CYC:%d",
			nes.p.dbg_PC^,
			nes.p.dbg_A^,
			nes.p.dbg_X^,
			nes.p.dbg_Y^,
			nes.p.dbg_P^,
			nes.p.dbg_S^,
			nes.cycle_scanline,
			nes.cycle_dot,
			RESET_CYCLES + (nes.dots - first_dot) / DOTS_PER_CPU_CYCLE,
		)
		// Everything after the first difference would be wrong too, so stop
		if got != expected {
			testing.expectf(
				t,
				false,
				"%s:%d: wrong after `%s`\n  expected %s\n  got      %s",
				LOG_PATH,
				lines,
				previous,
				expected,
				got,
			)
			return
		}

		previous = strings.trim_space(line[:48])
		for i := 1; ; i += 1 {
			run_cycle(&nes)
			if nes.p.dbg_rw^ == 0 && (nes.p.dbg_address^ == 2 || nes.p.dbg_address^ == 3) {
				errors[nes.p.dbg_address^ - 2] = nes.p.dbg_data^
			}
			if nes.p.dbg_sync^ == 1 do break
			if i >= MAX_INSTRUCTION_CYCLES {
				testing.expectf(t, false, "%s:%d: `%s` never finished", LOG_PATH, lines, previous)
				return
			}
		}
	}

	testing.expectf(t, lines > 0, "%s is empty", LOG_PATH)
	testing.expectf(t, errors[0] == 0, "nestest reports error $%02x (official opcodes)", errors[0])
	testing.expectf(t, errors[1] == 0, "nestest reports error $%02x (unofficial opcodes)", errors[1])
	log.infof("nestest: matches the log at all %d instructions", lines)
}

// The parts of a log line to compare: all but the disassembly.
// C000  4C F5 C5  JMP $C5F5                       A:00 X:00 Y:00 P:24 SP:FD PPU:  0, 21 CYC:7
@(private = "file")
log_state :: proc(line: string) -> (state: string, ok: bool) {
	if len(line) < 86 || line[48:50] != "A:" do return
	return fmt.tprintf("%s %s", line[:4], strings.trim_space(line[48:])), true
}

// nestest from its reset vector, as on a NES: it shows a menu of its tests, and
// waits for a controller. png_out/nestest.png shows it.
@(test)
nestest_menu :: proc(t: ^testing.T) {
	if !os.exists(ROM_PATH) {
		log.warn("nestest_menu SKIPPED: run `make nestest` to download it")
		return
	}
	rom, err := os.read_entire_file(ROM_PATH, context.allocator)
	defer delete(rom)
	if !testing.expectf(t, err == nil, "can't read nestest: %v", err) do return
	cart, ok := ines_cartridge(rom)
	if !testing.expect(t, ok, "nestest.nes isn't an NROM cartridge") do return

	nes := power_on(cart)
	defer power_off(&nes)
	for _ in 0 ..< 30 do run_frame(&nes)
	write_png("./png_out/nestest.png", &nes.frame)
}
