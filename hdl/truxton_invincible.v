//============================================================================
// truxton_invincible -- Truxton Invincibility setting (Syl, 2026-12-25).
//
// Truxton has no dedicated invulnerability DIP: DSWB bit 6 is DIP
// Display (in-game pause / frozen DIP screen at boot). The game's
// no-death debug is the Test Mode switch (DSWA bit 2, the Service
// Mode menu entry) toggled *in game* (upstream va7deo README:
// "Toggle the Test Mode dipswitch to on in-game for No Death").
// Asserting that bit at boot enters the service menu instead, so
// this gate only forces it once the program is in a real game.
//
// "In game" needs two snooped words, not one (hardware bug,
// Syl 2026-12-25: idle attract eventually fell into the service
// menu with Invincibility left on). The state word 0x081cfe == 5
// covers BOTH a real game and the attract demo gameplay, so
// forcing Test Mode on state 5 alone also forced it through the
// demo, and the attract re-init check (ROM 0x09f4, btst #2 on the
// DSWA mirror) then entered the service menu. The flag word
// 0x081cfc separates them: bit 7 of its low byte (0x081cfd) is
// the demo flag -- attract init writes 0x0080/0x00a0 there, a
// real game start (ROM 0x0f9c) writes 0x0002. So the force is
// state 5 AND demo flag clear. The same in_game_real output
// tells the top level a real game is running (truxton_autostart
// stops injecting coin/start then).
//
// The setting rides free status bit 20, persistent, Off by
// default, so toggling it in the Pocket menu does not reboot
// the game: turn it on mid-game and it applies immediately,
// leave it on and it applies from the next game start, never
// at boot and never in the demo. DIP Display (DSWB bit 6) is
// untouched.
//============================================================================
module truxton_invincible(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,        // pcb == Truxton
    input  wire        setting,   // status bit 20, persistent
    input  wire        state_wr,  // CPU word write to 0x081cfe
    input  wire [15:0] state_data,
    input  wire        flag_wr,   // CPU write to flag low byte 0x081cfd
    input  wire [7:0]  flag_data,
    output wire        force_service, // OR into DSWA bit 2
    output wire        in_game_real   // state 5 and not the demo
);
    reg in_game;
    reg demo;
    always @(posedge clk) begin
        if (rst) begin
            in_game <= 1'b0;
            demo    <= 1'b0;
        end else begin
            if (state_wr)
                in_game <= (state_data == 16'd5);
            if (flag_wr)
                demo <= flag_data[7];
        end
    end
    assign in_game_real  = en & in_game & ~demo;
    assign force_service = setting & in_game_real;
endmodule
