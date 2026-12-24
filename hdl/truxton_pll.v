//============================================================================
// truxton_pll -- game PLL for the Truxton Pocket port (Jalon 2).
//
// Dedicated fractional PLL from the Pocket reference clock (74.25 MHz):
//   outclk_0 = clk_sys   70.000 MHz, phase 0
//   outclk_1 = SDRAM_CLK 70.000 MHz, phase -4762 ps (-120 deg at 70 MHz;
//              advanced 30 deg from the original MiSTer -90 deg so the
//              SDRAM read-data capture closes timing on Pocket)
//
// The counter solution is Quartus's own: the altera_pll instance below
// only carries frequencies (same form as the wizard-generated PLLs of
// zerowing and of the jtframe Pocket target). The exact fractional
// solution Quartus must find is N=33 (ref 2.25 MHz), M=280 (VCO
// 630 MHz), C=9 -- all counters <= 512, VCO inside the Cyclone V fPLL
// range. See the Jalon 2 report for the Quartus outcome.
//============================================================================
module truxton_pll(
    input  wire refclk,     // 74.25 MHz (clk_74a)
    input  wire rst,
    output wire outclk_0,   // clk_sys 70 MHz
    output wire outclk_1,   // SDRAM_CLK 70 MHz, -120 deg
    output wire locked
);

truxton_pll_0002 truxton_pll_inst(
    .refclk   ( refclk   ),
    .rst      ( rst      ),
    .outclk_0 ( outclk_0 ),
    .outclk_1 ( outclk_1 ),
    .locked   ( locked   )
);

endmodule
