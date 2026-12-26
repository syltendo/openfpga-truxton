`default_nettype none
//============================================================================
// truxton_test_top -- test top for the EXTRACTED core (Jalon 1 parity
// bench, see SIM.md). Plays the role the MiSTer framework + emu's own
// top-level plumbing played for the original: behavioral PLL lock,
// the identical ioctl pump scenario, the SDRAM controller (GHDL
// netlist, MiSTer geometry) between toaplan_v1 and the chip model,
// and the core reset composition (identical to emu's: RESET |
// status[0]=0 | (ioctl_download & !ioctl_index) | buttons[1]=0 |
// key_reset=0).
//============================================================================
module truxton_test_top
(
    input  wire        CLK_50M,
    input  wire        RESET,

    output wire        SDRAM_CLK,
    output wire        SDRAM_CKE,
    output wire [12:0] SDRAM_A,
    output wire [1:0]  SDRAM_BA,
    inout  wire [15:0] SDRAM_DQ,
    output wire        SDRAM_DQML,
    output wire        SDRAM_DQMH,
    output wire        SDRAM_nCS,
    output wire        SDRAM_nCAS,
    output wire        SDRAM_nRAS,
    output wire        SDRAM_nWE
);

wire clk_sys = CLK_50M;
wire locked;

// Same behavioral PLL as the original bench (lock after 16 cycles);
// only `locked` is used here (controller reset), clk_sys is CLK_50M.
pll pll
(
    .refclk(CLK_50M),
    .rst(1'b0),
    .outclk_0(),
    .outclk_1(),
    .locked(locked)
);

// Identical pump module and scenario as the original bench.
wire        ioctl_download;
wire        ioctl_wr;
wire [26:0] ioctl_addr;
wire [15:0] ioctl_dout;
wire [15:0] ioctl_index;

ioctl_pump pump
(
    .clk(clk_sys),
    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr),
    .ioctl_dout(ioctl_dout),
    .ioctl_index(ioctl_index)
);

// SDRAM controller interface (controller outside the core).
wire [22:0] sdram_addr;
wire [31:0] sdram_data;
wire        sdram_we;
wire        sdram_req;
wire        sdram_ack;
wire        sdram_valid;
wire [31:0] sdram_q;

sdram #(.CLK_FREQ(70.0)) sdram
(
  .reset(~locked),
  .clk(clk_sys),

  .addr(sdram_addr),
  .data(sdram_data),
  .we(sdram_we),
  .req(sdram_req),

  .ack(sdram_ack),
  .valid(sdram_valid),
  .q(sdram_q),

  .sdram_a(SDRAM_A),
  .sdram_ba(SDRAM_BA),
  .sdram_dq(SDRAM_DQ),
  .sdram_cke(SDRAM_CKE),
  .sdram_cs_n(SDRAM_nCS),
  .sdram_ras_n(SDRAM_nRAS),
  .sdram_cas_n(SDRAM_nCAS),
  .sdram_we_n(SDRAM_nWE),
  .sdram_dqml(SDRAM_DQML),
  .sdram_dqmh(SDRAM_DQMH)
);

assign SDRAM_CLK = clk_sys;

// Core reset, composed exactly as in emu (all other terms are 0 in
// this scenario): RESET | (ioctl_download & !ioctl_index).
wire core_reset = RESET | (ioctl_download & !ioctl_index);

// Optional scripted inputs (Zero Wing Start Stage bench,
// 2026-12-26): -DJOY_SCRIPT holds P1 Down from download end
// (warning skip), pulses Coin A and Start 1P repeatedly so a
// real game starts whenever the title is up, then releases
// everything once in_game is seen. Without the define the
// bench keeps its original all-zero inputs (parity).
wire [15:0] joy0_script;
`ifdef SCRIPT_COIN_FRAME_DEF
localparam [15:0] SCRIPT_COIN_FRAME = `SCRIPT_COIN_FRAME_DEF;
`else
localparam [15:0] SCRIPT_COIN_FRAME = 16'd240;
`endif
`ifdef JOY_SCRIPT
reg [15:0] joy0_r = 16'b0;
reg [15:0] script_frames = 16'd0;
reg script_vbl_z = 1'b0;
wire script_done = u_core.zerowing_in_game |
                   u_core.truxton_in_game |
                   u_core.hellfire_in_game |
                   u_core.outzone_in_game |
                   u_core.fireshark_in_game;
