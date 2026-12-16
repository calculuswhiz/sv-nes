package nes

/*
Runs blargg's test ROMs (https://www.nesdev.org/wiki/Emulator_tests). Each one
writes its result to the cartridge's RAM at $6000: a status byte, a signature,
and from $6004 the text it shows on screen. A picture of the screen goes in
png_out. Its readme says what the text
and the result codes mean.

`make test-roms` downloads them into test_roms. They aren't ours, so they aren't
in the repo, and these tests are skipped until they're downloaded.
*/

import "core:fmt"
import "core:log"
import "core:os"
import "core:path/filepath"
import "core:strings"
import "core:testing"

@(private = "file")
RESULTS :: 0x6000
@(private = "file")
SIGNATURE :: [3]u8{0xde, 0xb0, 0x61}
// The status while the test runs. Below this, it's the result: 0 means passed.
@(private = "file")
RUNNING :: 0x80
// The tests take a few seconds of NES time
@(private = "file")
TIME_LIMIT_FRAMES :: 60 * 20
@(private = "file")
FRAME_DOTS :: SCANLINES_PER_FRAME * DOTS_PER_SCANLINE

@(private = "file")
signed :: proc(results: []u8) -> bool {
	return results[1] == SIGNATURE[0] && results[2] == SIGNATURE[1] && results[3] == SIGNATURE[2]
}

@(private = "file")
run_blargg :: proc(t: ^testing.T, path: string) {
	if !os.exists(path) {
		log.warnf("%s SKIPPED: run `make test-roms` to download it", path)
		return
	}
	file, err := os.read_entire_file(path, context.allocator)
	defer delete(file)
	if !testing.expectf(t, err == nil, "can't read %s: %v", path, err) do return
	cart, ok := ines_cartridge(file)
	if !testing.expectf(t, ok, "%s isn't an NROM cartridge", path) do return

	nes := power_on(cart)
	defer power_off(&nes)

	// The cartridge's RAM, as the CPU writes it
	results: [0x2000]u8
	end := nes.dots + TIME_LIMIT_FRAMES * FRAME_DOTS
	for nes.dots < end {
		run_cycle(&nes)
		address := nes.p.dbg_address^
		if nes.p.dbg_rw^ != 0 || address < RESULTS || address >= RESULTS + len(results) do continue
		results[address - RESULTS] = nes.p.dbg_data^
		// Done once the status says so, but the text may still change
		// until then
		if address == RESULTS && results[0] < RUNNING && signed(results[:]) do break
	}

	// What it shows on screen, once that's drawn
	run_frame(&nes)
	run_frame(&nes)
	picture := fmt.tprintf("./png_out/%s.png", strings.trim_suffix(filepath.base(path), ".nes"))
	write_png(picture, &nes.frame)

	text := strings.trim_space(string(cstring(raw_data(results[4:]))))
	if !signed(results[:]) || results[0] >= RUNNING {
		testing.expectf(t, false, "%s didn't finish in %d frames. It says:\n%s", path, TIME_LIMIT_FRAMES, text)
		return
	}
	testing.expectf(t, results[0] == 0, "%s failed with result %d. It says:\n%s", path, results[0], text)
}

@(private = "file")
ppu_vbl_nmi :: proc(t: ^testing.T, name: string) {
	run_blargg(t, fmt.tprintf("./test_roms/ppu_vbl_nmi/%s.nes", name))
}

@(test)
ppu_vbl_nmi_01_vbl_basics :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "01-vbl_basics")}
@(test)
ppu_vbl_nmi_02_vbl_set_time :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "02-vbl_set_time")}
@(test)
ppu_vbl_nmi_03_vbl_clear_time :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "03-vbl_clear_time")}
@(test)
ppu_vbl_nmi_04_nmi_control :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "04-nmi_control")}
@(test)
ppu_vbl_nmi_05_nmi_timing :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "05-nmi_timing")}
@(test)
ppu_vbl_nmi_06_suppression :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "06-suppression")}
@(test)
ppu_vbl_nmi_07_nmi_on_timing :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "07-nmi_on_timing")}
@(test)
ppu_vbl_nmi_08_nmi_off_timing :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "08-nmi_off_timing")}
@(test)
ppu_vbl_nmi_09_even_odd_frames :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "09-even_odd_frames")}
@(test)
ppu_vbl_nmi_10_even_odd_timing :: proc(t: ^testing.T) {ppu_vbl_nmi(t, "10-even_odd_timing")}
