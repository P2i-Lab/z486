//
// 80386 ALU variant written for Intel/Altera carry chains.
//
// P2i Lab (alufast, 2026-12-17): three stages of one LUT for a late operand. The adder's two
// operands are functions of one operand bit and three early controls, which the arithmetic cells
// hold themselves (no LUT in front of the chain); everything that is not a sum is one LUT (other);
// one LUT per bit chooses between the sum, the other result, a sign and zero. Before, an operand
// passed two LUTs to the adder and three or four behind it. The carries out of bits 7 and 15 are read
// back from the sum (sum ^ operands, one bit further) instead of two more adders.
// The decimal and ASCII adjusts take their decision from adj, the low byte of the register that
// their microcode words read, so it does not stand behind the operand selection.
//
`include "z486_platform.svh"
module alu_alt
    import z486_pkg::*;
(
    input  [4:0]  op,           // ALUOPC
    input  [31:0] src,
    input  [31:0] dst,
    input  [7:0]  adj,          // dst[7:0] for DAA, DAS, AAA and AAS
    input  [1:0]  op_size,      // 0=byte, 1=word, 2=dword
    input  [31:0] flags,
    input         update_carry, // gate CF updates

    output [31:0] result,
    // P2i Lab (sigsum, 2026-12-17): the result's parts, for the registers that choose among more than this
    // result: the sum, the other function and the sign fill, each with its selects for bits {31:16, 15:8, 7:4,
    // 3:0}: result = sum | other | fill where selected, zero where none is.
    output [31:0] part_sum,
    output [31:0] part_other,
    output        part_fill,
    output [1:0]  part_fill_k,  // P2i Lab (sgrest): {it is the sign of a word, of a byte}: the data unit makes the fill itself
    output [3:0]  sel_sum,
    output [3:0]  sel_other,
    output [3:0]  sel_fill,
    output [31:0] flags_out,
    // 1 when this op updates ZF/SF/PF (see alu.sv)
    output        zsp_update
);

wire is_byte  = (op_size == 2'd0);
wire is_word  = (op_size == 2'd1);
wire is_dword = (op_size == 2'd2);

wire is_logic  = (op == ALU_AND) || (op == ALU_OR) || (op == ALU_XOR) || (op == ALU_ANDN);
wire is_extend = (op == ALU_ZEXT) || (op == ALU_SEXT);
wire is_not    = (op == ALU_NOT);
wire is_neg    = (op == ALU_NEG);
wire ext_b     = (op == ALU_ZEXT_B) || (op == ALU_SEXT_B);
wire is_addfam = (op == ALU_ADD) || (op == ALU_ADC) || (op == ALU_INC) || (op == ALU_INC2);
wire is_subfam = (op == ALU_SUBT) || (op == ALU_SBB) || (op == ALU_CMP) ||
                 (op == ALU_DEC) || (op == ALU_DEC2) || (op == ALU_NEG);
wire is_decimal = (op == ALU_DAA) || (op == ALU_DAS);   // packed: the low byte only
wire is_ascii   = (op == ALU_AAA) || (op == ALU_AAS);   // unpacked: AX, the high digit cleared
wire is_adjust  = is_decimal || is_ascii;
wire adj_sub    = (op == ALU_DAS) || (op == ALU_AAS);
wire arith_op   = is_addfam || is_subfam || is_adjust;
assign zsp_update = !(is_extend || is_not || is_ascii);

// Decimal/ASCII adjust decisions.
wire adj_low        = (adj[3:0] > 4'd9) || flags[4];
wire adj_high       = (adj[7:0] > 8'h99) || flags[0];
wire daa_low_carry  = adj_low && (adj[7:0] > 8'hF9);
wire das_low_borrow = adj_low && (adj[7:0] < 8'h06);

// The second operand of the adder is src ? bp : bq, bit by bit: src (1 0), its complement (0 1), or
// a constant (both equal): zeros for INC, NEG, DAA and AAA, ones for DEC, DAS and AAS, with the
// bits of INC2, DEC2 (2 = 1 and the carry, -2 = FFFFFFFE) and of the adjusts (06, 60, 106) apart.
wire b_ones = (op == ALU_DEC) || (op == ALU_DEC2) || adj_sub;
`Z486_KEEP_NODE wire bp = (op == ALU_ADD) || (op == ALU_ADC) || b_ones;
`Z486_KEEP_NODE wire bq = (op == ALU_SUBT) || (op == ALU_CMP) || (op == ALU_SBB) || b_ones;
wire b_two0 = (op == ALU_INC2);
wire b_two1 = (op == ALU_DEC2);
`Z486_KEEP_NODE wire bp0 = (bp || b_two0) && !b_two1;                     // bit 0
`Z486_KEEP_NODE wire bq0 = (bq || b_two0) && !b_two1;
`Z486_KEEP_NODE wire bp1 = is_adjust  ? (adj_low  ^ adj_sub) : bp;        // bits 1 and 2
`Z486_KEEP_NODE wire bq1 = is_adjust  ? (adj_low  ^ adj_sub) : bq;
`Z486_KEEP_NODE wire bp5 = is_decimal ? (adj_high ^ adj_sub) : bp;        // bits 5 and 6
`Z486_KEEP_NODE wire bq5 = is_decimal ? (adj_high ^ adj_sub) : bq;
`Z486_KEEP_NODE wire bp8 = is_ascii   ? (adj_low  ^ adj_sub) : bp;        // bit 8
`Z486_KEEP_NODE wire bq8 = is_ascii   ? (adj_low  ^ adj_sub) : bq;
wire [31:0] bp_v = {{23{bp}}, bp8, bp, {2{bp5}}, {2{bp}}, {2{bp1}}, bp0};
wire [31:0] bq_v = {{23{bq}}, bq8, bq, {2{bq5}}, {2{bq}}, {2{bq1}}, bq0};

`Z486_KEEP_NODE wire a_inv = is_neg;                                      // NEG: ~dst + 1
wire [31:0] add_a = dst ^ {32{a_inv}};
wire [31:0] add_b = (src & bp_v) | (~src & bq_v);
// Carry in: 1 for SUB, CMP, INC, INC2, NEG, DAS, AAS; CF for ADC, its complement for SBB.
wire cin_cf  = (op == ALU_ADC) || (op == ALU_SBB);
wire cin_one = (op == ALU_SUBT) || (op == ALU_CMP) || (op == ALU_SBB) || (op == ALU_INC) ||
               (op == ALU_INC2) || is_neg || adj_sub;
