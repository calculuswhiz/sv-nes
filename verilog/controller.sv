// A standard controller: its 8 buttons go into a shift register (a 4021),
// which the CPU reads a bit at a time.
// https://www.nesdev.org/wiki/Standard_controller
module controller (
	input clk,

	// 1 for pressed: A, B, Select, Start, Up, Down, Left, Right, from bit 0
	input [7:0] buttons,

	// While high, the register loads the buttons on every clk, so reads all
	// return A. Bit 0 of the last write to $4016.
	input strobe,
	// The CPU reads the port on this edge of clk, which moves the next
	// button up
	input read,
	// What the read gets in bit 0
	output data
);

	logic [7:0] shifter;

	// Its serial input is tied high, so reads after the 8th return 1
	always_ff @(posedge clk) begin
		if (strobe)
			shifter <= buttons;
		else if (read)
			shifter <= {1'b1, shifter[7:1]};
	end

	assign data = shifter[0];

endmodule
