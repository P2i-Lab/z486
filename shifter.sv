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
    input  logic [3:0]  pre_terms,          // P2i Lab (shclass): {ALU SRCREG, ALU GPR, src OPR_R, src GPR}, registered
    input  logic        capture_ce,         // q_mem -> q advance
    input  logic        capture_valid,      // Upcoming q word prereads its operand
    input  logic [31:0] capture_value,      // Forwarded upcoming shift operand
    input  logic [5:0]  alu_source,

    input  logic        instr_start,        // Capture per-instruction shift state
    input  logic        instr_is_shxd_next, // D2 lookahead for SHLD/SHRD
`ifdef P2I_CORE_FAST
    // P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift (decoder.sv instr_sh1w)
    input  logic        sh1c_load,          // instr_start of a one-word shift
    input  logic [4:0]  sh1c_raw_next,      //   its raw count: imm8[4:0], or 1 (D0 / D1)
    input  logic [2:0]  sh1c_op_next,       //   its operation (ModR/M.reg)
    input  logic [1:0]  sh1c_size_next,     //   its operand size
    input  logic        sh1c_fw,            // the word in q is such a shift's only word (z486.sv)
`endif
    input  logic        carry_in,           // Carry captured at instruction start
    input  logic        shift_right,
    input  logic [2:0]  shift_operation,
    input  logic [1:0]  op_size,

    input  logic [31:0] alu_dst,
    input  logic [31:0] alu_src,
    input  logic [31:0] gpr_src_op_size,
    input  logic [31:0] gpr_dst_shift_size,
    input  logic [31:0] gpr_src_shift_size,
    // P2i Lab (timing study 8, shpack): the four forwarded GPR views behind those two reads
    // (data_unit.sv: shvw_src_lo / hi, shvw_dst_lo / hi) and bit 2 of the two register selects
    input  logic [31:0] gpr_src_lo,
    input  logic [31:0] gpr_src_hi,
    input  logic [31:0] gpr_dst_lo,
    input  logic [31:0] gpr_dst_hi,
    input  logic        shpk_r2s,
    input  logic        shpk_r2d,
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
    // P2i Lab (timing study 8, sgovf): the raw barrel, the overflow flop and the overflowing fill,
    // so that SIGMA's select takes the barrel before the overflow select (data_unit.sv)
    output logic [31:0] result_barrel,
    output logic        result_ovf,
    output logic        result_fill,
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
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's only word (its SHIFT2 word 0FA / 106
// with sh1c_fw: decoder.sv instr_sh1w, z486.sv sh1c_fw_r) has no SHIFT1 result to capture: its
// operands are the register itself, the ALU operand being DSTREG in that word. ROL / ROR take
// DSTREG as the source too (class 2), SHL / SHR / SAR take 0 (class 0; SAR's sign fill joins at
// shift_input). Every other word, and the other cores, as before.
`ifdef P2I_CORE_FAST
wire sh1c_fast = sh1c_fw && is_shift2;
wire use_captured_source = captured && !sh1c_fast;
wire [3:0] src_class = sh1c_fast ? ((operation[2:1] == 2'b00) ? 4'd2 : 4'd0) : source_class;
`else
wire sh1c_fast = 1'b0;
wire use_captured_source = captured;
wire [3:0] src_class = source_class;
`endif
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

`ifdef P2I_CORE_FAST
// P2i Lab (sh1c): captured, not use_captured_source: in a one-word shift's word shift1_size is its
// op_size (both loaded on its issue edge; check "P2I SH1C MISMATCH (state)"), so data_size stays one
// LUT of flops in front of the shpack enables and the size taps.
assign data_size = captured ? shift1_size : op_size;
`else
assign data_size = use_captured_source ? shift1_size : op_size;
`endif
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
// P2i Lab (shclass, 2026-12-06): src_is_gpr, src_is_opr, alu_is_gpr and alu_is_src are flops of
// ucode_rom (q_shift_pre_r, loaded with the word from the same fields as source_class, captured
// and alu_source), so that the GPR selects and the packing enables below are one LUT closer to the
// registers; on the Fast core a one-word shift's word (sh1c_fast) still forms its source terms
// here, as src_class does above. Check SHCLASS (below the ALU terms) against the old decode.
// +p2i_shclass_break=1 (simulation only, a broken version for that check): alu_is_src takes the
// ALU GPR term (a DSTREG ALU source counts as SRCREG).
logic [3:0] shclass_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shclass_break=%d", shclass_break_sim)) shclass_break_sim = 4'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire src_is_gpr = sh1c_fast ? (operation[2:1] == 2'b00) : pre_terms[0];
`else
wire src_is_gpr = pre_terms[0];
`endif
// P2i Lab (timing study 8, shopr): class 9 (OPR_R) leaves the case too and is picked by src_is_opr
// in the swap select below (src_mem_other).
`ifdef P2I_CORE_FAST
wire src_is_opr = !sh1c_fast && pre_terms[1];
`else
wire src_is_opr = pre_terms[1];
`endif
// P2i Lab (shsel, timing, 2026-12-16): the class for the case below. The source of a one-word shift
// is DSTREG, which src_is_gpr picks after the case, or 0: the case gives 0 for both (class 2 falls to
// its default), so the operation is not looked at here. It was at the start of the longest path of
// the Fast core (kit trial z486m-fast62-s1: operation, this case, the barrel, recipe_shift_data:
// 11 levels, -6.02 ns). src_class keeps the former decode for the checks (SHOP, SHCLASS below).
// +p2i_shsel_break (simulation only, a broken version for SHOP): all ones instead of 0.
`ifdef P2I_CORE_FAST
logic shsel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shsel_break")) shsel_break_sim = 1'b1;
// synthesis translate_on
wire [3:0] src_class_o = sh1c_fast ? (shsel_break_sim ? 4'd11 : 4'd0) : source_class;
`else
wire [3:0] src_class_o = source_class;
`endif
logic [31:0] src_other;
always_comb begin
    if (use_captured_source) begin
        src_other = shift2_operand_r;
    end else begin
        case (src_class_o)
            4'd1:    src_other = sigma;
            // The only DSTREG source sites are BITTST, whose operand width is
            // the same width already selected for the shifter ALU operand.
            // P2i Lab: 4'd2 (DSTREG: gpr_dst_shift_size) is src_is_gpr (fwd5-shop).
            4'd4:    src_other = immediate;
            4'd5:    src_other = tmpb;
            4'd6:    src_other = tmpc;
            4'd7:    src_other = tmpd;
            4'd8:    src_other = tmpe;
            // P2i Lab: 4'd9 (OPR_R) is src_is_opr (shopr).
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
        (source_class == 4'd2) && (data_size != op_size))
        $fatal(1, "BITTST DSTREG source/ALU width mismatch");
// synthesis translate_on

// P2i Lab (fwd5-shop): the ALU operand without its two GPR terms: alu_other is the old alu_value
// case with DSTREG and SRCREG removed (they fall to the default); alu_is_gpr / alu_is_src select
// the forwarded reads at the last level instead. Every other entry is unchanged.
// P2i Lab (shclass): the two ALU terms are flops of ucode_rom (see src_is_gpr above).
wire alu_is_gpr = pre_terms[2];
wire alu_is_src = (shclass_break_sim == 4'd1) ? pre_terms[2] : pre_terms[3];
// synthesis translate_off
// P2i Lab: SHCLASS check (shclass), every clock edge from the first executed word on (the ROM
// registers are loaded, p2i_cap_on): the four terms equal the old decode of source_class, captured
// and alu_source (and, on the Fast core, of sh1c_fast). Coverage: executed shifter words with a GPR
// term set.
wire p2i_shc_src_gpr = !use_captured_source && (src_class == 4'd2);
wire p2i_shc_src_opr = !use_captured_source && (src_class == 4'd9);
wire p2i_shc_alu_gpr = (alu_source == ALUSRC_DSTREG) || (alu_source == ALUSRC_SRCREG);
wire p2i_shc_alu_src = (alu_source == ALUSRC_SRCREG);
integer p2i_shc_n = 0;
always @(posedge clk) begin
    if (p2i_cap_on && ({alu_is_src, alu_is_gpr, src_is_opr, src_is_gpr} !==
                       {p2i_shc_alu_src, p2i_shc_alu_gpr, p2i_shc_src_opr, p2i_shc_src_gpr}))
        $fatal(1, "P2I SHCLASS: terms %b, old %b (class %0d captured %b alu source %02x)",
               {alu_is_src, alu_is_gpr, src_is_opr, src_is_gpr},
               {p2i_shc_alu_src, p2i_shc_alu_gpr, p2i_shc_src_opr, p2i_shc_src_gpr},
               source_class, captured, alu_source);
    if (exec && (src_is_gpr || alu_is_gpr))
        p2i_shc_n <= p2i_shc_n + 1;
end
final $display("[shifter] shclass coverage: executed shifter words with a GPR term %0d", p2i_shc_n);
// synthesis translate_on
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
        ALUSRC_BITS_V:       alu_other = data_size == 2'd0 ? 32'd7 :
                                         data_size == 2'd2 ? 32'd31 : 32'd15;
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
// P2i Lab (shopr): the memory operand joins at this level, in the same LUT as the swap select.
wire [31:0] src_mem_other = src_is_opr ? opr_r : src_other;
`Z486_KEEP_NODE wire [31:0] pre_hi = swap ? alu_other : src_mem_other;
`Z486_KEEP_NODE wire [31:0] pre_lo = swap ? src_mem_other : alu_other;
wire hi_gpr = swap ? alu_is_gpr : src_is_gpr;
wire hi_src = swap && alu_is_src;
wire lo_gpr = swap ? src_is_gpr : alu_is_gpr;
wire lo_src = !swap && alu_is_src;
wire [31:0] high_word = hi_gpr ? (hi_src ? gpr_src_shift_size : gpr_dst_shift_size) : pre_hi;
wire [31:0] low_word  = lo_gpr ? (lo_src ? gpr_src_shift_size : gpr_dst_shift_size) : pre_lo;
// P2i Lab: the two operands as before. alu_value feeds bit_test_cf; source_value has no other
// reader now (high_word / low_word select directly) and stays for the check and for debugging.
assign alu_value    = alu_is_gpr ? (alu_is_src ? gpr_src_shift_size : gpr_dst_shift_size) : alu_other;
assign source_value = src_is_gpr ? gpr_dst_shift_size : src_mem_other;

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
        case (src_class)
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
        ALUSRC_BITS_V:       p2i_shop_av_ref = data_size == 2'd0 ? 32'd7 :
                                               data_size == 2'd2 ? 32'd31 : 32'd15;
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
    if (!$isunknown({swap, use_captured_source, src_class, alu_source}) &&
        ((high_word !== p2i_shop_hi_ref) || (low_word !== p2i_shop_lo_ref) ||
         (alu_value !== p2i_shop_av_ref) || (source_value !== p2i_shop_sv_ref)))
        $fatal(1, "P2I SHOP MISMATCH: swap=%0d captured=%0d class=%0d alusrc=%02x high=%08x ref=%08x low=%08x ref=%08x alu=%08x ref=%08x src=%08x ref=%08x",
               swap, use_captured_source, src_class, alu_source,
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
// P2i Lab (timing study 8, shpack): the old barrel input, kept for the check SHPACK only (the
// barrel takes shpk_input below; Quartus drops this one).
wire [63:0] shift_input_old = data_size == 2'd0 ? {high_word, low_word[7:0]} :
                              data_size == 2'd1 ? shift_input_w :
                                                    {high_word, low_word};
// P2i Lab (shpack): every bit of the barrel input is, for each value of the controls, one bit of
// one of the four GPR views, of pre_hi / pre_lo, or 0: the old size format (shvw_format), high_word
// / low_word, shift_input_w and shift_input folded into one AND-OR per bit, whose enables are
// functions of flops only (data_size, instr_is_shxd, swap, hi_gpr / hi_src / lo_gpr / lo_src and
// the two select bits). Generated by edit_b17_shpack.py, which checked it against a model of the
// old structure for every bit and every value of the controls; check SHPACK below.
wire shpk_b  = (data_size == 2'd0);
wire shpk_w  = (data_size == 2'd1);
wire shpk_d  = data_size[1];
wire shpk_wn = shpk_w && !instr_is_shxd;
wire shpk_ws = shpk_w && instr_is_shxd && swap;
wire shpk_wd = shpk_w && instr_is_shxd && !swap;
wire [63:0] shpk_input;
`Z486_KEEP_NODE wire shpk_e0 = (!shpk_b && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e1 = (lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e2 = (shpk_b && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e3 = (!lo_gpr);
`Z486_KEEP_NODE wire shpk_e4 = (!shpk_b && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e5 = (lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e6 = (shpk_b && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e7 = (shpk_b && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e8 = (shpk_b && hi_gpr && !hi_src && shpk_r2d) || (!shpk_b && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e9 = (shpk_b && !hi_gpr);
`Z486_KEEP_NODE wire shpk_e10 = (!shpk_b && !lo_gpr);
`Z486_KEEP_NODE wire shpk_e11 = (shpk_b && hi_gpr && hi_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e12 = (shpk_b && hi_gpr && hi_src && shpk_r2s) || (!shpk_b && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e13 = (shpk_w && hi_gpr && !hi_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e14 = (shpk_d && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e15 = (shpk_w && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e16 = (shpk_d && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e17 = (shpk_w && !hi_gpr);
`Z486_KEEP_NODE wire shpk_e18 = (shpk_d && !lo_gpr);
`Z486_KEEP_NODE wire shpk_e19 = (shpk_w && hi_gpr && hi_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e20 = (shpk_d && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e21 = (shpk_w && hi_gpr && hi_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e22 = (shpk_d && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e23 = ((shpk_wd || shpk_d) && hi_gpr && !hi_src && shpk_r2d) || (shpk_ws && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e24 = ((shpk_wd || shpk_d) && hi_gpr && !hi_src && !shpk_r2d) || (shpk_ws && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e25 = ((shpk_wd || shpk_d) && !hi_gpr);
`Z486_KEEP_NODE wire shpk_e26 = (shpk_wn && !hi_gpr);
`Z486_KEEP_NODE wire shpk_e27 = (shpk_ws && !lo_gpr);
`Z486_KEEP_NODE wire shpk_e28 = ((shpk_wd || shpk_d) && hi_gpr && hi_src && shpk_r2s) || (shpk_ws && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e29 = ((shpk_wd || shpk_d) && hi_gpr && hi_src && !shpk_r2s) || (shpk_ws && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e30 = (shpk_ws && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e31 = (shpk_d && hi_gpr && !hi_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e32 = (shpk_ws && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e33 = (shpk_d && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e34 = (shpk_d && !hi_gpr);
`Z486_KEEP_NODE wire shpk_e35 = (shpk_ws && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e36 = (shpk_d && hi_gpr && hi_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e37 = (shpk_ws && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e38 = (shpk_d && hi_gpr && hi_src && !shpk_r2s);
assign shpk_input[0] = (shpk_e0 && gpr_dst_hi[0]) ||
                        (shpk_e1 && gpr_dst_lo[0]) ||
                        (shpk_e2 && gpr_dst_lo[8]) ||
                        (shpk_e3 && pre_lo[0]) ||
                        (shpk_e4 && gpr_src_hi[0]) ||
                        (shpk_e5 && gpr_src_lo[0]) ||
                        (shpk_e6 && gpr_src_lo[8]);
assign shpk_input[1] = (shpk_e0 && gpr_dst_hi[1]) ||
                        (shpk_e1 && gpr_dst_lo[1]) ||
                        (shpk_e2 && gpr_dst_lo[9]) ||
                        (shpk_e3 && pre_lo[1]) ||
                        (shpk_e4 && gpr_src_hi[1]) ||
                        (shpk_e5 && gpr_src_lo[1]) ||
                        (shpk_e6 && gpr_src_lo[9]);
assign shpk_input[2] = (shpk_e0 && gpr_dst_hi[2]) ||
                        (shpk_e1 && gpr_dst_lo[2]) ||
                        (shpk_e2 && gpr_dst_lo[10]) ||
                        (shpk_e3 && pre_lo[2]) ||
                        (shpk_e4 && gpr_src_hi[2]) ||
                        (shpk_e5 && gpr_src_lo[2]) ||
                        (shpk_e6 && gpr_src_lo[10]);
assign shpk_input[3] = (shpk_e0 && gpr_dst_hi[3]) ||
                        (shpk_e1 && gpr_dst_lo[3]) ||
                        (shpk_e2 && gpr_dst_lo[11]) ||
                        (shpk_e3 && pre_lo[3]) ||
                        (shpk_e4 && gpr_src_hi[3]) ||
                        (shpk_e5 && gpr_src_lo[3]) ||
                        (shpk_e6 && gpr_src_lo[11]);
assign shpk_input[4] = (shpk_e0 && gpr_dst_hi[4]) ||
                        (shpk_e1 && gpr_dst_lo[4]) ||
                        (shpk_e2 && gpr_dst_lo[12]) ||
                        (shpk_e3 && pre_lo[4]) ||
                        (shpk_e4 && gpr_src_hi[4]) ||
                        (shpk_e5 && gpr_src_lo[4]) ||
                        (shpk_e6 && gpr_src_lo[12]);
assign shpk_input[5] = (shpk_e0 && gpr_dst_hi[5]) ||
                        (shpk_e1 && gpr_dst_lo[5]) ||
                        (shpk_e2 && gpr_dst_lo[13]) ||
                        (shpk_e3 && pre_lo[5]) ||
                        (shpk_e4 && gpr_src_hi[5]) ||
                        (shpk_e5 && gpr_src_lo[5]) ||
                        (shpk_e6 && gpr_src_lo[13]);
assign shpk_input[6] = (shpk_e0 && gpr_dst_hi[6]) ||
                        (shpk_e1 && gpr_dst_lo[6]) ||
                        (shpk_e2 && gpr_dst_lo[14]) ||
                        (shpk_e3 && pre_lo[6]) ||
                        (shpk_e4 && gpr_src_hi[6]) ||
                        (shpk_e5 && gpr_src_lo[6]) ||
                        (shpk_e6 && gpr_src_lo[14]);
assign shpk_input[7] = (shpk_e0 && gpr_dst_hi[7]) ||
                        (shpk_e1 && gpr_dst_lo[7]) ||
                        (shpk_e2 && gpr_dst_lo[15]) ||
                        (shpk_e3 && pre_lo[7]) ||
                        (shpk_e4 && gpr_src_hi[7]) ||
                        (shpk_e5 && gpr_src_lo[7]) ||
                        (shpk_e6 && gpr_src_lo[15]);
assign shpk_input[8] = (shpk_e0 && gpr_dst_hi[8]) ||
                        (shpk_e7 && gpr_dst_lo[0]) ||
                        (shpk_e8 && gpr_dst_lo[8]) ||
                        (shpk_e9 && pre_hi[0]) ||
                        (shpk_e10 && pre_lo[8]) ||
                        (shpk_e4 && gpr_src_hi[8]) ||
                        (shpk_e11 && gpr_src_lo[0]) ||
                        (shpk_e12 && gpr_src_lo[8]);
assign shpk_input[9] = (shpk_e0 && gpr_dst_hi[9]) ||
                        (shpk_e7 && gpr_dst_lo[1]) ||
                        (shpk_e8 && gpr_dst_lo[9]) ||
                        (shpk_e9 && pre_hi[1]) ||
                        (shpk_e10 && pre_lo[9]) ||
                        (shpk_e4 && gpr_src_hi[9]) ||
                        (shpk_e11 && gpr_src_lo[1]) ||
                        (shpk_e12 && gpr_src_lo[9]);
assign shpk_input[10] = (shpk_e0 && gpr_dst_hi[10]) ||
                        (shpk_e7 && gpr_dst_lo[2]) ||
                        (shpk_e8 && gpr_dst_lo[10]) ||
                        (shpk_e9 && pre_hi[2]) ||
                        (shpk_e10 && pre_lo[10]) ||
                        (shpk_e4 && gpr_src_hi[10]) ||
                        (shpk_e11 && gpr_src_lo[2]) ||
                        (shpk_e12 && gpr_src_lo[10]);
assign shpk_input[11] = (shpk_e0 && gpr_dst_hi[11]) ||
                        (shpk_e7 && gpr_dst_lo[3]) ||
                        (shpk_e8 && gpr_dst_lo[11]) ||
                        (shpk_e9 && pre_hi[3]) ||
                        (shpk_e10 && pre_lo[11]) ||
                        (shpk_e4 && gpr_src_hi[11]) ||
                        (shpk_e11 && gpr_src_lo[3]) ||
                        (shpk_e12 && gpr_src_lo[11]);
assign shpk_input[12] = (shpk_e0 && gpr_dst_hi[12]) ||
                        (shpk_e7 && gpr_dst_lo[4]) ||
                        (shpk_e8 && gpr_dst_lo[12]) ||
                        (shpk_e9 && pre_hi[4]) ||
                        (shpk_e10 && pre_lo[12]) ||
                        (shpk_e4 && gpr_src_hi[12]) ||
                        (shpk_e11 && gpr_src_lo[4]) ||
                        (shpk_e12 && gpr_src_lo[12]);
assign shpk_input[13] = (shpk_e0 && gpr_dst_hi[13]) ||
                        (shpk_e7 && gpr_dst_lo[5]) ||
                        (shpk_e8 && gpr_dst_lo[13]) ||
                        (shpk_e9 && pre_hi[5]) ||
                        (shpk_e10 && pre_lo[13]) ||
                        (shpk_e4 && gpr_src_hi[13]) ||
                        (shpk_e11 && gpr_src_lo[5]) ||
                        (shpk_e12 && gpr_src_lo[13]);
assign shpk_input[14] = (shpk_e0 && gpr_dst_hi[14]) ||
                        (shpk_e7 && gpr_dst_lo[6]) ||
                        (shpk_e8 && gpr_dst_lo[14]) ||
                        (shpk_e9 && pre_hi[6]) ||
                        (shpk_e10 && pre_lo[14]) ||
                        (shpk_e4 && gpr_src_hi[14]) ||
                        (shpk_e11 && gpr_src_lo[6]) ||
                        (shpk_e12 && gpr_src_lo[14]);
assign shpk_input[15] = (shpk_e0 && gpr_dst_hi[15]) ||
                        (shpk_e7 && gpr_dst_lo[7]) ||
                        (shpk_e8 && gpr_dst_lo[15]) ||
                        (shpk_e9 && pre_hi[7]) ||
                        (shpk_e10 && pre_lo[15]) ||
                        (shpk_e4 && gpr_src_hi[15]) ||
                        (shpk_e11 && gpr_src_lo[7]) ||
                        (shpk_e12 && gpr_src_lo[15]);
assign shpk_input[16] = (shpk_e13 && gpr_dst_hi[0]) ||
                        (shpk_e14 && gpr_dst_hi[16]) ||
                        (shpk_e15 && gpr_dst_lo[0]) ||
                        (shpk_e16 && gpr_dst_lo[16]) ||
                        (shpk_e17 && pre_hi[0]) ||
                        (shpk_e9 && pre_hi[8]) ||
                        (shpk_e18 && pre_lo[16]) ||
                        (shpk_e19 && gpr_src_hi[0]) ||
                        (shpk_e20 && gpr_src_hi[16]) ||
                        (shpk_e21 && gpr_src_lo[0]) ||
                        (shpk_e22 && gpr_src_lo[16]);
assign shpk_input[17] = (shpk_e13 && gpr_dst_hi[1]) ||
                        (shpk_e14 && gpr_dst_hi[17]) ||
                        (shpk_e15 && gpr_dst_lo[1]) ||
                        (shpk_e16 && gpr_dst_lo[17]) ||
                        (shpk_e17 && pre_hi[1]) ||
                        (shpk_e9 && pre_hi[9]) ||
                        (shpk_e18 && pre_lo[17]) ||
                        (shpk_e19 && gpr_src_hi[1]) ||
                        (shpk_e20 && gpr_src_hi[17]) ||
                        (shpk_e21 && gpr_src_lo[1]) ||
                        (shpk_e22 && gpr_src_lo[17]);
assign shpk_input[18] = (shpk_e13 && gpr_dst_hi[2]) ||
                        (shpk_e14 && gpr_dst_hi[18]) ||
                        (shpk_e15 && gpr_dst_lo[2]) ||
                        (shpk_e16 && gpr_dst_lo[18]) ||
                        (shpk_e17 && pre_hi[2]) ||
                        (shpk_e9 && pre_hi[10]) ||
                        (shpk_e18 && pre_lo[18]) ||
                        (shpk_e19 && gpr_src_hi[2]) ||
                        (shpk_e20 && gpr_src_hi[18]) ||
                        (shpk_e21 && gpr_src_lo[2]) ||
                        (shpk_e22 && gpr_src_lo[18]);
assign shpk_input[19] = (shpk_e13 && gpr_dst_hi[3]) ||
                        (shpk_e14 && gpr_dst_hi[19]) ||
                        (shpk_e15 && gpr_dst_lo[3]) ||
                        (shpk_e16 && gpr_dst_lo[19]) ||
                        (shpk_e17 && pre_hi[3]) ||
                        (shpk_e9 && pre_hi[11]) ||
                        (shpk_e18 && pre_lo[19]) ||
                        (shpk_e19 && gpr_src_hi[3]) ||
                        (shpk_e20 && gpr_src_hi[19]) ||
                        (shpk_e21 && gpr_src_lo[3]) ||
                        (shpk_e22 && gpr_src_lo[19]);
assign shpk_input[20] = (shpk_e13 && gpr_dst_hi[4]) ||
                        (shpk_e14 && gpr_dst_hi[20]) ||
                        (shpk_e15 && gpr_dst_lo[4]) ||
                        (shpk_e16 && gpr_dst_lo[20]) ||
                        (shpk_e17 && pre_hi[4]) ||
                        (shpk_e9 && pre_hi[12]) ||
                        (shpk_e18 && pre_lo[20]) ||
                        (shpk_e19 && gpr_src_hi[4]) ||
                        (shpk_e20 && gpr_src_hi[20]) ||
                        (shpk_e21 && gpr_src_lo[4]) ||
                        (shpk_e22 && gpr_src_lo[20]);
assign shpk_input[21] = (shpk_e13 && gpr_dst_hi[5]) ||
                        (shpk_e14 && gpr_dst_hi[21]) ||
                        (shpk_e15 && gpr_dst_lo[5]) ||
                        (shpk_e16 && gpr_dst_lo[21]) ||
                        (shpk_e17 && pre_hi[5]) ||
                        (shpk_e9 && pre_hi[13]) ||
                        (shpk_e18 && pre_lo[21]) ||
                        (shpk_e19 && gpr_src_hi[5]) ||
                        (shpk_e20 && gpr_src_hi[21]) ||
                        (shpk_e21 && gpr_src_lo[5]) ||
                        (shpk_e22 && gpr_src_lo[21]);
assign shpk_input[22] = (shpk_e13 && gpr_dst_hi[6]) ||
                        (shpk_e14 && gpr_dst_hi[22]) ||
                        (shpk_e15 && gpr_dst_lo[6]) ||
                        (shpk_e16 && gpr_dst_lo[22]) ||
                        (shpk_e17 && pre_hi[6]) ||
                        (shpk_e9 && pre_hi[14]) ||
                        (shpk_e18 && pre_lo[22]) ||
                        (shpk_e19 && gpr_src_hi[6]) ||
                        (shpk_e20 && gpr_src_hi[22]) ||
                        (shpk_e21 && gpr_src_lo[6]) ||
                        (shpk_e22 && gpr_src_lo[22]);
assign shpk_input[23] = (shpk_e13 && gpr_dst_hi[7]) ||
                        (shpk_e14 && gpr_dst_hi[23]) ||
                        (shpk_e15 && gpr_dst_lo[7]) ||
                        (shpk_e16 && gpr_dst_lo[23]) ||
                        (shpk_e17 && pre_hi[7]) ||
                        (shpk_e9 && pre_hi[15]) ||
                        (shpk_e18 && pre_lo[23]) ||
                        (shpk_e19 && gpr_src_hi[7]) ||
                        (shpk_e20 && gpr_src_hi[23]) ||
                        (shpk_e21 && gpr_src_lo[7]) ||
                        (shpk_e22 && gpr_src_lo[23]);
assign shpk_input[24] = (shpk_e13 && gpr_dst_hi[8]) ||
                        (shpk_e14 && gpr_dst_hi[24]) ||
                        (shpk_e15 && gpr_dst_lo[8]) ||
                        (shpk_e16 && gpr_dst_lo[24]) ||
                        (shpk_e17 && pre_hi[8]) ||
                        (shpk_e9 && pre_hi[16]) ||
                        (shpk_e18 && pre_lo[24]) ||
                        (shpk_e19 && gpr_src_hi[8]) ||
                        (shpk_e20 && gpr_src_hi[24]) ||
                        (shpk_e21 && gpr_src_lo[8]) ||
                        (shpk_e22 && gpr_src_lo[24]);
assign shpk_input[25] = (shpk_e13 && gpr_dst_hi[9]) ||
                        (shpk_e14 && gpr_dst_hi[25]) ||
                        (shpk_e15 && gpr_dst_lo[9]) ||
                        (shpk_e16 && gpr_dst_lo[25]) ||
                        (shpk_e17 && pre_hi[9]) ||
                        (shpk_e9 && pre_hi[17]) ||
                        (shpk_e18 && pre_lo[25]) ||
                        (shpk_e19 && gpr_src_hi[9]) ||
                        (shpk_e20 && gpr_src_hi[25]) ||
                        (shpk_e21 && gpr_src_lo[9]) ||
                        (shpk_e22 && gpr_src_lo[25]);
assign shpk_input[26] = (shpk_e13 && gpr_dst_hi[10]) ||
                        (shpk_e14 && gpr_dst_hi[26]) ||
                        (shpk_e15 && gpr_dst_lo[10]) ||
                        (shpk_e16 && gpr_dst_lo[26]) ||
                        (shpk_e17 && pre_hi[10]) ||
                        (shpk_e9 && pre_hi[18]) ||
                        (shpk_e18 && pre_lo[26]) ||
                        (shpk_e19 && gpr_src_hi[10]) ||
                        (shpk_e20 && gpr_src_hi[26]) ||
                        (shpk_e21 && gpr_src_lo[10]) ||
                        (shpk_e22 && gpr_src_lo[26]);
assign shpk_input[27] = (shpk_e13 && gpr_dst_hi[11]) ||
                        (shpk_e14 && gpr_dst_hi[27]) ||
                        (shpk_e15 && gpr_dst_lo[11]) ||
                        (shpk_e16 && gpr_dst_lo[27]) ||
                        (shpk_e17 && pre_hi[11]) ||
                        (shpk_e9 && pre_hi[19]) ||
                        (shpk_e18 && pre_lo[27]) ||
                        (shpk_e19 && gpr_src_hi[11]) ||
                        (shpk_e20 && gpr_src_hi[27]) ||
                        (shpk_e21 && gpr_src_lo[11]) ||
                        (shpk_e22 && gpr_src_lo[27]);
assign shpk_input[28] = (shpk_e13 && gpr_dst_hi[12]) ||
                        (shpk_e14 && gpr_dst_hi[28]) ||
                        (shpk_e15 && gpr_dst_lo[12]) ||
                        (shpk_e16 && gpr_dst_lo[28]) ||
                        (shpk_e17 && pre_hi[12]) ||
                        (shpk_e9 && pre_hi[20]) ||
                        (shpk_e18 && pre_lo[28]) ||
                        (shpk_e19 && gpr_src_hi[12]) ||
                        (shpk_e20 && gpr_src_hi[28]) ||
                        (shpk_e21 && gpr_src_lo[12]) ||
                        (shpk_e22 && gpr_src_lo[28]);
assign shpk_input[29] = (shpk_e13 && gpr_dst_hi[13]) ||
                        (shpk_e14 && gpr_dst_hi[29]) ||
                        (shpk_e15 && gpr_dst_lo[13]) ||
                        (shpk_e16 && gpr_dst_lo[29]) ||
                        (shpk_e17 && pre_hi[13]) ||
                        (shpk_e9 && pre_hi[21]) ||
                        (shpk_e18 && pre_lo[29]) ||
                        (shpk_e19 && gpr_src_hi[13]) ||
                        (shpk_e20 && gpr_src_hi[29]) ||
                        (shpk_e21 && gpr_src_lo[13]) ||
                        (shpk_e22 && gpr_src_lo[29]);
assign shpk_input[30] = (shpk_e13 && gpr_dst_hi[14]) ||
                        (shpk_e14 && gpr_dst_hi[30]) ||
                        (shpk_e15 && gpr_dst_lo[14]) ||
                        (shpk_e16 && gpr_dst_lo[30]) ||
                        (shpk_e17 && pre_hi[14]) ||
                        (shpk_e9 && pre_hi[22]) ||
                        (shpk_e18 && pre_lo[30]) ||
                        (shpk_e19 && gpr_src_hi[14]) ||
                        (shpk_e20 && gpr_src_hi[30]) ||
                        (shpk_e21 && gpr_src_lo[14]) ||
                        (shpk_e22 && gpr_src_lo[30]);
assign shpk_input[31] = (shpk_e13 && gpr_dst_hi[15]) ||
                        (shpk_e14 && gpr_dst_hi[31]) ||
                        (shpk_e15 && gpr_dst_lo[15]) ||
                        (shpk_e16 && gpr_dst_lo[31]) ||
                        (shpk_e17 && pre_hi[15]) ||
                        (shpk_e9 && pre_hi[23]) ||
                        (shpk_e18 && pre_lo[31]) ||
                        (shpk_e19 && gpr_src_hi[15]) ||
                        (shpk_e20 && gpr_src_hi[31]) ||
                        (shpk_e21 && gpr_src_lo[15]) ||
                        (shpk_e22 && gpr_src_lo[31]);
assign shpk_input[32] = (shpk_e23 && gpr_dst_hi[0]) ||
                        (shpk_e24 && gpr_dst_lo[0]) ||
                        (shpk_e25 && pre_hi[0]) ||
                        (shpk_e26 && pre_hi[16]) ||
                        (shpk_e9 && pre_hi[24]) ||
                        (shpk_e27 && pre_lo[0]) ||
                        (shpk_e28 && gpr_src_hi[0]) ||
                        (shpk_e29 && gpr_src_lo[0]);
assign shpk_input[33] = (shpk_e23 && gpr_dst_hi[1]) ||
                        (shpk_e24 && gpr_dst_lo[1]) ||
                        (shpk_e25 && pre_hi[1]) ||
                        (shpk_e26 && pre_hi[17]) ||
                        (shpk_e9 && pre_hi[25]) ||
                        (shpk_e27 && pre_lo[1]) ||
                        (shpk_e28 && gpr_src_hi[1]) ||
                        (shpk_e29 && gpr_src_lo[1]);
assign shpk_input[34] = (shpk_e23 && gpr_dst_hi[2]) ||
                        (shpk_e24 && gpr_dst_lo[2]) ||
                        (shpk_e25 && pre_hi[2]) ||
                        (shpk_e26 && pre_hi[18]) ||
                        (shpk_e9 && pre_hi[26]) ||
                        (shpk_e27 && pre_lo[2]) ||
                        (shpk_e28 && gpr_src_hi[2]) ||
                        (shpk_e29 && gpr_src_lo[2]);
assign shpk_input[35] = (shpk_e23 && gpr_dst_hi[3]) ||
                        (shpk_e24 && gpr_dst_lo[3]) ||
                        (shpk_e25 && pre_hi[3]) ||
                        (shpk_e26 && pre_hi[19]) ||
                        (shpk_e9 && pre_hi[27]) ||
                        (shpk_e27 && pre_lo[3]) ||
                        (shpk_e28 && gpr_src_hi[3]) ||
                        (shpk_e29 && gpr_src_lo[3]);
assign shpk_input[36] = (shpk_e23 && gpr_dst_hi[4]) ||
                        (shpk_e24 && gpr_dst_lo[4]) ||
                        (shpk_e25 && pre_hi[4]) ||
                        (shpk_e26 && pre_hi[20]) ||
                        (shpk_e9 && pre_hi[28]) ||
                        (shpk_e27 && pre_lo[4]) ||
                        (shpk_e28 && gpr_src_hi[4]) ||
                        (shpk_e29 && gpr_src_lo[4]);
assign shpk_input[37] = (shpk_e23 && gpr_dst_hi[5]) ||
                        (shpk_e24 && gpr_dst_lo[5]) ||
                        (shpk_e25 && pre_hi[5]) ||
                        (shpk_e26 && pre_hi[21]) ||
                        (shpk_e9 && pre_hi[29]) ||
                        (shpk_e27 && pre_lo[5]) ||
                        (shpk_e28 && gpr_src_hi[5]) ||
                        (shpk_e29 && gpr_src_lo[5]);
assign shpk_input[38] = (shpk_e23 && gpr_dst_hi[6]) ||
                        (shpk_e24 && gpr_dst_lo[6]) ||
                        (shpk_e25 && pre_hi[6]) ||
                        (shpk_e26 && pre_hi[22]) ||
                        (shpk_e9 && pre_hi[30]) ||
                        (shpk_e27 && pre_lo[6]) ||
                        (shpk_e28 && gpr_src_hi[6]) ||
                        (shpk_e29 && gpr_src_lo[6]);
assign shpk_input[39] = (shpk_e23 && gpr_dst_hi[7]) ||
                        (shpk_e24 && gpr_dst_lo[7]) ||
                        (shpk_e25 && pre_hi[7]) ||
                        (shpk_e26 && pre_hi[23]) ||
                        (shpk_e9 && pre_hi[31]) ||
                        (shpk_e27 && pre_lo[7]) ||
                        (shpk_e28 && gpr_src_hi[7]) ||
                        (shpk_e29 && gpr_src_lo[7]);
assign shpk_input[40] = (shpk_e23 && gpr_dst_hi[8]) ||
                        (shpk_e24 && gpr_dst_lo[8]) ||
                        (shpk_e25 && pre_hi[8]) ||
                        (shpk_e26 && pre_hi[24]) ||
                        (shpk_e27 && pre_lo[8]) ||
                        (shpk_e28 && gpr_src_hi[8]) ||
                        (shpk_e29 && gpr_src_lo[8]);
assign shpk_input[41] = (shpk_e23 && gpr_dst_hi[9]) ||
                        (shpk_e24 && gpr_dst_lo[9]) ||
                        (shpk_e25 && pre_hi[9]) ||
                        (shpk_e26 && pre_hi[25]) ||
                        (shpk_e27 && pre_lo[9]) ||
                        (shpk_e28 && gpr_src_hi[9]) ||
                        (shpk_e29 && gpr_src_lo[9]);
assign shpk_input[42] = (shpk_e23 && gpr_dst_hi[10]) ||
                        (shpk_e24 && gpr_dst_lo[10]) ||
                        (shpk_e25 && pre_hi[10]) ||
                        (shpk_e26 && pre_hi[26]) ||
                        (shpk_e27 && pre_lo[10]) ||
                        (shpk_e28 && gpr_src_hi[10]) ||
                        (shpk_e29 && gpr_src_lo[10]);
assign shpk_input[43] = (shpk_e23 && gpr_dst_hi[11]) ||
                        (shpk_e24 && gpr_dst_lo[11]) ||
                        (shpk_e25 && pre_hi[11]) ||
                        (shpk_e26 && pre_hi[27]) ||
                        (shpk_e27 && pre_lo[11]) ||
                        (shpk_e28 && gpr_src_hi[11]) ||
                        (shpk_e29 && gpr_src_lo[11]);
assign shpk_input[44] = (shpk_e23 && gpr_dst_hi[12]) ||
                        (shpk_e24 && gpr_dst_lo[12]) ||
                        (shpk_e25 && pre_hi[12]) ||
                        (shpk_e26 && pre_hi[28]) ||
                        (shpk_e27 && pre_lo[12]) ||
                        (shpk_e28 && gpr_src_hi[12]) ||
                        (shpk_e29 && gpr_src_lo[12]);
assign shpk_input[45] = (shpk_e23 && gpr_dst_hi[13]) ||
                        (shpk_e24 && gpr_dst_lo[13]) ||
                        (shpk_e25 && pre_hi[13]) ||
                        (shpk_e26 && pre_hi[29]) ||
                        (shpk_e27 && pre_lo[13]) ||
                        (shpk_e28 && gpr_src_hi[13]) ||
                        (shpk_e29 && gpr_src_lo[13]);
assign shpk_input[46] = (shpk_e23 && gpr_dst_hi[14]) ||
                        (shpk_e24 && gpr_dst_lo[14]) ||
                        (shpk_e25 && pre_hi[14]) ||
                        (shpk_e26 && pre_hi[30]) ||
                        (shpk_e27 && pre_lo[14]) ||
                        (shpk_e28 && gpr_src_hi[14]) ||
                        (shpk_e29 && gpr_src_lo[14]);
assign shpk_input[47] = (shpk_e23 && gpr_dst_hi[15]) ||
                        (shpk_e24 && gpr_dst_lo[15]) ||
                        (shpk_e25 && pre_hi[15]) ||
                        (shpk_e26 && pre_hi[31]) ||
                        (shpk_e27 && pre_lo[15]) ||
                        (shpk_e28 && gpr_src_hi[15]) ||
                        (shpk_e29 && gpr_src_lo[15]);
assign shpk_input[48] = (shpk_e30 && gpr_dst_hi[0]) ||
                        (shpk_e31 && gpr_dst_hi[16]) ||
                        (shpk_e32 && gpr_dst_lo[0]) ||
                        (shpk_e33 && gpr_dst_lo[16]) ||
                        (shpk_e34 && pre_hi[16]) ||
                        (shpk_e27 && pre_lo[0]) ||
                        (shpk_e35 && gpr_src_hi[0]) ||
                        (shpk_e36 && gpr_src_hi[16]) ||
                        (shpk_e37 && gpr_src_lo[0]) ||
                        (shpk_e38 && gpr_src_lo[16]);
assign shpk_input[49] = (shpk_e30 && gpr_dst_hi[1]) ||
                        (shpk_e31 && gpr_dst_hi[17]) ||
                        (shpk_e32 && gpr_dst_lo[1]) ||
                        (shpk_e33 && gpr_dst_lo[17]) ||
                        (shpk_e34 && pre_hi[17]) ||
                        (shpk_e27 && pre_lo[1]) ||
                        (shpk_e35 && gpr_src_hi[1]) ||
                        (shpk_e36 && gpr_src_hi[17]) ||
                        (shpk_e37 && gpr_src_lo[1]) ||
                        (shpk_e38 && gpr_src_lo[17]);
assign shpk_input[50] = (shpk_e30 && gpr_dst_hi[2]) ||
                        (shpk_e31 && gpr_dst_hi[18]) ||
                        (shpk_e32 && gpr_dst_lo[2]) ||
                        (shpk_e33 && gpr_dst_lo[18]) ||
                        (shpk_e34 && pre_hi[18]) ||
                        (shpk_e27 && pre_lo[2]) ||
                        (shpk_e35 && gpr_src_hi[2]) ||
                        (shpk_e36 && gpr_src_hi[18]) ||
                        (shpk_e37 && gpr_src_lo[2]) ||
                        (shpk_e38 && gpr_src_lo[18]);
assign shpk_input[51] = (shpk_e30 && gpr_dst_hi[3]) ||
                        (shpk_e31 && gpr_dst_hi[19]) ||
                        (shpk_e32 && gpr_dst_lo[3]) ||
                        (shpk_e33 && gpr_dst_lo[19]) ||
                        (shpk_e34 && pre_hi[19]) ||
                        (shpk_e27 && pre_lo[3]) ||
                        (shpk_e35 && gpr_src_hi[3]) ||
                        (shpk_e36 && gpr_src_hi[19]) ||
                        (shpk_e37 && gpr_src_lo[3]) ||
                        (shpk_e38 && gpr_src_lo[19]);
assign shpk_input[52] = (shpk_e30 && gpr_dst_hi[4]) ||
                        (shpk_e31 && gpr_dst_hi[20]) ||
                        (shpk_e32 && gpr_dst_lo[4]) ||
                        (shpk_e33 && gpr_dst_lo[20]) ||
                        (shpk_e34 && pre_hi[20]) ||
                        (shpk_e27 && pre_lo[4]) ||
                        (shpk_e35 && gpr_src_hi[4]) ||
                        (shpk_e36 && gpr_src_hi[20]) ||
                        (shpk_e37 && gpr_src_lo[4]) ||
                        (shpk_e38 && gpr_src_lo[20]);
assign shpk_input[53] = (shpk_e30 && gpr_dst_hi[5]) ||
                        (shpk_e31 && gpr_dst_hi[21]) ||
                        (shpk_e32 && gpr_dst_lo[5]) ||
                        (shpk_e33 && gpr_dst_lo[21]) ||
                        (shpk_e34 && pre_hi[21]) ||
                        (shpk_e27 && pre_lo[5]) ||
                        (shpk_e35 && gpr_src_hi[5]) ||
                        (shpk_e36 && gpr_src_hi[21]) ||
                        (shpk_e37 && gpr_src_lo[5]) ||
                        (shpk_e38 && gpr_src_lo[21]);
assign shpk_input[54] = (shpk_e30 && gpr_dst_hi[6]) ||
                        (shpk_e31 && gpr_dst_hi[22]) ||
                        (shpk_e32 && gpr_dst_lo[6]) ||
                        (shpk_e33 && gpr_dst_lo[22]) ||
                        (shpk_e34 && pre_hi[22]) ||
                        (shpk_e27 && pre_lo[6]) ||
                        (shpk_e35 && gpr_src_hi[6]) ||
                        (shpk_e36 && gpr_src_hi[22]) ||
                        (shpk_e37 && gpr_src_lo[6]) ||
                        (shpk_e38 && gpr_src_lo[22]);
assign shpk_input[55] = (shpk_e30 && gpr_dst_hi[7]) ||
                        (shpk_e31 && gpr_dst_hi[23]) ||
                        (shpk_e32 && gpr_dst_lo[7]) ||
                        (shpk_e33 && gpr_dst_lo[23]) ||
                        (shpk_e34 && pre_hi[23]) ||
                        (shpk_e27 && pre_lo[7]) ||
                        (shpk_e35 && gpr_src_hi[7]) ||
                        (shpk_e36 && gpr_src_hi[23]) ||
                        (shpk_e37 && gpr_src_lo[7]) ||
                        (shpk_e38 && gpr_src_lo[23]);
assign shpk_input[56] = (shpk_e30 && gpr_dst_hi[8]) ||
                        (shpk_e31 && gpr_dst_hi[24]) ||
                        (shpk_e32 && gpr_dst_lo[8]) ||
                        (shpk_e33 && gpr_dst_lo[24]) ||
                        (shpk_e34 && pre_hi[24]) ||
                        (shpk_e27 && pre_lo[8]) ||
                        (shpk_e35 && gpr_src_hi[8]) ||
                        (shpk_e36 && gpr_src_hi[24]) ||
                        (shpk_e37 && gpr_src_lo[8]) ||
                        (shpk_e38 && gpr_src_lo[24]);
assign shpk_input[57] = (shpk_e30 && gpr_dst_hi[9]) ||
                        (shpk_e31 && gpr_dst_hi[25]) ||
                        (shpk_e32 && gpr_dst_lo[9]) ||
                        (shpk_e33 && gpr_dst_lo[25]) ||
                        (shpk_e34 && pre_hi[25]) ||
                        (shpk_e27 && pre_lo[9]) ||
                        (shpk_e35 && gpr_src_hi[9]) ||
                        (shpk_e36 && gpr_src_hi[25]) ||
                        (shpk_e37 && gpr_src_lo[9]) ||
                        (shpk_e38 && gpr_src_lo[25]);
assign shpk_input[58] = (shpk_e30 && gpr_dst_hi[10]) ||
                        (shpk_e31 && gpr_dst_hi[26]) ||
                        (shpk_e32 && gpr_dst_lo[10]) ||
                        (shpk_e33 && gpr_dst_lo[26]) ||
                        (shpk_e34 && pre_hi[26]) ||
                        (shpk_e27 && pre_lo[10]) ||
                        (shpk_e35 && gpr_src_hi[10]) ||
                        (shpk_e36 && gpr_src_hi[26]) ||
                        (shpk_e37 && gpr_src_lo[10]) ||
                        (shpk_e38 && gpr_src_lo[26]);
assign shpk_input[59] = (shpk_e30 && gpr_dst_hi[11]) ||
                        (shpk_e31 && gpr_dst_hi[27]) ||
                        (shpk_e32 && gpr_dst_lo[11]) ||
                        (shpk_e33 && gpr_dst_lo[27]) ||
                        (shpk_e34 && pre_hi[27]) ||
                        (shpk_e27 && pre_lo[11]) ||
                        (shpk_e35 && gpr_src_hi[11]) ||
                        (shpk_e36 && gpr_src_hi[27]) ||
                        (shpk_e37 && gpr_src_lo[11]) ||
                        (shpk_e38 && gpr_src_lo[27]);
assign shpk_input[60] = (shpk_e30 && gpr_dst_hi[12]) ||
                        (shpk_e31 && gpr_dst_hi[28]) ||
                        (shpk_e32 && gpr_dst_lo[12]) ||
                        (shpk_e33 && gpr_dst_lo[28]) ||
                        (shpk_e34 && pre_hi[28]) ||
                        (shpk_e27 && pre_lo[12]) ||
                        (shpk_e35 && gpr_src_hi[12]) ||
                        (shpk_e36 && gpr_src_hi[28]) ||
                        (shpk_e37 && gpr_src_lo[12]) ||
                        (shpk_e38 && gpr_src_lo[28]);
assign shpk_input[61] = (shpk_e30 && gpr_dst_hi[13]) ||
                        (shpk_e31 && gpr_dst_hi[29]) ||
                        (shpk_e32 && gpr_dst_lo[13]) ||
                        (shpk_e33 && gpr_dst_lo[29]) ||
                        (shpk_e34 && pre_hi[29]) ||
                        (shpk_e27 && pre_lo[13]) ||
                        (shpk_e35 && gpr_src_hi[13]) ||
                        (shpk_e36 && gpr_src_hi[29]) ||
                        (shpk_e37 && gpr_src_lo[13]) ||
                        (shpk_e38 && gpr_src_lo[29]);
assign shpk_input[62] = (shpk_e30 && gpr_dst_hi[14]) ||
                        (shpk_e31 && gpr_dst_hi[30]) ||
                        (shpk_e32 && gpr_dst_lo[14]) ||
                        (shpk_e33 && gpr_dst_lo[30]) ||
                        (shpk_e34 && pre_hi[30]) ||
                        (shpk_e27 && pre_lo[14]) ||
                        (shpk_e35 && gpr_src_hi[14]) ||
                        (shpk_e36 && gpr_src_hi[30]) ||
                        (shpk_e37 && gpr_src_lo[14]) ||
                        (shpk_e38 && gpr_src_lo[30]);
assign shpk_input[63] = (shpk_e30 && gpr_dst_hi[15]) ||
                        (shpk_e31 && gpr_dst_hi[31]) ||
                        (shpk_e32 && gpr_dst_lo[15]) ||
                        (shpk_e33 && gpr_dst_lo[31]) ||
                        (shpk_e34 && pre_hi[31]) ||
                        (shpk_e27 && pre_lo[15]) ||
                        (shpk_e35 && gpr_src_hi[15]) ||
                        (shpk_e36 && gpr_src_hi[31]) ||
                        (shpk_e37 && gpr_src_lo[15]) ||
                        (shpk_e38 && gpr_src_lo[31]);
`ifdef P2I_CORE_FAST
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word SAR has 0 in the high part (class 0) where
// the two-word recipe had SHIFT1's {32{sign}}: the sign of the register at the operand size
// (shpk_sgn, a kept node on the register views; the AND-OR above is unchanged, check SHPACK) is
// ORed into the high part at that size. 0 in every other word.
`Z486_KEEP_NODE wire shpk_sgn = shpk_b ? (shpk_r2d ? gpr_dst_lo[15] : gpr_dst_lo[7]) :
                               shpk_w ? (shpk_r2d ? gpr_dst_hi[15] : gpr_dst_lo[15]) :
                                        (shpk_r2d ? gpr_dst_hi[31] : gpr_dst_lo[31]);
wire        sh1c_sar = sh1c_fast && (operation == SAR);
wire [63:0] shpk_sar_rgn = !sh1c_sar ? 64'd0 :
                           shpk_b ? 64'h0000_00ff_ffff_ff00 :
                           shpk_w ? 64'h0000_ffff_ffff_0000 : 64'hffff_ffff_0000_0000;
wire [63:0] shift_input = shpk_input | ({64{shpk_sgn}} & shpk_sar_rgn);
`else
wire [63:0] shift_input = shpk_input;
`endif
// synthesis translate_off
// P2i Lab: SHPACK check (shpack), every clock edge out of reset with known controls: the AND-OR is
// the old barrel input. A combinational identity on the current signals.
always @(posedge clk)
    if (reset_n && (^{data_size, instr_is_shxd, swap, hi_gpr, hi_src, lo_gpr, lo_src, shpk_r2s,
                      shpk_r2d} !== 1'bx) && (shpk_input !== shift_input_old))
        $fatal(1, "P2I SHPACK MISMATCH: input %016x old %016x (size %0d shxd %b swap %b hi %b%b lo %b%b r2 %b%b)",
               shpk_input, shift_input_old, data_size, instr_is_shxd, swap, hi_gpr, hi_src,
               lo_gpr, lo_src, shpk_r2s, shpk_r2d);
// synthesis translate_on
wire [63:0] shifted = shift_input >> count;
wire        is_sar = (shift_operation == SAR) && !instr_is_shxd;
wire        low_sign = data_size == 2'd0 ? low_word[7] :
                       data_size == 2'd1 ? low_word[15] : low_word[31];
wire [31:0] sar_overflow_result = low_sign ? 32'hffff_ffff : 32'd0;
wire        last_out_lsb = shift_input[count-1];
// SHIFT2 width has only three architectural values. Spell out these taps so
// flag retirement does not infer full variable-index muxes after the barrel.
wire        last_out_msb = data_size == 2'd0 ? shifted[8] :
                           data_size == 2'd1 ? shifted[16] : shifted[32];
wire        shifted_sign = data_size == 2'd0 ? shifted[7] :
                           data_size == 2'd1 ? shifted[15] : shifted[31];
wire        shifted_next_sign = data_size == 2'd0 ? shifted[6] :
                                data_size == 2'd1 ? shifted[14] : shifted[30];
// Overflow is architecturally defined only for a count of one.  Right
// operations use a barrel count of one, while left operations are represented
// as a right shift by width-1.  Select fixed taps for those two cases instead
// of routing the 64-bit barrel result back into the OF register.
wire count1_barrel_right = count == 6'd1;
wire count1_shifted_sign_right = data_size == 2'd0 ? shift_input[8] :
                                     data_size == 2'd1 ? shift_input[16] :
                                                         shift_input[32];
wire count1_shifted_sign_left = data_size == 2'd0 ? shift_input[14] :
                                    data_size == 2'd1 ? shift_input[30] :
                                                        shift_input[62];
wire count1_shifted_next_sign_right = data_size == 2'd0 ? shift_input[7] :
                                          data_size == 2'd1 ? shift_input[15] :
                                                              shift_input[31];
wire count1_shifted_next_sign_left = data_size == 2'd0 ? shift_input[13] :
                                         data_size == 2'd1 ? shift_input[29] :
                                                             shift_input[61];
wire count1_last_out_msb_right = data_size == 2'd0 ? shift_input[9] :
                                    data_size == 2'd1 ? shift_input[17] :
                                                        shift_input[33];
wire count1_last_out_msb_left = data_size == 2'd0 ? shift_input[15] :
                                   data_size == 2'd1 ? shift_input[31] :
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
// P2i Lab (sgovf): result = result_ovf ? {32{result_fill}} : result_barrel.
assign result_barrel = shifted[31:0];
assign result_ovf = overflow;
assign result_fill = is_sar && low_sign;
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
// P2i Lab (timing study 8, fvraw): flags_value_r holds the raw barrel (shifted[31:0]) and
// fv_ovf_r / fv_fill_r the overflow and its fill, written together: the old register's value is
// fv_ovf_r ? {32{fv_fill_r}} : flags_value_r (result's overflow select, moved after the flop).
// An all-equal value has even parity in its low byte, is zero at any width iff the fill is 0, and
// has the fill as its sign. Check FVRAW below.
logic [31:0] flags_value_r;
logic        fv_ovf_r, fv_fill_r;
// P2i Lab (sh1c, the Fast core, 2026-12-05): Z / S at the size of the shift whose value
// flags_value_r holds (fv_size_r, written with it): a one-word shift issued on an older shift's RNI
// edge loads shift1_size on the edge that starts the older shift's flag retirement.
// +p2i_sh1c_brksize (simulation, a broken version for the check) takes shift1_size again. The
// other cores load no SHIFT1 state at an issue and keep shift1_size.
`ifdef P2I_CORE_FAST
logic [1:0]  fv_size_r;
logic        sh1c_brksize_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sh1c_brksize")) sh1c_brksize_sim = 1'b1;
// synthesis translate_on
wire  [1:0]  fv_size = sh1c_brksize_sim ? shift1_size : fv_size_r;
`else
wire  [1:0]  fv_size = shift1_size;
`endif
wire fv_zf_raw = fv_size == 2'd0 ? flags_value_r[7:0] == 8'd0 :
                 fv_size == 2'd1 ? flags_value_r[15:0] == 16'd0 :
                                        flags_value_r[31:0] == 32'd0;
wire fv_sf_raw = fv_size == 2'd0 ? flags_value_r[7] :
                 fv_size == 2'd1 ? flags_value_r[15] : flags_value_r[31];
assign flags_pf = fv_ovf_r ? 1'b1 : ~^flags_value_r[7:0];
assign flags_zf = fv_ovf_r ? !fv_fill_r : fv_zf_raw;
assign flags_sf = fv_ovf_r ? fv_fill_r : fv_sf_raw;

always_comb begin
    setup_result = alu_dst;
    if (!instr_is_shxd) begin
        case (shift_operation)
            // Width is only 8/16/32: fixed taps avoid a width-dependent
            // bit-placement mux and mask/shift chain in SHIFT1 setup.
            RCL:     setup_result = op_size == 2'd0 ? {24'd0, instr_cf, alu_dst[7:1]} :
                                    op_size == 2'd1 ? {16'd0, instr_cf, alu_dst[15:1]} :
                                                         {instr_cf, alu_dst[31:1]};
            RCR:     setup_result = {alu_dst, instr_cf};
            SHL,
            SHR,
            SAL:     setup_result = 32'd0;
            SAR:     setup_result = {32{dst_sign}};
            default: setup_result = alu_dst;
        endcase
    end
end

always_ff @(posedge clk) begin
`ifdef P2I_CORE_FAST
    // P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's SHIFT1 state, loaded on its
    // issue edge (sh1c_load) from the D2 instruction as the SHIFT1 case below loads it from its
    // word: the count from imm8 or 1, the size, the operation and the terms derived from them.
    // eq_width_cf needs the register, not known here: the one-word SHIFT2 forms it from the
    // register (eq_width_cf_eff). No SHIFT1 or LDBS* word executes on an issue edge (none is at
    // or after an RNI; check "P2I SH1C MISMATCH (load)").
    if (sh1c_load) begin
        automatic logic [5:0] sh1c_w;
        automatic logic [5:0] sh1c_raw;
        automatic logic [5:0] sh1c_red;
        automatic logic       sh1c_shf;
        sh1c_w = (sh1c_size_next == 2'd0) ? 6'd8 : (sh1c_size_next == 2'd1) ? 6'd16 : 6'd32;
        sh1c_raw = {1'b0, sh1c_raw_next};
        case (sh1c_size_next)
            2'd0:    sh1c_red = {3'd0, sh1c_raw[2:0]};
            2'd1:    sh1c_red = {2'd0, sh1c_raw[3:0]};
            default: sh1c_red = sh1c_raw;
        endcase
        sh1c_shf = (sh1c_op_next == SHL) || (sh1c_op_next == SAL) ||
                   (sh1c_op_next == SHR) || (sh1c_op_next == SAR);
        count_raw_r <= sh1c_raw_next;
        shift1_size <= sh1c_size_next;
        swap <= !sh1c_op_next[0];
        overflow <= (sh1c_raw >= sh1c_w) && sh1c_shf;
        eq_width <= (sh1c_raw == sh1c_w) && sh1c_shf;
        case (sh1c_op_next)
            ROL:     count <= sh1c_w - sh1c_red;
            ROR:     count <= sh1c_red[4:0];
            SHL,
            SAL:     count <= (sh1c_raw >= sh1c_w) ? 5'd31 : sh1c_w - sh1c_raw;
            default: count <= (sh1c_raw >= sh1c_w) ? 5'd31 : sh1c_raw;
        endcase
        operation <= sh1c_op_next;
        set_zsp <= sh1c_shf;
    end else
`endif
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

// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's eq_width_cf (SHIFT1 took it from
// the register: SHR its sign, SHL its bit 0) from the barrel's operand, the register: low_sign for
// SHR (the low word is the register), high_word[0] for SHL (the high word is).
`ifdef P2I_CORE_FAST
wire eq_width_cf_eff = sh1c_fast ? (operation[0] ? low_sign : high_word[0]) : eq_width_cf;
`else
wire eq_width_cf_eff = eq_width_cf;
`endif

// P2i Lab: the SHIFT2 carry flag's next value as one AND-OR of the barrel taps (timing study
// 5, fwd5-shflags). The old statements picked one of last_out_msb, last_out_lsb, shifted[0],
// shifted_sign, low_sign, eq_width_cf or 0 by instr_is_shxd, shift_right, operation, overflow
// and eq_width, after the data_size taps: Quartus built tap -> mux -> mux -> flop, three LUTs
// after the barrel. Here the selects (flops, or one LUT of flops for data_size) are spread over
// the taps: cf_g1 = the msb taps, cf_g2 = the sign taps, cf_g3 = bit 0, last_out_lsb and the
// overflow term; at most one select term is 1 and the taps' data_size terms are exclusive, so
// flags_cf_next is the old value for every input. Checked below ("P2I SHFLAGS MISMATCH").
wire cf_ds0   = (data_size == 2'd0);
wire cf_ds1   = (data_size == 2'd1);
wire cf_ds2   = !cf_ds0 && !cf_ds1;     // the old taps' "else" (data_size 2, and 3)
wire cf_shl   = (operation == SHL) || (operation == SAL);
wire cf_t_msb = instr_is_shxd ? !shift_right :
                ((cf_shl && !overflow) || (operation == RCL));
wire cf_t_lsb = instr_is_shxd ?  shift_right :
                ((((operation == SHR) || (operation == SAR)) && !overflow) || (operation == RCR));
wire cf_t_s0  = !instr_is_shxd && (operation == ROL);
wire cf_t_sg  = !instr_is_shxd && (operation == ROR);
wire cf_c     = !instr_is_shxd && overflow &&
                (((cf_shl || (operation == SHR)) && eq_width && eq_width_cf_eff) ||
                 ((operation == SAR) && low_sign));
`Z486_KEEP_NODE wire cf_g1 = (cf_t_msb && cf_ds0 && shifted[8]) ||
                             (cf_t_msb && cf_ds1 && shifted[16]) ||
                             (cf_t_msb && cf_ds2 && shifted[32]);
`Z486_KEEP_NODE wire cf_g2 = (cf_t_sg && cf_ds0 && shifted[7]) ||
                             (cf_t_sg && cf_ds1 && shifted[15]) ||
                             (cf_t_sg && cf_ds2 && shifted[31]);
`Z486_KEEP_NODE wire cf_g3 = (cf_t_s0 && shifted[0]) || (cf_t_lsb && last_out_lsb) || cf_c;
wire flags_cf_next = cf_g1 || cf_g2 || cf_g3;

// P2i Lab (timing study 8, flraw): CF and OF formed after their flops from registered barrel taps
// (as fvraw does for the Z / S / P value), so that no LUT follows the barrel before a flop. CF: the
// taps, last_out_lsb, the one-hot select terms and cf_c, registered on every SHIFT2 edge with a
// nonzero count (E, the old flags_cf's only write): flags_cf is flags_cf_next on those values. OF:
// on the old flags_of's writes, of_mode_r records the case (10 ROL, 01 RCL, 00 a count of one) and
// of_early_r the count-of-one value; ROL / RCL also record the taps and data_size. Checks: SHFLAGS
// (3) for CF, FLRAW for OF.
logic [6:0] fl_cf_tap_r;     // {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15], shifted[7], shifted[0]}
logic       fl_cf_lsb_r;     // last_out_lsb
logic [7:0] fl_cf_sel_r;     // {msb by ds2, ds1, ds0, sign by ds2, ds1, ds0, bit 0, last_out_lsb}
logic       fl_cf_c_r;       // cf_c
assign flags_cf = (fl_cf_sel_r[7] && fl_cf_tap_r[6]) || (fl_cf_sel_r[6] && fl_cf_tap_r[5]) ||
                  (fl_cf_sel_r[5] && fl_cf_tap_r[4]) || (fl_cf_sel_r[4] && fl_cf_tap_r[3]) ||
                  (fl_cf_sel_r[3] && fl_cf_tap_r[2]) || (fl_cf_sel_r[2] && fl_cf_tap_r[1]) ||
                  (fl_cf_sel_r[1] && fl_cf_tap_r[0]) || (fl_cf_sel_r[0] && fl_cf_lsb_r) || fl_cf_c_r;
logic [1:0] fl_of_mode_r;    // 10 ROL, 01 RCL, 00 a count-of-one case
logic       fl_of_early_r;   // the count-of-one value
logic [6:0] fl_of_tap_r;     // ROL / RCL: the same seven taps as fl_cf_tap_r
logic [1:0] fl_of_ds_r;      // ROL / RCL: data_size
wire fl_of_sign = (fl_of_ds_r == 2'd0) ? fl_of_tap_r[1] : (fl_of_ds_r == 2'd1) ? fl_of_tap_r[2] : fl_of_tap_r[3];
wire fl_of_lom  = (fl_of_ds_r == 2'd0) ? fl_of_tap_r[4] : (fl_of_ds_r == 2'd1) ? fl_of_tap_r[5] : fl_of_tap_r[6];
wire fl_of_b0   = fl_of_tap_r[0];
assign flags_of = fl_of_mode_r[1] ? (fl_of_sign ^ fl_of_b0) :
                  fl_of_mode_r[0] ? (fl_of_sign ^ fl_of_lom) : fl_of_early_r;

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
            SAL: p2i_shflags_old = overflow ? (eq_width ? eq_width_cf_eff : 1'b0) : last_out_msb;
            RCL: p2i_shflags_old = last_out_msb;
            SHR: p2i_shflags_old = overflow ? (eq_width ? eq_width_cf_eff : 1'b0) : last_out_lsb;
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
                              data_size} !== 1'bx);
logic p2i_shflags_exp = 1'b0;
logic p2i_shflags_exp_v = 1'b0;
always @(posedge clk) begin
    if (p2i_shflags_known && (flags_cf_next !== p2i_shflags_old))
        $fatal(1, "P2I SHFLAGS MISMATCH: next new=%b old=%b (shxd=%b right=%b op=%0d ovf=%b eqw=%b eqcf=%b ds=%0d)",
               flags_cf_next, p2i_shflags_old, instr_is_shxd, shift_right, operation, overflow,
               eq_width, eq_width_cf_eff, data_size);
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

// synthesis translate_off
// P2i Lab: FVRAW check (fvraw). p2i_fv_old is the old register (result, on the same enable). From
// its first write on, every edge: the old value must be fv_ovf_r ? {32{fv_fill_r}} :
// flags_value_r, and the three flags the old formulas on it.
logic [31:0] p2i_fv_old;
logic        p2i_fv_on = 1'b0;
wire  [31:0] p2i_fv_val = fv_ovf_r ? {32{fv_fill_r}} : flags_value_r;
wire         p2i_fv_pf = ~^p2i_fv_old[7:0];
// P2i Lab (sh1c): at the size of the stored value (fv_size), as flags_zf / flags_sf.
wire         p2i_fv_zf = fv_size == 2'd0 ? p2i_fv_old[7:0] == 8'd0 :
                         fv_size == 2'd1 ? p2i_fv_old[15:0] == 16'd0 :
                                                p2i_fv_old[31:0] == 32'd0;
wire         p2i_fv_sf = fv_size == 2'd0 ? p2i_fv_old[7] :
                         fv_size == 2'd1 ? p2i_fv_old[15] : p2i_fv_old[31];
always @(posedge clk) begin
    if (p2i_fv_on && (^{p2i_fv_old, fv_size} !== 1'bx) &&
        ((p2i_fv_val !== p2i_fv_old) || (flags_pf !== p2i_fv_pf) || (flags_zf !== p2i_fv_zf) ||
         (flags_sf !== p2i_fv_sf)))
        $fatal(1, "P2I FVRAW MISMATCH: value %08x old %08x (raw %08x ovf %b fill %b) flags p%b z%b s%b old p%b z%b s%b",
               p2i_fv_val, p2i_fv_old, flags_value_r, fv_ovf_r, fv_fill_r, flags_pf, flags_zf,
               flags_sf, p2i_fv_pf, p2i_fv_zf, p2i_fv_sf);
    if (reset_n && exec && is_shift2 && count_nonzero) begin
        p2i_fv_old <= result;
        p2i_fv_on <= 1'b1;
    end
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab: FLRAW check (flraw). p2i_fl_of_old is the old flags_of register, written by the old
// statements on the same edges. From its first write on, every edge: flags_of must equal it.
logic p2i_fl_of_old;
logic p2i_fl_of_on = 1'b0;
always @(posedge clk) begin
    if (p2i_fl_of_on && (flags_of !== p2i_fl_of_old))
        $fatal(1, "P2I FLRAW MISMATCH: flags_of %b, old register %b (mode %b early %b taps %b ds %0d)",
               flags_of, p2i_fl_of_old, fl_of_mode_r, fl_of_early_r, fl_of_tap_r, fl_of_ds_r);
    if (reset_n && exec && is_shift2 && count_nonzero) begin
        if (instr_is_shxd) begin
            if (count_raw_r == 5'd1) begin
                p2i_fl_of_old <= shift_right ? (count1_shifted_sign ^ count1_shifted_next_sign) :
                                               (count1_shifted_sign ^ count1_last_out_msb);
                p2i_fl_of_on <= 1'b1;
            end
        end else begin
            if (count_raw_r == 5'd1)
                case (operation)
                    SHL: begin p2i_fl_of_old <= count1_shifted_sign ^ count1_last_out_msb; p2i_fl_of_on <= 1'b1; end
                    SHR: begin p2i_fl_of_old <= low_sign; p2i_fl_of_on <= 1'b1; end
                    SAR: begin p2i_fl_of_old <= 1'b0; p2i_fl_of_on <= 1'b1; end
                    ROR,
                    RCR: begin p2i_fl_of_old <= count1_shifted_sign ^ count1_shifted_next_sign; p2i_fl_of_on <= 1'b1; end
                    default: ;
                endcase
            if (operation == ROL) begin p2i_fl_of_old <= shifted_sign ^ shifted[0]; p2i_fl_of_on <= 1'b1; end
            if (operation == RCL) begin p2i_fl_of_old <= shifted_sign ^ last_out_msb; p2i_fl_of_on <= 1'b1; end
        end
    end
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
            flags_value_r <= shifted[31:0];     // P2i Lab (fvraw): the raw barrel, and
            fv_ovf_r <= overflow;               //   the overflow select's inputs
            fv_fill_r <= is_sar && low_sign;
`ifdef P2I_CORE_FAST
            fv_size_r <= shift1_size;           // P2i Lab (sh1c): and the size of the value
`endif
            flags_we_zsp <= set_zsp;
            flags_we_of <= 1'b0;
            // P2i Lab (flraw): flags_cf_next's inputs (flags_cf is formed after these flops)
            fl_cf_tap_r <= {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15], shifted[7], shifted[0]};
            fl_cf_lsb_r <= last_out_lsb;
            fl_cf_sel_r <= {cf_t_msb && cf_ds2, cf_t_msb && cf_ds1, cf_t_msb && cf_ds0,
                            cf_t_sg && cf_ds2, cf_t_sg && cf_ds1, cf_t_sg && cf_ds0, cf_t_s0, cf_t_lsb};
            fl_cf_c_r <= cf_c;
            // P2i Lab (flraw): the old flags_of writes, recorded (flags_of is formed after these flops)
            if (instr_is_shxd) begin
                if (count_raw_r == 5'd1) begin
                    flags_we_of <= 1'b1;
                    fl_of_mode_r <= 2'b00;
                    fl_of_early_r <= shift_right ?
                        (count1_shifted_sign ^ count1_shifted_next_sign) :
                        (count1_shifted_sign ^ count1_last_out_msb);
                end
            end else begin
                if (count_raw_r == 5'd1) begin
                    case (operation)
                        SHL: begin
                            flags_we_of <= 1'b1;
                            fl_of_mode_r <= 2'b00;
                            fl_of_early_r <= count1_shifted_sign ^
                                             count1_last_out_msb;
                        end
                        SHR: begin
                            flags_we_of <= 1'b1;
                            fl_of_mode_r <= 2'b00;
                            fl_of_early_r <= low_sign;
                        end
                        SAR: begin
                            flags_we_of <= 1'b1;
                            fl_of_mode_r <= 2'b00;
                            fl_of_early_r <= 1'b0;
                        end
                        ROR,
                        RCR: begin
                            flags_we_of <= 1'b1;
                            fl_of_mode_r <= 2'b00;
                            fl_of_early_r <= count1_shifted_sign ^
                                             count1_shifted_next_sign;
                        end
                        default: ;
                    endcase
                end
                if (operation == ROL) begin
                    flags_we_of <= 1'b1;
                    fl_of_mode_r <= 2'b10;
                    fl_of_tap_r <= {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15],
                                    shifted[7], shifted[0]};
                    fl_of_ds_r <= data_size;
                end
                if (operation == RCL) begin
                    flags_we_of <= 1'b1;
                    fl_of_mode_r <= 2'b01;
                    fl_of_tap_r <= {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15],
                                    shifted[7], shifted[0]};
                    fl_of_ds_r <= data_size;
                end
            end
        end
    end
end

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
// P2i Lab (sh1c): a one-word shift's word reads no captured operand (none is set up for it).
always @(posedge clk)
    if (reset_n && exec && is_shift2 && !sh1c_fast &&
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

`ifdef P2I_CORE_FAST
// synthesis translate_off
// P2i Lab (sh1c, the Fast core, 2026-12-05): check of the one-word shifts ("P2I SH1C MISMATCH")
// against a model of the instruction on the register it reads, on every word executed with sh1c_fw:
//  (state)  the SHIFT1 state loaded at the issue is the one the SHIFT1 word computes from the same
//           count, operation and size, and the word is a plain register SHIFT2;
//  (input)  the barrel input is {register, register} (ROL / ROR), {register, 0} (SHL),
//           {0, register} (SHR) or {sign, register} (SAR), packed at the operand size;
//  (result) the barrel result is the instruction's;
//  (flags)  on the next edge, the deferred flags and their write enables are the instruction's (CF;
//           OF for ROL and for a count of 1; Z / S / P for the shifts);
// and on every edge:
//  (size)   a flag retirement uses the size of the SHIFT2 that stored its value (+p2i_sh1c_brksize);
//  (load)   no SHIFT1 or LDBS* word executes on a one-word shift's issue edge.
// Coverage by operation and of the counts of the width or more, printed by a final block.
logic        p2i_sh1c_ret = 1'b0;      // a one-word shift's deferred flags retire now
logic        p2i_sh1c_wz, p2i_sh1c_wo, p2i_sh1c_cf, p2i_sh1c_of, p2i_sh1c_zf, p2i_sh1c_sf, p2i_sh1c_pf;
logic [1:0]  p2i_sh1c_fvsize;          // data_size of the last SHIFT2 that stored flags
longint      p2i_sh1c_n_rol = 0, p2i_sh1c_n_ror = 0, p2i_sh1c_n_shl = 0, p2i_sh1c_n_shr = 0;
longint      p2i_sh1c_n_sar = 0, p2i_sh1c_n_wide = 0;
always @(posedge clk) begin
    if (reset_n && p2i_sh1c_ret &&
        (!flags_commit || (flags_we_zsp !== p2i_sh1c_wz) || (flags_we_of !== p2i_sh1c_wo) ||
         (flags_cf !== p2i_sh1c_cf) || (p2i_sh1c_wo && (flags_of !== p2i_sh1c_of)) ||
         (p2i_sh1c_wz && ({flags_zf, flags_sf, flags_pf} !== {p2i_sh1c_zf, p2i_sh1c_sf, p2i_sh1c_pf}))))
        $fatal(1, "P2I SH1C MISMATCH (flags): commit %b we zsp %b of %b, cf %b of %b zsp %b%b%b; model we %b %b, cf %b of %b zsp %b%b%b",
               flags_commit, flags_we_zsp, flags_we_of, flags_cf, flags_of, flags_zf, flags_sf,
               flags_pf, p2i_sh1c_wz, p2i_sh1c_wo, p2i_sh1c_cf, p2i_sh1c_of, p2i_sh1c_zf,
               p2i_sh1c_sf, p2i_sh1c_pf);
    if (reset_n && flags_commit && (fv_size !== p2i_sh1c_fvsize))
        $fatal(1, "P2I SH1C MISMATCH (size): the flags of a SHIFT2 of size %0d retire at size %0d",
               p2i_sh1c_fvsize, fv_size);
    if (reset_n && sh1c_load && exec &&
        ((shift_aluop == ALUJMP_SHIFT1) || (shift_aluop == ALUJMP_LDBSRM) ||
         (shift_aluop == ALUJMP_LDBSRU) || (shift_aluop == ALUJMP_LDBSLM) ||
         (shift_aluop == ALUJMP_LDBSLU)))
        $fatal(1, "P2I SH1C MISMATCH (load): a one-word shift issues on the edge of a word %02x",
               shift_aluop);
    if (reset_n && exec && is_shift2 && count_nonzero)
        p2i_sh1c_fvsize <= data_size;
    p2i_sh1c_ret <= 1'b0;
    if (reset_n && exec && sh1c_fw) begin : p2i_sh1c_word
        logic [5:0]  vw, vc, vk, vec;
        logic [31:0] vm, vd, vfill, vhi, vlo, vr;
        logic [63:0] vinp;
        logic signed [31:0] vs;
        logic        vsg, vshf, vcf, vof;
        vw = (op_size == 2'd0) ? 6'd8 : (op_size == 2'd1) ? 6'd16 : 6'd32;
        vm = (op_size == 2'd0) ? 32'h0000_00ff : (op_size == 2'd1) ? 32'h0000_ffff : 32'hffff_ffff;
        vd = gpr_dst_shift_size & vm;
        vsg = vd[vw - 6'd1];
        vc = {1'b0, count_raw_r};
        vk = (op_size == 2'd0) ? {3'd0, vc[2:0]} : (op_size == 2'd1) ? {2'd0, vc[3:0]} : vc;
        vshf = (operation == SHL) || (operation == SHR) || (operation == SAR);
        case (operation)
            ROL:     vec = vw - vk;
            ROR:     vec = vk;
            SHL:     vec = (vc >= vw) ? 6'd31 : vw - vc;
            default: vec = (vc >= vw) ? 6'd31 : vc;
        endcase
        if (!is_shift2 || instr_is_shxd || use_captured_source || (data_size != op_size) ||
            (shift1_size != op_size) || (operation != shift_operation) ||
            !((operation == ROL) || (operation == ROR) || vshf) || (count != vec) ||
            (swap != !operation[0]) || (overflow != ((vc >= vw) && vshf)) ||
            (eq_width != ((vc == vw) && vshf)) || (set_zsp != vshf))
            $fatal(1, "P2I SH1C MISMATCH (state): op %0d/%0d size %0d/%0d/%0d raw %0d count %0d/%0d swap %b ovf %b eqw %b zsp %b shift2 %b shxd %b captured %b",
                   operation, shift_operation, op_size, shift1_size, data_size, count_raw_r,
                   count, vec, swap, overflow, eq_width, set_zsp, is_shift2, instr_is_shxd,
                   use_captured_source);
        vfill = (operation == SAR) ? {32{vsg}} : (operation[2:1] == 2'b00) ? vd : 32'd0;
        vhi = operation[0] ? vfill : vd;
        vlo = operation[0] ? vd : vfill;
        vinp = (op_size == 2'd0) ? {24'd0, vhi, vlo[7:0]} :
               (op_size == 2'd1) ? {16'd0, vhi, vlo[15:0]} : {vhi, vlo};
        if ((shift_input !== vinp) || (shpk_sgn !== vsg))
            $fatal(1, "P2I SH1C MISMATCH (input): op %0d size %0d register %08x: input %016x, model %016x; sign %b, model %b",
                   operation, op_size, vd, shift_input, vinp, shpk_sgn, vsg);
        case (operation)
            ROL:     vr = ((vd << vk) | (vd >> (vw - vk))) & vm;
            ROR:     vr = ((vd >> vk) | (vd << (vw - vk))) & vm;
            SHL:     vr = (vc >= vw) ? 32'd0 : ((vd << vc) & vm);
            SHR:     vr = (vc >= vw) ? 32'd0 : (vd >> vc);
            default: begin                 // SAR: three statements, the shift in a signed context
                vs = vsg ? (vd | ~vm) : vd;
                vs = vs >>> vc;
                vr = vs & vm;
            end
        endcase
        if ((result & vm) !== vr)
            $fatal(1, "P2I SH1C MISMATCH (result): op %0d size %0d register %08x count %0d: result %08x, model %08x",
                   operation, op_size, vd, vc, result & vm, vr);
        case (operation)
            ROL:     begin vcf = vr[0]; vof = vr[vw - 6'd1] ^ vr[0]; end
            ROR:     begin vcf = vr[vw - 6'd1]; vof = vr[vw - 6'd1] ^ vr[vw - 6'd2]; end
            SHL:     begin
                vcf = ((vc == 6'd0) || (vc > vw)) ? 1'b0 : vd[vw - vc];
                vof = vr[vw - 6'd1] ^ vcf;
            end
            SHR:     begin
                vcf = ((vc == 6'd0) || (vc > vw)) ? 1'b0 : vd[vc - 6'd1];
                vof = vsg;
            end
            default: begin
                vcf = (vc == 6'd0) ? 1'b0 : (vc >= vw) ? vsg : vd[vc - 6'd1];
                vof = 1'b0;
            end
        endcase
        p2i_sh1c_ret <= (vc != 6'd0);
        p2i_sh1c_wz <= vshf;
        p2i_sh1c_wo <= (operation == ROL) || (vc == 6'd1);
        p2i_sh1c_cf <= vcf;
        p2i_sh1c_of <= vof;
        p2i_sh1c_zf <= (vr == 32'd0);
        p2i_sh1c_sf <= vr[vw - 6'd1];
        p2i_sh1c_pf <= ~^vr[7:0];
        case (operation)
            ROL:     p2i_sh1c_n_rol <= p2i_sh1c_n_rol + 1;
            ROR:     p2i_sh1c_n_ror <= p2i_sh1c_n_ror + 1;
            SHL:     p2i_sh1c_n_shl <= p2i_sh1c_n_shl + 1;
            SHR:     p2i_sh1c_n_shr <= p2i_sh1c_n_shr + 1;
            default: p2i_sh1c_n_sar <= p2i_sh1c_n_sar + 1;
        endcase
        if (vshf && (vc >= vw))
            p2i_sh1c_n_wide <= p2i_sh1c_n_wide + 1;
    end
end
final $display("[shifter] sh1c coverage: %0d one-word shift words: ROL %0d, ROR %0d, SHL %0d, SHR %0d, SAR %0d; %0d shifts by the width or more",
               p2i_sh1c_n_rol + p2i_sh1c_n_ror + p2i_sh1c_n_shl + p2i_sh1c_n_shr + p2i_sh1c_n_sar,
               p2i_sh1c_n_rol, p2i_sh1c_n_ror, p2i_sh1c_n_shl, p2i_sh1c_n_shr, p2i_sh1c_n_sar,
               p2i_sh1c_n_wide);
// synthesis translate_on
`endif

endmodule
