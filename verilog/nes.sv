// The NES. So far the CPU, its RAM and an NROM cartridge.
module nes (
	// One cycle per PPU dot, 3 per CPU cycle
	input clk,
	// Hold it low for at least a CPU cycle, and while loading a program
	input reset_n,

	// Fills the cartridge, see nrom.sv
	input prg_load,
	input [14:0] prg_load_address,
	input [7:0] prg_load_data,

	// The CPU's bus. The data is valid from dot 1 of the cycle to its end.
	output [15:0] dbg_address,
	output dbg_rw,
	output [7:0] dbg_data,

	// The CPU's registers as the cycle started
	output [15:0] dbg_PC,
	output [7:0] dbg_A,
	output [7:0] dbg_X,
	output [7:0] dbg_Y,
	output [7:0] dbg_S,
	output [7:0] dbg_P,
	// The CPU is fetching an opcode
	output dbg_sync,
	output dbg_jammed
);

	wire cpu_clk, bus_access;

	cpu_clock Clock(.*);

	// #region CPU

	wire [15:0] cpu_address;
	wire [7:0] cpu_wdata;
	// 1 to read, 0 to write
	wire cpu_rw;

	logic [7:0] data_bus;

	/* verilator lint_off PINCONNECTEMPTY */
	cpu_6502 CPU(
		.clk(cpu_clk),
		.force_reset_n(reset_n),

		// Nothing drives these yet
		.nmi_n(1'b1),
		.irq_n(1'b1),
		.rdy(1'b1),

		.mem_rdata(data_bus),
		.mem_rw(cpu_rw),
		.mem_wdata(cpu_wdata),
		.mem_address(cpu_address),

		.dbg_IR_out(),
		.dbg_A_out(dbg_A),
		.dbg_X_out(dbg_X),
		.dbg_Y_out(dbg_Y),
		.dbg_S_out(dbg_S),
		.dbg_P_out(dbg_P),
		.dbg_D_out(),
		.dbg_T_out(),
		.dbg_PC_out(dbg_PC),
		.dbg_state_out(),
		.dbg_sync(dbg_sync),
		.dbg_interrupt(),
		.dbg_jammed(dbg_jammed)
	);
	/* verilator lint_on PINCONNECTEMPTY */

	assign dbg_address = cpu_address;
	assign dbg_rw = cpu_rw;
	assign dbg_data = data_bus;

	// #endregion

	// #region CPU bus
	// https://www.nesdev.org/wiki/CPU_memory_map

	// $0000-$1FFF: the RAM, 4 times over
	wire ram_selected = cpu_address[15:13] == 3'b000;
	// $8000-$FFFF
	wire prg_selected = cpu_address[15];

	wire [7:0] ram_rdata, prg_rdata;

	// Everything the CPU does to the bus happens on this one edge, so a device
	// can change as it's read and the CPU still gets what it held before.
	always_ff @(posedge clk) begin
		if (bus_access) begin
			if (~cpu_rw)
				data_bus <= cpu_wdata;
			else if (ram_selected)
				data_bus <= ram_rdata;
			else if (prg_selected)
				data_bus <= prg_rdata;
			// Otherwise nothing answers, and the CPU reads what was last on
			// the bus, as on the NES ("open bus")
		end
	end

	cpu_ram RAM(
		.clk(clk),
		.write(bus_access & ram_selected & ~cpu_rw),
		.address(cpu_address[10:0]),
		.wdata(cpu_wdata),
		.rdata(ram_rdata)
	);

	nrom Cartridge(
		.clk(clk),
		.load(prg_load),
		.load_address(prg_load_address),
		.load_data(prg_load_data),
		.prg_address(cpu_address[14:0]),
		.prg_rdata(prg_rdata)
	);

	// #endregion

endmodule
