// pause_dim -- dimmed frozen-game preview behind Pocket menu.
//
// Syl prototype, 2026-12-25: instead of gating RGB to plain black
// while the Pocket menu is open, keep the paused game image visible
// at 25% brightness (each 8-bit channel shifted right by two).
// Pause and audio muting stay in truxton_top; this module only
// scales RGB combinationally, so video timing is untouched.
module pause_dim(
    input  wire        dim,
    input  wire [23:0] rgb_in,
    output wire [23:0] rgb_out
);
    assign rgb_out = dim ? {2'b00, rgb_in[23:18],
                            2'b00, rgb_in[15:10],
                            2'b00, rgb_in[7:2]}
                         : rgb_in;
endmodule
