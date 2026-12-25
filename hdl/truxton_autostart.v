//============================================================================
// truxton_autostart -- Start Stage / Loop change goes straight
// into the game (Syl, 2026-12-25).
//
// Changing Start Stage or Start Loop reboots Truxton
// (truxton_reset), which meant sitting through the timed boot
// warning, the title screen, then coin+start by hand before
// the chosen stage even began. Syl asked for a bypass. The
// program itself provides one: the warning wait loops poll
// the P1/P2 input mirrors (ROM 0x4e9a btst #2 on 0x81b79,
// taken after the RAM test at ~frame 68) and a pressed input
// skips the warning -- holding P1 Down through boot is how
// the simulation bench reaches the scheduler at frame ~71.
//
// First hardware version held Down for 72 frames from reset
// release, then coin/start, giving up by frame ~348. Syl
// still got the warning and title (2026-12-25): the margin
// between the RAM test ending (~frame 68) and Down release
// (frame 72) is only a few frames, and on hardware the reset
// releases while the Pocket menu is still open with the CPUs
// paused, so the frame alignment against the boot sequence
// is not the bench's. This version is deliberately generous:
//   frames   0-119  P1 Down held (warning skip, ~50 frames
//                   of margin past the RAM test)
//   frame  126      Coin A pulse (5 frames), repeated at
//                   486 and 846 in case a pulse is eaten
//   frames 136+     Start 1P pulse (5 frames) every 30
//                   frames until a real game is running
//                   (in_game, demo excluded) or frame 960.
// If Down somehow misses the warning poll entirely, the
// warning runs its ~640 frames, the later coin is credited
// through the IRQ mirrors meanwhile, and a Start pulse after
// it lands on the title -- slower, but still no manual
// coin/start. Extra Start pulses during the attract demo
// simply start the game from there.
//
// Scope guards: only a Stage/Loop change triggers it (cold
// boot and DIP-change reboots keep the original warning and
// title), only on Truxton, and never while the Service Mode
// or DIP Display DIP is on (en, from the top level) -- coin/
// start/down injection must not navigate the service menu.
// The sequence proper starts only once the stretched reset
// has released AND the Pocket menu is closed, so the frame
// count is aligned with the CPUs actually resuming. A reset
// during the sequence (PocketOS may reset the core again on
// menu exit after a settings change) restarts the sequence
// instead of cancelling it; en dropping while the menu is
// open only cancels once the menu closes with it still off,
// so toggling Service Mode in the same menu session as the
// Stage change does not lose or wrongly fire the sequence.
// The injected mask ORs over the player's own joy0, so
// manual coin/start still work and simply end the sequence
// early via in_game. It starts a 1P game; a second player
// joins in game as usual.
//============================================================================
module truxton_autostart(
    input  wire        clk,
    input  wire        rst,        // game_reset (stretched)
    input  wire        en,         // Truxton, no Service/DIP Display
    input  wire [4:0]  stage_loop, // status[18:14]
    input  wire        frame_tick, // vbl rising edge
    input  wire        osd_shown,  // Pocket menu open: wait/freeze
    input  wire        in_game,    // real game running (not demo)
    output wire [15:0] inject      // joy0 mask to OR in
);
    localparam IDLE = 2'd0, WAIT_RST = 2'd1, RUN = 2'd2;
    reg [1:0] state = IDLE;
    reg [4:0] prev  = 5'd0;
    reg [9:0] count = 10'd0;  // frames since sequence start
    reg [4:0] phase = 5'd0;   // count mod 30, for Start pulses

    wire stage_changed = en & (stage_loop != prev);

    always @(posedge clk) begin
        prev <= stage_loop;
        case (state)
            IDLE: begin
                if (stage_changed)
                    state <= WAIT_RST;
            end
            WAIT_RST: begin
                if (!en && !osd_shown)
                    state <= IDLE;      // Service/DIP Display on
                else if (!rst && !osd_shown) begin
                    state <= RUN;
                    count <= 10'd0;
                    phase <= 5'd0;
                end
            end
            RUN: begin
                if (!en && !osd_shown)
                    state <= IDLE;
                else if (rst)
                    state <= WAIT_RST;  // reset again: restart
                else if (in_game)
                    state <= IDLE;      // game started: done
                else if (frame_tick && !osd_shown) begin
                    if (count >= 10'd960)
                        state <= IDLE;  // give up, leave attract
                    else begin
                        count <= count + 10'd1;
                        phase <= (phase == 5'd29) ? 5'd0 :
                                 phase + 5'd1;
                    end
                end
            end
            default: state <= IDLE;
        endcase
    end

    wire running = (state == RUN) && !osd_shown;
    wire down  = running && (count < 10'd120);
    wire coin  = running &&
        ((count >= 10'd126 && count < 10'd131) ||
         (count >= 10'd486 && count < 10'd491) ||
         (count >= 10'd846 && count < 10'd851));
    // Start pulses every 30 frames from 136 (136 mod 30 = 16,
    // so phase 16-20), tracked by the phase counter above --
    // no divider in the frame path.
    wire start = running && (count >= 10'd136) &&
                 (phase >= 5'd16) && (phase < 5'd21);

    assign inject = {5'b0, coin, 1'b0, start, 5'b0, down, 2'b0};
    // joy0 layout: bit 10 Coin A, bit 8 Start 1P, bit 2 Down.
endmodule
