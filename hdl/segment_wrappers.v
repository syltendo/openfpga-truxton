//============================================================================
// segment_wrappers -- Quartus-build glue for rom_controller (Jalon 2).
//
// src/shared/rom_controller.v is the validated Jalon 1 copy of the
// original: its three `segment` instantiations carry the distinct names
// segment_prog / segment_tile / segment_sprite because the parity bench
// binds them to three separately renamed GHDL netlists (see SIM.md,
// post-processing P2). Quartus compiles the ORIGINAL VHDL entity
// `segment` (src/vhdl/mem/segment.vhd) natively, so the three names are
// provided here as thin wrappers around that single entity, with the
// generics passed through unchanged. No logic of any kind.
//============================================================================
module segment_prog #(
    parameter ROM_ADDR_WIDTH = 19,
    parameter ROM_DATA_WIDTH = 16,
    parameter ROM_OFFSET     = 0
)(
    input  wire        reset,
    input  wire        clk,
    input  wire        cs,
    input  wire        oe,
    output wire [22:0] ctrl_addr,
    output wire        ctrl_req,
    output wire        ctrl_hit,
    input  wire        ctrl_ack,
    input  wire        ctrl_valid,
    input  wire [31:0] ctrl_data,
    input  wire [ROM_ADDR_WIDTH-1:0] rom_addr,
    output wire [ROM_DATA_WIDTH-1:0] rom_data
);
    segment #(
        .ROM_ADDR_WIDTH ( ROM_ADDR_WIDTH ),
        .ROM_DATA_WIDTH ( ROM_DATA_WIDTH ),
        .ROM_OFFSET     ( ROM_OFFSET     )
    ) u_segment (
        .reset     ( reset     ),
        .clk       ( clk       ),
        .cs        ( cs        ),
        .oe        ( oe        ),
        .ctrl_addr ( ctrl_addr ),
        .ctrl_req  ( ctrl_req  ),
        .ctrl_hit  ( ctrl_hit  ),
        .ctrl_ack  ( ctrl_ack  ),
        .ctrl_valid( ctrl_valid),
        .ctrl_data ( ctrl_data ),
        .rom_addr  ( rom_addr  ),
        .rom_data  ( rom_data  )
    );
endmodule

module segment_tile #(
    parameter ROM_ADDR_WIDTH = 18,
    parameter ROM_DATA_WIDTH = 32,
    parameter ROM_OFFSET     = 0
)(
    input  wire        reset,
    input  wire        clk,
    input  wire        cs,
    input  wire        oe,
    output wire [22:0] ctrl_addr,
    output wire        ctrl_req,
    output wire        ctrl_hit,
    input  wire        ctrl_ack,
    input  wire        ctrl_valid,
    input  wire [31:0] ctrl_data,
    input  wire [ROM_ADDR_WIDTH-1:0] rom_addr,
    output wire [ROM_DATA_WIDTH-1:0] rom_data
);
    segment #(
        .ROM_ADDR_WIDTH ( ROM_ADDR_WIDTH ),
        .ROM_DATA_WIDTH ( ROM_DATA_WIDTH ),
        .ROM_OFFSET     ( ROM_OFFSET     )
    ) u_segment (
        .reset     ( reset     ),
        .clk       ( clk       ),
        .cs        ( cs        ),
        .oe        ( oe        ),
        .ctrl_addr ( ctrl_addr ),
        .ctrl_req  ( ctrl_req  ),
        .ctrl_hit  ( ctrl_hit  ),
        .ctrl_ack  ( ctrl_ack  ),
        .ctrl_valid( ctrl_valid),
        .ctrl_data ( ctrl_data ),
        .rom_addr  ( rom_addr  ),
        .rom_data  ( rom_data  )
    );
endmodule

module segment_sprite #(
    parameter ROM_ADDR_WIDTH = 18,
    parameter ROM_DATA_WIDTH = 32,
    parameter ROM_OFFSET     = 0
)(
    input  wire        reset,
    input  wire        clk,
    input  wire        cs,
    input  wire        oe,
    output wire [22:0] ctrl_addr,
    output wire        ctrl_req,
    output wire        ctrl_hit,
    input  wire        ctrl_ack,
    input  wire        ctrl_valid,
    input  wire [31:0] ctrl_data,
    input  wire [ROM_ADDR_WIDTH-1:0] rom_addr,
    output wire [ROM_DATA_WIDTH-1:0] rom_data
);
    segment #(
        .ROM_ADDR_WIDTH ( ROM_ADDR_WIDTH ),
        .ROM_DATA_WIDTH ( ROM_DATA_WIDTH ),
        .ROM_OFFSET     ( ROM_OFFSET     )
    ) u_segment (
        .reset     ( reset     ),
        .clk       ( clk       ),
        .cs        ( cs        ),
        .oe        ( oe        ),
        .ctrl_addr ( ctrl_addr ),
        .ctrl_req  ( ctrl_req  ),
        .ctrl_hit  ( ctrl_hit  ),
        .ctrl_ack  ( ctrl_ack  ),
        .ctrl_valid( ctrl_valid),
        .ctrl_data ( ctrl_data ),
        .rom_addr  ( rom_addr  ),
        .rom_data  ( rom_data  )
    );
endmodule
