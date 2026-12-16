package nes

// GENERATED from ./obj_dir/Vnes.h by scripts/generateBindings.odin. DO NOT EDIT.

import "../LibVerilator/VerilatedVcdC"

// Where the libraries are, relative to this file. Another build of Vnes can
// be linked instead with -define:Vnes_LIB_DIR=<folder>.
Vnes_LIB_DIR :: #config(Vnes_LIB_DIR, "../../../obj_dir")

foreign import Vnes_lib {"system:c++", Vnes_LIB_DIR + "/Vnes.binding.a", Vnes_LIB_DIR + "/libVnes.a"}

Vnes :: distinct rawptr

// Pointers to every port of the model. Valid until destroy().
Vnes_Ports :: struct {
	clk:                ^u8, // input [0:0]
	reset_n:            ^u8, // input [0:0]
	load_prg:           ^u8, // input [0:0]
	load_chr:           ^u8, // input [0:0]
	load_address:       ^u16, // input [14:0]
	load_data:          ^u8, // input [7:0]
	vertical_mirroring: ^u8, // input [0:0]
	buttons_1:          ^u8, // input [7:0]
	buttons_2:          ^u8, // input [7:0]
	dbg_address:        ^u16, // output [15:0]
	dbg_rw:             ^u8, // output [0:0]
	dbg_data:           ^u8, // output [7:0]
	dbg_PC:             ^u16, // output [15:0]
	dbg_A:              ^u8, // output [7:0]
	dbg_X:              ^u8, // output [7:0]
	dbg_Y:              ^u8, // output [7:0]
	dbg_S:              ^u8, // output [7:0]
	dbg_P:              ^u8, // output [7:0]
	dbg_sync:           ^u8, // output [0:0]
	dbg_jammed:         ^u8, // output [0:0]
	pixel_color:        ^u8, // output [5:0]
	dbg_scanline:       ^u16, // output [8:0]
	dbg_dot:            ^u16, // output [8:0]
}

@(default_calling_convention = "c", link_prefix = "Vnes_")
foreign Vnes_lib {
	create :: proc() -> Vnes ---
	destroy :: proc(instance: Vnes) ---
	eval :: proc(instance: Vnes) ---
	trace :: proc(instance: Vnes, vcd: VerilatedVcdC.Ptr, levels: i32) ---
	ports :: proc(instance: Vnes) -> Vnes_Ports ---
}
