// The NES. So far the CPU, its RAM, the PPU without sprites, two standard
// controllers, and an NROM cartridge.
module nes (
	// One cycle per PPU dot, 3 per CPU cycle
	input clk,
	// Hold it low for at least a CPU cycle, and while loading a cartridge
	input reset_n,

	// Fills the cartridge, see nrom.sv
	input load_prg,
	input load_chr,
	input [14:0] load_address,
	input [7:0] load_data,
	input vertical_mirroring,

	// The buttons pressed on each controller: A, B, Select, Start, Up, Down,
	// Left, Right, from bit 0
	input [7:0] buttons_1,
	input [7:0] buttons_2,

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
	output dbg_jammed,

	// The colour (0-63) of the dot the PPU is drawing, on dots 1-256 of
	// lines 0-239. https://www.nesdev.org/wiki/PPU_palettes
	output [5:0] pixel_color,

	// The dot the PPU is drawing
	output [8:0] dbg_scanline,
	output [8:0] dbg_dot
);

	wire cpu_clk, bus_access, cycle_start;

	cpu_clock Clock(.*);

	// #region Reset

	// reset_n, passed on as a CPU cycle starts. The PPU's frame then starts
	// with a CPU cycle.
	logic system_reset_n;
	// Since system_reset_n rose, up to 5
	logic [2:0] cycles_since_reset;

	always_ff @(posedge clk) begin
		if (cycle_start)
			system_reset_n <= reset_n;
		// Mid-cycle, so that the CPU's edges never see it change
		if (bus_access) begin
			if (~system_reset_n)
				cycles_since_reset <= 0;
			else if (cycles_since_reset != 3'd5)
				cycles_since_reset <= cycles_since_reset + 1'b1;
		end
	end

	// The CPU's reset takes 3 cycles and the 6502's 7, so hold it for 4 more.
	// The CPU then fetches its first opcode in cycle 7, on dot 21, as in
	// nestest's log.
	wire cpu_reset_n = cycles_since_reset == 3'd5;

	// #endregion

	// #region CPU

	wire [15:0] cpu_address;
	wire [7:0] cpu_wdata;
	// 1 to read, 0 to write
	wire cpu_rw;
	wire nmi_n;

	logic [7:0] data_bus;

	/* verilator lint_off PINCONNECTEMPTY */
	cpu_6502 CPU(
		.clk(cpu_clk),
		.force_reset_n(cpu_reset_n),

		.nmi_n(nmi_n),
		// Nothing drives these yet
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
	// $2000-$3FFF: the PPU's 8 registers, over and over
	wire ppu_selected = cpu_address[15:13] == 3'b001;
	// $4016 and $4017 read the controllers, and writing $4016 strobes them.
	// ($4017's writes will be the APU's.)
	wire controller_selected = cpu_address[15:1] == 15'h200b;

	wire [7:0] ram_rdata, ppu_rdata, cart_rdata;
	wire cart_answers;

	// Everything the CPU does to the bus happens on this one edge, so a device
	// can change as it's read and the CPU still gets what it held before.
	always_ff @(posedge clk) begin
		if (bus_access) begin
			if (~cpu_rw)
				data_bus <= cpu_wdata;
			else if (ram_selected)
				data_bus <= ram_rdata;
			else if (ppu_selected)
				data_bus <= ppu_rdata;
			// Only bits 0-4 are driven. Bits 1-4 are for other devices.
			else if (controller_selected)
				data_bus <= {data_bus[7:5], 4'b0000, cpu_address[0] ? controller_2_data : controller_1_data};
			else if (cart_answers)
				data_bus <= cart_rdata;
			// Otherwise nothing answers, and the CPU reads what was last on
			// the bus, as on the NES ("open bus")
		end
	end

	ram #(.ADDRESS_BITS(11)) RAM(
		.clk(clk),
		.write(bus_access & ram_selected & ~cpu_rw),
		.address(cpu_address[10:0]),
		.wdata(cpu_wdata),
		.rdata(ram_rdata)
	);

	// #endregion

	// #region Controllers

	logic controller_strobe;
	wire controller_1_data, controller_2_data;
	wire controller_read = bus_access & controller_selected & cpu_rw;

	always_ff @(posedge clk) begin
		if (bus_access & controller_selected & ~cpu_rw & ~cpu_address[0])
			controller_strobe <= cpu_wdata[0];
	end

	controller Controller1(
		.clk(clk),
		.buttons(buttons_1),
		.strobe(controller_strobe),
		.read(controller_read & ~cpu_address[0]),
		.data(controller_1_data)
	);

	controller Controller2(
		.clk(clk),
		.buttons(buttons_2),
		.strobe(controller_strobe),
		.read(controller_read & cpu_address[0]),
		.data(controller_2_data)
	);

	// #endregion

	// #region PPU

	wire [13:0] vram_address;
	wire [7:0] vram_wdata, chr_rdata, ciram_rdata;
	wire vram_write, ciram_a10;

	ppu PPU(
		.clk(clk),
		.reset_n(system_reset_n),
		.reg_access(bus_access & ppu_selected),
		.reg_rw(cpu_rw),
		.reg_address(cpu_address[2:0]),
		.reg_wdata(cpu_wdata),
		.reg_rdata(ppu_rdata),
		.nmi_n(nmi_n),
		.vram_address(vram_address),
		.vram_rdata(vram_address[13] ? ciram_rdata : chr_rdata),
		.vram_write(vram_write),
		.vram_wdata(vram_wdata),
		.pixel_color(pixel_color),
		.dbg_scanline(dbg_scanline),
		.dbg_dot(dbg_dot)
	);

	// The 2K of nametable RAM ("CIRAM"), at $2000-$3EFF of the PPU's bus. The
	// cartridge chooses its top address bit.
	ram #(.ADDRESS_BITS(11)) CIRAM(
		.clk(clk),
		.write(vram_write & vram_address[13]),
		.address({ciram_a10, vram_address[9:0]}),
		.wdata(vram_wdata),
		.rdata(ciram_rdata)
	);

	// #endregion

	nrom Cartridge(
		.clk(clk),
		.load_prg(load_prg),
		.load_chr(load_chr),
		.load_address(load_address),
		.load_data(load_data),
		.vertical_mirroring(vertical_mirroring),
		.cpu_access(bus_access),
		.cpu_rw(cpu_rw),
		.cpu_address(cpu_address),
		.cpu_wdata(cpu_wdata),
		.cpu_rdata(cart_rdata),
		.cpu_answers(cart_answers),
		.ppu_address(vram_address[12:0]),
		.chr_rdata(chr_rdata),
		.ciram_a10(ciram_a10)
	);

endmodule
