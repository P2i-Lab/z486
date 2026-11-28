//
// Barrel Shifter
// Microcode-driven shifts and rotates, from SHIFT1 setup to SHIFT2 flags
//
`include "z486_platform.svh"
module shifter
    import z486_pkg::*;
(
    input  logic        clk,
    input  logic        reset_n,
    input  logic        exec,               // Execute current shift micro-op
    input  logic [6:0]  aluop,
    input  logic [6:0]  shift_aluop,        // ROM-early ALU/jump field
    input  logic [5:0]  source_field,
    input  logic [3:0]  source_class,       // Predecoded SHIFT1 operand source
    input  logic [1:0]  shift2_source,      // Predecoded SHIFT2 operand source
    input  logic        is_shift2,          // ROM-predecoded SHIFT2 control
    input  logic        captured,           // P2i Lab: SHIFT2 or SHIFT SRCREG, registered with the word
    input  logic        capture_ce,         // q_mem -> q advance
    input  logic        capture_valid,      // Upcoming q word prereads its operand
    input  logic [31:0] capture_value,      // Forwarded upcoming shift operand
    input  logic [5:0]  alu_source,

    input  logic        instr_start,        // Capture per-instruction shift state
    input  logic        instr_is_shxd_next, // D2 lookahead for SHLD/SHRD
    input  logic        carry_in,           // Carry captured at instruction start
    input  logic        shift_right,
    input  logic [2:0]  shift_operation,
    input  logic [1:0]  op_size,

    input  logic [31:0] alu_dst,
    input  logic [31:0] alu_src,
    input  logic [31:0] gpr_src_op_size,
    input  logic [31:0] gpr_dst_shift_size,
    input  logic [31:0] gpr_src_shift_size,
    input  logic [31:0] immediate,
    input  logic [31:0] ecx,
    input  logic [31:0] sigma,
    input  logic [31:0] tmpb,
    input  logic [31:0] tmpc,
    input  logic [31:0] tmpd,
    input  logic [31:0] tmpe,
    input  logic [31:0] opr_r,
    input  logic [31:0] countr,

    output logic [1:0]  data_size,
    output logic [31:0] result,
    output logic [31:0] setup_result,       // SHIFT1 result consumed by data unit
    output logic        bit_test_cf,        // Direct BITTST operand tap (bypasses barrel)
    output logic        count_nonzero,      // Captured count enables SHIFT2 commit
    output logic        flags_commit,       // SHIFT2 deferred flags are ready
    output logic        flags_we_zsp,
    output logic        flags_we_of,
    output logic        flags_cf,
    output logic        flags_of,
    output logic        flags_zf,
    output logic        flags_sf,
    output logic        flags_pf
);

logic        instr_is_shxd;
logic        instr_cf;
logic        swap;
logic [5:0]  count;       // Needs to represent 32 for LDBSLU with count zero.
logic [4:0]  count_raw_r;
logic        overflow;
logic        eq_width;
logic        eq_width_cf;
logic        set_zsp;
logic [1:0]  shift1_size;
logic [2:0]  operation;
logic [31:0] source_value;
logic [31:0] alu_value;
logic [31:0] shift2_operand_r;

// P2i Lab: registered in ucode_rom with the word (the same decode of the same fields).
wire use_captured_source = captured;
// synthesis translate_off
logic p2i_cap_on = 1'b0;    // from the first executed word on (the ROM registers are loaded)
always @(posedge clk) begin
    if (exec)
        p2i_cap_on <= 1'b1;
    if (reset_n && p2i_cap_on &&
        (captured !== (is_shift2 || ((aluop == ALUJMP_SHIFT) && (source_class == 4'd3)))))
        $fatal(1, "P2I SHIFT CAPTURED MISMATCH: aluop=%02x class=%0d captured=%0d",
               aluop, source_class, captured);
end
// synthesis translate_on
wire [5:0] width = op_size == 2'd0 ? 6'd8 :
                   op_size == 2'd1 ? 6'd16 : 6'd32;
wire dst_sign = op_size == 2'd0 ? alu_dst[7] :
                op_size == 2'd1 ? alu_dst[15] : alu_dst[31];

// P2i Lab (study 7, alu7-dsdup): the same select twice, kept, to split its fanout (38): the port
// (the data unit's two shift-size GPR reads) and the shifter's own taps ("P2I DSDUP MISMATCH")
`Z486_KEEP_NODE wire [1:0] data_size_rd  = use_captured_source ? shift1_size : op_size;
`Z486_KEEP_NODE wire [1:0] data_size_own = use_captured_source ? shift1_size : op_size;
assign data_size = data_size_rd;
assign count_nonzero = count_raw_r != 5'd0;

always_ff @(posedge clk) begin
    if (!reset_n) begin
        instr_is_shxd <= 1'b0;
        instr_cf      <= 1'b0;
    end else if (instr_start) begin
        instr_is_shxd <= instr_is_shxd_next;
        instr_cf      <= carry_in;
    end
end

always_ff @(posedge clk) begin
    if (!reset_n)
        shift2_operand_r <= 32'd0;
    else if (capture_ce && capture_valid)
        shift2_operand_r <= capture_value;
end

// P2i Lab (timing study 5, fwd5-shop): the source operand without its GPR term. The old
// case's DSTREG entry (class 4'd2: gpr_dst_shift_size) is selected by src_is_gpr at the last
// level of high_word / low_word below; src_other is the old case with that entry removed (class
// 2 falls to the default), so source_value = src_is_gpr ? gpr_dst_shift_size : src_other is the
// old value for every class and captured. Checked in simulation ("P2I SHOP MISMATCH").
wire src_is_gpr = !use_captured_source && (source_class == 4'd2);
logic [31:0] src_other;
always_comb begin
    if (use_captured_source) begin
        src_other = shift2_operand_r;
    end else begin
        case (source_class)
            4'd1:    src_other = sigma;
            // The only DSTREG source sites are BITTST, whose operand width is
            // the same width already selected for the shifter ALU operand.
            // P2i Lab: 4'd2 (DSTREG: gpr_dst_shift_size) is src_is_gpr (fwd5-shop).
            4'd4:    src_other = immediate;
            4'd5:    src_other = tmpb;
            4'd6:    src_other = tmpc;
            4'd7:    src_other = tmpd;
            4'd8:    src_other = tmpe;
            4'd9:    src_other = opr_r;
            4'd10:   src_other = countr;
            4'd11:   src_other = 32'hffff_ffff;
            default: src_other = 32'd0;
        endcase
    end
end

// synthesis translate_off
// Prove that moving the only plain SRCREG SHIFT operands and widths to the
// existing preread registers preserves the former live values.
always @(posedge clk)
    if (reset_n && exec && (aluop == ALUJMP_SHIFT) &&
        (source_class == 4'd3)) begin
        if (shift2_operand_r !== gpr_src_op_size)
            $fatal(1, "SRCREG SHIFT PREREAD MISMATCH: captured=%08x live=%08x",
                   shift2_operand_r, gpr_src_op_size);
        if (shift1_size !== op_size)
            $fatal(1, "SRCREG SHIFT SIZE MISMATCH: captured=%x live=%x",
                   shift1_size, op_size);
    end
always @(posedge clk)
    if (reset_n && exec && (aluop == ALUJMP_BITTST) &&
        (source_class == 4'd2) && (data_size_own != op_size))
        $fatal(1, "BITTST DSTREG source/ALU width mismatch");
// synthesis translate_on

// P2i Lab (fwd5-shop): the ALU operand without its two GPR terms: alu_other is the old alu_value
// case with DSTREG and SRCREG removed (they fall to the default); alu_is_gpr / alu_is_src select
// the forwarded reads at the last level instead. Every other entry is unchanged.
wire alu_is_gpr = (alu_source == ALUSRC_DSTREG) || (alu_source == ALUSRC_SRCREG);
wire alu_is_src = (alu_source == ALUSRC_SRCREG);
logic [31:0] alu_other;
always_comb begin
    case (alu_source)
        ALUSRC_CONST_0:      alu_other = 32'd0;
        ALUSRC_TMPC:         alu_other = tmpc;
        ALUSRC_TMPD:         alu_other = tmpd;
        ALUSRC_TMPB:         alu_other = tmpb;
        // P2i Lab: DSTREG / SRCREG are alu_is_gpr / alu_is_src (fwd5-shop).
        ALUSRC_ECX:          alu_other = ecx;
        ALUSRC_IMM:          alu_other = immediate;
        ALUSRC_BITS_V:       alu_other = data_size_own == 2'd0 ? 32'd7 :
                                         data_size_own == 2'd2 ? 32'd31 : 32'd15;
        ALUSRC_CONST_1:      alu_other = 32'd1;
        ALUSRC_CONST_3:      alu_other = 32'd3;
        ALUSRC_CONST_7:      alu_other = 32'd7;
        ALUSRC_CONST_1FF:    alu_other = 32'h0000_01ff;
        ALUSRC_CONST_4000:   alu_other = 32'h0000_4000;
        ALUSRC_CONST_F0000:  alu_other = 32'h000f_0000;
        ALUSRC_MASK16:       alu_other = 32'h0000_ffff;
        ALUSRC_CONST_FFFF0000: alu_other = 32'hffff_0000;
        default:             alu_other = 32'd0;
    endcase
end

// P2i Lab (fwd5-shop): high_word = swap ? alu_value : source_value and low_word = swap ?
// source_value : alu_value, with the swap folded into the selects so that the forwarded GPR
// reads (the late inputs) meet one LUT before the shift_input packing. The non-GPR candidates
// are pre-selected by swap in two kept nodes; a GPR pick overrides them at the last level:
//   swap = 1: high = the ALU operand (GPR if alu_is_gpr: SRCREG if alu_is_src, else DSTREG),
//             low  = the source operand (GPR = DSTREG if src_is_gpr);
//   swap = 0: high = the source operand, low = the ALU operand.
// Every select is a flop (swap, captured, source_class, alu_source).
`Z486_KEEP_NODE wire [31:0] pre_hi = swap ? alu_other : src_other;
`Z486_KEEP_NODE wire [31:0] pre_lo = swap ? src_other : alu_other;
wire hi_gpr = swap ? alu_is_gpr : src_is_gpr;
wire hi_src = swap && alu_is_src;
wire lo_gpr = swap ? src_is_gpr : alu_is_gpr;
wire lo_src = !swap && alu_is_src;
wire [31:0] high_word = hi_gpr ? (hi_src ? gpr_src_shift_size : gpr_dst_shift_size) : pre_hi;
wire [31:0] low_word  = lo_gpr ? (lo_src ? gpr_src_shift_size : gpr_dst_shift_size) : pre_lo;
// P2i Lab: the two operands as before. alu_value feeds bit_test_cf; source_value has no other
// reader now (high_word / low_word select directly) and stays for the check and for debugging.
assign alu_value    = alu_is_gpr ? (alu_is_src ? gpr_src_shift_size : gpr_dst_shift_size) : alu_other;
assign source_value = src_is_gpr ? gpr_dst_shift_size : src_other;

// synthesis translate_off
// P2i Lab: check of fwd5-shop ("P2I SHOP MISMATCH"). p2i_shop_sv_ref / p2i_shop_av_ref are the
// old source_value and alu_value always_comb blocks (base shifter.sv:113-133 and 154-176, only
// the target renamed), p2i_shop_hi_ref / p2i_shop_lo_ref the old high_word / low_word lines.
// Both forms are combinational functions of the same current signals (no state): compared on
// every clock edge, in or out of reset, with no start-up phase, so testbench writes after reset
// and uninitialised registers cannot upset the compare. The X guard matters only in a 4-state
// simulator (swap and the ROM output fields have no reset; Verilator is 2-state). The case codes
// the proof uses (DSTREG and SRCREG distinct from each other and from the other 15 items) are
// asserted at time 0. Coverage, printed by a final block (only on benches whose main calls
// final()): edges on which the high / low word took a GPR read while the two reads differed.
logic [31:0] p2i_shop_sv_ref;
logic [31:0] p2i_shop_av_ref;
always_comb begin
    if (use_captured_source) begin
        p2i_shop_sv_ref = shift2_operand_r;
    end else begin
        case (source_class)
            4'd1:    p2i_shop_sv_ref = sigma;
            // The only DSTREG source sites are BITTST, whose operand width is
            // the same width already selected for the shifter ALU operand.
            4'd2:    p2i_shop_sv_ref = gpr_dst_shift_size;
            4'd4:    p2i_shop_sv_ref = immediate;
            4'd5:    p2i_shop_sv_ref = tmpb;
            4'd6:    p2i_shop_sv_ref = tmpc;
            4'd7:    p2i_shop_sv_ref = tmpd;
            4'd8:    p2i_shop_sv_ref = tmpe;
            4'd9:    p2i_shop_sv_ref = opr_r;
            4'd10:   p2i_shop_sv_ref = countr;
            4'd11:   p2i_shop_sv_ref = 32'hffff_ffff;
            default: p2i_shop_sv_ref = 32'd0;
        endcase
    end
end
always_comb begin
    case (alu_source)
        ALUSRC_CONST_0:      p2i_shop_av_ref = 32'd0;
        ALUSRC_TMPC:         p2i_shop_av_ref = tmpc;
        ALUSRC_TMPD:         p2i_shop_av_ref = tmpd;
        ALUSRC_TMPB:         p2i_shop_av_ref = tmpb;
        ALUSRC_DSTREG:       p2i_shop_av_ref = gpr_dst_shift_size;
        ALUSRC_SRCREG:       p2i_shop_av_ref = gpr_src_shift_size;
        ALUSRC_ECX:          p2i_shop_av_ref = ecx;
        ALUSRC_IMM:          p2i_shop_av_ref = immediate;
        ALUSRC_BITS_V:       p2i_shop_av_ref = data_size_own == 2'd0 ? 32'd7 :
                                               data_size_own == 2'd2 ? 32'd31 : 32'd15;
        ALUSRC_CONST_1:      p2i_shop_av_ref = 32'd1;
        ALUSRC_CONST_3:      p2i_shop_av_ref = 32'd3;
        ALUSRC_CONST_7:      p2i_shop_av_ref = 32'd7;
        ALUSRC_CONST_1FF:    p2i_shop_av_ref = 32'h0000_01ff;
        ALUSRC_CONST_4000:   p2i_shop_av_ref = 32'h0000_4000;
        ALUSRC_CONST_F0000:  p2i_shop_av_ref = 32'h000f_0000;
        ALUSRC_MASK16:       p2i_shop_av_ref = 32'h0000_ffff;
        ALUSRC_CONST_FFFF0000: p2i_shop_av_ref = 32'hffff_0000;
        default:             p2i_shop_av_ref = 32'd0;
    endcase
end
wire [31:0] p2i_shop_hi_ref = swap ? p2i_shop_av_ref : p2i_shop_sv_ref;
wire [31:0] p2i_shop_lo_ref = swap ? p2i_shop_sv_ref : p2i_shop_av_ref;
function automatic logic p2i_shop_other_code(input logic [5:0] c);   // one of the other 15 items
    p2i_shop_other_code = (c == ALUSRC_CONST_0) || (c == ALUSRC_TMPC) || (c == ALUSRC_TMPD) ||
                          (c == ALUSRC_TMPB) || (c == ALUSRC_ECX) || (c == ALUSRC_IMM) ||
                          (c == ALUSRC_BITS_V) || (c == ALUSRC_CONST_1) || (c == ALUSRC_CONST_3) ||
                          (c == ALUSRC_CONST_7) || (c == ALUSRC_CONST_1FF) ||
                          (c == ALUSRC_CONST_4000) || (c == ALUSRC_CONST_F0000) ||
                          (c == ALUSRC_MASK16) || (c == ALUSRC_CONST_FFFF0000);
endfunction
initial
    if ((ALUSRC_DSTREG == ALUSRC_SRCREG) || p2i_shop_other_code(ALUSRC_DSTREG) ||
        p2i_shop_other_code(ALUSRC_SRCREG))
        $fatal(1, "P2I SHOP MISMATCH: ALUSRC_DSTREG (%02x) / ALUSRC_SRCREG (%02x) share a code with another shifter ALU source",
               ALUSRC_DSTREG, ALUSRC_SRCREG);
always @(posedge clk)
    if (!$isunknown({swap, use_captured_source, source_class, alu_source}) &&
        ((high_word !== p2i_shop_hi_ref) || (low_word !== p2i_shop_lo_ref) ||
         (alu_value !== p2i_shop_av_ref) || (source_value !== p2i_shop_sv_ref)))
        $fatal(1, "P2I SHOP MISMATCH: swap=%0d captured=%0d class=%0d alusrc=%02x high=%08x ref=%08x low=%08x ref=%08x alu=%08x ref=%08x src=%08x ref=%08x",
               swap, use_captured_source, source_class, alu_source,
               high_word, p2i_shop_hi_ref, low_word, p2i_shop_lo_ref,
               alu_value, p2i_shop_av_ref, source_value, p2i_shop_sv_ref);
longint p2i_shop_edges = 0, p2i_shop_hd = 0, p2i_shop_hs = 0, p2i_shop_ld = 0, p2i_shop_ls = 0;
always @(posedge clk) begin
    p2i_shop_edges <= p2i_shop_edges + 1;
    if (gpr_dst_shift_size != gpr_src_shift_size) begin
        if (hi_gpr && !hi_src)
            p2i_shop_hd <= p2i_shop_hd + 1;
        if (hi_gpr && hi_src)
            p2i_shop_hs <= p2i_shop_hs + 1;
        if (lo_gpr && !lo_src)
            p2i_shop_ld <= p2i_shop_ld + 1;
        if (lo_gpr && lo_src)
            p2i_shop_ls <= p2i_shop_ls + 1;
    end
end
final $display("[shifter] shop coverage: %0d edges; with the two GPR reads different: high word DSTREG %0d, SRCREG %0d; low word DSTREG %0d, SRCREG %0d",
               p2i_shop_edges, p2i_shop_hd, p2i_shop_hs, p2i_shop_ld, p2i_shop_ls);
// synthesis translate_on

// A 16-bit SHLD/SHRD count of 17..31 shifts the 48-bit pattern dest:src:src
// (SHLD) or src:src:dest (SHRD) on the 386/486, so bits shifted past the
// source come from the source again (checked against 386 SingleStepTests).
// SHRD gets the second source copy above the destination; SHLD puts src:src
// in the upper half and selects it with count 64-c, leaving the dest:src
// window and all count <= 16 taps where they were.
wire [63:0] shift_input_w = !instr_is_shxd ? {high_word, low_word[15:0]} :
                            swap ? {low_word[15:0], low_word[15:0],
                                    high_word[15:0], low_word[15:0]} :
                                   {16'd0, high_word[15:0], high_word[15:0],
                                    low_word[15:0]};
wire [63:0] shift_input = data_size_own == 2'd0 ? {high_word, low_word[7:0]} :
                          data_size_own == 2'd1 ? shift_input_w :
                                                {high_word, low_word};
wire [63:0] shifted = shift_input >> count;
wire        is_sar = (shift_operation == SAR) && !instr_is_shxd;
wire        low_sign = data_size_own == 2'd0 ? low_word[7] :
                       data_size_own == 2'd1 ? low_word[15] : low_word[31];
wire [31:0] sar_overflow_result = low_sign ? 32'hffff_ffff : 32'd0;
wire        last_out_lsb = shift_input[count-1];
// SHIFT2 width has only three architectural values. Spell out these taps so
// flag retirement does not infer full variable-index muxes after the barrel.
wire        last_out_msb = data_size_own == 2'd0 ? shifted[8] :
                           data_size_own == 2'd1 ? shifted[16] : shifted[32];
wire        shifted_sign = data_size_own == 2'd0 ? shifted[7] :
                           data_size_own == 2'd1 ? shifted[15] : shifted[31];
wire        shifted_next_sign = data_size_own == 2'd0 ? shifted[6] :
                                data_size_own == 2'd1 ? shifted[14] : shifted[30];
// Overflow is architecturally defined only for a count of one.  Right
// operations use a barrel count of one, while left operations are represented
// as a right shift by width-1.  Select fixed taps for those two cases instead
// of routing the 64-bit barrel result back into the OF register.
wire count1_barrel_right = count == 6'd1;
wire count1_shifted_sign_right = data_size_own == 2'd0 ? shift_input[8] :
                                     data_size_own == 2'd1 ? shift_input[16] :
                                                         shift_input[32];
wire count1_shifted_sign_left = data_size_own == 2'd0 ? shift_input[14] :
                                    data_size_own == 2'd1 ? shift_input[30] :
                                                        shift_input[62];
wire count1_shifted_next_sign_right = data_size_own == 2'd0 ? shift_input[7] :
                                          data_size_own == 2'd1 ? shift_input[15] :
                                                              shift_input[31];
wire count1_shifted_next_sign_left = data_size_own == 2'd0 ? shift_input[13] :
                                         data_size_own == 2'd1 ? shift_input[29] :
                                                             shift_input[61];
wire count1_last_out_msb_right = data_size_own == 2'd0 ? shift_input[9] :
                                    data_size_own == 2'd1 ? shift_input[17] :
                                                        shift_input[33];
wire count1_last_out_msb_left = data_size_own == 2'd0 ? shift_input[15] :
                                   data_size_own == 2'd1 ? shift_input[31] :
                                                       shift_input[63];
wire count1_shifted_sign = count1_barrel_right ? count1_shifted_sign_right :
                                                count1_shifted_sign_left;
wire count1_shifted_next_sign = count1_barrel_right ?
    count1_shifted_next_sign_right : count1_shifted_next_sign_left;
wire count1_last_out_msb = count1_barrel_right ? count1_last_out_msb_right :
                                                count1_last_out_msb_left;

// synthesis translate_off
always @(posedge clk)
    if (reset_n && exec && is_shift2 && (count_raw_r == 5'd1) &&
        ((count1_shifted_sign !== shifted_sign) ||
         (count1_shifted_next_sign !== shifted_next_sign) ||
         (count1_last_out_msb !== last_out_msb)))
        $fatal(1, "count-one fixed shift taps disagree with barrel result");
// synthesis translate_on

assign result = overflow ? (is_sar ? sar_overflow_result : 32'd0) : shifted[31:0];
// Every BITTST site uses a right-count setup with swap clear.  Its carry is
// therefore the selected low-word bit; do not route the full 64-bit barrel
// result back into the architectural flag write path.
assign bit_test_cf = alu_value[count[4:0]];
// SHIFT2 registers the barrel result on the edge that starts the one-cycle
// deferred flag retirement; Z/S/P are derived from that register during the
// retirement cycle, keeping the barrel, width selection and zero reduction
// out of the flag flops. A private copy, not SIGMA: an instruction issued
// into the shift's dead slot (a PUSH's ESP update) may write SIGMA on the
// same edge. shift1_size is the operand size captured by the SHIFT1 setup.
logic [31:0] flags_value_r;
assign flags_pf = ~^flags_value_r[7:0];
assign flags_zf = shift1_size == 2'd0 ? flags_value_r[7:0] == 8'd0 :
                  shift1_size == 2'd1 ? flags_value_r[15:0] == 16'd0 :
                                             flags_value_r[31:0] == 32'd0;
assign flags_sf = shift1_size == 2'd0 ? flags_value_r[7] :
                  shift1_size == 2'd1 ? flags_value_r[15] : flags_value_r[31];

// P2i Lab (study 7, alu7-setupao): the SHIFT1 setup as one AND-OR per bit (two LUTs after alu_dst
// instead of four): ROL / ROR / SHxD pass dst[b]; RCL takes dst[b+1] below its top bit and CF at
// the top (8 / 16 / 32 by op_size, 0 above); RCR dst[b-1] above bit 0 and CF at bit 0; SAR the
// sign of the operand size (one shared kept LUT); SHL / SHR / SAL 0. Every select is a function
// of flops. The old case is kept below as the reference of "P2I SETUPAO MISMATCH".
wire        su_pass = instr_is_shxd || (shift_operation == ROL) || (shift_operation == ROR);
wire        su_rcl  = !instr_is_shxd && (shift_operation == RCL);
wire        su_rcr  = !instr_is_shxd && (shift_operation == RCR);
wire        su_sar  = !instr_is_shxd && (shift_operation == SAR);
wire        su_s0   = (op_size == 2'd0);
wire        su_s1   = (op_size == 2'd1);
wire        su_sh   = !su_s0 && !su_s1;          // dword, and 3 as the old else-arms
`Z486_KEEP_NODE wire su_sx = (su_sar && su_s0 && alu_dst[7]) || (su_sar && su_s1 && alu_dst[15]) ||
                             (su_sar && su_sh && alu_dst[31]);
