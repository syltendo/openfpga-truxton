// truxton_reset -- stretched game reset for Toaplan V1.
//
// jtframe_pocket_cfg pulses dipsw_rst for a single clk_rom cycle on
// a DIP-word change, and jtframe_pocket_base pipelines it into a
// rst_req pulse of about two clk_sys cycles. That is shorter than
// the gap between clk_10M enable pulses, and the fx68k samples its
// extReset on that enable (used as its clock), while other blocks
// sample reset on clk_sys or on the clk_7M enable. A two-cycle
// pulse can therefore reset part of the machine and be missed by
// the CPU entirely: hardware 2026-12-25, changing Lives with
// Start Stage 2 selected crashed the game instead of rebooting,
// while a Difficulty change happened to land on a CPU enable and
// rebooted cleanly. Stretching every reset request to 8192
// clk_sys cycles (~117 us at 70 MHz, over a thousand CPU enables)
// makes the reset atomic for every clock domain in the core.
//
// Start Stage / Start Loop (status bits 18:14, Truxton only) also
// trigger the stretched reset: they live on free status bits, so
// PocketOS itself never resets on them, and changing Stage alone
// appeared to do nothing (Syl, 2026-12-25). Now changing Stage or
// Loop reboots the game exactly like a DIP change, and the chosen
// stage applies at the next game start. Turbo Shot (bit 13) and
// Rotate screen (bit 2) are outside the watched field, so toggling
// them still does not reset. The watched field defaults to 0 at
// launch (non-persistent lists), matching prev's power-on value,
// so the initial status write does not trigger; other games leak
// ones into the uncovered bits but stage_en gates them out.
module truxton_reset(
    input  wire       clk,
    input  wire       req,        // adapter reset (host/DIP/ioctl)
    input  wire [5:0] stage_loop, // {stage bit 3, status[18:14]}
    input  wire       stage_en,   // pcb == Truxton
    output wire       reset
);
    reg [12:0] count = 13'd0;
    reg [5:0]  prev  = 6'd0;

    wire trigger = req | (stage_en & (stage_loop != prev));

    always @(posedge clk) begin
        prev <= stage_loop;
        if (trigger)
            count <= 13'd8191;
        else if (count != 13'd0)
            count <= count - 13'd1;
    end

    assign reset = trigger | (count != 13'd0);
endmodule
