package nes

import "../LibVerilator/Verilated"
import "../LibVerilator/VerilatedContext"
import "../LibVerilator/VerilatedVcdC"

DOTS_PER_CPU_CYCLE :: 3

PRG_BANK_SIZE :: 0x4000
// What the cartridge shows the CPU, from $8000
PRG_SPACE :: 0x8000

Nes :: struct {
	verilator_context: VerilatedContext.VerilatedContext_Ptr,
	model:             Vnes,
	p:                 Vnes_Ports,
	// Since power-on
	dots:              int,
	// The waveform, if there is one
	vcd:               VerilatedVcdC.Ptr,
}

// Loads a program of 16K or 32K and resets the NES. Returns in the cycle that
// fetches the first opcode. If there's a vcd_path, it writes a waveform there.
power_on :: proc(prg: []u8, vcd_path: cstring = nil) -> (nes: Nes) {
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
	nes.p.prg_load^ = 1
	for i in 0 ..< PRG_SPACE {
		nes.p.prg_load_address^ = u16(i)
		// The NES shows a 16K program twice
		nes.p.prg_load_data^ = prg[i % len(prg)]
		run_dot(&nes)
	}
	nes.p.prg_load^ = 0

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
}

// Runs to the last dot of a CPU cycle. The ports then show what the cycle did on
// the bus, and the registers as they were when it started.
run_cycle :: proc(nes: ^Nes) {
	run_dot(nes)
	for nes.dots % DOTS_PER_CPU_CYCLE != 0 do run_dot(nes)
}

// The program in an iNES file (https://www.nesdev.org/wiki/INES). Only for NROM
// cartridges.
ines_prg :: proc(file: []u8) -> (prg: []u8, ok: bool) {
	HEADER_SIZE :: 16
	TRAINER_SIZE :: 512

	if len(file) < HEADER_SIZE || string(file[:4]) != "NES\x1a" do return
	banks := int(file[4])
	mapper := file[6] >> 4 | file[7] & 0xf0
	if mapper != 0 || (banks != 1 && banks != 2) do return

	start := HEADER_SIZE
	if file[6] & 0x04 != 0 do start += TRAINER_SIZE
	end := start + banks * PRG_BANK_SIZE
	if len(file) < end do return
	return file[start:end], true
}
