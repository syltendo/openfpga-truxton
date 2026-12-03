// hps_io stub for the ORIGINAL bench: same module name, parameter and port
// list as the MiSTer framework's hps_io as instantiated by zerowing.sv, but
// the protocol is played by ioctl_pump and every other output is tied to
// the bench scenario constants (see SIM.md):
//   status = 64'd0  -> no OSD reset, no turbo (status[15]=0), no P1/P2 swap
//                      (status[38]=0), scroll debug off (status[32]=0),
//                      refresh_mod 0 (status[19]), sync offsets/widths 0,
//                      OPL2 volume = step 0 (status[44:43]=0 -> gain 0x0c,
//                      75%, the CONF_STR default "100%..25%" first entry).
//   buttons = 0, ps2_key = 0 (the PS/2 handler in emu never fires, so the
//   key_* nets stay 0 exactly as in the extract), joysticks = 0,
//   direct_video = 0, video_rotated = 0, gamma_bus = 0.
module hps_io #(
    parameter CONF_STR = ""
)(
    input  wire        clk_sys,
    inout  wire [48:0] HPS_BUS,
    output wire [1:0]  buttons,
    output wire [10:0] ps2_key,
    output wire [63:0] status,
    input  wire        status_menumask,
    output wire        forced_scandoubler,
    output wire [21:0] gamma_bus,
    input  wire        new_vmode,
    output wire        direct_video,
    output wire        video_rotated,
    output wire        ioctl_download,
    output wire        ioctl_upload,
    output wire        ioctl_wr,
    output wire [26:0] ioctl_addr,
    output wire [15:0] ioctl_dout,
    input  wire [15:0] ioctl_din,
    output wire [15:0] ioctl_index,
    input  wire        ioctl_wait,
    output wire [15:0] joystick_0,
    output wire [15:0] joystick_1
);
    assign buttons           = 2'b0;
    assign ps2_key           = 11'b0;
    assign status            = 64'b0;
    assign forced_scandoubler = 1'b0;
    assign gamma_bus         = 22'b0;
    assign direct_video      = 1'b0;
    assign video_rotated     = 1'b0;
    assign ioctl_upload      = 1'b0;
    assign joystick_0        = 16'b0;
    assign joystick_1        = 16'b0;

    wire pump_done;
    ioctl_pump pump(
        .clk            ( clk_sys        ),
        .ioctl_download ( ioctl_download ),
        .ioctl_wr       ( ioctl_wr       ),
        .ioctl_addr     ( ioctl_addr     ),
        .ioctl_dout     ( ioctl_dout     ),
        .ioctl_index    ( ioctl_index    ),
        .done           ( pump_done      )
    );
endmodule
