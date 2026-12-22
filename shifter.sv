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
    input  logic [8:0]  src_oh,             // P2i Lab (shsrc): {captured, ones, COUNTR, TMPE, TMPD, TMPC, TMPB, immediate, SIGMA}
    input  logic [11:0] alu_oh,             // P2i Lab (shalu): {the constants' groups of bits, immediate, TMPD, TMPC, TMPB}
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
    output logic        flags_pf,
    // P2i Lab (condlast): what those three come from: the raw value, which of its bits 31-16, 15-8 and 7-0 count (none behind
    // an overflow), and an overflow's fill of ones
    output logic [31:0] flags_raw,
    output logic [2:0]  flags_lanes,
    output logic        flags_ones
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
// (shsrc: never set in a one-word shift's word, a SHIFT2, whose source counts as captured)
wire src_is_opr = pre_terms[1];
// P2i Lab (shsrc, timing only, 2026-12-17): the source operand that is neither DSTREG nor OPR_R, as an AND-OR of two levels behind
// one bit of the microcode ROM's registers for each value (src_oh). It was a selection by a class that a one-word shift's word
// changed on the way: up to six levels in front of the packing. For such a word the value here is the captured operand and is not
// used: the packing's enables give the zero (hi_pre, lo_pre below). +p2i_shsrc_break=N (simulation only, broken versions for the
// check P2I SHOP): 1, it is used; 2, TMPE is lost.
logic [1:0] shsrc_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shsrc_break=%d", shsrc_break_sim)) shsrc_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] so_a = ({32{src_oh[0]}} & sigma) | ({32{src_oh[1]}} & immediate) | ({32{src_oh[2]}} & tmpb);
`Z486_KEEP_NODE wire [31:0] so_b = ({32{src_oh[3]}} & tmpc)  | ({32{src_oh[4]}} & tmpd) |
                                   ({32{src_oh[5] && (shsrc_break_sim != 2'd2)}} & tmpe);
// P2i Lab (shpre, timing only, 2026-12-20): the three groups went through one more gate, with OPR_R, in front of the swap. OPR_R takes the
// place of the constant (all ones) in the third group, and the swap's gate takes the three groups, the constant and the other operand.
// P2i Lab (shslow, timing only, 2026-12-22): OPR_R stands beside the memory path, COUNTR beside the other operands, and from them this
// was the core's most frequent slow path (the barrel, then SIGMA). Four words of the microcode shift one of the two. 5D0 and A8E join
// the halves of a descriptor's base: SIGMA takes them directly (data_unit.sv "shdir"), OPR_R is no operand here any more. 174 (a bit
// test) and 635 take COUNTR, whose last writer is two words before: a register of the shifter's own, a clock behind, holds the same
// value there. Check "P2I SHSLOW" (simulation). +p2i_shslow_break=1 (simulation only, a broken version for it): two clocks behind.
`Z486_KEEP logic [31:0] so_ctr_r;
logic [1:0] shslow_break_sim = 2'd0;
// synthesis translate_off
logic [31:0] p2i_ctr_1 = 32'd0;
integer p2i_shslow_n = 0;
initial if (!$value$plusargs("p2i_shslow_break=%d", shslow_break_sim)) shslow_break_sim = 2'd0;
wire p2i_shslow_w = reset_n && exec && ((aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_BITTST) || (aluop == ALUJMP_SHIFT2));     // the words that shift
always @(posedge clk) begin
    p2i_ctr_1 <= countr;
    if (p2i_shslow_w && src_oh[6]) begin
        p2i_shslow_n <= p2i_shslow_n + 1;
        if (countr !== so_ctr_r)
            $fatal(1, "P2I SHSLOW MISMATCH: COUNTR %08x, a clock before %08x", countr, so_ctr_r);
    end