wire add_cin = cin_cf ? (flags[0] ^ cin_one) : cin_one;

// One chain of 33 cells. (A cell that adds constants inside the chain, to show the carry there, makes Quartus split it into
// adders one behind the other: three more times out of a chain and into the next.)
wire [32:0] add_sum33 = {1'b0, add_a} + {1'b0, add_b} + {32'd0, add_cin};
wire [31:0] add_sum = add_sum33[31:0];
`Z486_KEEP_NODE wire add_hs8  = add_a[8]  ^ add_b[8];
`Z486_KEEP_NODE wire add_hs16 = add_a[16] ^ add_b[16];
wire carry7  = add_sum33[8]  ^ add_hs8;
wire carry15 = add_sum33[16] ^ add_hs16;
wire carry31 = add_sum33[32];

// Everything else: one function of the two operands for all bits. PASS2 and the unused codes give
// src; the extensions, SIGN and the adjusts' upper bits give dst.
`Z486_KEEP_NODE wire [2:0] oth = (op == ALU_AND)  ? 3'd3 :
                                 (op == ALU_OR)   ? 3'd4 :
                                 (op == ALU_XOR)  ? 3'd5 :
                                 (op == ALU_ANDN) ? 3'd6 :
                                 is_not           ? 3'd2 :
                                 (is_extend || ext_b || is_decimal || (op == ALU_PASS)) ? 3'd0 : 3'd1;
// P2i Lab (sgrest, timing only, 2026-12-24): one gate a bit: the function's answers to {src, dst} = 11, 10, 01, 00 are made once for all bits.
`Z486_KEEP_NODE wire [3:0]  oth_t = (oth == 3'd0) ? 4'b1010 :        // dst
                                    (oth == 3'd1) ? 4'b1100 :        // src
                                    (oth == 3'd2) ? 4'b0101 :        // ~dst
                                    (oth == 3'd3) ? 4'b1000 :        // src & dst
                                    (oth == 3'd4) ? 4'b1110 :        // src | dst
                                    (oth == 3'd5) ? 4'b0110 :        // src ^ dst
                                                    4'b0010;         // dst & ~src
`Z486_KEEP_NODE wire [31:0] other = ({32{oth_t[3]}} & src & dst) | ({32{oth_t[2]}} & src & ~dst) | ({32{oth_t[1]}} & ~src & dst) | ({32{oth_t[0]}} & ~src & ~dst);

// The sign of the operand, for the sign extensions and SIGN.
wire ext_word  = is_extend && is_word;          // byte to word or dword: bits 31:8 are the extension
wire ext_dword = is_extend && is_dword;         // word to dword: bits 31:16
wire is_signed = (op == ALU_SEXT) || (op == ALU_SEXT_B);
wire is_sign   = (op == ALU_SIGN);
wire is_sextd  = (op == ALU_SEXTD);
`Z486_KEEP_NODE wire fill_7  = ext_b || ext_word || (is_sign && is_byte);
`Z486_KEEP_NODE wire fill_15 = ext_dword || (is_sign && is_word) || (is_sextd && !is_dword);
wire fill = fill_7 ? dst[7] : fill_15 ? dst[15] : dst[31];

// The result: 0 other, 1 the sum, 2 the sign, 3 zero; per group of bits.
`Z486_KEEP_NODE wire [1:0] sel_0  = arith_op ? 2'd1 : (is_sign || is_sextd) ? 2'd2 : 2'd0;       // 3:0
`Z486_KEEP_NODE wire [1:0] sel_4  = is_ascii ? 2'd3 : sel_0;                                     // 7:4
`Z486_KEEP_NODE wire [1:0] sel_8  = is_decimal ? 2'd0 :                                          // 15:8
                                    (ext_word || ext_b) ? {1'b1, !is_signed} : sel_0;
`Z486_KEEP_NODE wire [1:0] sel_16 = is_decimal ? 2'd0 :                                          // 31:16
                                    (ext_word || ext_b || ext_dword) ? {1'b1, !is_signed} :
                                    (is_sextd && !is_dword) ? 2'd3 : sel_0;
wire [31:0] sel1 = {{16{sel_16[1]}}, {8{sel_8[1]}}, {4{sel_4[1]}}, {4{sel_0[1]}}};
wire [31:0] sel0 = {{16{sel_16[0]}}, {8{sel_8[0]}}, {4{sel_4[0]}}, {4{sel_0[0]}}};
assign result = (~sel1 & ~sel0 & other) | (~sel1 & sel0 & add_sum) | (sel1 & ~sel0 & {32{fill}});
assign part_sum   = add_sum;
assign part_other = other;
assign part_fill  = fill;
assign part_fill_k = {fill_15, fill_7};
assign sel_sum    = {sel_16 == 2'd1, sel_8 == 2'd1, sel_4 == 2'd1, sel_0 == 2'd1};
assign sel_other  = {sel_16 == 2'd0, sel_8 == 2'd0, sel_4 == 2'd0, sel_0 == 2'd0};
assign sel_fill   = {sel_16 == 2'd2, sel_8 == 2'd2, sel_4 == 2'd2, sel_0 == 2'd2};

// Flags.
wire flag_byte_mode = is_byte || is_adjust;
wire [31:0] raw_result = arith_op ? add_sum :
                         ((oth == 3'd0) && (op != ALU_PASS)) || is_not ? src : other;
wire r_msb = flag_byte_mode ? raw_result[7] : (is_word ? raw_result[15] : raw_result[31]);
wire zf_byte  = raw_result[7:0] == 8'h00;
wire zf_word  = raw_result[15:0] == 16'h0000;
wire zf_dword = raw_result == 32'h0000_0000;
wire zf_result = is_dword ? zf_dword : (is_word ? zf_word : zf_byte);
wire pf_result = ~^raw_result[7:0];

// Overflow: the sum's sign differs from the signs of both operands of the adder.
wire ov7  = (add_a[7]  ^ add_sum[7])  & (add_b[7]  ^ add_sum[7]);
wire ov15 = (add_a[15] ^ add_sum[15]) & (add_b[15] ^ add_sum[15]);
wire ov31 = (add_a[31] ^ add_sum[31]) & (add_b[31] ^ add_sum[31]);
`Z486_KEEP_NODE wire [1:0] of_sel = !arith_op ? 2'd3 : flag_byte_mode ? 2'd0 : is_word ? 2'd1 : 2'd2;
wire of_arith = (of_sel == 2'd0) ? ov7 : (of_sel == 2'd1) ? ov15 : (of_sel == 2'd2) ? ov31 : 1'b0;

// Auxiliary carry: the sum's bit 4 against the two operands' (src only where the adder takes it:
// bp and bq differ).
wire af_arith = dst[4] ^ (src[4] & (bp ^ bq)) ^ add_sum[4];

// Carry: NEG's is that of the whole operand (dst not 0) at every size.
`Z486_KEEP_NODE wire [1:0] cf_sel = !((is_addfam || is_subfam) && update_carry) ? 2'd3 :
                                    is_neg ? 2'd2 : is_byte ? 2'd0 : is_word ? 2'd1 : 2'd2;
`Z486_KEEP_NODE wire cf_x = (cf_sel != 2'd3) ? is_subfam :
                            (is_extend || is_not)  ? flags[0] :
                            (op == ALU_DAA)        ? (adj_high || daa_low_carry) :
                            (op == ALU_DAS)        ? (adj_high || das_low_borrow) :
                            is_ascii               ? adj_low :
                            (is_logic && update_carry) ? 1'b0 : flags[0];
wire cf_result = ((cf_sel == 2'd0) ? carry7  : (cf_sel == 2'd1) ? carry15 :
                  (cf_sel == 2'd2) ? carry31 : 1'b0) ^ cf_x;

reg [31:0] f2;
always_comb begin
    f2 = flags;
    f2[0] = cf_result;
    if (!(is_extend || is_not)) begin
        if (!is_ascii) begin
            f2[7] = r_msb;
            f2[6] = zf_result;
            f2[2] = pf_result;
        end
        f2[11] = is_decimal ? 1'b0 : of_arith;
        f2[4]  = (is_addfam || is_subfam) ? af_arith :
                 is_adjust ? adj_low :
                 ((op == ALU_PASS) || (op == ALU_PASS2)) ? flags[4] : 1'b0;
    end
end

assign flags_out = f2;

endmodule
