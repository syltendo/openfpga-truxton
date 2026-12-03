// arcade_video stub for the parity bench (see SIM.md). Same module name,
// parameters and ports as sys/arcade_video.v, but it is a pure output sink:
// nothing it produces feeds back into the game logic (VGA/FB/DDRAM are emu
// outputs only). The traced signals (rgb, hsync, vsync, hbl, vbl) are
// upstream of this module. Outputs are tied off except the two passthrough
// clocks, mirroring the real module's assigns.
module arcade_video #(
    parameter WIDTH = 320, DW = 8, GAMMA = 1
)(
    input  wire          clk_video,
    input  wire          ce_pix,
    input  wire [DW-1:0] RGB_in,
    input  wire          HBlank,
    input  wire          VBlank,
    input  wire          HSync,
    input  wire          VSync,
    output wire          CLK_VIDEO,
    output wire          CE_PIXEL,
    output wire [7:0]    VGA_R,
    output wire [7:0]    VGA_G,
    output wire [7:0]    VGA_B,
    output wire          VGA_HS,
    output wire          VGA_VS,
    output wire          VGA_DE,
    output wire [2:0]    VGA_SL,
    input  wire [2:0]    fx,
    input  wire          forced_scandoubler,
    inout  wire [21:0]   gamma_bus
);
    assign CLK_VIDEO = clk_video;
    assign CE_PIXEL  = ce_pix;
    assign VGA_R = 8'b0, VGA_G = 8'b0, VGA_B = 8'b0;
    assign VGA_HS = 1'b0, VGA_VS = 1'b0, VGA_DE = 1'b0;
    assign VGA_SL = 3'b0;
endmodule
