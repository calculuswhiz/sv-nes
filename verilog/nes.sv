// The NES. So far only the CPU, with its bus passed straight out.
module nes (
	// One cycle per CPU cycle for now
	input clk,
	input reset_n,

	input [7:0] mem_rdata,
	output mem_rw,
	output [7:0] mem_wdata,
	output [15:0] mem_address
);

	/* verilator lint_off PINCONNECTEMPTY */
	cpu_6502 CPU(
		.clk(clk),
		.force_reset_n(reset_n),

		// Nothing drives these yet
		.nmi_n(1'b1),
		.irq_n(1'b1),
		.rdy(1'b1),

		.mem_rdata(mem_rdata),
		.mem_rw(mem_rw),
		.mem_wdata(mem_wdata),
		.mem_address(mem_address),

		.dbg_IR_out(),
		.dbg_A_out(),
		.dbg_X_out(),
		.dbg_Y_out(),
		.dbg_S_out(),
		.dbg_P_out(),
		.dbg_D_out(),
		.dbg_T_out(),
		.dbg_PC_out(),
		.dbg_state_out(),
		.dbg_sync(),
		.dbg_interrupt(),
		.dbg_jammed()
	);
	/* verilator lint_on PINCONNECTEMPTY */

endmodule
