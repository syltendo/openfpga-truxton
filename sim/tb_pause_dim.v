// Unit test for pause_dim: menu closed passes RGB unchanged;
// menu open keeps the frozen image at 25% per channel.
// Run: iverilog -o /tmp/tb_pause_dim sim/tb_pause_dim.v \
//        hdl/pause_dim.v && vvp /tmp/tb_pause_dim
`timescale 1ns/1ps
module tb_pause_dim;
    reg         dim = 0;
    reg  [23:0] rgb_in = 0;
    wire [23:0] rgb_out;
    integer errors = 0;
    integer v;

    pause_dim dut(.dim(dim), .rgb_in(rgb_in), .rgb_out(rgb_out));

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
        dim = 0;
        rgb_in = 24'h000000; check(24'h000000, "off black");
        rgb_in = 24'hffffff; check(24'hffffff, "off white");
        rgb_in = 24'h804020; check(24'h804020, "off colour");
        for( v = 0; v < 16777216; v = v + 65537 ) begin
            rgb_in = v[23:0];
            check(v[23:0], "off sweep");
        end

        dim = 1;
        rgb_in = 24'h000000; check(24'h000000, "dim black");
        rgb_in = 24'hffffff; check(24'h3f3f3f, "dim white 25pct");
        rgb_in = 24'h804020; check(24'h201008, "dim colour");
        rgb_in = 24'hff0000; check(24'h3f0000, "dim red only");
        rgb_in = 24'h00ff00; check(24'h003f00, "dim green only");
        rgb_in = 24'h0000ff; check(24'h00003f, "dim blue only");
        rgb_in = 24'h030303; check(24'h000000, "dim near black");
        for( v = 0; v < 16777216; v = v + 65537 ) begin
            rgb_in = v[23:0];
            check({2'b00, v[23:18], 2'b00, v[15:10],
                   2'b00, v[7:2]}, "dim sweep");
        end

        if( errors == 0 ) $display("PASS tb_pause_dim");
        else $display("FAIL tb_pause_dim: %0d errors", errors);
        $finish;
    end
endmodule
