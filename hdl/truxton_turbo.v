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

Turbo Shot joystick gate (Syl, 2026-12-25).

One instance per player. The pulse train above is applied to
joystick bit 4 (Shot, button B) and to nothing else: bit 5
(Bomb, Shot Direction in Hellfire, Shield in Zero Wing),
directions, Coin and Start pass through bit-identical whether
Turbo Shot is on or off, so holding the second button can
never be pulsed by the turbo. Syl reported the turbo seemed
to concern both action buttons; the top level already gated
bit 4 only, and this module locks that in by construction,
with sim/tb_turbo_gate.v proving bit 5 steady while bit 4
pulses. Any repeat seen while holding Bomb / Direction /
Shield with Turbo Shot Off is the arcade game's own
hold behaviour, not this gate.

en is the per-player enable: status bit 13, already ANDed
with the Fire Shark smart suspension (red weapon) by the
caller. osd_shown pauses the pulse train while the Pocket
menu is open, as before.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module truxton_turbo_gate(
    input  wire        clk,
    input  wire        rst,
    input  wire        frame_tick,
    input  wire        en,
    input  wire        osd_shown,
    input  wire [15:0] joy_in,
    output wire [15:0] joy_out
);

wire active;
truxton_turbo u_turbo(
    .clk        ( clk        ),
    .rst        ( rst        ),
    .frame_tick ( frame_tick ),
    .held       ( en & joy_in[4] & ~osd_shown ),
    .active     ( active     )
);

// Shot (bit 4) is the only bit the turbo may touch.
assign joy_out = en ? { joy_in[15:5], joy_in[4] & active,
                        joy_in[3:0] } : joy_in;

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

/*

Truxton blue-weapon detector for smart Turbo Shot
(Syl, 2026-12-25).

Truxton's blue weapon (value 0x10) is the homing weapon: the
player update (ROM 0x5b34) sets the spawn-request flag every
frame Shot is held while it is active, and the dispatch
(ROM 0x5f4e, table 0x5f72) routes active+4 = 0x14 to the
cleanup at 0x64b6, which destroys all live homing objects.
A one-frame-in-five turbo pulse therefore repeatedly
destroys and respawns it -- Syl's hardware report -- so,
like Fire Shark's red flamethrower, the top level suspends
the pulse train (Shot passes through held steady) while
blue is equipped, and resumes it for the other weapons
(values 0 and 8, whose spawn timer makes each turbo pulse
fire a salvo, harmless).

Program facts (disassembly of Syl's truxton.rom, 2026-12-25):
 - Single player object at 0x081820 (Truxton is alternating
   2P; both players use it on their turn, and the respawn
   template at ROM 0x5e20 resets the weapon to 0 each life,
   so no per-player weapon state exists to track). Pending
   weapon at +0x20 (0x081840), active weapon at +0x22
   (0x081842), same offsets and 0/8/0x10 encoding as Fire
   Shark, different colour assignment: bit 4 of the active
   word's low byte is exactly "blue weapon active".
 - Pickup (ROM 0x6a3c table): blue writes pending only, the
   delayed switch at 0x611c moves pending to active once no
   live shots remain, so snooping the active word keeps
   turbo running until blue is really firing. Picking up
   red/green while blue is active switches active
   immediately and cleans up the homing objects.
 - All writes to the active word are word writes or the
   second cycle of the template long write, every one
   strobing LDS with the value in the low byte. The boot
   RAM test also writes here; the respawn template rewrites
   it before gameplay, so a stale flag can only suspend
   turbo on the title screen.
 - No vblank latch: unlike Fire Shark's structs, this word
   never exchanges owners mid-frame.

This file license is GNU GPLv3.
You can read the whole license file at http://www.gnu.org/licenses/

*/

`default_nettype none

module truxton_blue(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,        // pcb == Truxton
    input  wire        cpu_cen,   // clk_10M enable, write sample
    input  wire        ram_wr,    // ram_cs & !cpu_rw & !cpu_lds_n
    input  wire [23:1] cpu_a,     // word address
    input  wire [7:0]  cpu_dout,  // low byte
    output reg         blue
);

// Active-weapon word address (byte addr 0x081842 >> 1).
localparam [23:1] ADDR_ACTIVE = 23'h040c21;

always @(posedge clk) begin
    if( rst )
        blue <= 1'b0;
    else if( en & cpu_cen & ram_wr & (cpu_a == ADDR_ACTIVE) )
        blue <= cpu_dout[4];
end

endmodule

`default_nettype wire