end
final $display("[shifter] shslow coverage: words that shift COUNTR %0d", p2i_shslow_n);
// synthesis translate_on
always_ff @(posedge clk) begin
    so_ctr_r <= countr;
    // synthesis translate_off
    if (shslow_break_sim == 2'd1) so_ctr_r <= p2i_ctr_1;
    // synthesis translate_on
end
`Z486_KEEP_NODE wire [31:0] so_c = ({32{src_oh[6]}} & so_ctr_r) | ({32{src_oh[8]}} & shift2_operand_r);              // (shdir: without OPR_R)
wire [31:0] src_mem_other = so_a | so_b | so_c | {32{src_oh[7]}};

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

// P2i Lab (shsrc): ECX and the width less one (BITS_V) are left out: only SHIFT1 words name them (the count, taken from the ALU's
// own operand in data_unit.sv), whose result is the setup's; no word that uses the barrel or the bit test does (checked: P2I SHOP).
// ECX came with the loads forwarded to it, in front of the whole selection: the shifter's longest paths.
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
// P2i Lab (shalu, timing only, 2026-12-17): that operand as an AND-OR of two levels behind one bit of the microcode ROM's registers
// for each value and for each group of the constants' bits (alu_oh). It was a selection by the ALU source's code: four levels in
// front of the packing. The former selection, alu_other_ref, is the reference (check "P2I SHALU", and P2I SHOP behind it).
// +p2i_shalu_break=N (simulation only, broken versions for it): 1, TMPD is lost; 2, FFFF0000h loses its bits 19-16.
logic [1:0] shalu_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shalu_break=%d", shalu_break_sim)) shalu_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] alu_const = {{12{alu_oh[11]}}, {4{alu_oh[10] && !((shalu_break_sim == 2'd2) && alu_oh[11])}}, alu_oh[8], alu_oh[9],
                         {5{alu_oh[8]}}, {6{alu_oh[7]}}, alu_oh[6], alu_oh[5], alu_oh[4]};
`Z486_KEEP_NODE wire [31:0] ao_a = ({32{alu_oh[0]}} & tmpb) | ({32{alu_oh[1]}} & tmpc) |
                                   ({32{alu_oh[2] && (shalu_break_sim != 2'd1)}} & tmpd);
`Z486_KEEP_NODE wire [31:0] ao_b = ({32{alu_oh[3]}} & immediate) | alu_const;
wire [31:0] alu_other = ao_a | ao_b;
// synthesis translate_off
logic [31:0] alu_other_ref;
always @(posedge clk)
    if (p2i_cap_on && (alu_other !== alu_other_ref))
        $fatal(1, "P2I SHALU MISMATCH: %08x, by the code %02x %08x (bits %03x)", alu_other, alu_source, alu_other_ref, alu_oh);
always_comb begin
    case (alu_source)
        ALUSRC_CONST_0:      alu_other_ref = 32'd0;
        ALUSRC_TMPC:         alu_other_ref = tmpc;
        ALUSRC_TMPD:         alu_other_ref = tmpd;
        ALUSRC_TMPB:         alu_other_ref = tmpb;
        // P2i Lab: DSTREG / SRCREG are alu_is_gpr / alu_is_src (fwd5-shop).
        ALUSRC_IMM:          alu_other_ref = immediate;
        ALUSRC_CONST_1:      alu_other_ref = 32'd1;
        ALUSRC_CONST_3:      alu_other_ref = 32'd3;
        ALUSRC_CONST_7:      alu_other_ref = 32'd7;
        ALUSRC_CONST_1FF:    alu_other_ref = 32'h0000_01ff;
        ALUSRC_CONST_4000:   alu_other_ref = 32'h0000_4000;
        ALUSRC_CONST_F0000:  alu_other_ref = 32'h000f_0000;
        ALUSRC_MASK16:       alu_other_ref = 32'h0000_ffff;
        ALUSRC_CONST_FFFF0000: alu_other_ref = 32'hffff_0000;
        default:             alu_other_ref = 32'd0;
    endcase
end
// synthesis translate_on

// P2i Lab (fwd5-shop): high_word = swap ? alu_value : source_value and low_word = swap ?
// source_value : alu_value, with the swap folded into the selects so that the forwarded GPR
// reads (the late inputs) meet one LUT before the shift_input packing. The non-GPR candidates
// are pre-selected by swap in two kept nodes; a GPR pick overrides them at the last level:
//   swap = 1: high = the ALU operand (GPR if alu_is_gpr: SRCREG if alu_is_src, else DSTREG),
//             low  = the source operand (GPR = DSTREG if src_is_gpr);
//   swap = 0: high = the source operand, low = the ALU operand.
// Every select is a flop (swap, captured, source_class, alu_source).
// P2i Lab (shopr): the memory operand joins at this level, in the same LUT as the swap select.
`Z486_KEEP_NODE wire [31:0] pre_hi = swap ? alu_other : (so_a | so_b | so_c | {32{src_oh[7]}});          // (shpre: src_mem_other)
`Z486_KEEP_NODE wire [31:0] pre_lo = swap ? (so_a | so_b | so_c | {32{src_oh[7]}}) : alu_other;
wire hi_gpr = swap ? alu_is_gpr : src_is_gpr;
wire hi_src = swap && alu_is_src;
wire lo_gpr = swap ? src_is_gpr : alu_is_gpr;
wire lo_src = !swap && alu_is_src;
// P2i Lab (shsrc): the half that comes from pre_hi / pre_lo. In a one-word shift the half beside the register is the register
// again (ROL, ROR) or 0, whatever pre_* holds then (the captured operand): the packing's enables leave it out.
wire hi_pre = swap ? !alu_is_gpr : (!src_is_gpr && !(sh1c_fast && (shsrc_break_sim != 2'd1)));
wire lo_pre = swap ? (!src_is_gpr && !(sh1c_fast && (shsrc_break_sim != 2'd1))) : !alu_is_gpr;
wire [31:0] high_word = hi_gpr ? (hi_src ? gpr_src_shift_size : gpr_dst_shift_size) : hi_pre ? pre_hi : 32'd0;
wire [31:0] low_word  = lo_gpr ? (lo_src ? gpr_src_shift_size : gpr_dst_shift_size) : lo_pre ? pre_lo : 32'd0;
// P2i Lab: the two operands as before. alu_value feeds bit_test_cf; source_value has no other
// reader now (high_word / low_word select directly) and stays for the check and for debugging.
assign alu_value    = alu_is_gpr ? (alu_is_src ? gpr_src_shift_size : gpr_dst_shift_size) : alu_other;
assign source_value = src_is_gpr ? gpr_dst_shift_size : sh1c_fast ? 32'd0 : src_mem_other;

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
            4'd9:    p2i_shop_sv_ref = 32'd0;               // (shdir: its words do not take their result from here)
            4'd10:   p2i_shop_sv_ref = so_ctr_r;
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
        ALUSRC_IMM:          p2i_shop_av_ref = immediate;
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
    if (reset_n && exec && ((alu_source == ALUSRC_ECX) || (alu_source == ALUSRC_BITS_V)) &&       // (shsrc)
        ((aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_SHIFT2) || (aluop == ALUJMP_BITTST)))
        $fatal(1, "P2I SHOP MISMATCH: the shifter's operation %02x on ALU source %02x", aluop, alu_source);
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
`Z486_KEEP_NODE wire shpk_e3 = (lo_pre);
`Z486_KEEP_NODE wire shpk_e4 = (!shpk_b && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e5 = (lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e6 = (shpk_b && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e7 = (shpk_b && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e8 = (shpk_b && hi_gpr && !hi_src && shpk_r2d) || (!shpk_b && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e9 = (shpk_b && hi_pre);
`Z486_KEEP_NODE wire shpk_e10 = (!shpk_b && lo_pre);
`Z486_KEEP_NODE wire shpk_e11 = (shpk_b && hi_gpr && hi_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e12 = (shpk_b && hi_gpr && hi_src && shpk_r2s) || (!shpk_b && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e13 = (shpk_w && hi_gpr && !hi_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e14 = (shpk_d && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e15 = (shpk_w && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e16 = (shpk_d && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e17 = (shpk_w && hi_pre);
`Z486_KEEP_NODE wire shpk_e18 = (shpk_d && lo_pre);
`Z486_KEEP_NODE wire shpk_e19 = (shpk_w && hi_gpr && hi_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e20 = (shpk_d && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e21 = (shpk_w && hi_gpr && hi_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e22 = (shpk_d && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e23 = ((shpk_wd || shpk_d) && hi_gpr && !hi_src && shpk_r2d) || (shpk_ws && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e24 = ((shpk_wd || shpk_d) && hi_gpr && !hi_src && !shpk_r2d) || (shpk_ws && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e25 = ((shpk_wd || shpk_d) && hi_pre);
`Z486_KEEP_NODE wire shpk_e26 = (shpk_wn && hi_pre);
`Z486_KEEP_NODE wire shpk_e27 = (shpk_ws && lo_pre);
`Z486_KEEP_NODE wire shpk_e28 = ((shpk_wd || shpk_d) && hi_gpr && hi_src && shpk_r2s) || (shpk_ws && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e29 = ((shpk_wd || shpk_d) && hi_gpr && hi_src && !shpk_r2s) || (shpk_ws && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e30 = (shpk_ws && lo_gpr && !lo_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e31 = (shpk_d && hi_gpr && !hi_src && shpk_r2d);
`Z486_KEEP_NODE wire shpk_e32 = (shpk_ws && lo_gpr && !lo_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e33 = (shpk_d && hi_gpr && !hi_src && !shpk_r2d);
`Z486_KEEP_NODE wire shpk_e34 = (shpk_d && hi_pre);
`Z486_KEEP_NODE wire shpk_e35 = (shpk_ws && lo_gpr && lo_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e36 = (shpk_d && hi_gpr && hi_src && shpk_r2s);
`Z486_KEEP_NODE wire shpk_e37 = (shpk_ws && lo_gpr && lo_src && !shpk_r2s);
`Z486_KEEP_NODE wire shpk_e38 = (shpk_d && hi_gpr && hi_src && !shpk_r2s);
// P2i Lab (shpk2, timing only, 2026-12-17): the same AND-OR in two levels. Written as one line per bit (seven to eleven terms)
// Quartus chained it, three or four LUTs one behind the other, and a one-word SAR's sign took two more in front. Here kept
// nodes of three terms each (six inputs), and one LUT per bit that ORs them, one more term and the sign fill. Checks: SHPACK
// (below) and P2I SH1C MISMATCH (input). +p2i_shpk2_break=N (simulation only, broken versions for them): 1, bits 31-16 without
// the second operand's upper half; 2, a word's sign fill always from the low registers; 3, a byte's sign always from bit 7.
logic [1:0] shpk2_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_shpk2_break=%d", shpk2_break_sim)) shpk2_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [7:0] shpn_0_a = ({8{shpk_e0}} & gpr_dst_hi[7:0]) |
                                  ({8{shpk_e2}} & gpr_dst_lo[15:8]) |
                                  ({8{shpk_e4}} & gpr_src_hi[7:0]);
`Z486_KEEP_NODE wire [7:0] shpn_0_b = ({8{shpk_e5}} & gpr_src_lo[7:0]) |
                                  ({8{shpk_e6}} & gpr_src_lo[15:8]) |
                                  ({8{shpk_e3}} & pre_lo[7:0]);
`Z486_KEEP_NODE wire [7:0] shpn_8_a = ({8{shpk_e0}} & gpr_dst_hi[15:8]) |
                                  ({8{shpk_e7}} & gpr_dst_lo[7:0]) |
                                  ({8{shpk_e4}} & gpr_src_hi[15:8]);
`Z486_KEEP_NODE wire [7:0] shpn_8_b = ({8{shpk_e11}} & gpr_src_lo[7:0]) |
                                  ({8{shpk_e12}} & gpr_src_lo[15:8]) |
                                  ({8{shpk_e9}} & pre_hi[7:0]);
`Z486_KEEP_NODE wire [7:0] shpn_8_c = ({8{shpk_e8}} & gpr_dst_lo[15:8]) |
                                  ({8{shpk_e10}} & pre_lo[15:8]);
`Z486_KEEP_NODE wire [15:0] shpn_16_a = ({16{shpk_e13}} & gpr_dst_hi[15:0]) |
                                  ({16{shpk_e14}} & gpr_dst_hi[31:16]) |
                                  ({16{shpk_e15}} & gpr_dst_lo[15:0]);
`Z486_KEEP_NODE wire [15:0] shpn_16_b = ({16{shpk_e16}} & gpr_dst_lo[31:16]) |
                                  ({16{shpk_e19}} & gpr_src_hi[15:0]) |
                                  ({16{shpk_e20}} & gpr_src_hi[31:16]);
`Z486_KEEP_NODE wire [15:0] shpn_16_c = ({16{shpk_e21}} & gpr_src_lo[15:0]) |
                                  ({16{shpk_e22}} & gpr_src_lo[31:16]) |
                                  ({16{shpk_e17}} & pre_hi[15:0]);
`Z486_KEEP_NODE wire [15:0] shpn_16_d = ({16{shpk_e9}} & pre_hi[23:8]) |
                                  ({16{shpk_e18 && (shpk2_break_sim != 2'd1)}} & pre_lo[31:16]);
`Z486_KEEP_NODE wire [7:0] shpn_32_a = ({8{shpk_e23}} & gpr_dst_hi[7:0]) |
                                  ({8{shpk_e24}} & gpr_dst_lo[7:0]) |
                                  ({8{shpk_e28}} & gpr_src_hi[7:0]);
`Z486_KEEP_NODE wire [7:0] shpn_32_b = ({8{shpk_e29}} & gpr_src_lo[7:0]) |
                                  ({8{shpk_e25}} & pre_hi[7:0]) |
                                  ({8{shpk_e26}} & pre_hi[23:16]);
// (shreg: shpn_32_c stands behind the sign fill's enables, below)
`Z486_KEEP_NODE wire [7:0] shpn_40_a = ({8{shpk_e23}} & gpr_dst_hi[15:8]) |
                                  ({8{shpk_e28}} & gpr_src_hi[15:8]) |
                                  ({8{shpk_e29}} & gpr_src_lo[15:8]);
`Z486_KEEP_NODE wire [7:0] shpn_40_b = ({8{shpk_e25}} & pre_hi[15:8]) |
                                  ({8{shpk_e26}} & pre_hi[31:24]) |
                                  ({8{shpk_e27}} & pre_lo[15:8]);
`Z486_KEEP_NODE wire [15:0] shpn_48_a = ({16{shpk_e30}} & gpr_dst_hi[15:0]) |
                                  ({16{shpk_e31}} & gpr_dst_hi[31:16]) |
                                  ({16{shpk_e32}} & gpr_dst_lo[15:0]);
`Z486_KEEP_NODE wire [15:0] shpn_48_b = ({16{shpk_e34}} & pre_hi[31:16]) |
                                  ({16{shpk_e27}} & pre_lo[15:0]) |
                                  ({16{shpk_e35}} & gpr_src_hi[15:0]);
`Z486_KEEP_NODE wire [15:0] shpn_48_c = ({16{shpk_e36}} & gpr_src_hi[31:16]) |
                                  ({16{shpk_e37}} & gpr_src_lo[15:0]) |
                                  ({16{shpk_e38}} & gpr_src_lo[31:16]);
// The sign fill of a one-word SAR (sh1c: its other half has class 0, where the two-word recipe had SHIFT1's {32{sign}}): the
// register's sign at the operand size, in bits 39-8 of a byte's input, 47-16 of a word's, 63-32 of a dword's; one node for each
// group of bits, from the register views. 0 in every other word and in the other cores.
`ifdef P2I_CORE_FAST
wire        sh1c_sar = sh1c_fast && (operation == SAR);
`else
wire        sh1c_sar = 1'b0;
`endif
`Z486_KEEP_NODE wire shpf_eb0 = sh1c_sar && shpk_b && !shpk_r2d;
`Z486_KEEP_NODE wire shpf_eb1 = sh1c_sar && shpk_b && shpk_r2d;
`Z486_KEEP_NODE wire shpf_ew0 = sh1c_sar && shpk_w && (!shpk_r2d || (shpk2_break_sim == 2'd2));
`Z486_KEEP_NODE wire shpf_ew1 = sh1c_sar && shpk_w && shpk_r2d && (shpk2_break_sim != 2'd2);
`Z486_KEEP_NODE wire shpf_ebw = sh1c_sar && ((shpk_b && shpk_r2d) || (shpk_w && (!shpk_r2d || (shpk2_break_sim == 2'd2))));
`Z486_KEEP_NODE wire shpf_ed0 = sh1c_sar && shpk_d && !shpk_r2d;
`Z486_KEEP_NODE wire shpf_ed1 = sh1c_sar && shpk_d && shpk_r2d;
// P2i Lab (shreg): bits 39-32 take a dword's fill here and a byte's or word's below: both together went through one more LUT
// that the eight bits shared
`Z486_KEEP_NODE wire [7:0] shpn_32_c = ({8{shpk_e27}} & pre_lo[7:0]) | {8{shpf_ed0 && gpr_dst_lo[31]}} | {8{shpf_ed1 && gpr_dst_hi[31]}};
`Z486_KEEP_NODE wire shpf_b  = (shpf_eb0 && gpr_dst_lo[7]) || (shpf_eb1 && gpr_dst_lo[15]);
`Z486_KEEP_NODE wire shpf_bw = (shpf_eb0 && gpr_dst_lo[7]) || (shpf_ebw && gpr_dst_lo[15]) || (shpf_ew1 && gpr_dst_hi[15]);
`Z486_KEEP_NODE wire shpf_w  = (shpf_ew0 && gpr_dst_lo[15]) || (shpf_ew1 && gpr_dst_hi[15]);
`Z486_KEEP_NODE wire shpf_d  = (shpf_ed0 && gpr_dst_lo[31]) || (shpf_ed1 && gpr_dst_hi[31]);
wire [63:0] shift_input = {
    shpn_48_a | shpn_48_b | shpn_48_c | ({16{shpk_e33}} & gpr_dst_lo[31:16]) | {16{shpf_d}},
    shpn_40_a | shpn_40_b | ({8{shpk_e24}} & gpr_dst_lo[15:8]) | {8{shpf_w}} | {8{shpf_d}},
    shpn_32_a | shpn_32_b | shpn_32_c | ({8{shpk_e9}} & pre_hi[31:24]) | {8{shpf_bw}},
    shpn_16_a | shpn_16_b | shpn_16_c | shpn_16_d | {16{shpf_bw}},
    shpn_8_a | shpn_8_b | shpn_8_c | {8{shpf_b}},
    shpn_0_a | shpn_0_b | ({8{shpk_e1}} & gpr_dst_lo[7:0])};
// synthesis translate_off
assign shpk_input = {                                          // (without the fill: for the check SHPACK)
    shpn_48_a | shpn_48_b | shpn_48_c | ({16{shpk_e33}} & gpr_dst_lo[31:16]),
    shpn_40_a | shpn_40_b | ({8{shpk_e24}} & gpr_dst_lo[15:8]),
    shpn_32_a | shpn_32_b | ({8{shpk_e9}} & pre_hi[31:24]) | ({8{shpk_e27}} & pre_lo[7:0]),
    shpn_16_a | shpn_16_b | shpn_16_c | shpn_16_d,
    shpn_8_a | shpn_8_b | shpn_8_c,
    shpn_0_a | shpn_0_b | ({8{shpk_e1}} & gpr_dst_lo[7:0])};
wire shpk_sgn = shpk_b ? (shpk_r2d ? gpr_dst_lo[15] : gpr_dst_lo[7]) :      // (for the check P2I SH1C MISMATCH (input))
                shpk_w ? (shpk_r2d ? gpr_dst_hi[15] : gpr_dst_lo[15]) :
                         (shpk_r2d ? gpr_dst_hi[31] : gpr_dst_lo[31]);
// synthesis translate_on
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
// P2i Lab (shpk2): the low word's sign straight from the views, two LUTs behind them as the barrel's input, instead of behind the
// size format, the low word's select and the size's tap: an overflowing SAR fills SIGMA with it, after the barrel's time.
wire lsg_d = lo_gpr && !lo_src, lsg_s = lo_gpr && lo_src;
wire lsg_bh = (shpk2_break_sim != 2'd3);
`Z486_KEEP_NODE wire lsg_e0 = lsg_d && shpk_b && !(shpk_r2d && lsg_bh);
`Z486_KEEP_NODE wire lsg_e1 = lsg_d && ((shpk_b && shpk_r2d && lsg_bh) || (shpk_w && !shpk_r2d));
`Z486_KEEP_NODE wire lsg_e2 = lsg_d && shpk_w && shpk_r2d;
`Z486_KEEP_NODE wire lsg_e3 = lsg_d && shpk_d && !shpk_r2d;
`Z486_KEEP_NODE wire lsg_e4 = lsg_d && shpk_d && shpk_r2d;
`Z486_KEEP_NODE wire lsg_e5 = lsg_s && shpk_b && !shpk_r2s;
`Z486_KEEP_NODE wire lsg_e6 = lsg_s && ((shpk_b && shpk_r2s) || (shpk_w && !shpk_r2s));
`Z486_KEEP_NODE wire lsg_e7 = lsg_s && shpk_w && shpk_r2s;
`Z486_KEEP_NODE wire lsg_e8 = lsg_s && shpk_d && !shpk_r2s;
`Z486_KEEP_NODE wire lsg_e9 = lsg_s && shpk_d && shpk_r2s;
`Z486_KEEP_NODE wire lsg_a  = (lsg_e0 && gpr_dst_lo[7]) || (lsg_e1 && gpr_dst_lo[15]) || (lsg_e2 && gpr_dst_hi[15]);
`Z486_KEEP_NODE wire lsg_b  = (lsg_e3 && gpr_dst_lo[31]) || (lsg_e4 && gpr_dst_hi[31]) || (lsg_e5 && gpr_src_lo[7]);
`Z486_KEEP_NODE wire lsg_c  = (lsg_e6 && gpr_src_lo[15]) || (lsg_e7 && gpr_src_hi[15]) || (lsg_e8 && gpr_src_lo[31]);
`Z486_KEEP_NODE wire lsg_p  = lo_pre && (shpk_b ? pre_lo[7] : shpk_w ? pre_lo[15] : pre_lo[31]);
wire        low_sign = lsg_a || lsg_b || lsg_c || (lsg_e9 && gpr_src_hi[31]) || lsg_p;
// synthesis translate_off
wire p2i_low_sign_old = data_size == 2'd0 ? low_word[7] :
                        data_size == 2'd1 ? low_word[15] : low_word[31];
always @(posedge clk)
    if (reset_n && (^{data_size, lo_gpr, lo_src, shpk_r2s, shpk_r2d, low_word} !== 1'bx) && (low_sign !== p2i_low_sign_old))
        $fatal(1, "P2I LOWSIGN MISMATCH: %b, before %b (size %0d lo %b%b r2 %b%b low word %08x)",
               low_sign, p2i_low_sign_old, data_size, lo_gpr, lo_src, shpk_r2s, shpk_r2d, low_word);
// synthesis translate_on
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
// synthesis translate_off
// P2i Lab (shdir): what the barrel gave for a word that shifts OPR_R, for the data unit's check
wire [63:0] p2i_shdir_in  = swap ? {p2i_shop_av_ref, opr_r} : {opr_r, p2i_shop_av_ref};
wire [63:0] p2i_shdir_out = p2i_shdir_in >> count;
wire [31:0] p2i_shdir_ref = p2i_shdir_out[31:0];
wire        p2i_shdir_bad = overflow || (data_size != 2'd2);           // not the shift of 32 bits that it must be
// synthesis translate_on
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
assign flags_raw   = flags_value_r;                                     // P2i Lab (condlast)
assign flags_lanes = {3{!fv_ovf_r}} & {fv_size[1], fv_size != 2'd0, 1'b1};
assign flags_ones  = fv_ovf_r && fv_fill_r;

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