logic [31:0] su_up, su_dn, su_cf;                // functions of flops only
always_comb begin
    for (int b = 0; b < 32; b++) begin
        su_up[b] = su_rcl && ((b < 7) || ((b < 15) && !su_s0) || ((b < 31) && su_sh));
        su_dn[b] = su_rcr && (b > 0);
        su_cf[b] = (su_rcr && (b == 0)) ||
                   (su_rcl && (((b == 7) && su_s0) || ((b == 15) && su_s1) || ((b == 31) && su_sh)));
    end
end
`Z486_KEEP_NODE wire [31:0] su_l1 = ({32{su_pass}} & alu_dst) | (su_up & {1'b0, alu_dst[31:1]}) |
                                    (su_dn & {alu_dst[30:0], 1'b0});
always_comb setup_result = su_l1 | {32{su_sx}} | (su_cf & {32{instr_cf}});
// synthesis translate_off
logic [31:0] p2i_setup_old;
always_comb begin
    p2i_setup_old = alu_dst;
    if (!instr_is_shxd) begin
        case (shift_operation)
            RCL:     p2i_setup_old = op_size == 2'd0 ? {24'd0, instr_cf, alu_dst[7:1]} :
                                     op_size == 2'd1 ? {16'd0, instr_cf, alu_dst[15:1]} :
                                                          {instr_cf, alu_dst[31:1]};
            RCR:     p2i_setup_old = {alu_dst, instr_cf};
            SHL,
            SHR,
            SAL:     p2i_setup_old = 32'd0;
            SAR:     p2i_setup_old = {32{dst_sign}};
            default: p2i_setup_old = alu_dst;
        endcase
    end
end
always @(posedge clk)
    if (reset_n && !$isunknown({instr_is_shxd, shift_operation, op_size, alu_dst, instr_cf}) &&
        (setup_result !== p2i_setup_old))
        $fatal(1, "P2I SETUPAO MISMATCH: new %08h old %08h (op %0d size %0d shxd %b cf %b dst %08h)",
               setup_result, p2i_setup_old, shift_operation, op_size, instr_is_shxd, instr_cf,
               alu_dst);
always @(posedge clk)
    if (reset_n && !$isunknown({use_captured_source, shift1_size, op_size}) &&
        (data_size_own !== data_size_rd))
        $fatal(1, "P2I DSDUP MISMATCH: own %0d rd %0d", data_size_own, data_size_rd);
// synthesis translate_on

always_ff @(posedge clk) begin
    if (exec) begin
        case (shift_aluop)
            ALUJMP_SHIFT1: begin
                automatic logic [5:0] reduced_count;
                automatic logic [5:0] raw_count;
                raw_count = alu_src[4:0];
                case (op_size)
                    2'd0:    reduced_count = {3'd0, raw_count[2:0]};
                    2'd1:    reduced_count = {2'd0, raw_count[3:0]};
                    default: reduced_count = raw_count;
                endcase
                count_raw_r <= raw_count;
                shift1_size <= op_size;

                if (instr_is_shxd) begin
                    swap <= !shift_right;
                    overflow <= 1'b0;
                    // A left count past a 16-bit width selects src:src in
                    // the upper half of shift_input: 64-c.
                    count <= shift_right ? raw_count :
                             raw_count > width ? 6'd0 - raw_count :
                                                 width - raw_count;
                    operation <= shift_right ? ROR : ROL;
                    set_zsp <= 1'b1;
                end else begin
                    swap <= !shift_operation[0];
                    overflow <= raw_count >= width &&
                                (shift_operation == SHL || shift_operation == SAL ||
                                 shift_operation == SHR || shift_operation == SAR);
                    eq_width <= raw_count == width &&
                                (shift_operation == SHL || shift_operation == SAL ||
                                 shift_operation == SHR || shift_operation == SAR);
                    eq_width_cf <= shift_operation[0] ? dst_sign : alu_dst[0];
                    case (shift_operation)
                        ROL:     count <= width - reduced_count;
                        ROR:     count <= reduced_count[4:0];
                        RCL:     count <= width - raw_count[4:0];
                        RCR:     count <= raw_count[4:0];
                        SHL,
                        SAL:     count <= raw_count >= width ? 5'd31 : width - raw_count;
                        SHR:     count <= raw_count >= width ? 5'd31 : raw_count;
                        default: count <= raw_count >= width ? 5'd31 : raw_count;
                    endcase
                    operation <= shift_operation;
                    set_zsp <= shift_operation == SHL || shift_operation == SHR ||
                               shift_operation == SAR || shift_operation == SAL;
                end
            end

            ALUJMP_LDBSRM: begin
                swap <= 1'b0;
                count <= alu_src[4:0] & (width - 1'b1);
                overflow <= 1'b0;
            end
            ALUJMP_LDBSRU: begin
                swap <= 1'b0;
                count <= alu_src[4:0];
                shift1_size <= op_size;
                overflow <= 1'b0;
            end
            ALUJMP_LDBSLM: begin
                swap <= 1'b1;
                count <= width - (alu_src[4:0] & (width - 1'b1));
                overflow <= 1'b0;
            end
            ALUJMP_LDBSLU: begin
                swap <= 1'b1;
                count <= width - alu_src[4:0];
                shift1_size <= op_size;
                count_raw_r <= alu_src[4:0];
                set_zsp <= 1'b0;
                operation <= SHL;
                overflow <= 1'b0;
            end
            default: ;
        endcase
    end
end

// P2i Lab: the SHIFT2 carry flag's next value as one AND-OR of the barrel taps (timing study
// 5, fwd5-shflags). The old statements picked one of last_out_msb, last_out_lsb, shifted[0],
// shifted_sign, low_sign, eq_width_cf or 0 by instr_is_shxd, shift_right, operation, overflow
// and eq_width, after the data_size_own taps: Quartus built tap -> mux -> mux -> flop, three LUTs
// after the barrel. Here the selects (flops, or one LUT of flops for data_size_own) are spread over
// the taps: cf_g1 = the msb taps, cf_g2 = the sign taps, cf_g3 = bit 0, last_out_lsb and the
// overflow term; at most one select term is 1 and the taps' data_size_own terms are exclusive, so
// flags_cf_next is the old value for every input. Checked below ("P2I SHFLAGS MISMATCH").
wire cf_ds0   = (data_size_own == 2'd0);
wire cf_ds1   = (data_size_own == 2'd1);
wire cf_ds2   = !cf_ds0 && !cf_ds1;     // the old taps' "else" (data_size_own 2, and 3)
wire cf_shl   = (operation == SHL) || (operation == SAL);
wire cf_t_msb = instr_is_shxd ? !shift_right :
                ((cf_shl && !overflow) || (operation == RCL));
wire cf_t_lsb = instr_is_shxd ?  shift_right :
                ((((operation == SHR) || (operation == SAR)) && !overflow) || (operation == RCR));
wire cf_t_s0  = !instr_is_shxd && (operation == ROL);
wire cf_t_sg  = !instr_is_shxd && (operation == ROR);
wire cf_c     = !instr_is_shxd && overflow &&
                (((cf_shl || (operation == SHR)) && eq_width && eq_width_cf) ||
                 ((operation == SAR) && low_sign));
`Z486_KEEP_NODE wire cf_g1 = (cf_t_msb && cf_ds0 && shifted[8]) ||
                             (cf_t_msb && cf_ds1 && shifted[16]) ||
                             (cf_t_msb && cf_ds2 && shifted[32]);
