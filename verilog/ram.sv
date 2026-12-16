// RAM with one byte per address
module ram #(
	parameter ADDRESS_BITS = 11
) (
	input clk,

	input write,
	input [ADDRESS_BITS-1:0] address,
	input [7:0] wdata,
	output [7:0] rdata
);

	logic [7:0] data [2**ADDRESS_BITS];

	always_ff @(posedge clk) begin
		if (write)
			data[address] <= wdata;
	end

	assign rdata = data[address];

endmodule
