// The PPU (Ricoh 2C02), so far without drawing anything: its frame timing,
// its registers, the vblank flag and NMI, and its palette and sprite memory.
// https://www.nesdev.org/wiki/PPU_registers
// https://www.nesdev.org/wiki/PPU_frame_timing
//
// `scanline` and `dot` are the dot being drawn between two edges of clk. What
// happens "at" a dot happens on the edge that starts it.
module ppu (
	// One cycle per dot
	input clk,
	// Also restarts the frame, which the NES's PPU doesn't do, so that every
	// run lines the CPU and PPU up the same way
	input reset_n,

	// The CPU's side: $2000-$2007, mirrored up to $3FFF. A register is read
	// or written on the edge of clk where reg_access is high, and reg_rdata
	// holds what a read returns just before that edge.
	input reg_access,
	// 1 to read, 0 to write
	input reg_rw,
	input [2:0] reg_address,
	input [7:0] reg_wdata,
	output logic [7:0] reg_rdata,
	output logic nmi_n,

	// The PPU's bus from $0000 to $3EFF: the pattern tables in the cartridge,
	// and the nametables. The palette ($3F00-$3FFF) is inside the PPU.
	output [13:0] vram_address,
	input [7:0] vram_rdata,
	output vram_write,
	output [7:0] vram_wdata,

	output [8:0] dbg_scanline,
	output [8:0] dbg_dot
);

	localparam LAST_DOT = 9'd340;
	localparam VBLANK_SCANLINE = 9'd241;
	// The line before the first visible one, which gets the next frame ready
	localparam PRE_RENDER_SCANLINE = 9'd261;

	// #region Registers

	// Rendering will use the parts of these that nothing reads yet
	/* verilator lint_off UNUSEDSIGNAL */

	// $2000
	typedef struct packed {
		logic nmi_enable;
		logic ext_output;
		logic sprite_size;
		logic bg_table;
		logic sprite_table;
		logic increment_32;
		logic [1:0] nametable;
	} ctrl_t;
	ctrl_t ctrl;
	// $2001. Bits 3 and 4 turn on drawing the background and the sprites.
	logic [7:0] mask;

	// $2002
	logic vblank, sprite_0_hit, sprite_overflow;

	// $2003 and $2004
	logic [7:0] oam_address;
	logic [7:0] oam [256];

	// The VRAM address, and the one $2005 and $2006 build up for it
	// (https://www.nesdev.org/wiki/PPU_scrolling)
	logic [14:0] v, t;
	logic [2:0] fine_x;
	/* verilator lint_on UNUSEDSIGNAL */
	// Which of its two writes $2005 or $2006 is waiting for
	logic w;

	// $2007 reads below the palette return what the last one read
	logic [7:0] read_buffer;

	// 6 bits per colour. $3F10, $3F14, $3F18 and $3F1C are the same bytes as
	// $3F00, $3F04, $3F08 and $3F0C.
	logic [5:0] palette [32];
	wire [4:0] palette_index = v[1:0] == 2'b00 ? {1'b0, v[3:0]} : v[4:0];
	wire in_palette = v[13:8] == 6'h3f;

	// What was last written to or read from a register. Bits that a register
	// doesn't drive read back as this ("open bus").
	logic [7:0] io_latch;

	// #endregion

	// #region Timing

	logic [8:0] scanline, dot;
	logic odd_frame;

	// Bits 3 and 4 of $2001 reach the rendering a dot after they're written,
	// as in Mesen
	logic rendering;
	always_ff @(posedge clk) begin
		rendering <= mask[3] | mask[4];
	end

	// With rendering on, every other frame skips the last dot of the
	// pre-render line. Whether it does is settled on the dot before, which
	// blargg's 10-even_odd_timing pins down.
	logic skip_last_dot;
	always_ff @(posedge clk) begin
		if (scanline == PRE_RENDER_SCANLINE & dot == LAST_DOT - 2)
			skip_last_dot <= odd_frame & rendering;
	end

	wire last_dot = dot == LAST_DOT
		| (dot == LAST_DOT - 1 & scanline == PRE_RENDER_SCANLINE & skip_last_dot);

	always_ff @(posedge clk) begin
		if (~reset_n) begin
			scanline <= 0;
			dot <= 0;
			odd_frame <= 0;
		end
		else if (last_dot) begin
			dot <= 0;
			if (scanline == PRE_RENDER_SCANLINE) begin
				scanline <= 0;
				odd_frame <= ~odd_frame;
			end
			else
				scanline <= scanline + 1'b1;
		end
		else
			dot <= dot + 1'b1;
	end

	assign dbg_scanline = scanline;
	assign dbg_dot = dot;

	// #endregion

	// #region Vblank and NMI

	// This edge starts dot 1 of the line, where vblank starts or ends
	wire vblank_starts = scanline == VBLANK_SCANLINE & dot == 0;
	wire vblank_ends = scanline == PRE_RENDER_SCANLINE & dot == 0;

	wire reading_status = reg_access & reg_rw & reg_address == 3'd2;

	// Reading $2002 one dot before vblank starts reads it clear, and stops it
	// starting this frame. Reading it as it starts reads it set, but it
	// doesn't start. (https://www.nesdev.org/wiki/PPU_frame_timing)
	logic vblank_suppressed;

	always_ff @(posedge clk) begin
		vblank_suppressed <= reading_status
			& scanline == VBLANK_SCANLINE - 1 & dot == LAST_DOT;

		if (vblank_ends) begin
			vblank <= 0;
			sprite_0_hit <= 0;
			sprite_overflow <= 0;
		end
		else if (vblank_starts)
			vblank <= ~vblank_suppressed & ~reading_status;
		else if (reading_status)
			vblank <= 0;
	end

	// A dot late, so that reading $2002 on the dot after vblank starts clears
	// it before the CPU can see NMI
	always_ff @(posedge clk) begin
		nmi_n <= ~(vblank & ctrl.nmi_enable);
	end

	// #endregion

	// #region Register access

	always_comb begin
		reg_rdata = io_latch;
		case (reg_address)
			// On the edge where vblank starts or ends, a read already sees it
			3'd2: reg_rdata = {(vblank | vblank_starts) & ~vblank_ends, sprite_0_hit, sprite_overflow, io_latch[4:0]};
			3'd4: reg_rdata = oam[oam_address];
			3'd7: reg_rdata = in_palette ? {io_latch[7:6], palette[palette_index]} : read_buffer;
			default: ;
		endcase
	end

	wire [14:0] v_increment = ctrl.increment_32 ? 15'd32 : 15'd1;

	always_ff @(posedge clk) begin
		if (~reset_n) begin
			ctrl <= 0;
			mask <= 0;
			t <= 0;
			fine_x <= 0;
			w <= 0;
			read_buffer <= 0;
		end
		else if (reg_access & ~reg_rw) begin
			io_latch <= reg_wdata;
			case (reg_address)
				3'd0: begin
					ctrl <= reg_wdata;
					t[11:10] <= reg_wdata[1:0];
				end
				3'd1: mask <= reg_wdata;
				3'd3: oam_address <= reg_wdata;
				3'd4: begin
					// Byte 2 of each sprite has no bits 2-4
					oam[oam_address] <= oam_address[1:0] == 2'd2 ? reg_wdata & 8'he3 : reg_wdata;
					oam_address <= oam_address + 1'b1;
				end
				3'd5: begin
					if (~w) begin
						t[4:0] <= reg_wdata[7:3];
						fine_x <= reg_wdata[2:0];
					end
					else begin
						t[14:12] <= reg_wdata[2:0];
						t[9:5] <= reg_wdata[7:3];
					end
					w <= ~w;
				end
				3'd6: begin
					if (~w)
						t[14:8] <= {1'b0, reg_wdata[5:0]};
					else begin
						t[7:0] <= reg_wdata;
						v <= {t[14:8], reg_wdata};
					end
					w <= ~w;
				end
				3'd7: begin
					if (in_palette)
						palette[palette_index] <= reg_wdata[5:0];
					v <= v + v_increment;
				end
				// $2002 can't be written
				default: ;
			endcase
		end
		else if (reg_access) begin
			io_latch <= reg_rdata;
			case (reg_address)
				3'd2: w <= 0;
				3'd7: begin
					// The palette's reads fill the buffer with the nametable
					// byte underneath it
					read_buffer <= vram_rdata;
					v <= v + v_increment;
				end
				default: ;
			endcase
		end
	end

	assign vram_address = v[13:0];
	assign vram_write = reg_access & ~reg_rw & reg_address == 3'd7 & ~in_palette;
	assign vram_wdata = reg_wdata;

	// #endregion

endmodule
