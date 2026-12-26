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
// Timing, corrected 2026-12-25 (Syl: Stage 2, untouched
// 20 s, crash -- regression once the trigger latch below let
// the sequence actually fire). The frame numbers quoted
// above are bench frames, counted from the first vbl after
// download, which only starts once the CRTC is programmed
// ~118 frame periods into boot. On a warm reboot the CRTC
// is already programmed, vbl ticks from reset release, and
// the warning poll is ~185 frame periods after reset
// release (224.75M clk_sys cycles at 1.215M cycles/frame in
// the bench logs), not ~68. Holding Down for 72, then 120
// frames therefore released it ~65 frames before the poll:
// the warning ran in full, the frame-126 coin landed during
// the RAM test, and Start pulses sprayed through the
// warning, title and attract demo, with coin repeats at
// 486/846, until the frame-960 give-up 16.7 s later --
// inputs injected into the demo/running game long after
// the stage change, which is the crash Syl hit untouched.
// Now Down is held 240 frames (poll at ~185, ~55 frames of
// margin, released before coin/start), Coin A pulses at
// 246 (title state is up ~211, scheduler ~185 + 26) with
// one repeat at 426, and Start 1P pulses every 30 frames
// from 256. The give-up is frame 600: if the warning is
// somehow still missed, the sequence stops and leaves the
// original warning/title for a manual coin/start instead
// of spraying inputs into the attract demo or a running
// game for 16 s. in_game ends the sequence from frame 200
// (past the RAM test, whose marching patterns write the
// state/flag words the snoop watches; a real start cannot
// happen before the title at ~211 anyway).
//
// Scope guards: only a Stage/Loop change triggers it (cold
// boot and DIP-change reboots keep the original warning and
// title), only on Truxton (pcb_en), and never inject while
// the Service Mode or DIP Display DIP is on (en) -- coin/
// start/down injection must not navigate the service menu.
// Second hardware failure (Syl, 2026-12-25, d2f2304): still
// warning and title, no bypass at all, although the reboot
// itself fired. That reboot comes from truxton_reset, whose
// trigger has no DIP gate; this module's trigger was a
// one-cycle edge gated by en with prev updated
// unconditionally, and its cancel on !en was instantaneous
// and outranked the reset restart. A transient en drop at
// the change instant or on PocketOS's menu-exit interact
// rewrites therefore killed the sequence silently, in a way
// the idealized unit test never stimulated. Now the change
// is latched on pcb_en alone, en is evaluated at sequence
// start, injection is gated by en immediately, but
// cancellation needs en low for 60 frames after menu close,
// reset restart outranks it, and in_game only ends the
// sequence once the RAM test has passed (frame 200).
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
    input  wire        pcb_en,     // pcb == Truxton
    input  wire        en,         // no Service/DIP Display DIP on
    input  wire [5:0]  stage_loop, // {stage bit 3, status[18:14]}
    input  wire        frame_tick, // vbl rising edge
    input  wire        osd_shown,  // Pocket menu open: wait/freeze
    input  wire        in_game,    // real game running (not demo)
    output wire [15:0] inject      // joy0 mask to OR in
);
    localparam IDLE = 2'd0, WAIT_RST = 2'd1, RUN = 2'd2;
    reg [1:0] state = IDLE;
    reg [5:0] prev  = 6'd0;
    reg [9:0] count = 10'd0;  // frames since sequence start
    reg [4:0] phase = 5'd0;   // count mod 30, for Start pulses
    reg [5:0] en_bad = 6'd0;  // frames en low after menu close

    wire stage_changed = pcb_en & (stage_loop != prev);

    always @(posedge clk) begin
        prev <= stage_loop;
        case (state)
            IDLE: begin
                if (stage_changed) begin
                    state  <= WAIT_RST;
                    en_bad <= 6'd0;
                end
            end
            WAIT_RST: begin
                if (stage_changed) begin
                    en_bad <= 6'd0;     // changed again: re-arm
                end else if (!rst && !osd_shown && en) begin
                    state  <= RUN;
                    count  <= 10'd0;
                    phase  <= 5'd0;
                    en_bad <= 6'd0;
                end else if (frame_tick && !osd_shown && !en) begin
                    // Service/DIP Display really on: cancel only
                    // after a sustained 60 frames, so a menu-exit
                    // interact rewrite transient cannot kill it.
                    if (en_bad >= 6'd59)
                        state <= IDLE;
                    else
                        en_bad <= en_bad + 6'd1;
                end else if (en)
                    en_bad <= 6'd0;
            end
            RUN: begin
                if (rst || stage_changed) begin
                    state  <= WAIT_RST;  // reset again: restart
                    en_bad <= 6'd0;
                end else if (in_game && count >= 10'd200)
                    state <= IDLE;      // game started: done
                else if (frame_tick && !osd_shown) begin
                    if (!en && en_bad >= 6'd59)
                        state <= IDLE;  // Service/DIP sustained
                    else if (count >= 10'd600)
                        state <= IDLE;  // give up, leave attract
                    else begin
                        count  <= count + 10'd1;
                        phase  <= (phase == 5'd29) ? 5'd0 :
                                  phase + 5'd1;
                        en_bad <= en ? 6'd0 : en_bad + 6'd1;
                    end
                end
            end
            default: state <= IDLE;
        endcase
    end

    // Injection stops the instant en drops (no service-menu
    // navigation); only the cancellation waits out the grace.
    wire running = (state == RUN) && !osd_shown && en;
    wire down  = running && (count < 10'd240);
    wire coin  = running &&
        ((count >= 10'd246 && count < 10'd251) ||
         (count >= 10'd426 && count < 10'd431));
    // Start pulses every 30 frames from 256 (256 mod 30 = 16,
    // so phase 16-20), tracked by the phase counter above --
    // no divider in the frame path.
    wire start = running && (count >= 10'd256) &&
                 (phase >= 5'd16) && (phase < 5'd21);

    assign inject = {5'b0, coin, 1'b0, start, 5'b0, down, 2'b0};
    // joy0 layout: bit 10 Coin A, bit 8 Start 1P, bit 2 Down.
endmodule
