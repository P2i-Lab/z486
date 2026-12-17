// The two arithmetic units side by side: alu.sv (simulation, other FPGAs) and alu_alt.sv (the one built for Cyclone V, where
// Z486_ALTERA_ALU is set). sim_main_alu_alt.cpp gives the operands; a difference in the result, in CF, AF or OF, or in SF, ZF
// and PF when the operation writes them, is an error; so is a difference between alu_alt's result and its parts under their
// selects (data_unit.sv, sigsum). `make test-alu-alt`.
module tb_alu_alt (
    input  logic  [4:0] op,
    input  logic [31:0] src,
    input  logic [31:0] dst,
    input  logic  [1:0] op_size,
    input  logic [31:0] flags,
    input  logic        update_carry,
    output logic        bad_result,
    output logic        bad_flags,
    output logic [31:0] result,
    output logic [31:0] result_alt,
    output logic [31:0] flags_out,
    output logic [31:0] flags_alt
);
    logic zsp, zsp_alt;
    logic [31:0] part_sum, part_other;
    logic        part_fill;
    logic [3:0]  sel_sum, sel_other, sel_fill;          // for bits {31:16, 15:8, 7:4, 3:0}
    alu u_alu (
        .op(op), .src(src), .dst(dst), .op_size(op_size), .flags(flags), .update_carry(update_carry),
        .result(result), .flags_out(flags_out), .zsp_update(zsp)
    );
    alu_alt u_alt (
        .op(op), .src(src), .dst(dst), .adj(dst[7:0]), .op_size(op_size), .flags(flags), .update_carry(update_carry),
        .result(result_alt), .part_sum(part_sum), .part_other(part_other), .part_fill(part_fill),
        .sel_sum(sel_sum), .sel_other(sel_other), .sel_fill(sel_fill), .flags_out(flags_alt), .zsp_update(zsp_alt)
    );
    function automatic logic [31:0] spread(input logic [3:0] s);
        spread = {{16{s[3]}}, {8{s[2]}}, {4{s[1]}}, {4{s[0]}}};
    endfunction
    wire [31:0] joined = (spread(sel_sum) & part_sum) | (spread(sel_other) & part_other) | (spread(sel_fill) & {32{part_fill}});
    localparam logic [31:0] CAO = 32'h0000_0811;        // OF, AF, CF
    localparam logic [31:0] ZSP = 32'h0000_00C4;        // SF, ZF, PF
    assign bad_result = (result != result_alt) || (joined != result_alt);
    assign bad_flags  = (((flags_out ^ flags_alt) & (zsp ? (CAO | ZSP) : CAO)) != 32'd0);
endmodule
