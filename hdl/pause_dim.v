// pause_dim -- RGB scaling for the two pauses (Syl, 2026-12-26).
//
// Pocket menu open: plain black, the standing rule for every
// core Syl develops (the 25% prototype of 2026-12-25 read as
// black under the PocketOS overlay anyway, so black it is,
// explicitly). Button pause (R): the frozen game stays
// visible at 75% brightness, exact 3/4 per 8-bit channel with
// no hue shift, like Gradius and Salamander the same day --
// there is no OS overlay in button pause, so the slight dim
// is genuinely visible and marks the pause. Menu wins over
// button pause. Combinational only: video timing, rotation
// and the scaler path are untouched, so vertical games stay
// upright (or in TATE) while paused.
module pause_dim(
    input  wire        menu,   // Pocket menu open: black
    input  wire        dim75,  // button pause: 75% brightness
    input  wire [23:0] rgb_in,
    output wire [23:0] rgb_out
);
    function [7:0] three_quarter(input [7:0] v);
        reg [9:0] t;
        begin
            t = {2'b00, v} * 10'd3;
            three_quarter = t[9:2];
        end
    endfunction

    assign rgb_out = menu  ? 24'd0 :
                     dim75 ? {three_quarter(rgb_in[23:16]),
                              three_quarter(rgb_in[15:8]),
                              three_quarter(rgb_in[7:0])}
                           : rgb_in;
endmodule
