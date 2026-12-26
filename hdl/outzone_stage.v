//============================================================================
// outzone_stage -- Out Zone Start Stage / Start Loop
// (Syl, 2026-12-26).
//
// Program facts (disassembly of Syl's outzone.rom,
// 2026-12-26; work RAM at 0x240000, pcb 2):
//
//  - Seven stages, separate loop word: checkpoint
//    0x240c00, stage 0x240c02 (0-6; the stage-clear
//    sequence increments it at ROM 0x1f14, and at 7 the
//    ending at ROM 0x2150 clears it and increments the
//    loop word 0x240c04, unbounded). Rank 0x240bf4 is
//    recomputed by the program at stage init (ROM 0x2a2c:
//    loop*0x6d plus the stage-length table at ROM 0x2698
//    for the stages before the current one plus checkpoint,
//    >>3, plus the Difficulty base 0x240bf6, capped at
//    0x3f), and the stage music word 0x240b84 is set from
//    the stage table at ROM 0x4026 (6,8,9,7,4,5,10) by
//    ROM 0x4014 at every stage transition, so seeding
//    checkpoint/stage/loop/music at new game gives exactly
//    the played-through difficulty and music. The chosen
//    Difficulty DIP is never touched.
//  - Unlike Zero Wing/Hellfire there is no debug word to
//    substitute: a new game relies on the title-entry bulk
//    clear (ROM 0xe26 -> 0x960, clearing 0x240bcc..) having
//    zeroed checkpoint/stage/loop. The start handler
//    (ROM 0xea6, from the title state 4) writes the state
//    word 0x240bca (7 for a player-1 start, 5 for a
//    player-2 start) and the players-in word; the state-5
//    init (ROM 0xf32) then writes the intro music word
//    2 at 0x240b84 (ROM 0xf4a, real branch only) and
//    spawns the game task, whose first run is the stage
//    init (ROM 0x29aa). So on the start handler's state
//    write (5 or 7, previous state 4, demo flag clear)
//    this module writes checkpoint 0, stage, loop and
//    the stage's music word through RAM port B, a few
//    cycles later and a frame before the stage init reads
//    them; the state-5 intro-music write of 2 is
//    substituted with the stage music word so a player-2
//    start does not overwrite it. Stage 1 / Loop 1 never
//    substitutes or writes: the original boot, warning
//    and title are preserved by the top level too, which
//    only auto-starts on a Stage/Loop change.
//  - Arming: a real start is told apart from the attract
//    demo by the demo flag (bit 7 of the flag byte at
//    0x240bc9, set by the attract setup move.l #$800000
//    at ROM 0x6b8, clear for a real game) plus the state
//    transition out of the title (4 -> 5/7). The demo
//    enters state 5 from state 3 with the demo flag set
//    and writes its own checkpoint+stage long from a
//    table (ROM 0xf9c), so attract stays original;
//    continue and the second player's join run in states
//    6-9 and never write the state word from the title,
//    so they keep the current stage untouched.
//============================================================================
module outzone_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Out Zone
    input  wire [2:0]  stage,       // status[16:14], Stage-1 (0-6)
    input  wire [1:0]  loop_sel,    // status[18:17], Loop-1
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_wr,      // RAM write, low byte strobe
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output wire        b_req,       // RAM port-B write request
    output wire [13:0] b_addr,      // RAM word offset
    output wire [15:0] b_data,
    input  wire        b_ack,       // port-B write taken
    output wire        in_game      // real game, demo excluded
);
    // Word addresses (byte address >> 1).
    localparam [22:0] FLAG  = 23'h1205e4;  // 0x240bc8
    localparam [22:0] STATE = 23'h1205e5;  // 0x240bca
    localparam [22:0] MUSIC = 23'h1205c2;  // 0x240b84

    wire active = en && (stage != 3'd0 || loop_sel != 2'd0);

    // Stage music words, ROM table 0x4026.
    wire [15:0] music = (stage == 3'd0) ? 16'd6 :
                        (stage == 3'd1) ? 16'd8 :
                        (stage == 3'd2) ? 16'd9 :
                        (stage == 3'd3) ? 16'd7 :
                        (stage == 3'd4) ? 16'd4 :
                        (stage == 3'd5) ? 16'd5 : 16'd10;

    reg demo;
    reg [15:0] state;
    reg [2:0] seq;   // port-B sequencer, 0 = idle

    wire flag_wr  = cpu_cen && ram_wr && (cpu_a == FLAG);
    wire state_wr = cpu_cen && ram_word_wr && (cpu_a == STATE);
    wire start_wr = state_wr && !demo && state == 16'd4 &&
                    (cpu_dout == 16'd5 || cpu_dout == 16'd7);
    wire music_wr = ram_word_wr && cpu_dout == 16'd2 &&
                    (cpu_a == MUSIC);

    // The state-5 init's intro music word becomes the
    // chosen stage's music word (see header). Gated on
    // state 5 itself: the boot RAM test (ROM 0x13944)
    // writes marching patterns including 2 through the
    // music word and reads them back, so an unarmed
    // substitution would fail the test and halt the boot
    // whenever a Stage/Loop is chosen; the pattern sweep
    // never writes state 5 (powers of two, then clear),
    // and the demo's state 5 has the demo flag set.
    assign subst = active && !demo && state == 16'd5 &&
                   music_wr;
    assign subst_data = music;

    // Port-B sequence: checkpoint, stage, loop, music.
    assign b_req  = (seq != 3'd0);
    assign b_addr = (seq == 3'd1) ? 14'h0600 :  // 0x240c00
                    (seq == 3'd2) ? 14'h0601 :  // 0x240c02
                    (seq == 3'd3) ? 14'h0602 :  // 0x240c04
                                    14'h05c2;   // 0x240b84
    assign b_data = (seq == 3'd1) ? 16'd0 :
                    (seq == 3'd2) ? {13'd0, stage} :
                    (seq == 3'd3) ? {14'd0, loop_sel} : music;

    // A real game: init/join/gameplay states with the demo
    // flag clear (5 player-2 init, 6/7 join window, 8/9
    // gameplay and continue countdown).
    assign in_game = en && !demo &&
                     (state == 16'd5 || state == 16'd6 ||
                      state == 16'd7 || state == 16'd8 ||
                      state == 16'd9);

    always @(posedge clk) begin
        if (rst) begin
            demo  <= 1'b0;
            state <= 16'd0;
            seq   <= 3'd0;
        end else if (en) begin
            if (flag_wr)
                // Low byte of the flag word; bit 7 is the
                // demo flag.
                demo <= cpu_dout[7];
            if (state_wr)
                state <= cpu_dout;
            if (active && start_wr)
                seq <= 3'd1;
            else if (seq != 3'd0 && b_ack)
                seq <= (seq == 3'd4) ? 3'd0 : seq + 3'd1;
        end
    end
endmodule