`Z486_KEEP_NODE wire cf_g2 = (cf_t_sg && cf_ds0 && shifted[7]) ||
                             (cf_t_sg && cf_ds1 && shifted[15]) ||
                             (cf_t_sg && cf_ds2 && shifted[31]);
`Z486_KEEP_NODE wire cf_g3 = (cf_t_s0 && shifted[0]) || (cf_t_lsb && last_out_lsb) || cf_c;
wire flags_cf_next = cf_g1 || cf_g2 || cf_g3;

// synthesis translate_off
// P2i Lab: check of the flags_cf rewrite ("P2I SHFLAGS MISMATCH"). p2i_shflags_old is the old
// always_ff's flags_cf statements (each flags_cf write made a blocking write of
// p2i_shflags_old), kept here only. Every edge whose selects are known (always so in
// a 2-state simulator): (1) flags_cf_next equals it (a combinational identity on the current signals, in
// every cycle, so testbench writes and uninitialised registers cannot upset it); (2) at most one
// select term is 1; (3) flags_cf equals the old next state computed on the previous edge from
// the real state (enable ? p2i_shflags_old : flags_cf), which also covers the always_ff
// statement and its branch.
logic p2i_shflags_old;
always_comb begin
    if (instr_is_shxd) begin
        p2i_shflags_old = shift_right ? last_out_lsb : last_out_msb;
    end else begin
        case (operation)
            SHL,
            SAL: p2i_shflags_old = overflow ? (eq_width ? eq_width_cf : 1'b0) : last_out_msb;
            RCL: p2i_shflags_old = last_out_msb;
            SHR: p2i_shflags_old = overflow ? (eq_width ? eq_width_cf : 1'b0) : last_out_lsb;
            SAR: p2i_shflags_old = overflow ? low_sign : last_out_lsb;
            RCR: p2i_shflags_old = last_out_lsb;
            ROL: p2i_shflags_old = shifted[0];
            ROR: p2i_shflags_old = shifted_sign;
            default: p2i_shflags_old = 1'b0;
        endcase
    end
end
wire  p2i_shflags_en = reset_n && exec && is_shift2 && count_nonzero;   // the always_ff's enable
wire  p2i_shflags_known = (^{instr_is_shxd, shift_right, operation, overflow, eq_width,
                              data_size_own} !== 1'bx);
logic p2i_shflags_exp = 1'b0;
logic p2i_shflags_exp_v = 1'b0;
always @(posedge clk) begin
    if (p2i_shflags_known && (flags_cf_next !== p2i_shflags_old))
        $fatal(1, "P2I SHFLAGS MISMATCH: next new=%b old=%b (shxd=%b right=%b op=%0d ovf=%b eqw=%b eqcf=%b ds=%0d)",
               flags_cf_next, p2i_shflags_old, instr_is_shxd, shift_right, operation, overflow,
               eq_width, eq_width_cf, data_size_own);
    if (p2i_shflags_known && !$onehot0({cf_t_msb, cf_t_lsb, cf_t_s0, cf_t_sg, cf_c}))
        $fatal(1, "P2I SHFLAGS MISMATCH: select terms not exclusive: msb=%b lsb=%b s0=%b sg=%b c=%b (shxd=%b right=%b op=%0d ovf=%b)",
               cf_t_msb, cf_t_lsb, cf_t_s0, cf_t_sg, cf_c, instr_is_shxd, shift_right,
               operation, overflow);
    if (p2i_shflags_exp_v && (flags_cf !== p2i_shflags_exp))
        $fatal(1, "P2I SHFLAGS MISMATCH: register flags_cf=%b, old next state=%b",
               flags_cf, p2i_shflags_exp);
    p2i_shflags_exp <= p2i_shflags_en ? p2i_shflags_old : flags_cf;
    p2i_shflags_exp_v <= (^{reset_n, exec, is_shift2, count_nonzero} !== 1'bx) &&
                         (!p2i_shflags_en || p2i_shflags_known);
end
// synthesis translate_on

// SHIFT2 flags retire one cycle after the barrel operation. This keeps the
// barrel output out of the architectural flag-write path.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        flags_commit <= 1'b0;
    end else begin
        flags_commit <= exec && is_shift2 && count_nonzero;
        if (exec && is_shift2 && count_nonzero) begin
            flags_value_r <= result;
            flags_we_zsp <= set_zsp;
            flags_we_of <= 1'b0;
            flags_cf <= flags_cf_next;  // P2i Lab: the old per-operation selects, as one AND-OR (above)
            // P2i Lab (study 7, alu7-ofao): flags_of has its own flop below; the write enables of
            // flags_we_of are unchanged.
            if (instr_is_shxd) begin
                if (count_raw_r == 5'd1)
                    flags_we_of <= 1'b1;
            end else begin
                if (count_raw_r == 5'd1) begin
                    case (operation)
                        SHL, SHR, SAR, ROR, RCR: flags_we_of <= 1'b1;
                        default: ;
                    endcase
                end
                if ((operation == ROL) || (operation == RCL))
                    flags_we_of <= 1'b1;
            end
        end
    end
end

// P2i Lab (study 7, alu7-ofao): the SHIFT2 OF as one AND-OR after the barrel taps, in its own flop
// with an enable: of_pre the count-one terms (they come from shift_input, before the barrel),
// then ROL / RCL on the barrel taps; of_en the old write condition ("P2I OFAO MISMATCH").
wire of_t_rol = !instr_is_shxd && (operation == ROL);
wire of_t_rcl = !instr_is_shxd && (operation == RCL);
`Z486_KEEP_NODE wire of_pre =
    (instr_is_shxd && shift_right && (count1_shifted_sign ^ count1_shifted_next_sign)) ||
    (instr_is_shxd && !shift_right && (count1_shifted_sign ^ count1_last_out_msb)) ||
    (!instr_is_shxd && (operation == SHL) && (count1_shifted_sign ^ count1_last_out_msb)) ||
    (!instr_is_shxd && (operation == SHR) && low_sign) ||
    (!instr_is_shxd && ((operation == ROR) || (operation == RCR)) &&
     (count1_shifted_sign ^ count1_shifted_next_sign));
wire of_next = of_pre || (of_t_rol && (shifted_sign ^ shifted[0])) ||
                         (of_t_rcl && (shifted_sign ^ last_out_msb));
wire of_en = reset_n && exec && is_shift2 && count_nonzero &&
             (((count_raw_r == 5'd1) && (instr_is_shxd || (operation == SHL) || (operation == SHR) ||
                                         (operation == SAR) || (operation == ROR) ||
                                         (operation == RCR))) || of_t_rol || of_t_rcl);
always_ff @(posedge clk)
    if (of_en)
        flags_of <= of_next;
// synthesis translate_off
// The old statements, writing a reference flop; checked after each write.
logic p2i_of_ref = 1'b0;
logic p2i_of_chk = 1'b0;
wire  p2i_of_old_en = reset_n && exec && is_shift2 && count_nonzero &&
                      ((instr_is_shxd && (count_raw_r == 5'd1)) ||
                       (!instr_is_shxd && (count_raw_r == 5'd1) &&
                        ((operation == SHL) || (operation == SHR) || (operation == SAR) ||
                         (operation == ROR) || (operation == RCR))) ||
                       (!instr_is_shxd && ((operation == ROL) || (operation == RCL))));
always @(posedge clk) begin
    if (reset_n && exec && is_shift2 && count_nonzero) begin
        if (instr_is_shxd) begin
            if (count_raw_r == 5'd1)
                p2i_of_ref <= shift_right ? (count1_shifted_sign ^ count1_shifted_next_sign)
                                          : (count1_shifted_sign ^ count1_last_out_msb);
        end else begin
            if (count_raw_r == 5'd1) begin
                case (operation)
                    SHL:      p2i_of_ref <= count1_shifted_sign ^ count1_last_out_msb;
                    SHR:      p2i_of_ref <= low_sign;
                    SAR:      p2i_of_ref <= 1'b0;
                    ROR, RCR: p2i_of_ref <= count1_shifted_sign ^ count1_shifted_next_sign;
                    default: ;
                endcase
            end
            if (operation == ROL) p2i_of_ref <= shifted_sign ^ shifted[0];
            if (operation == RCL) p2i_of_ref <= shifted_sign ^ last_out_msb;
        end
    end
    p2i_of_chk <= of_en;
    if (reset_n && !$isunknown({exec, is_shift2, count_nonzero, instr_is_shxd, operation, count_raw_r}) &&
        (of_en !== p2i_of_old_en))
        $fatal(1, "P2I OFAO MISMATCH: write enable new %b old %b (op %0d shxd %b count %0d)",
               of_en, p2i_of_old_en, operation, instr_is_shxd, count_raw_r);
    if (p2i_of_chk && (flags_of !== p2i_of_ref))
        $fatal(1, "P2I OFAO MISMATCH: OF new %b reference %b (op %0d shxd %b)",
               flags_of, p2i_of_ref, operation, instr_is_shxd);
end
// synthesis translate_on

// synthesis translate_off
logic [31:0] shift2_live_reference;
always_comb begin
    case (shift2_source)
        2'd0:    shift2_live_reference = tmpc;
        2'd1:    shift2_live_reference = tmpe;
        2'd2:    shift2_live_reference = sigma;
        2'd3:    shift2_live_reference = gpr_src_shift_size;
        default: shift2_live_reference = 32'd0;
    endcase
end
always @(posedge clk)
    if (reset_n && exec && is_shift2 &&
        (shift2_operand_r !== shift2_live_reference))
        $fatal(1, "SHIFT2 OPERAND CAPTURE MISMATCH: captured=%08x live=%08x source=%0d",
               shift2_operand_r, shift2_live_reference, shift2_source);
always @(posedge clk)
    if (reset_n && exec && (shift_aluop == ALUJMP_SHIFT2) &&
        source_field != SRC_TMPC && source_field != SRC_TMPE &&
        source_field != SRC_SIGMA && source_field != SRC_SRCREG)
        $fatal(1, "SHIFT2 source outside ROM predecode inventory: %02x", source_field);
always @(posedge clk)
    if (reset_n && exec && (aluop == ALUJMP_BITTST) &&
        (bit_test_cf !== result[0]))
        $fatal(1, "BITTST DIRECT CARRY MISMATCH: direct=%b barrel=%b",
               bit_test_cf, result[0]);
// synthesis translate_on

endmodule
