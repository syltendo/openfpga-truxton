// screen_rotate stub for the parity bench (see SIM.md). Same module name
// and ports as the screen_rotate module in sys/arcade_video.v; pure output
// sink (framebuffer/DDRAM plumbing), tied off. The Pocket scaler rotation
// question is a later jalon; in-core rotation is not part of Jalon 1.
module screen_rotate(
    input  wire        CLK_VIDEO,
    input  wire        CE_PIXEL,
    input  wire [7:0]  VGA_R,
    input  wire [7:0]  VGA_G,
    input  wire [7:0]  VGA_B,
    input  wire        VGA_HS,
    input  wire        VGA_VS,
    input  wire        VGA_DE,
    input  wire        rotate_ccw,
    input  wire        no_rotate,
    input  wire        flip,
    output wire        video_rotated,
    output wire        FB_EN,
    output wire [4:0]  FB_FORMAT,
    output wire [11:0] FB_WIDTH,
    output wire [11:0] FB_HEIGHT,
    output wire [31:0] FB_BASE,
    output wire [13:0] FB_STRIDE,
    input  wire        FB_VBL,
    input  wire        FB_LL,
    output wire        DDRAM_CLK,
    input  wire        DDRAM_BUSY,
    output wire [7:0]  DDRAM_BURSTCNT,
    output wire [28:0] DDRAM_ADDR,
    output wire [63:0] DDRAM_DIN,
    output wire [7:0]  DDRAM_BE,
    output wire        DDRAM_WE,
    output wire        DDRAM_RD
);
    assign video_rotated  = 1'b0;
    assign FB_EN          = 1'b0;
    assign FB_FORMAT      = 5'b0;
    assign FB_WIDTH       = 12'b0;
    assign FB_HEIGHT      = 12'b0;
    assign FB_BASE        = 32'b0;
    assign FB_STRIDE      = 14'b0;
    assign DDRAM_CLK      = 1'b0;
    assign DDRAM_BURSTCNT = 8'b0;
    assign DDRAM_ADDR     = 29'b0;
    assign DDRAM_DIN      = 64'b0;
    assign DDRAM_BE       = 8'b0;
    assign DDRAM_WE       = 1'b0;
    assign DDRAM_RD       = 1'b0;
endmodule