always @(posedge clk_sys) begin
    if (core_reset) begin
        joy0_r <= 16'b0;
        script_frames <= 16'd0;
        script_vbl_z <= 1'b0;
    end else begin
        script_vbl_z <= u_core.vbl;
        if (u_core.vbl && !script_vbl_z)
            script_frames <= script_frames + 16'd1;
        if (script_done)
            joy0_r <= 16'b0;
        else
            joy0_r <= {5'b0,
                       (script_frames >= SCRIPT_COIN_FRAME) &&
                       (script_frames[4:0] < 5'd5),   // Coin A
                       1'b0,
                       (script_frames >= SCRIPT_COIN_FRAME + 16'd30) &&
                       (script_frames[4:0] >= 5'd10) &&
                       (script_frames[4:0] < 5'd15),  // Start 1P
                       5'b0,
                       (script_frames < SCRIPT_COIN_FRAME), // Down
                       2'b0};
    end
end
assign joy0_script = joy0_r;
`else
assign joy0_script = 16'b0;
`endif

toaplan_v1 u_core
(
    .clk_sys(clk_sys),
    .reset(core_reset),
    .pause_request(1'b0),
`ifdef START_STAGE_DEF
    .start_stage(`START_STAGE_DEF),
`else
    .start_stage(4'd0),
`endif
`ifdef START_LOOP_DEF
    .start_loop(`START_LOOP_DEF),
`else
    .start_loop(2'd0),
`endif
    .disable_red_flash(1'b0),
`ifdef ZW_1P
    .zw_1p(1'b1),
`else
    .zw_1p(1'b0),
`endif
`ifdef HF_1P
    .hf_1p(1'b1),
`else
    .hf_1p(1'b0),
`endif
    .zerowing_in_game(),
    .hellfire_in_game(),
    .outzone_in_game(),
    .fireshark_in_game(),
    .truxton_invincible(1'b0),
    .truxton_in_game(),
    .truxton_weapon(2'd0),
`ifdef FS_1P
    .fs_1p(1'b1),
`else
    .fs_1p(1'b0),
`endif
    .turbo_suspend_p1(),
    .turbo_suspend_p2(),

    .ioctl_download(ioctl_download),
    .ioctl_wr(ioctl_wr),
    .ioctl_addr(ioctl_addr[24:0]),
    .ioctl_dout(ioctl_dout[7:0]),
    .ioctl_index(ioctl_index),

    .joy0(joy0_script),
    .joy1(16'b0),

`ifdef DEMONSWORLD
    .sw0(8'h00),
    .sw1(8'h00),
    .sw2(8'h01),
    .pcb(4'd8),
`elsif PCB_ID
    .sw0(`SW0), .sw1(`SW1), .sw2(`SW2), .pcb(`PCB_ID),
`else
    .sw0(8'h01),
    .sw1(8'h00),
    .sw2(8'h00),
    .pcb(4'd4),
`endif

    .turbo_68k(1'b0),
    .opl2_volume(2'd0),
    .swap_p1p2(1'b0),
    .scroll_debug(1'b0),
    .status19(1'b0),
    .hs_offset(4'b0),
    .vs_offset(4'b0),
    .hs_width(4'b0),
    .vs_width(4'b0),

    .rgb(),
    .hbl(),
    .vbl(),
    .hsync(),
    .vsync(),

    .audio_out(),

    .sdram_addr(sdram_addr),
    .sdram_data(sdram_data),
    .sdram_we(sdram_we),
    .sdram_req(sdram_req),
    .sdram_ack(sdram_ack),
    .sdram_valid(sdram_valid),
    .sdram_q(sdram_q)
);

endmodule

`default_nettype wire
