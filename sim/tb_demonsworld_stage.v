// Unit test for demonsworld_stage: the real write
// sequences (attract flag/state, demo state 5 from state
// 3 with demo set, real start state 4 -> 7/5 then the
// handler stores, continue/join in states 6/7, boot
// RAM-test single-bit patterns) are replayed at the
// RAM-write level for both variants (Sets 1-2 port-B
// checkpoint seed + music substitution; Sets 3-5
// checkpoint/area/music substitution), with stock
// Stage 1, clamp and en = 0 included.
// Run: verilator --binary --timing --top-module
//   tb_demonsworld_stage sim/tb_demonsworld_stage.v
//   hdl/demonsworld_stage.v
`timescale 1ns/1ps
module tb_demonsworld_stage;
    reg        clk = 0;
    reg        rst = 1;
    reg        en = 1;
    reg        is_345 = 0;
    reg  [3:0] stage = 0;
    reg        cpu_cen = 0;
    reg        ram_wr = 0;
    reg        ram_word_wr = 0;
    reg  [22:0] cpu_a = 0;
    reg  [15:0] cpu_dout = 0;
    wire       subst;
    wire [15:0] subst_data;
    wire       b_req;
    wire [13:0] b_addr;
    wire [15:0] b_data;
    wire       in_game;
    integer errors = 0;

    localparam [22:0] MUSIC = 23'h60016c;
    localparam [22:0] FLAG  = 23'h600171;
    localparam [22:0] STATE = 23'h600172;
    localparam [22:0] AREA  = 23'h600197;
    localparam [22:0] CHECK = 23'h600199;

    demonsworld_stage dut(.clk(clk), .rst(rst), .en(en),
                          .is_345(is_345), .stage(stage),
                          .cpu_cen(cpu_cen), .ram_wr(ram_wr),
                          .ram_word_wr(ram_word_wr),
                          .cpu_a(cpu_a), .cpu_dout(cpu_dout),
                          .subst(subst),
                          .subst_data(subst_data),
                          .b_req(b_req), .b_addr(b_addr),
                          .b_data(b_data), .b_ack(b_req),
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
            if (subst !== exp_subst ||
                (exp_subst && subst_data !== exp_data)) begin
                errors = errors + 1;
                $display("FAIL %0s: subst=%b data=%h expected %b/%h",
                         what, subst, subst_data,
                         exp_subst, exp_data);
            end
            @(posedge clk);
            @(negedge clk);
            ram_wr = 0; ram_word_wr = 0; cpu_cen = 0;
        end
    endtask

    task expect_seed(input [15:0] exp_unit,
                     input [255:0] what);
        begin
            if (!b_req || b_addr !== 14'h0199 ||
                b_data !== exp_unit) begin
                errors = errors + 1;
                $display("FAIL %0s: req=%b addr=%h data=%h expected unit %h",
                         what, b_req, b_addr, b_data, exp_unit);
            end
            @(posedge clk); @(negedge clk);
            if (b_req) begin
                errors = errors + 1;
                $display("FAIL %0s: b_req stuck", what);
            end
        end
    endtask

    task expect_no_seed(input [255:0] what);
        integer i;
        begin
            for (i = 0; i < 4; i = i + 1) begin
                if (b_req) begin
                    errors = errors + 1;
                    $display("FAIL %0s: unexpected seed %h",
                             what, b_data);
                end
                @(posedge clk); @(negedge clk);
            end
        end
    endtask

    task expect_in_game(input exp, input [255:0] what);
        begin
            if (in_game !== exp) begin
                errors = errors + 1;
                $display("FAIL %0s: in_game=%b expected %b",
                         what, in_game, exp);
            end
        end
    endtask

    initial begin
        repeat (3) @(posedge clk);
        @(negedge clk); rst = 0;

        // Boot RAM test: single-bit patterns through the
        // state word, never 5/7 after a 4.
        stage = 9;
        wr(STATE, 16'h8000, 0, 0, "boot pattern");
        wr(STATE, 16'h0004, 0, 0, "boot pattern 4");
        wr(STATE, 16'h0002, 0, 0, "boot pattern 2");
        expect_no_seed("boot");
        expect_in_game(0, "boot");

        // Attract: demo set, state 3 -> 5 demo, header
        // checkpoint write: no arm, no substitution.
        wr(FLAG,  16'h0080, 0, 0, "attract flag");
        wr(STATE, 16'h0003, 0, 0, "attract state3");
        wr(STATE, 16'h0005, 0, 0, "demo state5");
        wr(CHECK, 16'h0050, 0, 0, "demo checkpoint");
        wr(MUSIC, 16'h0001, 0, 0, "demo music");
        expect_no_seed("demo");
        expect_in_game(0, "demo");

        // Sets 1-2 real start Stage 10, one player:
        // state 4 (demo cleared by handler), state 7,
        // port-B seed unit 0x7e, music 1 -> 8, disarm.
        wr(FLAG,  16'h0000, 0, 0, "title demo clear");
        wr(STATE, 16'h0004, 0, 0, "title state4");
        wr(STATE, 16'h0007, 0, 0, "start state7");
        expect_seed(16'h007e, "set12 stage10");
        expect_in_game(1, "set12 stage10");
        wr(MUSIC, 16'h0001, 1, 16'd8, "set12 music subst");
        // Disarmed: later script music store untouched.
        wr(MUSIC, 16'h0001, 0, 0, "set12 disarmed");
        wr(CHECK, 16'h0060, 0, 0, "in-play checkpoint");

        // Continue/join states: no re-arm.
        wr(STATE, 16'h0006, 0, 0, "join state6");
        wr(STATE, 16'h0007, 0, 0, "join state7");
        expect_no_seed("join");
        expect_in_game(1, "join");

        // Sets 3-5 real start Stage 5, both players:
        // area 8 -> 0, checkpoint 0x34 -> 0x88, music
        // 6 -> 9, no port-B seed.
        is_345 = 1; stage = 4;
        wr(FLAG,  16'h0080, 0, 0, "345 attract");
        wr(FLAG,  16'h0000, 0, 0, "345 title clear");
        wr(STATE, 16'h0004, 0, 0, "345 state4");
        wr(STATE, 16'h0005, 0, 0, "345 start state5");
        expect_no_seed("345 no port B");
        wr(AREA,  16'h0008, 1, 16'd0,    "345 area subst");
        wr(CHECK, 16'h0034, 1, 16'h0088, "345 check subst");
        wr(MUSIC, 16'h0006, 1, 16'd9,    "345 music subst");
        wr(MUSIC, 16'h0006, 0, 0, "345 disarmed");
        expect_in_game(1, "345 stage5");

        // Sets 3-5 Stage 6 wraps to unit 0, BGM 1, area 3.
        stage = 5;
        wr(FLAG,  16'h0080, 0, 0, "345 attract2");
        wr(FLAG,  16'h0000, 0, 0, "345 clear2");
        wr(STATE, 16'h0004, 0, 0, "345 state4b");
        wr(STATE, 16'h0007, 0, 0, "345 start7");
        wr(AREA,  16'h0008, 1, 16'd3, "345 wrap area");
        wr(CHECK, 16'h0034, 1, 16'd0, "345 wrap unit");
        wr(MUSIC, 16'h0006, 1, 16'd1, "345 wrap music");

        // Stock Stage 1 both variants: nothing.
        stage = 0;
        wr(FLAG,  16'h0080, 0, 0, "stock attract");
        wr(FLAG,  16'h0000, 0, 0, "stock clear");
        wr(STATE, 16'h0004, 0, 0, "stock state4");
        wr(STATE, 16'h0007, 0, 0, "stock start");
        expect_no_seed("stock 345");
        wr(AREA,  16'h0008, 0, 0, "stock area");
        wr(CHECK, 16'h0034, 0, 0, "stock check");
        wr(MUSIC, 16'h0006, 0, 0, "stock music");
        expect_in_game(1, "stock");

        is_345 = 0;
        wr(FLAG,  16'h0080, 0, 0, "stock12 attract");
        wr(FLAG,  16'h0000, 0, 0, "stock12 clear");
        wr(STATE, 16'h0004, 0, 0, "stock12 state4");
        wr(STATE, 16'h0007, 0, 0, "stock12 start");
        expect_no_seed("stock12");
        wr(MUSIC, 16'h0001, 0, 0, "stock12 music");

        // Clamp stage field 15 -> Stage 10 (Sets 1-2).
        stage = 15;
        wr(FLAG,  16'h0080, 0, 0, "clamp attract");
        wr(FLAG,  16'h0000, 0, 0, "clamp clear");
        wr(STATE, 16'h0004, 0, 0, "clamp state4");
        wr(STATE, 16'h0007, 0, 0, "clamp start");
        expect_seed(16'h007e, "clamp");
        wr(MUSIC, 16'h0001, 1, 16'd8, "clamp music");

        // Another game.
        en = 0; stage = 9;
        wr(FLAG,  16'h0000, 0, 0, "en0 clear");
        wr(STATE, 16'h0004, 0, 0, "en0 state4");
        wr(STATE, 16'h0007, 0, 0, "en0 start");
        expect_no_seed("en0");
        wr(MUSIC, 16'h0001, 0, 0, "en0 music");
        expect_in_game(0, "en0");

        if (errors == 0)
            $display("PASS tb_demonsworld_stage");
        else
            $display("FAIL tb_demonsworld_stage: %0d errors",
                     errors);
        $finish;
    end
endmodule
