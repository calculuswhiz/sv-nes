package nes

import "../LibVerilator/Verilated"
import "../LibVerilator/VerilatedContext"
import "../LibVerilator/VerilatedVcdC"

DOTS_PER_CPU_CYCLE :: 3
DOTS_PER_SCANLINE :: 341
SCANLINES_PER_FRAME :: 262
SCREEN_WIDTH :: 256
SCREEN_HEIGHT :: 240

// Where the model's libraries are, relative to bindings.generated.odin. The tests
// use the build in obj_dir, which can write waveforms. The window links the one
// in obj_dir/untraced, which can't, so power_on mustn't be given a vcd_path there.
NES_MODEL_DIR :: #config(NES_MODEL_DIR, "../../../obj_dir")

// A picture, one colour (0-63) per pixel
Frame :: [SCREEN_HEIGHT][SCREEN_WIDTH]u8

// A controller's buttons, in the order it sends them
Button :: enum u8 {
	A,
	B,
	Select,
	Start,
	Up,
	Down,
	Left,
	Right,
}
Buttons :: bit_set[Button;u8]

PRG_BANK_SIZE :: 0x4000
// What the cartridge shows the CPU, from $8000
PRG_SPACE :: 0x8000
CHR_SIZE :: 0x2000

// What goes in an NROM cartridge
Cartridge :: struct {
	// 16K or 32K
	prg:                []u8,
	// 8K, or empty for zeros
	chr:                []u8,
	vertical_mirroring: bool,
}

Nes :: struct {
	verilator_context: VerilatedContext.VerilatedContext_Ptr,
	model:             Vnes,
	p:                 Vnes_Ports,
	// Since power-on
	dots:              int,
	// The PPU's dot as the current CPU cycle started
	cycle_scanline:    int,
	cycle_dot:         int,
	// The waveform, if there is one
	vcd:               VerilatedVcdC.Ptr,
	// The picture being drawn. Each line is complete once the PPU has left it.
	frame:             Frame,
	// Frames finished since power-on
	frames:            int,
}

// Loads a cartridge and resets the NES. Returns in the cycle that fetches the
// first opcode. If there's a vcd_path, it writes a waveform there.
power_on :: proc(cart: Cartridge, vcd_path: cstring = nil) -> (nes: Nes) {
	// Becomes this thread's context, which create() uses. Models that share one
	// can't each have a waveform.
	nes.verilator_context = VerilatedContext.create()
	if vcd_path != nil do Verilated.traceEverOn(true)
	nes.model = create()
	nes.p = ports(nes.model)

	// Verilator only sees clk rise if an earlier eval saw it low
	nes.p.clk^ = 0
	eval(nes.model)

	nes.p.reset_n^ = 0
	nes.p.vertical_mirroring^ = u8(cart.vertical_mirroring)
	nes.p.load_prg^ = 1
	for i in 0 ..< PRG_SPACE {
		nes.p.load_address^ = u16(i)
		// The NES shows a 16K program twice
		nes.p.load_data^ = cart.prg[i % len(cart.prg)]
		run_dot(&nes)
	}
	nes.p.load_prg^ = 0
	nes.p.load_chr^ = 1
	for i in 0 ..< CHR_SIZE {
		nes.p.load_address^ = u16(i)
		nes.p.load_data^ = cart.chr[i] if i < len(cart.chr) else 0
		run_dot(&nes)
	}
	nes.p.load_chr^ = 0

	// After loading, which would be most of the waveform
	if vcd_path != nil {
		nes.vcd = VerilatedVcdC.VerilatedVcd_create()
		trace(nes.model, nes.vcd, 99)
		VerilatedVcdC.VerilatedVcd_open(nes.vcd, vcd_path)
	}

	// Finish the cycle that loading ended in, then reset for a whole one
	run_cycle(&nes)
	run_cycle(&nes)
	nes.p.reset_n^ = 1
	for nes.p.dbg_sync^ == 0 do run_cycle(&nes)
	return
}

// Holds down these buttons on controller 1 or 2, and lets go of the others
press :: proc(nes: ^Nes, controller: int, buttons: Buttons) {
	port := nes.p.buttons_1 if controller == 1 else nes.p.buttons_2
	port^ = transmute(u8)buttons
}

power_off :: proc(nes: ^Nes) {
	if nes.vcd != nil do VerilatedVcdC.VerilatedVcd_destroy(nes.vcd)
	destroy(nes.model)
	VerilatedContext.destroy(nes.verilator_context)
}

run_dot :: proc(nes: ^Nes) {
	for level in ([2]u8{1, 0}) {
		nes.p.clk^ = level
		eval(nes.model)
		if nes.vcd != nil {
			VerilatedVcdC.VerilatedVcd_dump(nes.vcd, 2 * nes.dots + int(1 - level))
		}
	}
	nes.dots += 1

	scanline, dot := int(nes.p.dbg_scanline^), int(nes.p.dbg_dot^)
	if scanline < SCREEN_HEIGHT && dot >= 1 && dot <= SCREEN_WIDTH {
		nes.frame[scanline][dot - 1] = nes.p.pixel_color^
	} else if scanline == SCREEN_HEIGHT && dot == 0 {
		nes.frames += 1
	}
}

// Runs until the next frame is complete
run_frame :: proc(nes: ^Nes) {
	start := nes.frames
	for nes.frames == start do run_dot(nes)
}

// Runs to the last dot of a CPU cycle. The ports then show what the cycle did on
// the bus, and the registers as they were when it started.
run_cycle :: proc(nes: ^Nes) {
	run_dot(nes)
	nes.cycle_scanline = int(nes.p.dbg_scanline^)
	nes.cycle_dot = int(nes.p.dbg_dot^)
	for nes.dots % DOTS_PER_CPU_CYCLE != 0 do run_dot(nes)
}

// Runs to the end of the instruction being fetched. Returns after the cycle that
// fetches the next one.
run_instruction :: proc(nes: ^Nes) {
	run_cycle(nes)
	for nes.p.dbg_sync^ == 0 do run_cycle(nes)
}

// An iNES file (https://www.nesdev.org/wiki/INES), if it's an NROM cartridge
ines_cartridge :: proc(file: []u8) -> (cart: Cartridge, ok: bool) {
	HEADER_SIZE :: 16
	TRAINER_SIZE :: 512

	if len(file) < HEADER_SIZE || string(file[:4]) != "NES\x1a" do return
	prg_banks := int(file[4])
	chr_banks := int(file[5])
	mapper := file[6] >> 4 | file[7] & 0xf0
	// No CHR means the cartridge has RAM for it instead, which NROM doesn't
	if mapper != 0 || (prg_banks != 1 && prg_banks != 2) || chr_banks != 1 do return

	start := HEADER_SIZE
	if file[6] & 0x04 != 0 do start += TRAINER_SIZE
	chr_start := start + prg_banks * PRG_BANK_SIZE
	if len(file) < chr_start + CHR_SIZE do return
	cart.prg = file[start:chr_start]
	cart.chr = file[chr_start:][:CHR_SIZE]
	cart.vertical_mirroring = file[6] & 0x01 != 0
	return cart, true
}

// Where a program starts. Both 16K and 32K ones show their last 16K at $C000,
// and the vectors are in its last bytes.
set_reset_vector :: proc(prg: []u8, address: u16) {
	prg[len(prg) - 4] = u8(address)
	prg[len(prg) - 3] = u8(address >> 8)
}

set_nmi_vector :: proc(prg: []u8, address: u16) {
	prg[len(prg) - 6] = u8(address)
	prg[len(prg) - 5] = u8(address >> 8)
}
