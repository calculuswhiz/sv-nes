// An NROM cartridge (iNES mapper 0): up to 32K of program, and no bank
// switching. https://www.nesdev.org/wiki/NROM
//
// Its graphics (CHR) will come with the PPU, the only one to read them.
module nrom (
	input clk,

	// Fills the ROM, a byte per clk. A 16K program has to be loaded twice, as
	// the NES sees it at both $8000 and $C000.
	input load,
	input [14:0] load_address,
	input [7:0] load_data,

	// From $8000
	input [14:0] prg_address,
	output [7:0] prg_rdata
);

	logic [7:0] prg [32768];

	always_ff @(posedge clk) begin
		if (load)
			prg[load_address] <= load_data;
	end

	assign prg_rdata = prg[prg_address];

endmodule
