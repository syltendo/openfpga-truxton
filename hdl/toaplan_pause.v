//============================================================================
// toaplan_pause -- button pause for every Toaplan V1 game
// (Syl, 2026-12-26), consistent with the Gradius / Salamander
// pause built the same day: press R, the game freezes with the
// image visible at 75% brightness and the audio muted; press R
// again, it resumes cleanly at full brightness. Either pad can
// pause (handheld pad 1, docked pad 2): the top level ORs both
// R levels into btn, so a press on either toggles once.
//
// The Pocket-menu pause is separate and unchanged in spirit:
// osd_shown freezes the CPUs on a plain black background. Here
// it also gates the toggle -- R presses while the menu is open
// are ignored, so menu navigation can never flip the button
// pause underneath, and opening the menu during a button pause
// just layers black over the frozen game; closing it returns
// to the 75% frozen image until R resumes. A reset (settings
// change, ROM load) clears the pause, so a reboot from the
// menu always boots running, never stuck paused. Attract and
// service mode can be paused like a game; nothing in the
// program state is touched, the CPUs simply stop (the same
// pause_request freeze the menu uses, DSP included).
//============================================================================
module toaplan_pause(
    input  wire clk,
    input  wire rst,       // game_reset: clear, ignore presses
    input  wire osd_shown, // Pocket menu open: ignore presses
    input  wire btn,       // R level, either pad
    output reg  paused = 1'b0
);
    reg btn_z = 1'b0;
    always @(posedge clk) begin
        btn_z <= btn;
        if (rst)
            paused <= 1'b0;
        else if (btn & ~btn_z & ~osd_shown)
            paused <= ~paused;
    end
endmodule
