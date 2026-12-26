//============================================================================
// zerowing_stage -- Zero Wing Start Stage / Start Loop
// (Syl, 2026-12-26).
//
// Program facts (disassembly of Syl's zerowing.rom and
// zerowing1.rom, 2026-12-26; both sets share the engine but
// not the RAM layout, so the 1P alternative carries MOD bit 3
// to select its addresses, like Same! Same! Same! 1P):
//
//  - The stage counter is unbounded: 0x081ba8 (2P set) /
//    0x0818b8 (1P set, plus the alternating player's copy at
//    0x0818ee). It increments on every stage clear
//    (ROM 0xb848 / 0xaf4e), every stage table masks it with
//    &7, and the rank word (0x081bac / 0x0818bc) is derived
//    at stage init as stage counter + difficulty offset
//    (ROM 0x2e3a). Loop is therefore not a separate variable:
//    Loop L Stage S is simply counter (L-1)*8 + (S-1), and
//    rank, music (table at ROM 0x5fb4, indexed &7), scroll
//    and enemy tables all follow from it exactly as in a
//    played-through game. The checkpoint/scroll word before
//    it (0x081ba6 / 0x0818b6) is cleared by the new-game
//    handler, so a substituted start begins at the stage
//    start, not mid-stage.
//  - New game (2P): the start handler writes the flag/state
//    long at 0x081b6a (flag 0, state 6 or 7 for the joining
//    player, ROM 0x16a6), clears the checkpoint, then copies
//    the never-written debug word 0x081bcc (0) into the stage
//    counter (ROM 0x173c). Substituting that one write is
//    the whole feature. The 1P handler writes state 5 at
//    0x08189a, clears both checkpoints, then copies its
//    debug word 0x081912 into both players' stage counters
//    (ROM 0x15ca/0x15d4); both writes are substituted.
//  - Arming: a real start is told apart from the attract
//    demo by the demo flag (bit 7 of the flag byte at
//    0x081b6b / 0x081899, set for the demo, clear for a real
//    game) plus the state write that opens the handler
//    (6/7 on the 2P set, 5 on the 1P set). The demo writes
//    its own checkpoint+stage long (stages 1-4) with the
//    demo flag set, so attract stays original; continue and
//    the second player's join never rewrite the stage
//    counter with 0 (stage clear increments it, data
//    nonzero), so they are untouched. Stage 1 / Loop 1
//    (target 0) never substitutes: the original boot,
//    warning and title are preserved by the top level too,
//    which only auto-starts on a Stage/Loop change.
//============================================================================
module zerowing_stage(
    input  wire        clk,
    input  wire        rst,
    input  wire        en,          // pcb == Zero Wing
    input  wire        is_1p,       // MOD bit 3: 1P set layout
    input  wire [2:0]  stage,       // status[16:14], Stage-1
    input  wire [1:0]  loop_sel,    // status[18:17], Loop-1
    input  wire        cpu_cen,     // clk_10M pulse
    input  wire        ram_wr,      // RAM write, low byte strobe
    input  wire        ram_word_wr, // RAM write, both strobes
    input  wire [22:0] cpu_a,       // word address, cpu_a[23:1]
    input  wire [15:0] cpu_dout,
    output wire        subst,       // replace this RAM write
    output wire [15:0] subst_data,
    output wire        in_game      // real game, demo excluded
);
    // Word addresses (byte address >> 1).
    localparam [22:0] FLAG_2P  = 23'h040db5;  // 0x081b6a
    localparam [22:0] STATE_2P = 23'h040db6;  // 0x081b6c
    localparam [22:0] STAGE_2P = 23'h040dd4;  // 0x081ba8
    localparam [22:0] FLAG_1P  = 23'h040c4c;  // 0x081898
    localparam [22:0] STATE_1P = 23'h040c4d;  // 0x08189a
    localparam [22:0] STAGE_1P = 23'h040c5c;  // 0x0818b8
    localparam [22:0] STAGE_1P_B = 23'h040c77; // 0x0818ee

    wire [15:0] target = {11'd0, loop_sel, stage};
    wire active = en && (target != 16'd0);

    reg demo;
    reg [15:0] state;
    reg arm;

    wire flag_wr  = cpu_cen && ram_wr &&
                    (cpu_a == (is_1p ? FLAG_1P : FLAG_2P));
    wire state_wr = cpu_cen && ram_word_wr &&
                    (cpu_a == (is_1p ? STATE_1P : STATE_2P));
    wire stage_wr = ram_word_wr && cpu_dout == 16'd0 &&
                    (is_1p ? (cpu_a == STAGE_1P ||
                              cpu_a == STAGE_1P_B)
                           : (cpu_a == STAGE_2P));

    assign subst = active && arm && stage_wr;
    assign subst_data = target;

    // A real game: gameplay/join states with the demo flag
    // clear. The 1P set plays in state 5; the 2P set in 5
    // (both in), 6 and 7 (one player in, join window open).
    assign in_game = en && !demo &&
                     (is_1p ? (state == 16'd5)
                            : (state == 16'd5 || state == 16'd6 ||
                               state == 16'd7));

    always @(posedge clk) begin
        if (rst) begin
            demo  <= 1'b0;
            state <= 16'd0;
            arm   <= 1'b0;
        end else if (en) begin
            if (flag_wr) begin
                // Low byte of the flag word; bit 7 is the
                // demo flag in both sets.
                demo <= cpu_dout[7];
                if (cpu_dout[7])
                    arm <= 1'b0;   // attract: never substitute
            end
            if (state_wr) begin
                state <= cpu_dout;
                if (!demo && ((is_1p && cpu_dout == 16'd5) ||
                              (!is_1p && (cpu_dout == 16'd6 ||
                                          cpu_dout == 16'd7))))
                    arm <= active;
                else if (!(cpu_dout == 16'd5 ||
                           cpu_dout == 16'd6 ||
                           cpu_dout == 16'd7))
                    arm <= 1'b0;
            end
            // The 2P handler writes the stage counter once;
            // disarm so nothing later in the game can match.
            // The 1P handler writes both players' counters
            // back to back, so the arm stays up until the
            // state or demo flag moves on (a stage-counter
            // write of 0 only ever happens in that handler
            // and in the demo, which the demo flag gates).
            if (subst && !is_1p)
                arm <= 1'b0;
        end
    end
endmodule
