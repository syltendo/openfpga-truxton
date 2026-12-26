// Unit test for zerowing_stage: the new-game handler of each
// set (flag/state write, checkpoint clear, stage counter
// copied from the never-written debug word 0) is replayed at
// the RAM-write level, plus the attract demo's own
// checkpoint+stage write, a stage-clear increment, continue
// (no stage write) and Stage 1 / Loop 1 (no substitution).
// Run: iverilog -o /tmp/tb_zwstage sim/tb_zerowing_stage.v \
//        hdl/zerowing_stage.v && vvp /tmp/tb_zwstage
`timescale 1ns/1ps
module tb_zerowing_stage;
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

    zerowing_stage dut(.clk(clk), .rst(rst), .en(en),
                       .is_1p(is_1p), .stage(stage),
                       .loop_sel(loop_sel), .cpu_cen(cpu_cen),
                       .ram_wr(ram_wr), .ram_word_wr(ram_word_wr),
                       .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                       .subst(subst), .subst_data(subst_data),
                       .in_game(in_game));

    always #5 clk = ~clk;

    // One RAM word write: check substitution during the
    // write, then clock it through (cpu_cen pulse included).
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
    localparam FLAG_2P = 23'h040db5, STATE_2P = 23'h040db6,
               CHK_2P  = 23'h040dd3, STAGE_2P = 23'h040dd4,
               FLAG_1P = 23'h040c4c, STATE_1P = 23'h040c4d,
               CHK_1P  = 23'h040c5b, STAGE_1P = 23'h040c5c,
               CHK_1P_B = 23'h040c76, STAGE_1P_B = 23'h040c77;

    initial begin
        @(posedge clk); @(negedge clk); rst = 0;

        // --- 2P set, Stage 5 / Loop 2 -> counter 12 ---
        stage = 3'd4; loop_sel = 2'd1;
        // Attract demo first: demo flag set, demo stage 1
        // with checkpoint 13, then a demo stage-3 long write
        // (checkpoint 0, stage 2): never substituted.
        wr(FLAG_2P, 16'h0080, 0, 0, "demo flag set");
        wr(STATE_2P, 16'd5, 0, 0, "demo state 5");
        check_in_game(0, "demo is not in_game");
        wr(CHK_2P, 16'd13, 0, 0, "demo checkpoint");
        wr(STAGE_2P, 16'd0, 0, 0, "demo stage 1 untouched");
        wr(CHK_2P, 16'd0, 0, 0, "demo checkpoint 0");
        wr(STAGE_2P, 16'd2, 0, 0, "demo stage 3 untouched");
        // Real start (P1): flag 0, state 7, checkpoint
        // clear, stage counter 0 -> substituted with 12.
        wr(FLAG_2P, 16'h0000, 0, 0, "real flag clear");
        wr(STATE_2P, 16'd7, 0, 0, "real state 7 arms");
        check_in_game(1, "real game in_game");
        wr(CHK_2P, 16'd0, 0, 0, "checkpoint clear");
        wr(STAGE_2P, 16'd0, 1, 16'd12, "stage 5 loop 2 subst");
        // Disarmed: a later zero write (none in the program,
        // but the arm must not linger) passes through, and
        // the stage-clear increment is never substituted.
        wr(STAGE_2P, 16'd0, 0, 0, "arm spent");
        wr(STAGE_2P, 16'd13, 0, 0, "stage clear increment");
        // Game over -> title state disarms, demo flag set.
        wr(STATE_2P, 16'd4, 0, 0, "title state");
        check_in_game(0, "title not in_game");
        wr(FLAG_2P, 16'h0080, 0, 0, "demo flag again");
        wr(STAGE_2P, 16'd0, 0, 0, "demo stage 1 again");

        // --- 2P set, Stage 1 / Loop 1: original ---
        stage = 3'd0; loop_sel = 2'd0;
        wr(FLAG_2P, 16'h0000, 0, 0, "s1 flag");
        wr(STATE_2P, 16'd6, 0, 0, "s1 state 6");
        wr(STAGE_2P, 16'd0, 0, 0, "stage 1 loop 1 original");

        // --- 2P set, Stage 1 / Loop 3 -> counter 16 ---
        stage = 3'd0; loop_sel = 2'd2;
        wr(FLAG_2P, 16'h0000, 0, 0, "l3 flag");
        wr(STATE_2P, 16'd7, 0, 0, "l3 state");
        wr(STAGE_2P, 16'd0, 1, 16'd16, "stage 1 loop 3 subst");

        // --- Other game (en=0): inert ---
        en = 0; stage = 3'd7; loop_sel = 2'd2;
        wr(FLAG_2P, 16'h0000, 0, 0, "other game flag");
        wr(STATE_2P, 16'd7, 0, 0, "other game state");
        wr(STAGE_2P, 16'd0, 0, 0, "other game untouched");
        en = 1;

        // --- 1P set, Stage 8 / Loop 1 -> counter 7 ---
        is_1p = 1; stage = 3'd7; loop_sel = 2'd0;
        wr(FLAG_1P, 16'h0080, 0, 0, "1p demo flag");
        wr(STATE_1P, 16'd5, 0, 0, "1p demo state");
        check_in_game(0, "1p demo not in_game");
        wr(CHK_1P, 16'd0, 0, 0, "1p demo checkpoint");
        wr(STAGE_1P, 16'd0, 0, 0, "1p demo stage untouched");
        // Real start: state 5, both checkpoints cleared,
        // both stage counters substituted.
        wr(FLAG_1P, 16'h0000, 0, 0, "1p real flag");
        wr(STATE_1P, 16'd5, 0, 0, "1p real state arms");
        check_in_game(1, "1p real in_game");
        wr(CHK_1P, 16'd0, 0, 0, "1p checkpoint clear");
        wr(CHK_1P_B, 16'd0, 0, 0, "1p checkpoint B clear");
        wr(STAGE_1P, 16'd0, 1, 16'd7, "1p stage 8 subst");
        wr(STAGE_1P_B, 16'd0, 1, 16'd7, "1p stage 8 subst B");
        wr(STAGE_1P, 16'd8, 0, 0, "1p stage clear increment");
        wr(STATE_1P, 16'd4, 0, 0, "1p title state");
        check_in_game(0, "1p title not in_game");

        if( errors == 0 ) $display("PASS tb_zerowing_stage");
        else $display("FAIL tb_zerowing_stage: %0d errors", errors);
        $finish;
    end
endmodule
