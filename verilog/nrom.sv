// An NROM cartridge (iNES mapper 0): up to 32K of program and 8K of graphics
// (CHR), and no bank switching. https://www.nesdev.org/wiki/NROM
module nrom (
	input clk,

	// Fills the cartridge, a byte per clk. A 16K program has to be loaded
	// twice, as the NES sees it at both $8000 and $C000.
	input load_prg,
	input load_chr,
	input [14:0] load_address,
	input [7:0] load_data,
	// Which nametables are the same: 1 when $2000 and $2800 are, 0 when $2000
	// and $2400 are. The iNES header says which.
	input vertical_mirroring,

	// The CPU's side, from $4020. An access happens on the edge of clk where
	// cpu_access is high.
	input cpu_access,
	input cpu_rw,
	input [15:0] cpu_address,
	input [7:0] cpu_wdata,
	output [7:0] cpu_rdata,
	// Something answers at cpu_address
	output cpu_answers,

	// The PPU's side, below $3000. The nametables are in the NES, but the
	// cartridge chooses which of its two 1K pages each one is.
	input [12:0] ppu_address,
	output [7:0] chr_rdata,
	output ciram_a10
);

	// #region Program, from $8000

	wire prg_selected = cpu_address[15];

	logic [7:0] prg [32768];

	always_ff @(posedge clk) begin
		if (load_prg)
			prg[load_address] <= load_data;
	end

	// #endregion

	// #region Program RAM, $6000-$7FFF
	// NROM boards hardly ever have it, but emulators give every iNES
	// cartridge 8K, and test ROMs write their results there.

	wire prg_ram_selected = cpu_address[15:13] == 3'b011;
	wire [7:0] prg_ram_rdata;

	ram #(.ADDRESS_BITS(13)) PrgRam(
		.clk(clk),
		.write(cpu_access & prg_ram_selected & ~cpu_rw),
		.address(cpu_address[12:0]),
		.wdata(cpu_wdata),
		.rdata(prg_ram_rdata)
	);

	// #endregion

	assign cpu_answers = prg_selected | prg_ram_selected;
	assign cpu_rdata = prg_selected ? prg[cpu_address[14:0]] : prg_ram_rdata;

	// #region Graphics, $0000-$1FFF of the PPU's bus

	logic [7:0] chr [8192];

	always_ff @(posedge clk) begin
		if (load_chr)
			chr[load_address[12:0]] <= load_data;
	end

	assign chr_rdata = chr[ppu_address];

	// #endregion

	assign ciram_a10 = vertical_mirroring ? ppu_address[10] : ppu_address[11];

endmodule
