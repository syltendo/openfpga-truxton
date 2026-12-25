//============================================================================
// truxton_autostart -- Start Stage / Loop change goes straight
// into the game (Syl, 2026-12-25).
//
// Changing Start Stage or Start Loop reboots Truxton
// (truxton_reset), which meant sitting through the timed boot
// warning (~640 frames), the title screen, then coin+start by
// hand before the chosen stage even began. Syl asked for a
// bypass. The program itself provides one: the warning wait
// loops poll the P1/P2 input mirrors (ROM 0x4f24) and any
// pressed input skips the warning -- holding P1 Down through
// boot is how the simulation bench reaches the scheduler at
// frame ~71. So on a Stage/Loop change this FSM, once the
// stretched reset releases, injects into joy0:
//   frames   0-71   P1 Down held (skips the warning)
//   frames  78-82   Coin A pulse
//   frames  88-92   Start 1P pulse, repeated every 30 frames
//                   (the first pulse can land before the title
//                   state is ready to accept it, as in the
//                   bench where game start came on the second)
// until in_game_real (state 5, not the demo --
// truxton_invincible) reports a real game running, then it
// stops and never injects again. If no game has started by
// frame 210 it retries the coin/start part once (a coin pulse
// eaten by the boot sequence), then gives up and leaves the
// title/attract alone rather than injecting forever.
//
// Scope guards: only a Stage/Loop change triggers it (cold
// boot and DIP-change reboots keep the original warning and
// title), only on Truxton, and never while the Service Mode
// or DIP Display DIP is on (en, from the top level) -- coin/
// start/down injection must not navigate the service menu.
// While the Pocket menu is open (osd_shown) the frame counter
// freezes and nothing is injected, so changing Stage in the
// menu and closing it later still works. A DIP-change reset
// during the sequence cancels it. The injected mask ORs over
// the player's own joy0, so manual coin/start still work and
// simply end the sequence early via in_game_real. It starts a
// 1P game; a second player joins in game as usual.
//============================================================================
module truxton_autostart(
    input  wire        clk,
    input  wire        rst,        // game_reset (stretched)
    input  wire        en,         // Truxton, no Service/DIP Display
    input  wire [4:0]  stage_loop, // status[18:14]
    input  wire        frame_tick, // vbl rising edge
    input  wire        osd_shown,  // Pocket menu open: freeze
    input  wire        in_game,    // real game running (not demo)
    output wire [15:0] inject      // joy0 mask to OR in
);
    localparam IDLE = 2'd0, WAIT_RST = 2'd1, RUN = 2'd2;
    reg [1:0] state = IDLE;
    reg [4:0] prev  = 5'd0;
    reg [8:0] count = 9'd0;   // frames since reset release
    reg       retry = 1'b0;

    wire stage_changed = en & (stage_loop != prev);

    always @(posedge clk) begin
        prev <= stage_loop;
        case (state)
            IDLE: begin
                if (stage_changed) begin
                    state <= WAIT_RST;
                    retry <= 1'b0;
                end
            end
            WAIT_RST: begin
                if (!en)
                    state <= IDLE;
                else if (!rst) begin
                    state <= RUN;
                    count <= 9'd0;
                end
            end
            RUN: begin
                if (!en || rst)
                    state <= IDLE;      // DIP reset / service: cancel
                else if (in_game)
                    state <= IDLE;      // game started: done
                else if (frame_tick && !osd_shown) begin
                    if (count >= 9'd210) begin
                        if (!retry) begin
                            retry <= 1'b1;
                            count <= 9'd72;  // re-coin, skip Down
                        end else
                            state <= IDLE;   // give up, leave title
                    end else
                        count <= count + 9'd1;
                end
            end
            default: state <= IDLE;
        endcase
    end

    wire running = (state == RUN) && !osd_shown;
    wire down  = running && (count < 9'd72);
    wire coin  = running && (count >= 9'd78) && (count < 9'd83);
    // Start pulses at 88, 118, 148, 178 (5 frames each).
    wire start = running &&
        ((count >= 9'd88  && count < 9'd93)  ||
         (count >= 9'd118 && count < 9'd123) ||
         (count >= 9'd148 && count < 9'd153) ||
         (count >= 9'd178 && count < 9'd183));

    assign inject = {5'b0, coin, 1'b0, start, 5'b0, down, 2'b0};
    // joy0 layout: bit 10 Coin A, bit 8 Start 1P, bit 2 Down.
endmodule
