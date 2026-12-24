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

# ---------------------------------------------------------------------
# SDRAM read-data capture. dram_clk is the game clock shifted -120 deg,
# so STA's default setup edge is only a quarter period after the SDRAM
# launches read data. The controller state machine captures each burst
# word on the following game-clock edge (first_word/read_done), giving
# a full extra cycle. This is the same multicycle pair jtframe's
# sdram_clk48_7000.sdc applies to its Pocket SDRAM clock.
# ---------------------------------------------------------------------
set truxton_game_pll_clock [get_clocks -nowarn \
    {u_pll|truxton_pll_inst|altera_pll_i|general[0].gpll~PLL_OUTPUT_COUNTER|divclk}]
if { [get_collection_size $truxton_game_pll_clock] == 1 } {
    set_multicycle_path -from [get_clocks {dram_clk}] -to \
        $truxton_game_pll_clock -setup -end 2
    set_multicycle_path -from [get_clocks {dram_clk}] -to \
        $truxton_game_pll_clock -hold -end 2
}

# ---------------------------------------------------------------------
# Pocket bridge CDC false paths. pocket.sdc carries these, but its
# keeper patterns assume the jtframe_pocket wrapper hierarchy
# (jtframe_pocket:u_frame|jtframe_pocket_base:u_base|...); this top
# instantiates jtframe_pocket_base directly as u_base, so those
# patterns match nothing here. Same paths, adapted hierarchy: the SPI
# address/data and the command read data are stable for many cycles
# before the receiving side samples them.
# ---------------------------------------------------------------------
set truxton_bridge_rd [get_keepers -nowarn \
    {jtframe_pocket_base:u_base|jtframe_pocket_cmd:u_cmd|bridge_rd_data_out[*]}]
set truxton_sys_din [get_keepers -nowarn \
    {jtframe_pocket_base:u_base|jtframe_pocket_cmd:u_cmd|sys_din[*]}]
set truxton_spi_tx [get_keepers -nowarn \
    {jtframe_pocket_base:u_base|jtframe_pocket_spi:u_spi|tx_buf[*]}]
set truxton_spi_addr [get_keepers -nowarn \
    {jtframe_pocket_base:u_base|jtframe_pocket_spi:u_spi|addr[*]}]
set truxton_spi_dout [get_keepers -nowarn \
    {jtframe_pocket_base:u_base|jtframe_pocket_spi:u_spi|dout[*]}]
set truxton_base_all [get_keepers -nowarn {jtframe_pocket_base:u_base|*}]
if { [get_collection_size $truxton_bridge_rd] > 0 && \
     [get_collection_size $truxton_spi_tx] > 0 } {
    set_false_path -from $truxton_bridge_rd -to $truxton_spi_tx
}
if { [get_collection_size $truxton_sys_din] > 0 && \
     [get_collection_size $truxton_spi_tx] > 0 } {
    set_false_path -from $truxton_sys_din -to $truxton_spi_tx
}
if { [get_collection_size $truxton_spi_addr] > 0 && \
     [get_collection_size $truxton_base_all] > 0 } {
    set_false_path -from $truxton_spi_addr -to $truxton_base_all
}
if { [get_collection_size $truxton_spi_dout] > 0 && \
     [get_collection_size $truxton_base_all] > 0 } {
    set_false_path -from $truxton_spi_dout -to $truxton_base_all
}
