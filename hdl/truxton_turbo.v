/*

Turbo Shot for the Truxton Pocket core (Syl, 2026-12-24).

While held is asserted (Turbo Shot setting On and Shot held),
assert the output for one video frame out of every five. At
Truxton's ~57.6 Hz frame rate that is an ~11.5 Hz pulse train,
the same one-frame-in-five cadence as Syl's Salamander Turbo
Shot+Missile. The first frame tick after the button is pressed
is active for a whole frame, so a press is not delayed by a
free-running divider phase and the pulse is always a full frame
wide for the game to sample. Releasing the button stops the
output immediately.

This module deliberately knows nothing about the individual
buttons: the caller ANDs its output with the held Shot line
only, never Bomb.

Logic follows jtsala_turbo from Syl's Salamander core.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module truxton_turbo(
    input  wire clk,
    input  wire rst,
    input  wire frame_tick,
    input  wire held,
    output wire active
);

reg       pulse_r;
reg       held_z;
reg [2:0] phase;

assign active = held & pulse_r;

always @(posedge clk) begin
    if( rst ) begin
        pulse_r <= 1'b0;
        held_z  <= 1'b0;
        phase   <= 3'd0;
    end else if( frame_tick ) begin
        held_z <= held;
        if( !held ) begin
            pulse_r <= 1'b0;
            phase   <= 3'd0;
        end else if( !held_z ) begin
            // First tick of a press: fire now, then stay quiet for
            // the next four frame ticks.
            pulse_r <= 1'b1;
            phase   <= 3'd1;
        end else begin
            pulse_r <= phase == 3'd0;
            phase   <= phase == 3'd4 ? 3'd0 : phase + 3'd1;
        end
    end
end

endmodule

`default_nettype wire
