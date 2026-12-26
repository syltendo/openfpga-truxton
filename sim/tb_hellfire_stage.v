// Unit test for hellfire_stage: the new-game handler (ROM
// 0x14f0: flag/state long write, checkpoint clear, stage
// copied from the never-written debug word 0, loop clear)
// is replayed at the RAM-write level, plus the attract
// demo's own checkpoint+stage long copy (ROM 0x1686), a
// stage-clear increment, the join/continue copy into the
// player struct (ROM 0xfac), Loop-only and Stage 1 / Loop 1
// (no substitution). The 1P set (Syl, 2026-12-26) replays
// its own handler (ROM 0x17d0: flag/state long 0x00020005,
// both checkpoints cleared, debug word copied into both
// stage words, both loop words cleared), its demo copy
// (ROM 0x19a0) and a stage-clear increment.
// Run: iverilog -o /tmp/tb_hfstage sim/tb_hellfire_stage.v \
//        hdl/hellfire_stage.v && vvp /tmp/tb_hfstage
`timescale 1ns/1ps
module tb_hellfire_stage;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        is_1p = 0;
    reg  [2:0] stage = 0;
    reg  [1:0] loop_sel = 0;
    reg        cpu_cen = 0;
    reg        ram_wr = 0;
    reg        ram_word_wr = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       in_game;
    integer errors = 0;

    hellfire_stage dut(.clk(clk), .rst(rst), .en(en),
                       .is_1p(is_1p),
                       .stage(stage), .loop_sel(loop_sel),
                       .cpu_cen(cpu_cen), .ram_wr(ram_wr),
                       .ram_word_wr(ram_word_wr),
                       .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                       .subst(subst), .subst_data(subst_data),
                       .in_game(in_game));

    always #5 clk = ~clk;

    task wr(input [22:0] addr, input [15:0] data,
            input exp_subst, input [15:0] exp_data,
            input [255:0] what);
        begin
            @(negedge clk);
            cpu_a = addr; cpu_dout = data;
            ram_wr = 1; ram_word_wr = 1; cpu_cen = 1;
            #1;
            if( subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data) ) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%0d expected %b/%0d",
                         what, subst, subst_data, exp_subst, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
            ram_wr = 0; ram_word_wr = 0; cpu_cen = 0;
        end
    endtask

    task check_in_game(input expected, input [255:0] what);
        begin
            #1;
            if( in_game !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game=%b expected %b",
                         what, in_game, expected);
            end
        end
    endtask

    // Word addresses.
    localparam FLAG  = 23'h0212fa, STATE = 23'h0212fb,
               CHK   = 23'h02132b, STAGE = 23'h02132c,
               LOOP  = 23'h02132d,
               P1CHK = 23'h02131d, P1STAGE = 23'h02131e;
    // 1P set word addresses.
    localparam FLAG1  = 23'h021207, STATE1 = 23'h021208,
               CHK1   = 23'h02121e, STAGE1 = 23'h02121f,
               LOOP1  = 23'h021220,
               CHK1B  = 23'h021240, STAGE1B = 23'h021241,
               LOOP1B = 23'h021242;

    initial begin
        @(posedge clk); @(negedge clk); rst = 0;

        // --- Stage 4 / Loop 2, player 1 starts (state 6) ---
        stage = 3; loop_sel = 1;
        wr(FLAG, 16'h0000, 0, 0, "flag clear");
        wr(STATE, 16'd6, 0, 0, "state 6");
        check_in_game(1, "in game state 6");
        wr(CHK, 16'd0, 0, 0, "checkpoint clear");
        wr(STAGE, 16'd0, 1, 16'd3, "stage subst 4");
        wr(LOOP, 16'd0, 1, 16'd1, "loop subst 2");
        // Disarmed: later zero writes pass through.
        wr(STAGE, 16'd0, 0, 0, "disarmed stage");
        wr(LOOP, 16'd0, 0, 0, "disarmed loop");
        // Stage clear increments (nonzero data, ROM 0x4cfc).
        wr(CHK, 16'd0, 0, 0, "clear checkpoint");
        wr(STAGE, 16'd4, 0, 0, "stage increment");
        // Join/continue copy into player struct (ROM 0xfac).
        wr(P1CHK, 16'd0, 0, 0, "join checkpoint copy");
        wr(P1STAGE, 16'd0, 0, 0, "join stage copy");
        // Both players in: state 8 still in game.
        wr(STATE, 16'd8, 0, 0, "state 8");
        check_in_game(1, "in game state 8");

        // --- Attract demo: flag set, own stage copy ---
        wr(FLAG, 16'h0080, 0, 0, "demo flag set");
        wr(STATE, 16'd0, 0, 0, "demo state 0");
        check_in_game(0, "demo not in game");
        wr(CHK, 16'd2, 0, 0, "demo checkpoint copy");
        wr(STAGE, 16'd0, 0, 0, "demo stage copy");
        wr(LOOP, 16'd0, 0, 0, "demo loop clear");

        // --- Player 2 starts (state 7), Stage 6 / Loop 3 ---
        stage = 5; loop_sel = 2;
        wr(FLAG, 16'h0000, 0, 0, "flag clear p2");
        wr(STATE, 16'd7, 0, 0, "state 7");
        check_in_game(1, "in game state 7");
        wr(CHK, 16'd0, 0, 0, "checkpoint clear p2");
        wr(STAGE, 16'd0, 1, 16'd5, "stage subst 6");
        wr(LOOP, 16'd0, 1, 16'd2, "loop subst 3");

        // --- Loop only: Stage 1 / Loop 3 ---
        stage = 0; loop_sel = 2;
        wr(FLAG, 16'h0000, 0, 0, "flag clear loop only");
        wr(STATE, 16'd6, 0, 0, "state 6 loop only");
        wr(STAGE, 16'd0, 1, 16'd0, "stage subst 1");
        wr(LOOP, 16'd0, 1, 16'd2, "loop subst 3 only");

        // --- Stage 1 / Loop 1: stock, no substitution ---
        stage = 0; loop_sel = 0;
        wr(FLAG, 16'h0000, 0, 0, "flag clear stock");
        wr(STATE, 16'd6, 0, 0, "state 6 stock");
        wr(CHK, 16'd0, 0, 0, "checkpoint stock");
        wr(STAGE, 16'd0, 0, 0, "stage stock");
        wr(LOOP, 16'd0, 0, 0, "loop stock");

        // --- 1P set: Stage 4 / Loop 2, both players ---
        is_1p = 1; stage = 3; loop_sel = 1;
        wr(FLAG1, 16'h0002, 0, 0, "1p flag write");
        wr(STATE1, 16'd5, 0, 0, "1p state 5");
        check_in_game(1, "1p in game state 5");
        wr(CHK1, 16'd0, 0, 0, "1p checkpoint clear");
        wr(CHK1B, 16'd0, 0, 0, "1p checkpoint clear p2");
        wr(STAGE1, 16'd0, 1, 16'd3, "1p stage subst 4");
        wr(STAGE1B, 16'd0, 1, 16'd3, "1p stage subst 4 p2");
        wr(LOOP1, 16'd0, 1, 16'd1, "1p loop subst 2");
        wr(LOOP1B, 16'd0, 1, 16'd1, "1p loop subst 2 p2");
        // Disarmed after the second loop clear.
        wr(STAGE1, 16'd0, 0, 0, "1p disarmed stage");
        wr(LOOP1B, 16'd0, 0, 0, "1p disarmed loop");
        // Stage clear increment (ROM 0x4376/0x4388).
        wr(CHK1, 16'd0, 0, 0, "1p clear checkpoint");
        wr(STAGE1, 16'd4, 0, 0, "1p stage increment");
        wr(LOOP1, 16'd2, 0, 0, "1p loop increment");

        // --- 1P attract demo: flag set, own stage copy ---
        wr(FLAG1, 16'h0080, 0, 0, "1p demo flag set");
        wr(STATE1, 16'd0, 0, 0, "1p demo state 0");
        check_in_game(0, "1p demo not in game");
        wr(CHK1, 16'd2, 0, 0, "1p demo checkpoint copy");
        wr(STAGE1, 16'd0, 0, 0, "1p demo stage copy");
        wr(LOOP1, 16'd0, 0, 0, "1p demo loop clear");

        // --- 1P Stage 1 / Loop 1: stock ---
        stage = 0; loop_sel = 0;
        wr(FLAG1, 16'h0002, 0, 0, "1p flag stock");
        wr(STATE1, 16'd5, 0, 0, "1p state stock");
        wr(STAGE1, 16'd0, 0, 0, "1p stage stock");
        wr(STAGE1B, 16'd0, 0, 0, "1p stage stock p2");
        wr(LOOP1, 16'd0, 0, 0, "1p loop stock");
        wr(LOOP1B, 16'd0, 0, 0, "1p loop stock p2");

        // --- Other pcb: en low, nothing happens ---
        en = 0; is_1p = 0; stage = 3; loop_sel = 1;
        wr(FLAG, 16'h0000, 0, 0, "flag other pcb");
        wr(STATE, 16'd6, 0, 0, "state other pcb");
        wr(STAGE, 16'd0, 0, 0, "stage other pcb");
        check_in_game(0, "other pcb not in game");

        if( errors == 0 ) $display("PASS tb_hellfire_stage");
        else $display("FAIL tb_hellfire_stage: %0d errors", errors);
        $finish;
    end
endmodule
