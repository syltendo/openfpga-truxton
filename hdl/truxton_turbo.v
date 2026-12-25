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

/*

Fire Shark red-weapon detector for smart Turbo Shot
(Syl, 2026-12-25).

The red weapon is a continuous flamethrower: it needs the Shot
button held steady for about a second to reach full length, so
the one-frame-in-five turbo pulse keeps it at candle length
(Syl, hardware 2026-12-25). The Mega Drive port solves this by
suppressing rapid fire while the flamethrower is equipped; this
module does the same by snooping the program's active-weapon
word in work RAM and letting the top level suspend the pulse
train (Shot passes through held steady) while red is equipped,
per player. Blue and green weapons keep the normal turbo.

Program facts (disassembly of Syl's fireshrk.rom and the five
alternative sets, 2026-12-25):
 - Player structs are 0x60 bytes at 0x0c16c2 (P1) and 0x0c1722
   (P2) in every 2P set; the Same! Same! Same! 1P set shifts
   the single struct to 0x0c12c2 (flagged by MOD bit 3, see
   truxton_adapter.v / pocket/package.py).
 - Struct offset 0x20 is the pending weapon (item pickup
   writes 0 = blue spread, 8 = green beam, 0x10 = red fire),
   offset 0x22 the active dispatch state (weapon, or weapon+4
   while no salvo is being spawned). The shot dispatch at
   ROM 0x3a76 jumps on that word; entries 4/5 (0x10/0x14) are
   the flamethrower spawn/update, so bit 4 of its low byte is
   exactly "red weapon active". Snooping the active word, not
   the pending one, keeps the flame held through the delayed
   weapon switch and resumes turbo only once blue/green is
   really firing.
 - The two structs are swapped in place while player 2 is
   processed (ROM 0x3330), so the raw snooped flags exchange
   owners mid-frame; the outputs are therefore latched on the
   vblank rising edge, when both structs are back at rest.
 - Only the low byte is captured (LDS writes: word and long
   writes, including the struct swap copies, all strobe LDS
   on this word). The boot RAM test also writes here; player
   init rewrites the word before any game starts, and a stale
   flag before that only suspends turbo on the title screen.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module fireshark_red(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,        // pcb == Fire Shark
    input  wire        fs_1p,     // Same! Same! Same! 1P set
    input  wire        cpu_cen,   // clk_10M enable, write sample
    input  wire        ram_wr,    // ram_cs & !cpu_rw & !cpu_lds_n
    input  wire [23:1] cpu_a,     // word address
    input  wire [7:0]  cpu_dout,  // low byte
    input  wire        vbl,
    output reg         red_p1,
    output reg         red_p2
);

// Active-weapon word addresses (byte addr >> 1).
localparam [23:1] ADDR_P1_2P = 23'h060b72;  // 0x0c16e4
localparam [23:1] ADDR_P2_2P = 23'h060ba2;  // 0x0c1744
localparam [23:1] ADDR_P1_1P = 23'h060972;  // 0x0c12e4

reg raw_p1, raw_p2;
reg vbl_z;

wire wr = en & cpu_cen & ram_wr;
wire wr_p1 = wr & (cpu_a == (fs_1p ? ADDR_P1_1P : ADDR_P1_2P));
wire wr_p2 = wr & ~fs_1p & (cpu_a == ADDR_P2_2P);

always @(posedge clk) begin
    if( rst ) begin
        raw_p1 <= 1'b0;
        raw_p2 <= 1'b0;
        red_p1 <= 1'b0;
        red_p2 <= 1'b0;
        vbl_z  <= 1'b0;
    end else begin
        if( wr_p1 ) raw_p1 <= cpu_dout[4];
        if( wr_p2 ) raw_p2 <= cpu_dout[4];
        vbl_z <= vbl;
        if( vbl & ~vbl_z ) begin
            // Structs at rest: publish this frame's owners.
            red_p1 <= raw_p1;
            red_p2 <= raw_p2;
        end
    end
end

endmodule

`default_nettype wire
