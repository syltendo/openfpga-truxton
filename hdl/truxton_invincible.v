//============================================================================
// truxton_invincible -- Truxton Invincibility setting (Syl, 2026-12-25).
//
// Truxton has no dedicated invulnerability DIP: DSWB bit 6 is DIP
// Display (in-game pause / frozen DIP screen at boot). The game's
// no-death debug is the Test Mode switch (DSWA bit 2, the Service
// Mode menu entry) toggled *in game* (upstream va7deo README:
// "Toggle the Test Mode dipswitch to on in-game for No Death").
// Asserting that bit at boot enters the service menu instead, so
// this gate only forces it once the program is in the in-game
// state (state word 0x081cfe == 5, the same word the Start Stage
// substitution watches). The setting rides free status bit 20,
// persistent, Off by default, so toggling it in the Pocket menu
// does not reboot the game: turn it on mid-game and it applies
// immediately, leave it on and it applies from the next game
// start, never at boot. DIP Display (DSWB bit 6) is untouched.
//============================================================================
module truxton_invincible(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,        // pcb == Truxton
    input  wire        setting,   // status bit 20, persistent
    input  wire        state_wr,  // CPU word write to 0x081cfe
    input  wire [15:0] state_data,
    output wire        force_service // OR into DSWA bit 2
);
    reg in_game;
    always @(posedge clk) begin
        if (rst)
            in_game <= 1'b0;
        else if (state_wr)
            in_game <= (state_data == 16'd5);
    end
    assign force_service = en & setting & in_game;
endmodule
