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
    input  logic        exec_ns,            // P2i Lab (shplain): the same if nothing stalls
    input  logic [6:0]  aluop,
    input  logic [6:0]  shift_aluop,        // ROM-early ALU/jump field
    input  logic [5:0]  source_field,
    input  logic [3:0]  source_class,       // Predecoded SHIFT1 operand source
    input  logic [1:0]  shift2_source,      // Predecoded SHIFT2 operand source
    input  logic        is_shift2,          // ROM-predecoded SHIFT2 control
    input  logic        captured,           // P2i Lab: SHIFT2 or SHIFT SRCREG, registered with the word
    input  logic [4:0]  pre_terms,          // P2i Lab (shclass; shplain): {ALU SRCREG or DSTREG, ALU SRCREG, ALU DSTREG, src OPR_R, src DSTREG}, registered
    // P2i Lab (shcap): the operands of the word at the microcode ROM's port, where it shifts (data_unit.sv)
    input  logic        capture_en,         // it shifts
    input  logic [31:0] capture_src,        // its source: 0 for DSTREG, OPR_R and for SIGMA as this word finds it
    input  logic        capture_sig,        // its source is SIGMA as it finds it
    input  logic [31:0] capture_alu,        // its ALU operand: 0 for DSTREG and SRCREG
    input  logic [5:0]  alu_source,

    input  logic        instr_start,        // Capture per-instruction shift state
    input  logic        instr_is_shxd_next, // D2 lookahead for SHLD/SHRD
`ifdef P2I_CORE_FAST
    // P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift (decoder.sv instr_sh1w)
    input  logic        sh1c_load,          // instr_start of a one-word shift
    input  logic [4:0]  sh1c_raw_next,      //   its raw count: imm8[4:0], or 1 (D0 / D1)
    input  logic [2:0]  sh1c_op_next,       //   its operation (ModR/M.reg)
    input  logic [1:0]  sh1c_size_next,     //   its operand size
    input  logic        sh1c_fw,            // the word in q is such a shift's only word (z486.sv; here for the checks)
    input  logic        sh1c_np,            // P2i Lab (shplain): the same, for the packing: no captured operand
    input  logic [10:0] sh1c_rt,            //   a rotate's other half, the register again: the packing's enables
    input  logic [6:0]  sh1c_sg,            //   SAR's other half, the register's sign: likewise
    input  logic        shp_np,             // P2i Lab (shfold): the packing leaves the captured operands out
    input  logic [28:0] shp_en,             //   and takes the register's pieces by these (z486.sv shp_dec)
    input  logic [31:0] reg_lo,             //   DSTREG's two halves, registers 0-3 and 4-7, as they are,
    input  logic [31:0] reg_hi,
    input  logic        ld_v,               //   and a plain load's data that stand for one of them: valid, for which (ldeq)
    input  logic        ld_lo,
    input  logic        ld_hi,
    input  logic [31:0] ld_data,
`endif
    input  logic        carry_in,           // Carry captured at instruction start
    input  logic        shift_right,
    input  logic [2:0]  shift_operation,
    input  logic [1:0]  op_size,
    input  logic [1:0]  op_size_c,          // P2i Lab (shpre, timing only): the same, a second register (z486.sv), for the packing's second selects (shi_c)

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
    input  logic [31:0] sigma_lo,           // P2i Lab (shpre): the same, a second register (data_unit.sv), for the packing's low word: no gate shared with the high one
    input  logic [31:0] tmpb,
    input  logic [31:0] tmpc,
    input  logic [31:0] tmpd,
    input  logic [31:0] tmpe,
    input  logic [31:0] opr_r,
    input  logic [31:0] countr,

    output logic [1:0]  data_size,
    output logic [31:0] result,
    output logic [31:0] setup_result,       // SHIFT1 result consumed by data unit
    output logic [31:0] setup_rest,         // P2i Lab (sgrest): the same, but for SAR's,
    output logic        setup_fill,         //   which is its operand's sign in every bit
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
    // P2i Lab (condlast): what those three come from: the value, and which of its bits 31-16, 15-8 and 7-0 count
    output logic [31:0] flags_raw,
    output logic [2:0]  flags_lanes
);

logic        instr_is_shxd;
logic        instr_cf;
logic        swap;
logic [5:0]  count;       // Needs to represent 32 for LDBSLU with count zero.
logic [4:0]  count_raw_r;
logic        set_zsp;
// P2i Lab (shplain, 2026-12-23): a shift by the operand's width or more is no case of its own any more. The barrel's input holds the
// operand beside the half that moves in (0, or SAR's sign), in 64 bits, so that a plain count is right for every count that an
// instruction can have (0-31): to the right the count itself, for SHR and SAR alike; to the left the width less the count, and by more
// than the width 63, where the input is empty. The result's bits above the operand's size are nobody's (they are the barrel's own in
// every other shift too). The carry is the last bit that went out for these counts as for the others: SHR by the width gives the sign,
// SHL by the width bit 0, more than that 0 or SAR's sign. Gone with it: the choice of the fill behind the barrel (SIGMA, the deferred
// register write, the flags' value) and the sign of the low word that it needed.
// sx_ws_r, sx_wd_r: the word now shifting is a 16-bit SHLD's or SHRD's (three words in the barrel's input, below), sx_n_r: it is not.
`Z486_KEEP logic sx_ws_r, sx_wd_r, sx_n_r;
// synthesis translate_off
logic        overflow, eq_width, eq_width_cf;                   // the former case, for the check "P2I SHPLAIN"
logic [5:0]  p2i_cnt_old;
// synthesis translate_on
logic [1:0]  shift1_size;
logic [2:0]  operation;
logic [31:0] alu_value;
logic [31:0] shift2_operand_r;          // P2i Lab (shcap): the source of every word that shifts, not of a SHIFT2 alone
logic [31:0] shift_alu_r;               //   and its ALU operand
`Z486_KEEP logic shift_sig_r;           //   its source is SIGMA

