// The NES's 2K of work RAM
module cpu_ram (
	input clk,

	input write,
	input [10:0] address,
	input [7:0] wdata,
	output [7:0] rdata
);

	logic [7:0] data [2048];

	always_ff @(posedge clk) begin
		if (write)
			data[address] <= wdata;
	end

	assign rdata = data[address];

endmodule
