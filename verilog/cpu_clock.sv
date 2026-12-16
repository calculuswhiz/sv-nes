// Makes the CPU's clock out of the PPU's. A CPU cycle is 3 dots:
//
//	dot            0     1     2     0
//	             _____ _____       _____
//	cpu_clk     /           \_____/
//	             _____             _____
//	bus_access  /     \___________/
//	                         _____
//	cycle_start ____________/     \____
//
// The CPU starts a cycle when cpu_clk rises, and decodes what it read when
// cpu_clk falls. The bus does its one access on the clk edge between the two,
// when nothing in the CPU is changing.
module cpu_clock (
	// One cycle per PPU dot
	input clk,

	// Power-on values: the first edge of clk starts a CPU cycle. Reset leaves
	// them alone, since the CPU needs its clock to be reset.
	/* verilator lint_off PROCASSINIT */
	output logic cpu_clk = 0,
	// The next rising edge of clk is the one that accesses the bus
	output bus_access,
	// The next rising edge of clk starts a CPU cycle
	output cycle_start
);

	logic [1:0] dot = 2'd2;
	/* verilator lint_on PROCASSINIT */

	always_ff @(posedge clk) begin
		dot <= dot == 2'd2 ? 2'd0 : dot + 1'b1;
		// Falls at the end of dot 1
		cpu_clk <= dot != 2'd1;
	end

	assign bus_access = dot == 2'd0;
	assign cycle_start = dot == 2'd2;

endmodule
