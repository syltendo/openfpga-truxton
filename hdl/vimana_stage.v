//============================================================================
// vimana_stage -- Vimana Start Stage / Start Loop
// (Syl, 2026-12-26).
//
// Program facts (disassembly of Syl's vimana.rom and
// vimanaj.rom, 2026-12-26; work RAM at 0x480000, pcb 6;
// both sets share the exact RAM layout and low-ROM
// routines, only the high-ROM handler addresses shift, so
// no MOD variant flag is needed):
//
//  - Six stages in one continuous scroll, looping forever
//    (Shmups Wiki records "stage 6-6"; no established stage
//    names, so the menu shows plain numbers like Out
//    Zone). There is no stage word: progression is the
//    scroll long 0x48033a, and the stage index 0-5 is
//    derived from it at ROM 0x104a against the threshold
//    table at ROM 0x1066 (0x0dc000, 0x1b8000, 0x294000,
//    0x370000, 0x44c000), stored at 0x4803b8. The scroll
//    ends at 0x528000; the ending sequence clears it and
//    increments the loop word 0x4803ba (ROM 0x2174 World /
//    0x2168 Japan), unbounded.
//  - Rank is recomputed every frame (ROM 0x190c8 / Japan
//    0x18ddc) from the loop word and the Difficulty DIP
//    only, and the spawn scripts are keyed by scroll
//    position, so seeding scroll + loop at new game gives
//    exactly the played-through difficulty and spawns.
//    The chosen Difficulty setting is never touched.
//  - Music needs no bypass (unlike Fire Shark): the intro
//    queues 0x1d and sets area bit 0 of 0x480005; after
//    the intro ROM 0xb32 derives the stage from the
//    scroll and, on a newly-set area bit, queues the stop
//    command then stage+1. A seeded stage 2-6 therefore
//    gets its own track automatically, exactly like a
//    played stage crossing; stage 1 keeps the intro
//    track, as stock.
//  - The new-game handler (World ROM 0x15b06 / Japan
//    0x1581a) bulk-clears scroll/stage/loop through (a0)+
//    loops -- there is no absolute zero write to
//    substitute -- then the shared tail (ROM 0x15af0 /
//    0x15804) writes state 0x480006 = 0x000c followed by
//    flag 0x480142 = 0x0000, clearing the attract bit
//    (bit 7 of the flag low byte). The attract demo
//    enters state 0xc with attract set and loads its own
//    demo scroll from a table; continue and the second
//    player's join never write the flag word. So on the
//    flag-zero write with attract previously set and the
//    last state write 0xc -- uniquely the real start --
//    this module seeds the chosen stage's scroll boundary
//    and the loop word through RAM port B, a few cycles
//    later and a frame before the checkpoint snap at
//    ROM 0xf7c reads them. Seeding the boundary value
//    itself is essential: the snap turns it into
//    boundary-0xa000 and derives the parallax/copy longs,
//    exactly as at a checkpoint respawn. Stage 1 / Loop 1
//    never writes: the original boot, warning and title
//    are preserved by the top level too, which only
//    auto-starts on a Stage/Loop change. The boot RAM
//    test writes flag 0 through its clear sweep, but at
//    reset attract = 0 and state = 0, so it cannot arm.
//============================================================================
module vimana_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Vimana
    input  wire [2:0]  stage,       // status[16:14], Stage-1 (0-5)
    input  wire [1:0]  loop_sel,    // status[18:17], Loop-1
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        b_req,       // RAM port-B write request
    output wire [13:0] b_addr,      // RAM word offset
    output wire [15:0] b_data,
    input  wire        b_ack,       // port-B write taken
    output wire        in_game      // real game, demo excluded
);
    // Word addresses (byte address >> 1).
    localparam [22:0] FLAG  = 23'h2400a1;  // 0x480142
    localparam [22:0] STATE = 23'h240003;  // 0x480006

    wire [2:0] stage_idx = (stage > 3'd5) ? 3'd5 : stage;
    wire active = en && (stage_idx != 3'd0 || loop_sel != 2'd0);

    // Stage-start scroll boundaries, ROM table 0x1066.
    reg [31:0] scroll;
    always @* begin
        case (stage_idx)
            3'd0:    scroll = 32'h00000000;
            3'd1:    scroll = 32'h000dc000;
            3'd2:    scroll = 32'h001b8000;
            3'd3:    scroll = 32'h00294000;
            3'd4:    scroll = 32'h00370000;
            default: scroll = 32'h0044c000;
        endcase
    end

    reg        attract;
    reg [15:0] state;
    reg        started;
    reg [1:0]  seq;   // port-B sequencer, 0 = idle

    wire flag_wr  = cpu_cen && ram_word_wr && (cpu_a == FLAG);
    wire state_wr = cpu_cen && ram_word_wr && (cpu_a == STATE);
    // Uniquely the real-start handler tail (see header).
    wire start_wr = flag_wr && attract && state == 16'h000c &&
                    cpu_dout == 16'h0000;

    // Port-B sequence: scroll high, scroll low, loop.
    assign b_req  = (seq != 2'd0);
    assign b_addr = (seq == 2'd1) ? 14'h019d :  // 0x48033a
                    (seq == 2'd2) ? 14'h019e :  // 0x48033c
                                    14'h01dd;   // 0x4803ba
    assign b_data = (seq == 2'd1) ? scroll[31:16] :
                    (seq == 2'd2) ? scroll[15:0] :
                                    {14'd0, loop_sel};

    // A real game runs from the start-handler flag write
    // until attract is set again (title/demo/game over).
    // Plain !attract would report in-game at boot (the
    // register resets to 0) and state 0xc is cleared and
    // reused during play, hence the latch.
    assign in_game = en && started;

    always @(posedge clk) begin
        if (rst) begin
            attract <= 1'b0;
            state   <= 16'd0;
            started <= 1'b0;
            seq     <= 2'd0;
        end else if (en) begin
            if (flag_wr) begin
                attract <= cpu_dout[7];
                if (start_wr)
                    started <= 1'b1;
                else if (cpu_dout[7])
                    started <= 1'b0;
            end
            if (state_wr)
                state <= cpu_dout;
            if (active && start_wr)
                seq <= 2'd1;
            else if (seq != 2'd0 && b_ack)
                seq <= (seq == 2'd3) ? 2'd0 : seq + 2'd1;
        end
    end
endmodule