// P2i Lab: registered in ucode_rom with the word (the same decode of the same fields).
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's only word (its SHIFT2 word 0FA / 106
// with sh1c_fw: decoder.sv instr_sh1w, z486.sv sh1c_fw_r) has no SHIFT1 result to capture: its
// operands are the register itself, the ALU operand being DSTREG in that word. ROL / ROR take
// DSTREG as the source too (class 2), SHL / SHR / SAR take 0 (class 0; SAR's sign fill joins at
// shift_input). Every other word, and the other cores, as before.
`ifdef P2I_CORE_FAST
wire sh1c_fast = sh1c_fw && is_shift2;                          // (shplain: only in the checks)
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
    if (!reset_n) begin
        shift2_operand_r <= 32'd0;
        shift_alu_r      <= 32'd0;
        shift_sig_r      <= 1'b0;
    end else if (capture_en) begin
        shift2_operand_r <= capture_src;
        shift_alu_r      <= capture_alu;
        shift_sig_r      <= capture_sig;
    end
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
// P2i Lab (shplain): the source is DSTREG by the word's own field; a one-word rotate's other half has its own enables (sh1c_rt).
wire src_d = pre_terms[0];
// P2i Lab (timing study 8, shopr): class 9 (OPR_R) leaves the case too and is picked by src_is_opr
// in the swap select below (src_mem_other).
// (shsrc: never set in a one-word shift's word, a SHIFT2, whose source counts as captured)
wire src_is_opr = pre_terms[1];
// P2i Lab (shcap, timing only, 2026-12-23): the operands that are no register of the instruction stand in registers beside the barrel when the word
// comes (shift2_operand_r, shift_alu_r; chosen in data_unit.sv while the word stands at the microcode ROM's port). They were chosen here, from
// TMPB to TMPE, SIGMA, COUNTR, the immediate and the constants: two or three gates and two long wires in front of the packing, the start of the
// core's slowest paths to SIGMA and to the deferred shift's data. SIGMA alone is still taken in the word's own clock: the word before may have
// written it. A one-word shift's word finds an older word's operands here and uses none (the packing's enables). Check "P2I SHCAP" (simulation):
// the former choices by the word's codes, in every word that shifts.
// synthesis translate_off
wire         p2i_shifts = reset_n && exec && ((aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_SHIFT2) || (aluop == ALUJMP_BITTST) ||
                                              (aluop == ALUJMP_USTEP_AAD_SHIFT));
wire  [31:0] p2i_shc_new = shift2_operand_r | ({32{shift_sig_r}} & sigma);
logic [31:0] p2i_shc_old;
int          p2i_shcap_n [0:3];
initial for (int k = 0; k < 4; k++) p2i_shcap_n[k] = 0;
always_comb begin
    case (source_class)
        4'd1:    p2i_shc_old = sigma;
        4'd2:    p2i_shc_old = gpr_dst_shift_size;                 // (regop)
        4'd4:    p2i_shc_old = immediate;
        4'd5:    p2i_shc_old = tmpb;
        4'd6:    p2i_shc_old = tmpc;
        4'd7:    p2i_shc_old = tmpd;
        4'd8:    p2i_shc_old = tmpe;
        4'd10:   p2i_shc_old = countr;
        4'd11:   p2i_shc_old = 32'hffff_ffff;
        default: p2i_shc_old = 32'd0;
    endcase
end
always @(posedge clk) if (p2i_shifts && !sh1c_fast) begin             // (a SHIFT2's operand: the check "SHIFT2 OPERAND CAPTURE" below)
    if (captured ? shift_sig_r : (p2i_shc_new !== p2i_shc_old))
        $fatal(1, "P2I SHCAP MISMATCH: the source %08x (SIGMA %b), by the code %08x (class %0d, captured %b, word %02x)", p2i_shc_new, shift_sig_r,
               p2i_shc_old, source_class, captured, aluop);
    if (!captured && (source_class >= 4'd4)) p2i_shcap_n[0] <= p2i_shcap_n[0] + 1;
    if (!captured && (source_class == 4'd1)) p2i_shcap_n[1] <= p2i_shcap_n[1] + 1;
    if (captured) p2i_shcap_n[2] <= p2i_shcap_n[2] + 1;
    if ((alu_source == ALUSRC_TMPB) || (alu_source == ALUSRC_TMPC) || (alu_source == ALUSRC_TMPD)) p2i_shcap_n[3] <= p2i_shcap_n[3] + 1;
end
final $display("[shifter] shcap coverage: words that shift: source a temporary, COUNTR, the immediate or ones %0d, SIGMA %0d, SHIFT2's %0d; ALU operand a temporary %0d",
               p2i_shcap_n[0], p2i_shcap_n[1], p2i_shcap_n[2], p2i_shcap_n[3]);
// synthesis translate_on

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
wire alu_g = pre_terms[4];                                       // (shplain) DSTREG or SRCREG
wire alu_d = pre_terms[2];                                       // DSTREG
wire alu_s = (shclass_break_sim == 4'd1) ? pre_terms[4] : pre_terms[3];         // SRCREG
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
    if (p2i_cap_on && ({alu_s, alu_d, alu_g, src_is_opr, src_d || (sh1c_fast && (operation[2:1] == 2'b00))} !==
                       {p2i_shc_alu_src, p2i_shc_alu_gpr && !p2i_shc_alu_src, p2i_shc_alu_gpr, p2i_shc_src_opr, p2i_shc_src_gpr}))
        $fatal(1, "P2I SHCLASS: terms %b, old %b (class %0d captured %b alu source %02x)",
               {alu_s, alu_d, alu_g, src_is_opr, src_d},
               {p2i_shc_alu_src, p2i_shc_alu_gpr && !p2i_shc_alu_src, p2i_shc_alu_gpr, p2i_shc_src_opr, p2i_shc_src_gpr},
               source_class, captured, alu_source);
    if (exec && (src_d || alu_g))
        p2i_shc_n <= p2i_shc_n + 1;
end
final $display("[shifter] shclass coverage: executed shifter words with a GPR term %0d", p2i_shc_n);
// synthesis translate_on
// synthesis translate_off
// (shcap) the ALU operand that is no register of the instruction, by the word's own code
logic [31:0] alu_other_ref;
always @(posedge clk)
    if (p2i_shifts && !sh1c_fast && (alu_source != ALUSRC_DSTREG) && (alu_source != ALUSRC_SRCREG) && (shift_alu_r !== alu_other_ref))
        $fatal(1, "P2I SHCAP MISMATCH: the ALU operand %08x, by the code %02x %08x (word %02x)", shift_alu_r, alu_source, alu_other_ref, aluop);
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
`ifdef P2I_CORE_FAST
wire pre_np = shp_np;                                           // (shfold: nothing of them in a one-word shift)
`else
wire pre_np = 1'b0;
`endif
`Z486_KEEP_NODE wire [31:0] pre_hi = {32{!pre_np}} & (swap ? shift_alu_r : (shift2_operand_r | ({32{shift_sig_r}} & sigma)));                // (shcap)
`Z486_KEEP_NODE wire [31:0] pre_lo = {32{!pre_np}} & (swap ? (shift2_operand_r | ({32{shift_sig_r}} & sigma_lo)) : shift_alu_r);          // (shpre)
// The ALU operand as such, for the bit test's carry. (regop, data_unit.sv: a register too stands in shift_alu_r when the word comes)
assign alu_value = shift_alu_r;
// synthesis translate_off
longint p2i_rgo_n [0:2] = '{default: 0};
always @(posedge clk) if (p2i_shifts && !sh1c_fast) begin
    if ((alu_source == ALUSRC_DSTREG) && (shift_alu_r !== gpr_dst_shift_size))
        $fatal(1, "P2I REGOP MISMATCH: DSTREG taken a clock before %08x, as the word reads it %08x (size %0d, word %02x)", shift_alu_r, gpr_dst_shift_size,
               data_size, aluop);
    if ((alu_source == ALUSRC_SRCREG) && (shift_alu_r !== gpr_src_shift_size))
        $fatal(1, "P2I REGOP MISMATCH: SRCREG taken a clock before %08x, as the word reads it %08x (size %0d, word %02x)", shift_alu_r, gpr_src_shift_size,
               data_size, aluop);
    if (!captured && (source_class == 4'd2) && (shift2_operand_r !== gpr_dst_shift_size))
        $fatal(1, "P2I REGOP MISMATCH: a bit test's register taken a clock before %08x, as the word reads it %08x (size %0d)", shift2_operand_r,
               gpr_dst_shift_size, data_size);
    if (alu_source == ALUSRC_DSTREG) p2i_rgo_n[(aluop == ALUJMP_BITTST) ? 1 : 0] <= p2i_rgo_n[(aluop == ALUJMP_BITTST) ? 1 : 0] + 1;
    if (alu_source == ALUSRC_SRCREG) p2i_rgo_n[2] <= p2i_rgo_n[2] + 1;
end
final $display("[shifter] regop coverage: words that shift DSTREG %0d, bit tests of it %0d, words that shift with SRCREG as the ALU operand %0d", p2i_rgo_n[0], p2i_rgo_n[1],
               p2i_rgo_n[2]);
// synthesis translate_on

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
// (shplain: the two halves are the packing's own now, checked behind it, "P2I SHPACK")
always @(posedge clk)
    if (p2i_shifts && !sh1c_fast && !$isunknown(alu_source) && (alu_value !== p2i_shop_av_ref))                     // (shcap: in every word that shifts)
        $fatal(1, "P2I SHOP MISMATCH: alusrc=%02x alu=%08x ref=%08x", alu_source, alu_value, p2i_shop_av_ref);
longint p2i_shop_edges = 0, p2i_shop_hd = 0, p2i_shop_hs = 0, p2i_shop_ld = 0, p2i_shop_ls = 0;
always @(posedge clk) begin
    p2i_shop_edges <= p2i_shop_edges + 1;
    if (gpr_dst_shift_size != gpr_src_shift_size) begin
        if (swap ? alu_d : src_d)
            p2i_shop_hd <= p2i_shop_hd + 1;
        if (swap && alu_s)
            p2i_shop_hs <= p2i_shop_hs + 1;
        if (swap ? src_d : alu_d)
            p2i_shop_ld <= p2i_shop_ld + 1;
        if (!swap && alu_s)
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
// synthesis translate_off
// P2i Lab (shplain): the barrel's former input, for the check SHPACK: from the reference operands, a one-word SAR's sign in place of its 0, and the
// double shift's layout for a captured word only (before shplain: for every word behind such an instruction).
// (The three words are a double shift's only, not those of another word that runs behind such an instruction.)
wire        p2i_sar1 = sh1c_fast && (operation == SAR);
wire        p2i_sar1_s = data_size == 2'd0 ? p2i_shop_lo_ref[7] : data_size == 2'd1 ? p2i_shop_lo_ref[15] : p2i_shop_lo_ref[31];
wire [31:0] high_word = p2i_sar1 ? {32{p2i_sar1_s}} : p2i_shop_hi_ref;
wire [31:0] low_word  = p2i_shop_lo_ref;
wire [63:0] shift_input_w = !(instr_is_shxd && captured) ? {high_word, low_word[15:0]} :
                            swap ? {low_word[15:0], low_word[15:0],
                                    high_word[15:0], low_word[15:0]} :
                                   {16'd0, high_word[15:0], high_word[15:0],
                                    low_word[15:0]};
wire [63:0] shift_input_old = data_size == 2'd0 ? {high_word, low_word[7:0]} :
                              data_size == 2'd1 ? shift_input_w :
                                                    {high_word, low_word};
// synthesis translate_on
// P2i Lab (shfold, timing only, 2026-12-24): THE COUNT'S UPPER PART GOES INTO THE PACKING. The barrel's input of 64 bits was put together from
// the registers' halves, the load that is forwarded and the captured operands, then shifted by the count's six bits: eight gates and their wires
// from a register to the held shift, the longest family of three compiles. Now 48 bits are put together that are already moved by the count's
// bits 5-4 (shift_m), and shifted by 0-15 in two steps. There are two kinds of words, and each has zeros where the other one packs:
//  - the microcode's own: both operands stand in registers (shcap, regop) and pass four gates: which half (pre_*), the size (shi_*: the
//    former packing, whose size codes are one gate behind the registers), bits 5-4 (shm_k), the join;
//  - a one-word shift (the Fast core): which piece of the register, or of the load that stands for it, or of SAR's sign goes where is known at the
//    issue for the operation, the size, the register and the count: shp_en (z486.sv), one gate behind registers with the load's choice; one gate that
//    takes the pieces (shn_*, shs_*), then the join. The register file, its read, these two, two for the shift: six gates.
// shift_low is the bit below shift_m, the last one that goes out if the count's lower part is 0 (made for SHR and SAR, the only ones that use it).
// The same in every word that shifts: check "P2I SHFOLD" against the former packing (shift_input_old), in all 48 bits, but for those that a one-word
// SAR of a byte or word leaves above its operand (nobody's: the result's bits above the size). The former enables' switches +p2i_shclass_break,
// +p2i_shplain_break=3 to 6 and sh1c_rt / sh1c_sg have nothing left to break here.
// +p2i_shpkb_break (simulation only, a broken version for it): a captured operand's own size is not used. +p2i_shpk2_break=1: bits 31-16 without
// the second operand's upper half. +p2i_shfold_break=N: 1, a load's data are not taken; 2, the register's upper half is not moved down; 3, a word's
// sign is not taken for SAR by 16 and more; 4, shift_low is lost; 5 (z486.sv).
logic       shpkb_brk_sim = 1'b0;
logic [1:0] shpk2_break_sim = 2'd0;
logic [2:0] shplain_break_sim = 3'd0;                           // (shplain: 1 and 2, the counts below)
logic [2:0] shfold_break_sim = 3'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shpkb_break")) shpkb_brk_sim = 1'b1;
initial if (!$value$plusargs("p2i_shpk2_break=%d", shpk2_break_sim)) shpk2_break_sim = 2'd0;
initial if (!$value$plusargs("p2i_shplain_break=%d", shplain_break_sim)) shplain_break_sim = 3'd0;
initial if (!$value$plusargs("p2i_shfold_break=%d", shfold_break_sim)) shfold_break_sim = 3'd0;
// synthesis translate_on
wire shi_cap = captured && !shpkb_brk_sim;
`Z486_KEEP_NODE wire [1:0]  shi_s  = shi_cap ? shift1_size : op_size;                                       // the size: b 0, w 1, d 2
`Z486_KEEP_NODE wire [1:0]  shi_c  = {((shi_cap ? shift1_size : op_size_c) == 2'd1) && !sx_wd_r, ((shi_cap ? shift1_size : op_size_c) == 2'd0) || sx_ws_r};   // (shpre)
`Z486_KEEP_NODE wire [15:0] shi_0  = {(shi_s == 2'd0) ? pre_hi[7:0] : pre_lo[15:8], pre_lo[7:0]};           // bits 15-0 of the former input
`Z486_KEEP_NODE wire [15:0] shi_1  = (shi_s == 2'd0) ? pre_hi[23:8] : (shi_s == 2'd1) ? pre_hi[15:0] : (pre_lo[31:16] & {16{shpk2_break_sim != 2'd1}});
`Z486_KEEP_NODE wire [15:0] shi_2  = {(shi_c == 2'd0) ? pre_hi[15:8] : (shi_c == 2'd1) ? 8'd0          : (shi_c == 2'd2) ? pre_hi[31:24] : pre_lo[15:8],
                                      (shi_c == 2'd0) ? pre_hi[7:0]  : (shi_c == 2'd1) ? pre_hi[31:24] : (shi_c == 2'd2) ? pre_hi[23:16] : pre_lo[7:0]};
`Z486_KEEP_NODE wire [15:0] shi_3  = ({16{shi_s[1]}} & pre_hi[31:16]) | ({16{sx_ws_r}} & pre_lo[15:0]);
`Z486_KEEP_NODE wire [47:0] shm_k  = {(count[5:4] == 2'd0) ? shi_2 : (count[5:4] == 2'd1) ? shi_3 : 16'd0,
                                      (count[5:4] == 2'd0) ? shi_1 : (count[5:4] == 2'd1) ? shi_2 : (count[5:4] == 2'd2) ? shi_3 : 16'd0,
                                      (count[5:4] == 2'd0) ? shi_0 : (count[5:4] == 2'd1) ? shi_1 : (count[5:4] == 2'd2) ? shi_2 : shi_3};
`Z486_KEEP_NODE wire        shm_l  = (count[5:4] == 2'd1) ? shi_0[15] : (count[5:4] == 2'd2) ? shi_1[15] : (count[5:4] == 2'd3) ? shi_2[15] : 1'b0;
`ifdef P2I_CORE_FAST
localparam logic [28:0] SHP_HI = 29'h154A_5514;                 // the enables that take reg_hi: m_h d2_h d1_h sb_h s1_h s0_h D_hiU D_hi0 C_hiU C_hi0 A_hiU A_hi0
wire        shl_v = ld_v && (shfold_break_sim != 3'd1);
wire [28:0] shp_e = shp_en & ~((shfold_break_sim == 3'd2) ? 29'h0000_0018 : 29'd0) & ~((shfold_break_sim == 3'd3) ? 29'h0001_0000 : 29'd0);
`Z486_KEEP_NODE wire [28:0] shp_r = shp_e & ~(({29{ld_v && ld_lo}} & ~SHP_HI) | ({29{ld_v && ld_hi}} & SHP_HI));     // from the register
`Z486_KEEP_NODE wire shl_a0 = shl_v && ((shp_e[0] && ld_lo) || (shp_e[2] && ld_hi)),   shl_a1 = shl_v && shp_e[1] && ld_lo;     // from the load's data
`Z486_KEEP_NODE wire shl_au = shl_v && ((shp_e[3] && ld_lo) || (shp_e[4] && ld_hi)),   shl_b1 = shl_v && shp_e[6] && ld_lo;
`Z486_KEEP_NODE wire shl_b0 = shl_v && ((shp_e[5] && ld_lo) || (shp_e[2] && ld_hi)),   shl_c0 = shl_v && ((shp_e[7] && ld_lo) || (shp_e[8] && ld_hi));
`Z486_KEEP_NODE wire shl_cu = shl_v && ((shp_e[9] && ld_lo) || (shp_e[10] && ld_hi)),  shl_d0 = shl_v && ((shp_e[11] && ld_lo) || (shp_e[12] && ld_hi));
`Z486_KEEP_NODE wire shl_du = shl_v && ((shp_e[13] && ld_lo) || (shp_e[14] && ld_hi)), shl_07 = shl_v && shp_e[15] && ld_lo;
`Z486_KEEP_NODE wire shl_0f = shl_v && ((shp_e[16] && ld_lo) || (shp_e[17] && ld_hi)), shl_1f = shl_v && ((shp_e[18] && ld_lo) || (shp_e[19] && ld_hi));
`Z486_KEEP_NODE wire shl_b7 = shl_v && shp_e[20] && ld_lo,                             shl_bf = shl_v && ((shp_e[21] && ld_lo) || (shp_e[22] && ld_hi));
`Z486_KEEP_NODE wire shl_1w = shl_v && ((shp_e[23] && ld_lo) || (shp_e[24] && ld_hi)), shl_2w = shl_v && ((shp_e[25] && ld_lo) || (shp_e[26] && ld_hi));
`Z486_KEEP_NODE wire shl_m  = shl_v && ((shp_e[27] && ld_lo) || (shp_e[28] && ld_hi));
`Z486_KEEP_NODE wire [15:0] shn_a = {({8{shp_r[5]}} & reg_lo[15:8]) | ({8{shp_r[6]}} & reg_lo[7:0])  | ({8{shp_r[2]}} & reg_hi[15:8]),
                                     ({8{shp_r[0]}} & reg_lo[7:0])  | ({8{shp_r[1]}} & reg_lo[15:8]) | ({8{shp_r[2]}} & reg_hi[7:0])};
`Z486_KEEP_NODE wire [15:0] shn_b = ({16{shp_r[3]}} & reg_lo[31:16]) | ({16{shp_r[4]}} & reg_hi[31:16]);
`Z486_KEEP_NODE wire [15:0] shn_l = {({8{shl_b0}} & ld_data[15:8]) | ({8{shl_b1}} & ld_data[7:0])  | ({8{shl_au}} & ld_data[31:24]),
                                     ({8{shl_a0}} & ld_data[7:0])  | ({8{shl_a1}} & ld_data[15:8]) | ({8{shl_au}} & ld_data[23:16])};
`Z486_KEEP_NODE wire [15:0] shn_c = ({16{shp_r[7]}} & reg_lo[15:0]) | ({16{shp_r[8]}} & reg_hi[15:0]) | ({16{shp_r[9]}} & reg_lo[31:16]);
`Z486_KEEP_NODE wire [15:0] shn_d = ({16{shp_r[10]}} & reg_hi[31:16]) | ({16{shl_c0}} & ld_data[15:0]) | ({16{shl_cu}} & ld_data[31:16]);
`Z486_KEEP_NODE wire [15:0] shn_e = ({16{shp_r[11]}} & reg_lo[15:0]) | ({16{shp_r[12]}} & reg_hi[15:0]) | ({16{shp_r[13]}} & reg_lo[31:16]);
`Z486_KEEP_NODE wire [15:0] shn_f = ({16{shp_r[14]}} & reg_hi[31:16]) | ({16{shl_d0}} & ld_data[15:0]) | ({16{shl_du}} & ld_data[31:16]);
`Z486_KEEP_NODE wire shs_0r = (shp_r[15] && reg_lo[7]) || (shp_r[16] && reg_lo[15]) || (shp_r[17] && reg_hi[15]);        // SAR's sign: bits 7-0
`Z486_KEEP_NODE wire shs_0l = (shl_07 && ld_data[7]) || (shl_0f && ld_data[15]);
`Z486_KEEP_NODE wire shs_1r = (shp_r[20] && reg_lo[7]) || (shp_r[18] && reg_lo[15]) || (shp_r[19] && reg_hi[15]);        //   15-8
`Z486_KEEP_NODE wire shs_1l = (shl_b7 && ld_data[7]) || (shl_1f && ld_data[15]);
`Z486_KEEP_NODE wire shs_br = (shp_r[20] && reg_lo[7]) || (shp_r[21] && reg_lo[15]) || (shp_r[22] && reg_hi[15]);        //   47-16, a byte's or word's
`Z486_KEEP_NODE wire shs_bl = (shl_b7 && ld_data[7]) || (shl_bf && ld_data[15]);
`Z486_KEEP_NODE wire shs_d1 = (shp_r[23] && reg_lo[31]) || (shp_r[24] && reg_hi[31]) || (shl_1w && ld_data[31]);         //   31-16, a dword's
`Z486_KEEP_NODE wire shs_d2 = (shp_r[25] && reg_lo[31]) || (shp_r[26] && reg_hi[31]) || (shl_2w && ld_data[31]);         //   47-32, a dword's
`Z486_KEEP_NODE wire shs_mr = (shp_r[15] && reg_lo[7]) || (shp_r[27] && reg_lo[15]) || (shp_r[28] && reg_hi[15]);        // the bit below shift_m
`Z486_KEEP_NODE wire shs_ml = (shl_07 && ld_data[7]) || (shl_m && ld_data[15]);
`Z486_KEEP_NODE wire [47:0] shift_m = {shm_k[47:32] | shn_e | shn_f | {16{shs_br}} | {16{shs_bl}} | {16{shs_d2}},
                                       shm_k[31:16] | shn_c | shn_d | {16{shs_br}} | {16{shs_bl}} | {16{shs_d1}},
                                       shm_k[15:0]  | shn_a | shn_b | shn_l | {{8{shs_1r}}, {8{shs_0r}}} | {{8{shs_1l}}, {8{shs_0l}}}};
wire        shift_low = (shm_l || shs_mr || shs_ml) && (shfold_break_sim != 3'd4);
`else
wire [47:0] shift_m   = shm_k;
wire        shift_low = shm_l && (shfold_break_sim != 3'd4);
`endif
// the shift by the count's bits 3-0: by 0, 4, 8, 12, then by 0 to 3
wire [35:0] shf_a = (count[3:2] == 2'd0) ? shift_m[35:0] : (count[3:2] == 2'd1) ? shift_m[39:4] : (count[3:2] == 2'd2) ? shift_m[43:8] : shift_m[47:12];
wire [32:0] shifted = (count[1:0] == 2'd0) ? shf_a[32:0] : (count[1:0] == 2'd1) ? shf_a[33:1] : (count[1:0] == 2'd2) ? shf_a[34:2] : shf_a[35:3];
wire [15:0] shf_o = {shift_m[14:0], shift_low};
wire [3:0]  shf_p = (count[3:2] == 2'd0) ? shf_o[3:0] : (count[3:2] == 2'd1) ? shf_o[7:4] : (count[3:2] == 2'd2) ? shf_o[11:8] : shf_o[15:12];
wire        last_out_lsb = shf_p[count[1:0]];                   // the last bit that goes out to the right
// synthesis translate_off
// P2I SHFOLD: the former packing moved by the count's bits 5-4, in every word that shifts, and the last bit out to the right; and the flags of a
// double shift's three words: what the word's own registers say. Coverage: one-word shifts by the count's bit 4, with a load's data.
wire        p2i_shw = reset_n && exec && ((aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_SHIFT2) || (aluop == ALUJMP_BITTST));
wire [2:0]  p2i_sx = {instr_is_shxd && captured && (data_size == 2'd1) && swap, instr_is_shxd && captured && (data_size == 2'd1) && !swap,
                      !(instr_is_shxd && captured)};
wire [47:0] p2i_shm_mask = !p2i_sar1 ? 48'hffff_ffff_ffff : (data_size == 2'd0) ? 48'h0000_00ff_ffff : (data_size == 2'd1) ? 48'h0000_ffff_ffff : 48'hffff_ffff_ffff;
wire [63:0] p2i_shm_all = shift_input_old >> {count[5:4], 4'd0};
wire        p2i_shm_lsb = instr_is_shxd ? shift_right : ((operation == SHR) || (operation == SAR) || (operation == RCR));
longint     p2i_shf_n [0:3] = '{default: 0};
always @(posedge clk)
    if (p2i_shw) begin
        if (((shift_m ^ p2i_shm_all[47:0]) & p2i_shm_mask) !== 48'd0)
            $fatal(1, "P2I SHFOLD MISMATCH: the barrel's bits %012x, by the former packing %012x (size %0d count %0d shxd %b swap %b one-word %b operation %0d, DSTREG %08x)",
                   shift_m, p2i_shm_all[47:0], data_size, count, instr_is_shxd, swap, sh1c_fast, operation, gpr_dst_shift_size);
        if (is_shift2 && p2i_shm_lsb && (count != 6'd0) && (last_out_lsb !== shift_input_old[count - 6'd1]))
            $fatal(1, "P2I SHFOLD MISMATCH: the last bit out %b, by the former packing %b (size %0d count %0d one-word %b operation %0d)", last_out_lsb,
                   shift_input_old[count - 6'd1], data_size, count, sh1c_fast, operation);
        if ({sx_ws_r, sx_wd_r, sx_n_r || (data_size != 2'd1)} !== {p2i_sx[2:1], p2i_sx[0] || (data_size != 2'd1)})
            $fatal(1, "P2I SHFOLD MISMATCH: a double shift's words %b%b%b, by the word %b (size %0d)", sx_ws_r, sx_wd_r, sx_n_r, p2i_sx, data_size);
        if (sh1c_fast) p2i_shf_n[{1'b0, count_raw_r[4]}] <= p2i_shf_n[{1'b0, count_raw_r[4]}] + 1; else p2i_shf_n[3] <= p2i_shf_n[3] + 1;
`ifdef P2I_CORE_FAST
        if (sh1c_fast && ld_v && (ld_lo || ld_hi)) p2i_shf_n[2] <= p2i_shf_n[2] + 1;
`endif
    end
`ifdef P2I_CORE_FAST
always @(posedge clk) if (reset_n && exec && (shp_np !== sh1c_fast) && ((aluop == ALUJMP_SHIFT) || (aluop == ALUJMP_SHIFT2) || (aluop == ALUJMP_BITTST)))
    $fatal(1, "P2I SHFOLD MISMATCH: a word that shifts (%02x) runs with a one-word shift's enables %b, it is one %b", aluop, shp_np, sh1c_fast);
`endif
final $display("[shifter] shfold coverage: one-word shifts by less than 16 %0d, by 16 or more %0d, of a load's data %0d; the microcode's words that shift %0d",
               p2i_shf_n[0], p2i_shf_n[1], p2i_shf_n[2], p2i_shf_n[3]);
wire shpk_sgn = data_size == 2'd0 ? (shpk_r2d ? gpr_dst_lo[15] : gpr_dst_lo[7]) :      // (for the check P2I SH1C MISMATCH (input))
                data_size == 2'd1 ? (shpk_r2d ? gpr_dst_hi[15] : gpr_dst_lo[15]) :
                                    (shpk_r2d ? gpr_dst_hi[31] : gpr_dst_lo[31]);
// synthesis translate_on
// SHIFT2 width has only three architectural values. Spell out these taps so
// flag retirement does not infer full variable-index muxes after the barrel.
wire        last_out_msb = data_size == 2'd0 ? shifted[8] :
                           data_size == 2'd1 ? shifted[16] : shifted[32];
wire        shifted_sign = data_size == 2'd0 ? shifted[7] :
                           data_size == 2'd1 ? shifted[15] : shifted[31];
assign result = shifted[31:0];                                  // (shplain: for every count)
// synthesis translate_off
// P2i Lab (shplain): the former result and its parts, for the checks: the count as it was, an overflowing shift's fill.
wire        is_sar = (shift_operation == SAR) && !instr_is_shxd;
wire        low_sign = data_size == 2'd0 ? low_word[7] : data_size == 2'd1 ? low_word[15] : low_word[31];
wire [63:0] p2i_shifted_old = shift_input_old >> p2i_cnt_old;
wire [31:0] p2i_result_old = overflow ? (is_sar ? {32{low_sign}} : 32'd0) : p2i_shifted_old[31:0];
wire [31:0] p2i_wmask = data_size == 2'd0 ? 32'h0000_00ff : data_size == 2'd1 ? 32'h0000_ffff : 32'hffff_ffff;
longint     p2i_shp_n [0:5];
initial for (int k = 0; k < 6; k++) p2i_shp_n[k] = 0;
always @(posedge clk)
    if (p2i_shw && (aluop != ALUJMP_BITTST) && !pre_terms[1]) begin
        if (((result ^ p2i_result_old) & ((overflow || p2i_sar1) ? p2i_wmask : 32'hffff_ffff)) !== 32'd0)               // (shfold)
            $fatal(1, "P2I SHPLAIN MISMATCH: result %08x, before %08x (size %0d count %0d, before %0d, raw %0d, operation %0d, by the width or more %b)",
                   result, p2i_result_old, data_size, count, p2i_cnt_old, count_raw_r, operation, overflow);
        if (!overflow && (count !== p2i_cnt_old))
            $fatal(1, "P2I SHPLAIN MISMATCH: count %0d, before %0d", count, p2i_cnt_old);
        if (overflow) p2i_shp_n[{1'b0, operation[1:0]}] <= p2i_shp_n[{1'b0, operation[1:0]}] + 1;       // SHL 0, SHR 1, SAL 2, SAR 3
        if (overflow && eq_width) p2i_shp_n[4] <= p2i_shp_n[4] + 1;
        if (sx_ws_r || sx_wd_r) p2i_shp_n[5] <= p2i_shp_n[5] + 1;
    end
final $display("[shifter] shplain coverage: shifts by the width or more: SHL %0d SHR %0d SAL %0d SAR %0d, by the width itself %0d; 16-bit double shifts %0d",
               p2i_shp_n[0], p2i_shp_n[1], p2i_shp_n[2], p2i_shp_n[3], p2i_shp_n[4], p2i_shp_n[5]);
// P2i Lab (shdir): what the barrel gave for a word that shifts OPR_R, for the data unit's check
wire [63:0] p2i_shdir_in  = swap ? {p2i_shop_av_ref, opr_r} : {opr_r, p2i_shop_av_ref};
wire [63:0] p2i_shdir_out = p2i_shdir_in >> count;
wire [31:0] p2i_shdir_ref = p2i_shdir_out[31:0];
wire        p2i_shdir_bad = overflow || (data_size != 2'd2);           // not the shift of 32 bits that it must be
`ifdef P2I_CORE_FAST
// the one-word shift's registered enables, against what the word's own registers say
wire        p2i_e_rol = sh1c_fast && (operation == ROL), p2i_e_ror = sh1c_fast && (operation == ROR), p2i_e_sar = p2i_sar1;
wire        p2i_e_b = (shift1_size == 2'd0), p2i_e_w = (shift1_size == 2'd1), p2i_e_d = shift1_size[1], p2i_e_h = shpk_r2d;
wire [10:0] p2i_e_rt = {p2i_e_ror && p2i_e_d && !p2i_e_h, p2i_e_ror && p2i_e_d && p2i_e_h, p2i_e_rol && p2i_e_d && !p2i_e_h,
                        p2i_e_ror && p2i_e_w && !p2i_e_h, p2i_e_rol && p2i_e_d && p2i_e_h, p2i_e_ror && p2i_e_w && p2i_e_h,
                        p2i_e_h ? (p2i_e_ror && p2i_e_b) : (p2i_e_rol && !p2i_e_b), p2i_e_ror && p2i_e_b && !p2i_e_h,
                        p2i_e_rol && p2i_e_b && p2i_e_h, p2i_e_rol && !p2i_e_h, p2i_e_rol && !p2i_e_b && p2i_e_h};
wire [6:0]  p2i_e_sg = {p2i_e_sar && p2i_e_d && p2i_e_h, p2i_e_sar && p2i_e_d && !p2i_e_h, p2i_e_sar && (p2i_e_h ? p2i_e_b : p2i_e_w),
                        p2i_e_sar && p2i_e_w && p2i_e_h, p2i_e_sar && p2i_e_w && !p2i_e_h, p2i_e_sar && p2i_e_b && p2i_e_h,
                        p2i_e_sar && p2i_e_b && !p2i_e_h};
always @(posedge clk)
    if (reset_n && exec && ({sh1c_np, sh1c_rt, sh1c_sg} !== {sh1c_fast, p2i_e_rt, p2i_e_sg}))
        $fatal(1, "P2I SHPLAIN MISMATCH: a one-word shift's enables %b %b %b, by the word %b %b %b (word %02x)", sh1c_np, sh1c_rt, sh1c_sg,
               sh1c_fast, p2i_e_rt, p2i_e_sg, aluop);
`endif
// synthesis translate_on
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
// P2i Lab (shplain): the barrel's output for every count. Check FVRAW below, against the former value.
logic [31:0] flags_value_r;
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
assign flags_pf = ~^flags_value_r[7:0];
assign flags_zf = fv_zf_raw;
assign flags_sf = fv_sf_raw;
assign flags_raw   = flags_value_r;                                     // P2i Lab (condlast)
assign flags_lanes = {fv_size[1], fv_size != 2'd0, 1'b1};

// P2i Lab (sgrest, timing only, 2026-12-24): THE SIGN OF A SAR'S SETUP goes to SIGMA by itself, past the choice among the other shifts' setups.
`Z486_KEEP_NODE wire setup_sar = !instr_is_shxd && (shift_operation == SAR);
assign setup_fill   = setup_sar && ((op_size == 2'd0) ? alu_dst[7] : (op_size == 2'd1) ? alu_dst[15] : alu_dst[31]);
assign setup_result = setup_rest | {32{setup_fill}};
always_comb begin
    setup_rest = alu_dst;
    if (!instr_is_shxd) begin
        case (shift_operation)
            // Width is only 8/16/32: fixed taps avoid a width-dependent
            // bit-placement mux and mask/shift chain in SHIFT1 setup.
            RCL:     setup_rest   = op_size == 2'd0 ? {24'd0, instr_cf, alu_dst[7:1]} :
                                    op_size == 2'd1 ? {16'd0, instr_cf, alu_dst[15:1]} :
                                                         {instr_cf, alu_dst[31:1]};
            RCR:     setup_rest   = {alu_dst, instr_cf};
            SHL,
            SHR,
            SAL,
            SAR:     setup_rest   = 32'd0;                        // (sgrest: SAR's sign: setup_fill)
            default: setup_rest   = alu_dst;
        endcase
    end
end

// P2i Lab (shplain): the shift's state. Which of the two writes it, the word in EX (st_w) or the issue of a one-word shift, is chosen as if
// nothing stalled; whether it is written is the enable's alone (st_we), which the issue, the latest signal of the clock, reaches. No
// SHIFT1 or LDBS* word executes on an issue edge (none is at or after an RNI; check "P2I SH1C MISMATCH (load)").
wire st_op = (shift_aluop == ALUJMP_SHIFT1) || (shift_aluop == ALUJMP_LDBSRM) || (shift_aluop == ALUJMP_LDBSRU) ||
             (shift_aluop == ALUJMP_LDBSLM) || (shift_aluop == ALUJMP_LDBSLU);
`ifdef P2I_CORE_FAST
wire st_w  = st_op && exec_ns;
wire st_we = sh1c_load || (st_op && exec);
`else
wire st_w  = 1'b1;
wire st_we = st_op && exec;
`endif
// P2i Lab (tim25, timing only, 2026-12-31): THE COUNT IN THREE GATES BEHIND THE WORD'S SOURCE. The register CL or the immediate, late as the ALU's source is, went through the reduction, a compare with the width, a
// subtraction and the choice among the kinds: seven gates, the slowest way of two compiles in nine. Every bit of width - count, of its reduced form and of what a count beyond the width gives is a function of a few
// late bits: bits 4 and 3 and whether one of the bits 2-0 is set (cn_z). Which function it is, the kind of shift and the size tell, from registers (cn_3, cn_4, cn_5, cn_8, cn_16, cn_l).
// Check "P2I CNTSEL" (simulation): the former expressions. +p2i_tim25_break=8 (simulation only, a broken version for it): a 16-bit RCL's bit 4 as a SHLD's.
logic [3:0] tim25_brk_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_tim25_break=%d", tim25_brk_sim)) tim25_brk_sim = 4'd0;
// synthesis translate_on
wire [4:0] cn_r  = alu_src[4:0];
wire       cn_s1 = (shift_aluop == ALUJMP_SHIFT1);
wire       cn_dl = cn_s1 && instr_is_shxd && !shift_right;                                 // SHLD
wire       cn_n  = cn_s1 && !instr_is_shxd;
wire       cn_sh = cn_n && ((shift_operation == SHL) || (shift_operation == SAL));
wire       cn_lu = (shift_aluop == ALUJMP_LDBSLU) || cn_dl || cn_sh || (cn_n && (shift_operation == RCL));                          // width - count
wire       cn_lm = (shift_aluop == ALUJMP_LDBSLM) || (cn_n && (shift_operation == ROL));                                          // width - reduced count
wire       cn_rm = (shift_aluop == ALUJMP_LDBSRM) || (cn_n && (shift_operation == ROR));                                          // reduced count; else the count itself
wire       cn_b  = (op_size == 2'd0);
wire       cn_w  = (op_size == 2'd1);
wire       cn_d  = op_size[1];
`Z486_KEEP_NODE wire       cn_l  = cn_lu || cn_lm;
`Z486_KEEP_NODE wire       cn_8  = cn_sh && cn_b;                                    // a SHL of a byte, of a word: 63 beyond the width
`Z486_KEEP_NODE wire       cn_16 = cn_sh && cn_w;
`Z486_KEEP_NODE wire [2:0] cn_3  = cn_8 ? 3'd5 : cn_16 ? 3'd6 : cn_l ? (!cn_b ? 3'd2 : cn_lm ? 3'd4 : 3'd3) : (cn_rm && cn_b) ? 3'd1 : 3'd0;
`Z486_KEEP_NODE wire [2:0] cn_4  = cn_8 ? 3'd6 : (cn_l && cn_d) ? 3'd2 : (cn_lm && cn_w) ? 3'd4 : cn_lm ? 3'd1 : ((cn_dl || (tim25_brk_sim == 4'd8)) && cn_l) ? 3'd7 : cn_l ? (cn_w ? 3'd3 : 3'd5) :
                             ((cn_rm && !cn_d) || ((shplain_break_sim == 3'd2) && cn_n && cn_b && shift_operation[2] && shift_operation[0])) ? 3'd1 : 3'd0;
`Z486_KEEP_NODE wire [1:0] cn_5  = (cn_l && cn_d) ? 2'd1 : (cn_lu && !((shplain_break_sim == 3'd1) && cn_sh)) ? (cn_w ? 2'd2 : 2'd3) : 2'd0;
`Z486_KEEP_NODE wire       cn_z  = |cn_r[2:0];
`Z486_KEEP_NODE wire       cn_a1 = cn_r[1] ^ (cn_l && cn_r[0]);
`Z486_KEEP_NODE wire       cn_a2 = cn_r[2] ^ (cn_l && (cn_r[1] || cn_r[0]));
wire       cn_ge = (cn_8 && (cn_r[4] || (cn_r[3] && cn_z))) || (cn_16 && cn_r[4] && (cn_r[3] || cn_z));                            // (a part of each of the next three gates)
`Z486_KEEP_NODE wire       cn_q0 = cn_r[0] || cn_ge;
`Z486_KEEP_NODE wire       cn_q1 = cn_a1 || cn_ge;
`Z486_KEEP_NODE wire       cn_q2 = cn_a2 || cn_ge;
logic      cn_c3, cn_c4, cn_c5;
always_comb begin
    case (cn_3)
        3'd0:    cn_c3 = cn_r[3];
        3'd2:    cn_c3 = cn_r[3] ^ cn_z;
        3'd3:    cn_c3 = !(cn_r[3] ^ cn_z);
        3'd4:    cn_c3 = !cn_z;
        3'd5:    cn_c3 = cn_r[4] || !(cn_r[3] ^ cn_z);
        3'd6:    cn_c3 = (cn_r[3] ^ cn_z) || (cn_r[4] && (cn_r[3] || cn_z));
        default: cn_c3 = 1'b0;
    endcase
    case (cn_4)
        3'd0:    cn_c4 = cn_r[4];
        3'd1:    cn_c4 = 1'b0;
        3'd2:    cn_c4 = cn_r[4] ^ (cn_r[3] || cn_z);
        3'd3:    cn_c4 = !(cn_r[4] ^ (cn_r[3] || cn_z));
        3'd4:    cn_c4 = !(cn_r[3] || cn_z);
        3'd5:    cn_c4 = cn_r[4] ^ (cn_r[3] || cn_z) ^ (cn_r[3] ^ cn_z);
        3'd6:    cn_c4 = cn_r[4] || (cn_r[3] && cn_z);
        default: cn_c4 = !(cn_r[4] || cn_r[3] || cn_z);
    endcase
    case (cn_5)
        2'd0:    cn_c5 = 1'b0;
        2'd1:    cn_c5 = !(cn_r[4] || cn_r[3] || cn_z);
        2'd2:    cn_c5 = cn_r[4] && (cn_r[3] || cn_z);
        default: cn_c5 = cn_r[4] || (cn_r[3] && cn_z);
    endcase
end
`Z486_KEEP_NODE wire [2:0] cn_qh = {cn_c5, cn_c4, cn_c3};
wire [5:0] cn_q  = {cn_qh, cn_q2, cn_q1, cn_q0};
`ifdef P2I_CORE_FAST
// a one-word shift's, at its issue: from D2's registers
wire [5:0] cs_w   = (sh1c_size_next == 2'd0) ? 6'd8 : (sh1c_size_next == 2'd1) ? 6'd16 : 6'd32;
wire [5:0] cs_raw = {1'b0, sh1c_raw_next};
wire [5:0] cs_red = (sh1c_size_next == 2'd0) ? {3'd0, sh1c_raw_next[2:0]} : (sh1c_size_next == 2'd1) ? {2'd0, sh1c_raw_next[3:0]} : cs_raw;
`Z486_KEEP_NODE wire [5:0] cs_q = (sh1c_op_next == ROL) ? cs_w - cs_red : (sh1c_op_next == ROR) ? cs_red :
                  ((sh1c_op_next == SHL) || (sh1c_op_next == SAL)) ? ((cs_raw > cs_w) ? ((shplain_break_sim == 3'd1) ? 6'd31 : 6'd63) : cs_w - cs_raw) :     // (shplain)
                  cs_raw & ~{1'b0, (shplain_break_sim == 3'd2) && (sh1c_size_next == 2'd0), 4'd0};
always_ff @(posedge clk) if (st_we) count <= st_w ? cn_q : cs_q;
`else
always_ff @(posedge clk) if (st_we) count <= cn_q;
`endif
// synthesis translate_off
logic [5:0] p2i_cn_ref;                                                          // the former expressions
wire  [5:0] p2i_cn_raw = {1'b0, alu_src[4:0]};
wire  [5:0] p2i_cn_red = (op_size == 2'd0) ? {3'd0, alu_src[2:0]} : (op_size == 2'd1) ? {2'd0, alu_src[3:0]} : {1'b0, alu_src[4:0]};
longint     p2i_cn_n [0:2] = '{default: 0};
always_comb begin
    p2i_cn_ref = count;
    case (shift_aluop)
        ALUJMP_SHIFT1:
            if (instr_is_shxd) p2i_cn_ref = shift_right ? p2i_cn_raw : p2i_cn_raw > width ? 6'd0 - p2i_cn_raw : width - p2i_cn_raw;
            else
                case (shift_operation)
                    ROL:     p2i_cn_ref = width - p2i_cn_red;
                    ROR:     p2i_cn_ref = p2i_cn_red;
                    RCL:     p2i_cn_ref = width - p2i_cn_raw;
                    RCR:     p2i_cn_ref = p2i_cn_raw;
                    SHL,
                    SAL:     p2i_cn_ref = p2i_cn_raw > width ? ((shplain_break_sim == 3'd1) ? 6'd31 : 6'd63) : width - p2i_cn_raw;
                    default: p2i_cn_ref = p2i_cn_raw & ~{1'b0, (shplain_break_sim == 3'd2) && (op_size == 2'd0), 4'd0};
                endcase
        ALUJMP_LDBSRM: p2i_cn_ref = {1'b0, alu_src[4:0]} & (width - 1'b1);
        ALUJMP_LDBSRU: p2i_cn_ref = {1'b0, alu_src[4:0]};
        ALUJMP_LDBSLM: p2i_cn_ref = width - ({1'b0, alu_src[4:0]} & (width - 1'b1));
        ALUJMP_LDBSLU: p2i_cn_ref = width - {1'b0, alu_src[4:0]};
        default: ;
    endcase
end
always @(posedge clk) if (reset_n && st_we && st_w) begin
    if (cn_q !== p2i_cn_ref)
        $fatal(1, "P2I CNTSEL MISMATCH: a shift's count %0d, before %0d (word's operation %02x, double %b right %b, kind %0d size %0d, count %0d)", cn_q, p2i_cn_ref, shift_aluop, instr_is_shxd, shift_right,
               shift_operation, op_size, alu_src[4:0]);
    p2i_cn_n[cn_l ? 1 : 0] <= p2i_cn_n[cn_l ? 1 : 0] + 1;
    if (cn_ge) p2i_cn_n[2] <= p2i_cn_n[2] + 1;
end
final $display("[shifter] cntsel coverage: counts to the right %0d, to the left %0d, beyond the width %0d", p2i_cn_n[0], p2i_cn_n[1], p2i_cn_n[2]);
// synthesis translate_on
always_ff @(posedge clk) if (st_we) begin                                        // (count: tim25, above)
`ifdef P2I_CORE_FAST
    // P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's SHIFT1 state, loaded on its
    // issue edge (sh1c_load) from the D2 instruction as the SHIFT1 case below loads it from its
    // word: the count from imm8 or 1, the size and the operation.
    if (!st_w) begin
        count_raw_r <= sh1c_raw_next;
        shift1_size <= sh1c_size_next;
        swap <= !sh1c_op_next[0];
        operation <= sh1c_op_next;
        set_zsp <= (sh1c_op_next == SHL) || (sh1c_op_next == SAL) || (sh1c_op_next == SHR) || (sh1c_op_next == SAR);
        sx_ws_r <= 1'b0;
        sx_wd_r <= 1'b0;
        sx_n_r  <= 1'b1;
    end else
`endif
    begin
        sx_ws_r <= 1'b0;
        sx_wd_r <= 1'b0;
        sx_n_r  <= 1'b1;
        case (shift_aluop)
            ALUJMP_SHIFT1: begin
                count_raw_r <= alu_src[4:0];
                shift1_size <= op_size;

                if (instr_is_shxd) begin
                    swap <= !shift_right;
                    // (A left count past a 16-bit width selects src:src in
                    // the upper half of shift_input: 64-c.)
                    operation <= shift_right ? ROR : ROL;
                    set_zsp <= 1'b1;
                    sx_ws_r <= !shift_right && (op_size == 2'd1);
                    sx_wd_r <= shift_right && (op_size == 2'd1);
                    sx_n_r  <= 1'b0;
                end else begin
                    swap <= !shift_operation[0];
                    operation <= shift_operation;
                    set_zsp <= shift_operation == SHL || shift_operation == SHR ||
                               shift_operation == SAR || shift_operation == SAL;
                end
            end

            ALUJMP_LDBSRM: begin
                swap <= 1'b0;
            end
            ALUJMP_LDBSRU: begin
                swap <= 1'b0;
                shift1_size <= op_size;
            end
            ALUJMP_LDBSLM: begin
                swap <= 1'b1;
            end
            ALUJMP_LDBSLU: begin
                swap <= 1'b1;
                shift1_size <= op_size;
                count_raw_r <= alu_src[4:0];
                set_zsp <= 1'b0;
                operation <= SHL;
            end
            default: ;
        endcase
    end
end
// synthesis translate_off
// P2i Lab (shplain): the former case of a shift by the width or more, and its count
function automatic logic [5:0] p2i_cnt_f(input logic [2:0] op, input logic [1:0] sz, input logic [5:0] raw);
    logic [5:0] w, red;
    w = (sz == 2'd0) ? 6'd8 : (sz == 2'd1) ? 6'd16 : 6'd32;
    red = (sz == 2'd0) ? {3'd0, raw[2:0]} : (sz == 2'd1) ? {2'd0, raw[3:0]} : raw;
    case (op)
        ROL:      p2i_cnt_f = w - red;
        ROR:      p2i_cnt_f = red;
        RCL:      p2i_cnt_f = w - raw;
        RCR:      p2i_cnt_f = raw;
        SHL, SAL: p2i_cnt_f = (raw >= w) ? 6'd31 : w - raw;
        default:  p2i_cnt_f = (raw >= w) ? 6'd31 : raw;
    endcase
endfunction
always @(posedge clk) begin
    if (reset_n && exec && !exec_ns)
        $fatal(1, "P2I SHPLAIN MISMATCH: a word executes that does not if nothing stalls");
`ifdef P2I_CORE_FAST
    if (sh1c_load) begin
        overflow    <= ({1'b0, sh1c_raw_next} >= ((sh1c_size_next == 2'd0) ? 6'd8 : (sh1c_size_next == 2'd1) ? 6'd16 : 6'd32)) && sh1c_op_next[2];
        eq_width    <= ({1'b0, sh1c_raw_next} == ((sh1c_size_next == 2'd0) ? 6'd8 : (sh1c_size_next == 2'd1) ? 6'd16 : 6'd32)) && sh1c_op_next[2];
        p2i_cnt_old <= p2i_cnt_f(sh1c_op_next, sh1c_size_next, {1'b0, sh1c_raw_next});
    end else
`endif
    if (exec) begin
        case (shift_aluop)
            ALUJMP_SHIFT1:
                if (instr_is_shxd) begin
                    overflow <= 1'b0;
                    p2i_cnt_old <= shift_right ? {1'b0, alu_src[4:0]} : ({1'b0, alu_src[4:0]} > width) ? 6'd0 - {1'b0, alu_src[4:0]} : width - {1'b0, alu_src[4:0]};
                end else begin
                    overflow    <= ({1'b0, alu_src[4:0]} >= width) && shift_operation[2];
                    eq_width    <= ({1'b0, alu_src[4:0]} == width) && shift_operation[2];
                    eq_width_cf <= shift_operation[0] ? dst_sign : alu_dst[0];
                    p2i_cnt_old <= p2i_cnt_f(shift_operation, op_size, {1'b0, alu_src[4:0]});
                end
            ALUJMP_LDBSRM: begin overflow <= 1'b0; p2i_cnt_old <= {1'b0, alu_src[4:0]} & (width - 1'b1); end
            ALUJMP_LDBSRU: begin overflow <= 1'b0; p2i_cnt_old <= {1'b0, alu_src[4:0]}; end
            ALUJMP_LDBSLM: begin overflow <= 1'b0; p2i_cnt_old <= width - ({1'b0, alu_src[4:0]} & (width - 1'b1)); end
            ALUJMP_LDBSLU: begin overflow <= 1'b0; p2i_cnt_old <= width - {1'b0, alu_src[4:0]}; end
            default: ;
        endcase
    end
end
initial if ((SHL != 3'd4) || (SHR != 3'd5) || (SAL != 3'd6) || (SAR != 3'd7))
    $fatal(1, "P2I SHPLAIN: the shifts' codes are not 4-7");
// synthesis translate_on

// synthesis translate_off
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift's eq_width_cf (SHIFT1 took it from
// the register: SHR its sign, SHL its bit 0) from the barrel's operand, the register: low_sign for
// SHR (the low word is the register), high_word[0] for SHL (the high word is). (shplain: for the checks)
`ifdef P2I_CORE_FAST
wire eq_width_cf_eff = sh1c_fast ? (operation[0] ? low_sign : high_word[0]) : eq_width_cf;
`else
wire eq_width_cf_eff = eq_width_cf;
`endif
// synthesis translate_on

// P2i Lab: the SHIFT2 carry flag's next value as one AND-OR of the barrel taps (timing study
// 5, fwd5-shflags). The old statements picked one of last_out_msb, last_out_lsb, shifted[0],
// shifted_sign, low_sign, eq_width_cf or 0 by instr_is_shxd, shift_right, operation, overflow
// and eq_width, after the data_size taps: Quartus built tap -> mux -> mux -> flop, three LUTs
// after the barrel. Here the selects (flops, or one LUT of flops for data_size) are spread over
// the taps: cf_g1 = the msb taps, cf_g2 = the sign taps, cf_g3 = bit 0 and last_out_lsb; at most one
// select term is 1 and the taps' data_size terms are exclusive, so flags_cf_next is the old value for
// every shift (shplain: also by the width or more). Checked below ("P2I SHFLAGS MISMATCH").
wire cf_ds0   = (data_size == 2'd0);
wire cf_ds1   = (data_size == 2'd1);
wire cf_ds2   = !cf_ds0 && !cf_ds1;     // the old taps' "else" (data_size 2, and 3)
wire cf_shl   = (operation == SHL) || (operation == SAL);
wire cf_t_msb = instr_is_shxd ? !shift_right : (cf_shl || (operation == RCL));
wire cf_t_lsb = instr_is_shxd ?  shift_right : ((operation == SHR) || (operation == SAR) || (operation == RCR));
wire cf_t_s0  = !instr_is_shxd && (operation == ROL);
wire cf_t_sg  = !instr_is_shxd && (operation == ROR);
`Z486_KEEP_NODE wire cf_g1 = (cf_t_msb && cf_ds0 && shifted[8]) ||
                             (cf_t_msb && cf_ds1 && shifted[16]) ||
                             (cf_t_msb && cf_ds2 && shifted[32]);
`Z486_KEEP_NODE wire cf_g2 = (cf_t_sg && cf_ds0 && shifted[7]) ||
                             (cf_t_sg && cf_ds1 && shifted[15]) ||
                             (cf_t_sg && cf_ds2 && shifted[31]);
`Z486_KEEP_NODE wire cf_g3 = (cf_t_s0 && shifted[0]) || (cf_t_lsb && last_out_lsb);
wire flags_cf_next = cf_g1 || cf_g2 || cf_g3;

// P2i Lab (timing study 8, flraw): CF and OF formed after their flops from registered barrel taps
// (as fvraw does for the Z / S / P value), so that no LUT follows the barrel before a flop. CF: the
// taps, last_out_lsb and the one-hot select terms, registered on every SHIFT2 edge with a
// nonzero count (E, the old flags_cf's only write): flags_cf is flags_cf_next on those values. OF:
// the same taps (shof, below). Checks: SHFLAGS (3) for CF, SHOF for OF.
logic [6:0] fl_cf_tap_r;     // {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15], shifted[7], shifted[0]}
logic       fl_cf_lsb_r;     // last_out_lsb
logic [7:0] fl_cf_sel_r;     // {msb by ds2, ds1, ds0, sign by ds2, ds1, ds0, bit 0, last_out_lsb}
assign flags_cf = (fl_cf_sel_r[7] && fl_cf_tap_r[6]) || (fl_cf_sel_r[6] && fl_cf_tap_r[5]) ||
                  (fl_cf_sel_r[5] && fl_cf_tap_r[4]) || (fl_cf_sel_r[4] && fl_cf_tap_r[3]) ||
                  (fl_cf_sel_r[3] && fl_cf_tap_r[2]) || (fl_cf_sel_r[2] && fl_cf_tap_r[1]) ||
                  (fl_cf_sel_r[1] && fl_cf_tap_r[0]) || (fl_cf_sel_r[0] && fl_cf_lsb_r);
// P2i Lab (shof, a correction, 2026-12-22): OF behind a shift or a rotate by more than one kept the value of an older instruction, and SAL
// (the /6 encoding) never wrote it. Intel leaves it undefined for a count above one; the real 80386 writes it for every count but 0 (the
// register forms of the SingleStepTests captures: 100 % of them by this rule), and later processors write it as well, so that a signed
// jump behind "imul eax, ecx / sar eax, 16" went the wrong way only here. The rule is that of a count of one, on the result: to the left
// (SHL SAL RCL SHLD) the sign xor CF, ROL the sign xor bit 0, to the right (SHR SAR ROR RCR SHRD) the sign xor the bit below it (0 for SAR
// and for SHR by more than one). The taps are those of CF, the bit below the sign is in the value of Z / S / P: all of them are written
// with every shift.
// Check (simulation): "P2I SHOF", against the shift's own result. +p2i_shof_off (simulation only): the old rule for the write.
logic shof_off_sim = 1'b0;
logic p2i_of_keep_r = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shof_off")) shof_off_sim = 1'b1;
// synthesis translate_on
logic       fl_of_right_r;   // to the right
logic       fl_of_rol_r;     // ROL
logic [1:0] fl_of_ds_r;      // data_size
wire fl_of_sign = (fl_of_ds_r == 2'd0) ? fl_cf_tap_r[1] : (fl_of_ds_r == 2'd1) ? fl_cf_tap_r[2] : fl_cf_tap_r[3];
wire fl_of_lom  = (fl_of_ds_r == 2'd0) ? fl_cf_tap_r[4] : (fl_of_ds_r == 2'd1) ? fl_cf_tap_r[5] : fl_cf_tap_r[6];
wire fl_of_nxt  = (fl_of_ds_r == 2'd0) ? flags_value_r[6] : (fl_of_ds_r == 2'd1) ? flags_value_r[14] : flags_value_r[30];
assign flags_of = fl_of_sign ^ (fl_of_right_r ? fl_of_nxt : fl_of_rol_r ? fl_cf_tap_r[0] : fl_of_lom);
assign flags_we_of = !p2i_of_keep_r;

// synthesis translate_off
// P2i Lab: check of the flags_cf rewrite ("P2I SHFLAGS MISMATCH"). p2i_shflags_old is the old
// always_ff's flags_cf statements (each flags_cf write made a blocking write of
// p2i_shflags_old), kept here only. In every SHIFT2 word with a count (shplain: before in every clock; its former
// case of an overflow is a register of the simulation): (1) flags_cf_next equals it; (2) at most one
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
    if (p2i_shflags_en && p2i_shflags_known && (flags_cf_next !== p2i_shflags_old))
        $fatal(1, "P2I SHFLAGS MISMATCH: next new=%b old=%b (shxd=%b right=%b op=%0d ovf=%b eqw=%b eqcf=%b ds=%0d)",
               flags_cf_next, p2i_shflags_old, instr_is_shxd, shift_right, operation, overflow,
               eq_width, eq_width_cf_eff, data_size);
    if (p2i_shflags_known && !$onehot0({cf_t_msb, cf_t_lsb, cf_t_s0, cf_t_sg}))
        $fatal(1, "P2I SHFLAGS MISMATCH: select terms not exclusive: msb=%b lsb=%b s0=%b sg=%b (shxd=%b right=%b op=%0d ovf=%b)",
               cf_t_msb, cf_t_lsb, cf_t_s0, cf_t_sg, instr_is_shxd, shift_right,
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
// P2i Lab: FVRAW check (fvraw). p2i_fv_old is the old register (the former result, on the same enable). From
// its first write on, every edge: the bits of the operand's size must be flags_value_r's (shplain; every bit but behind a shift by the
// width or more), and the three flags the old formulas on it. (fvchk, 2026-12-24) Z and S only at the size of the shift that stored it
// (the 486 core's size is the next shift's from that one's first word on), which must be the size in the clock in which the flags retire.
logic [31:0] p2i_fv_old;
logic [1:0]  p2i_fv_sz = 2'd0;
logic        p2i_fv_on = 1'b0;
logic [31:0] p2i_fv_m = 32'd0;
wire  [31:0] p2i_fv_val = flags_value_r;
wire         p2i_fv_pf = ~^p2i_fv_old[7:0];
// P2i Lab (sh1c): at the size of the stored value (fv_size), as flags_zf / flags_sf.
wire         p2i_fv_zf = fv_size == 2'd0 ? p2i_fv_old[7:0] == 8'd0 :
                         fv_size == 2'd1 ? p2i_fv_old[15:0] == 16'd0 :
                                                p2i_fv_old[31:0] == 32'd0;
wire         p2i_fv_sf = fv_size == 2'd0 ? p2i_fv_old[7] :
                         fv_size == 2'd1 ? p2i_fv_old[15] : p2i_fv_old[31];
wire         p2i_fv_own = (fv_size === p2i_fv_sz) || (p2i_fv_m === 32'hffff_ffff);
always @(posedge clk) begin
    if (reset_n && flags_commit && (fv_size !== p2i_fv_sz))
        $fatal(1, "P2I FVRAW MISMATCH (size): the flags of a shift of size %0d retire at size %0d", p2i_fv_sz, fv_size);
    if (p2i_fv_on && (^{p2i_fv_old, fv_size} !== 1'bx) &&
        ((((p2i_fv_val ^ p2i_fv_old) & p2i_fv_m) !== 32'd0) || (flags_pf !== p2i_fv_pf) ||
         (p2i_fv_own && ((flags_zf !== p2i_fv_zf) || (flags_sf !== p2i_fv_sf)))))
        $fatal(1, "P2I FVRAW MISMATCH: value %08x old %08x (mask %08x) flags p%b z%b s%b old p%b z%b s%b",
               p2i_fv_val, p2i_fv_old, p2i_fv_m, flags_pf, flags_zf,
               flags_sf, p2i_fv_pf, p2i_fv_zf, p2i_fv_sf);
    if (reset_n && exec && is_shift2 && count_nonzero) begin
        p2i_fv_old <= p2i_result_old;
        p2i_fv_sz <= data_size;
        p2i_fv_m <= (overflow || p2i_sar1) ? p2i_wmask : 32'hffff_ffff;                    // (shfold)
        p2i_fv_on <= 1'b1;
    end
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab: SHOF check (shof). The rule on the shift's own result and carry, at every edge from the first shift on; a count of one must
// also give what the manual defines: SHR the old sign, SAR 0. Coverage: shifts by more than one by operation, and those whose OF differs
// from the flag that they left standing before.
logic   p2i_of_exp = 1'b0, p2i_of_on = 1'b0;
longint p2i_of_n [0:9];
longint p2i_of_wide = 0;
initial for (int k = 0; k < 10; k++) p2i_of_n[k] = 0;
always @(posedge clk) begin : p2i_shof_check
    logic s, n, c, v;
    if (p2i_of_on && (flags_of !== p2i_of_exp))
        $fatal(1, "P2I SHOF MISMATCH: flags_of %b, the result's %b (right %b rol %b taps %b value %08x ds %0d)",
               flags_of, p2i_of_exp, fl_of_right_r, fl_of_rol_r, fl_cf_tap_r, flags_value_r, fl_of_ds_r);
    if (reset_n && exec && is_shift2 && count_nonzero) begin
        s = data_size == 2'd0 ? result[7] : data_size == 2'd1 ? result[15] : result[31];
        n = data_size == 2'd0 ? result[6] : data_size == 2'd1 ? result[14] : result[30];
        c = p2i_shflags_old;
        v = instr_is_shxd ? (shift_right ? s ^ n : s ^ c) : operation[0] ? s ^ n : (operation == ROL) ? s ^ result[0] : s ^ c;
        if (!instr_is_shxd && (count_raw_r == 5'd1) && (((operation == SHR) && (v !== low_sign)) || ((operation == SAR) && v)))
            $fatal(1, "P2I SHOF MISMATCH: op %0d by one gives OF %b (the operand's sign %b)", operation, v, low_sign);
        p2i_of_exp <= v;
        p2i_of_on <= 1'b1;
        if (count_raw_r != 5'd1) begin
            p2i_of_n[instr_is_shxd ? {3'b100, shift_right} : {1'b0, operation}] <= p2i_of_n[instr_is_shxd ? {3'b100, shift_right} : {1'b0, operation}] + 1;
            if (overflow) p2i_of_wide <= p2i_of_wide + 1;
        end
        p2i_of_keep_r <= shof_off_sim && !((count_raw_r == 5'd1) ? (instr_is_shxd || (operation != SAL)) :
                                           (!instr_is_shxd && ((operation == ROL) || (operation == RCL))));
    end
end
final $display("[shifter] shof coverage: by more than one ROL %0d ROR %0d RCL %0d RCR %0d SHL %0d SHR %0d SAL %0d SAR %0d SHLD %0d SHRD %0d, by the width or more %0d",
               p2i_of_n[0], p2i_of_n[1], p2i_of_n[2], p2i_of_n[3], p2i_of_n[4], p2i_of_n[5], p2i_of_n[6], p2i_of_n[7], p2i_of_n[8], p2i_of_n[9], p2i_of_wide);
// synthesis translate_on

// SHIFT2 flags retire one cycle after the barrel operation. This keeps the
// barrel output out of the architectural flag-write path.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        flags_commit <= 1'b0;
    end else begin
        flags_commit <= exec && is_shift2 && count_nonzero;
        if (exec && is_shift2 && count_nonzero) begin
            flags_value_r <= shifted[31:0];     // P2i Lab (fvraw): the barrel's output
`ifdef P2I_CORE_FAST
            fv_size_r <= shift1_size;           // P2i Lab (sh1c): and the size of the value
`endif
            flags_we_zsp <= set_zsp;
            // P2i Lab (flraw): flags_cf_next's inputs (flags_cf is formed after these flops)
            fl_cf_tap_r <= {shifted[32], shifted[16], shifted[8], shifted[31], shifted[15], shifted[7], shifted[0]};
            fl_cf_lsb_r <= last_out_lsb;
            fl_cf_sel_r <= {cf_t_msb && cf_ds2, cf_t_msb && cf_ds1, cf_t_msb && cf_ds0,
                            cf_t_sg && cf_ds2, cf_t_sg && cf_ds1, cf_t_sg && cf_ds0, cf_t_s0, cf_t_lsb};
            fl_of_right_r <= instr_is_shxd ? shift_right : operation[0];          // P2i Lab (shof)
            fl_of_rol_r <= !instr_is_shxd && (operation == ROL);
            fl_of_ds_r <= data_size;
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
//           OF; Z / S / P for the shifts);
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
            SHL:     vec = (vc > vw) ? 6'd63 : vw - vc;                         // (shplain)
            default: vec = vc;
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
        vinp = vinp >> {count[5:4], 4'd0};                                    // (shfold)
        if ((((shift_m ^ vinp[47:0]) & p2i_shm_mask) !== 48'd0) || (shpk_sgn !== vsg))
            $fatal(1, "P2I SH1C MISMATCH (input): op %0d size %0d register %08x: input %012x, model %012x; sign %b, model %b",
                   operation, op_size, vd, shift_m, vinp[47:0], shpk_sgn, vsg);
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
                vof = vr[vw - 6'd1] ^ vr[vw - 6'd2];                     // (shof)
            end
            default: begin
                vcf = (vc == 6'd0) ? 1'b0 : (vc >= vw) ? vsg : vd[vc - 6'd1];
                vof = 1'b0;
            end
        endcase
        p2i_sh1c_ret <= (vc != 6'd0);
        p2i_sh1c_wz <= vshf;
        p2i_sh1c_wo <= !shof_off_sim || (operation == ROL) || (vc == 6'd1);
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
