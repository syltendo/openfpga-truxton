// Unit test for pause_dim: no pause passes RGB unchanged,
// button pause dims to exact 75% per channel, Pocket menu
// is plain black and wins over the dim (Syl, 2026-12-26).
// Toggle semantics live in sim/tb_toaplan_pause.v.
// Run: iverilog -o /tmp/tb_pause_dim sim/tb_pause_dim.v \
//        hdl/pause_dim.v && vvp /tmp/tb_pause_dim
`timescale 1ns/1ps
module tb_pause_dim;
    reg         menu = 0, dim75 = 0;
    reg  [23:0] rgb_in = 0;
    wire [23:0] rgb_out;
    integer errors = 0;
    integer v;
    function [7:0] exp8(input [7:0] x);
        reg [9:0] t;
        begin t = {2'b00, x} * 10'd3; exp8 = t[9:2]; end
    endfunction

    pause_dim dut(.menu(menu), .dim75(dim75),
                  .rgb_in(rgb_in), .rgb_out(rgb_out));

    task check(input [23:0] expected, input [255:0] what);
        begin
            #1;
            if( rgb_out !== expected ) begin
                errors = errors + 1;
                $display("FAIL %0s: rgb_out=%h expected %h",
                         what, rgb_out, expected);
            end
        end
    endtask

    initial begin
        menu = 0; dim75 = 0;
        rgb_in = 24'h000000; check(24'h000000, "off black");
        rgb_in = 24'hffffff; check(24'hffffff, "off white");
        rgb_in = 24'h804020; check(24'h804020, "off colour");
        for( v = 0; v < 16777216; v = v + 65537 ) begin
            rgb_in = v[23:0];
            check(v[23:0], "off sweep");
        end

        dim75 = 1;
        rgb_in = 24'h000000; check(24'h000000, "dim black");
        rgb_in = 24'hffffff; check(24'hbfbfbf, "dim white 75pct");
        rgb_in = 24'h804020; check(24'h603018, "dim colour");
        rgb_in = 24'hff0000; check(24'hbf0000, "dim red only");
        rgb_in = 24'h00ff00; check(24'h00bf00, "dim green only");
        rgb_in = 24'h0000ff; check(24'h0000bf, "dim blue only");
        rgb_in = 24'h030303; check(24'h020202, "dim near black");
        for( v = 0; v < 16777216; v = v + 65537 ) begin
            rgb_in = v[23:0];
            check({exp8(v[23:16]), exp8(v[15:8]),
                   exp8(v[7:0])}, "dim sweep");
        end

        menu = 1;
        rgb_in = 24'hffffff; check(24'h000000, "menu black wins");
        dim75 = 0;
        rgb_in = 24'h804020; check(24'h000000, "menu black alone");

        if( errors == 0 ) $display("PASS tb_pause_dim");
        else $display("FAIL tb_pause_dim: %0d errors", errors);
        $finish;
    end
endmodule
