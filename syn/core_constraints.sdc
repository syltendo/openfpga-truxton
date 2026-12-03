# =====================================================================
# Truxton core constraints (loaded BEFORE pocket.sdc, which refers to
# the dram_clk generated clock created here).
# The header of the fork's pocket.sdc reserves this file for the core.
# =====================================================================

# Autogenerate the PLL clock names (game PLL 70 MHz x2, audio PLL)
derive_pll_clocks
derive_clock_uncertainty

# dram_clk: the SDRAM clock pin is a direct feed of the game PLL's
# second output (70 MHz, -90 deg). Same construction as the fork's
# sdram_clk48_7000.sdc, adapted to the truxton PLL hierarchy.
set truxton_sdram_pll_out [get_nets -nowarn \
    {u_pll|truxton_pll_inst|altera_pll_i|outclk_wire[1]}]
if { [get_collection_size $truxton_sdram_pll_out] == 1 } {
    create_generated_clock -name dram_clk -source $truxton_sdram_pll_out \
        -divide_by 1 [get_ports dram_clk]
}

# ---------------------------------------------------------------------
# fx68k multicycle paths, taken verbatim from the core's own
# rtl/fx68k/fx68k.sdc (also present in zerowing.sdc): the microcode
# ROM address and the CCR paths settle over two clk_10M enables.
# ---------------------------------------------------------------------
set_multicycle_path -start -setup -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|microAddr[*]] 2
set_multicycle_path -start -hold  -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|microAddr[*]] 1
set_multicycle_path -start -setup -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|nanoAddr[*]] 2
set_multicycle_path -start -hold  -from [get_keepers *fx68k:*|Ir[*]] -to [get_keepers *fx68k:*|nanoAddr[*]] 1

set_multicycle_path -start -setup -from [get_keepers {*|nanoLatch[*]}] -to [get_keepers {*|excUnit|alu|pswCcr[*]}] 2
set_multicycle_path -start -hold  -from [get_keepers {*|nanoLatch[*]}] -to [get_keepers {*|excUnit|alu|pswCcr[*]}] 1
set_multicycle_path -start -setup -from [get_keepers {*|excUnit|alu|oper[*]}] -to [get_keepers {*|excUnit|alu|pswCcr[*]}] 2
set_multicycle_path -start -hold  -from [get_keepers {*|excUnit|alu|oper[*]}] -to [get_keepers {*|excUnit|alu|pswCcr[*]}] 1
