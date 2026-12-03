// Behavioral replacement for the Altera PLL (rtl/pll.v) in the parity bench.
// Same module name and ports as the original so zerowing.sv stays verbatim.
// Passthrough: the bench drives CLK_50M at the true clk_sys frequency
// (70 MHz), so outclk_0 (clk_sys) = refclk and outclk_1 (clk_70M, only used
// as SDRAM_CLK in emu) = refclk too. The phase shift of the real clk_70M is
// NOT reproduced; the SDRAM chip model is synchronous to SDRAM_CLK and
// samples/drives with the same pre-edge convention, which preserves the
// controller<->chip protocol timing (see SIM.md).
// `locked` rises 16 refclk cycles after start, releasing the SDRAM
// controller reset (~pll_locked in zerowing.sv) like the real PLL lock.
module pll(
    input  wire refclk,
    input  wire rst,
    output wire outclk_0,
    output wire outclk_1,
    output reg  locked
);
    assign outclk_0 = refclk;
    assign outclk_1 = refclk;

    reg [7:0] cnt = 0;
    always @(posedge refclk) begin
        if (cnt < 100) cnt <= cnt + 1'b1;
        locked <= (cnt >= 16);
    end
endmodule
