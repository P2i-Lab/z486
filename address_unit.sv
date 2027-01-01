//
// Address Unit
// Effective and linear address formation for D2 issue and the microcode IND sequence
//
`include "z486_platform.svh"
module address_unit
    import z486_pkg::*;
(
    input  logic        clk,
    input  logic        reset_n,
    input  logic        instr_issue,           // Latch the next architectural address
    input  dec_entry_t  instr,
    input  logic        d2_start,            // Latch D2 base/index selection
    input  logic        d2_start_rst,        // P2i Lab (easrst): the same, or a reset, for the registers that have one
    input  ea_dec_t     d2_ea_d1,            // Predecoded D2 address recipe
    input  ea_dec_t     d2_ea_raw,           // P2i Lab (earraw): the same from D1's ModR/M and SIB bytes as they stand,
    input  logic        d2_ea_on,            //   whether there is a ModR/M byte,
    input  logic        d2_ea_cx,            //   whether it is LOOP in one word: the count register
    input  logic        d2_ea_si,            //   whether it is LODS: (E)SI (P2i Lab, lods3)
    input  ea_dec_t     d2_ea_kept,          // P2i Lab (eaidx): the kept target's, which D2 takes at a flush
    input  logic        d2_kept,             //   (the last signal: a taken branch)
    input  logic        d2_ea3_d1,           // P2i Lab (easel): D1's instruction has a three-term address; the kept target's
    input  logic        d2_ea3_kept,
    input  logic        split_ea_prepare,     // Capture base + scaled index
    input  logic        split_ea_use,         // Finish a three-term EA in D2b
    input  logic [2:0]  split_ea_adjust,      // Post-POP ESP correction in D2a
    input  logic [31:0] displacement,
    input  logic [31:0] moffs_lit,           // P2i Lab (mofflit): the address of a moffs operand (instr.immediate), not extended
    output gpr_ref_t    ea_base,             // GPR read request to data unit
    output gpr_ref_t    ea_index,            // Second GPR read request to data unit
    output logic [1:0]  ea_vk,               // P2i Lab (eavld): whether the address has {an index, a base}, once more
    output logic [2:0]  ea_base_cmp,         // P2i Lab (eafold): copies of the two register numbers, for the writers' compares
    output logic [2:0]  ea_index_cmp,
    output logic [19:0] ea_sel_b,            // P2i Lab (easel): what stands in the address's first term, for bits 31-16 and 15-0:
    output logic [17:0] ea_sel_x,            //   {partial sum, displacement, a register (one of eight)}; its second: {displacement, a register}
    input  logic [31:0] ea_base_value,
    input  logic [31:0] ea_index_value,
    input  logic [31:0] ea_base_sum,         // P2i Lab (eahit, eafold): the same two as the terms of the address (data_unit.sv): the
    input  logic [31:0] ea_index_sum,        //   base, else the partial sum or the displacement; the index, else the displacement
    output logic [31:0] ea_partial,          //   that partial sum
    input  logic        branch_relative,     // EA is a relative branch target
    input  logic [31:0] branch_target_eip,   // D2-computed relative target
    input  logic [31:0] forwarded_esp,       // ESP including prior delay-slot write
    // P2i Lab (stkthr): its three kinds of source, and which one it is: a value about to be written, SIGMA, else the register
    input  logic [31:0] esp_new,
    input  logic [31:0] esp_sig,
    input  logic [31:0] esp_reg,
    input  logic        esp_is_new,
    input  logic        esp_is_sig,
    input  logic        ss_stack32,
    input  logic [31:0] ss_base,             // P2i Lab (stkone): SS's base, a register
    input  logic [31:0] issue_seg_base,      // D2 segment base, independent of seg command feedback
    input  logic        issue_eff_mask,      // D2 address mask, independent of seg command feedback

    input  logic        exec,                // Execute a microcode IND operation
    input  logic        exec_addr32,
    input  logic [5:0]  alu_source,
    input  logic [8:0]  ind_ctrl,            // Registered compact IND controls
    input  logic [31:0] source_value,
    input  logic [31:0] alu_value,
    input  logic [31:0] alu_value_hold,
    input  logic [31:0] iv_a,                // P2i Lab (ivsrc): what the word adds: its two operands (data_unit.sv), IND included,
    input  logic [31:0] iv_b,
    input  logic [15:0] iv_xa,               //   their bits 31:16 for the linear address, 0 with a 16-bit offset,
    input  logic [15:0] iv_xb,
    output logic        iv_m16,              //   and whether it has one
    input  logic        jcc_word,            // Executing Jcc's IN=+ word: add the held displacement
    input  logic        pe,
    input  logic        is_dword,
    input  logic        descsw_mode,
    input  logic        cs_stack32,

    input  logic [3:0]  seg_cmd,             // Segment command paired with this cycle
    input  logic [3:0]  seg_sel,             // Segment selected by segmentation unit
    input  logic [31:0] seg_base_pending,    // Base for current relocation
    input  logic        eff_mask_pending,    // 32-bit effective-offset enable
    input  logic        cur_addr32,          // P2i Lab (rmss, ipdsz): the same for the segment selected before this word (registers)
    // P2i Lab: the LAR / LLIM / LBAS readbacks of the microcode word's target, each valid in its
    // own word (segmentation_unit.sv, segsel)
    input  logic [31:0] lar_exec,
    input  logic [31:0] llim_exec,
    input  logic [31:0] lbas_exec,
    input  logic [2:0]  fault_code,
    input  logic [31:0] fault_addr,
    input  logic [31:0] cr3,

    output logic [31:0] ind,
    output logic [31:0] ind_delta,
    // P2i Lab: ind_delta is +4 or -4 (written with ind_delta, by the same writers)
    output logic        ind_delta_dword,
    // P2i Lab (owntwo): the two registers behind ind and behind ind_linear, and which of them it is (1: the issuing instruction's)
    output logic [31:0] ind_iss,
    output logic [31:0] ind_exe,
    output logic        ind_own,
    output logic [31:0] lin_iss,
    output logic [31:0] lin_exe,
    output logic        lin_own,
    output logic [31:0] ind_linear,          // Registered relocated IND
    output logic        ind_linear_valid,    // Relocation matches current IND
    output logic [31:0] ea,
    output logic [31:0] issue_ea,              // Combinational D2 effective address
    output logic [31:0] issue_linear,          // Combinational D2 relocated address
    output logic [1:0]  issue_linear_low,      // Low address bits without full relocation
    output logic [31:0] issue_mem_linear,      // The issuing instruction's memory address (stack, moffs or ModR/M)
    // P2i Lab (linsel): its pieces, for a reader with another choice behind it: base and terms; bits 31:16 of the same 64 KB below;
    // a 16-bit offset wraps; a ModR/M address; one of 16 bits; the address of the other kinds (0 for a ModR/M address)
    output logic [31:0] lin_m,
    output logic [15:0] lin_w,
    output logic        lin_c,
    output logic        lin_ea,
    output logic        lin_ea16,
    output logic [31:0] lin_oth,
    output logic        ea_a16                 // the ModR/M address in D2 has 16 bits (a register)
);

logic       rmss_off_sim = 1'b0, ipdsz_off_sim = 1'b0;      // P2i Lab (rmss, ipdsz, below)
// synthesis translate_off
initial if ($test$plusargs("p2i_rmss_off")) rmss_off_sim = 1'b1;
initial if ($test$plusargs("p2i_ipdsz_off")) ipdsz_off_sim = 1'b1;
// synthesis translate_on
wire        rm16 = !pe && rmss_off_sim;
// P2i Lab (space, 2026-12-23): +p2i_ausp_break=N (simulation only): broken versions for the checks of this file's space changes, which say
// which number is theirs
logic [3:0] ausp_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_ausp_break=%d", ausp_break_sim)) ausp_break_sim = 4'd0;
// synthesis translate_on

// P2i Lab (eaterm, timing only, 2026-12-17): the scale of each register's term, 0 for a base unless the SIB byte has no index
logic [1:0] ea_scale_b_r;
logic       ea_is_16bit_r;
logic [31:0] ea_partial_r;
logic [31:0] issue_ind_r;
logic [31:0] exec_ind_r;
logic        ind_owner_issue_r;
logic [31:0] issue_linear_r;
logic [31:0] exec_linear_r;
logic        linear_owner_issue_r;

wire [3:0] ind_op = ind_ctrl[3:0];
wire       ind_source_irf2 = ind_ctrl[4];
wire [2:0] ind_dest_class = ind_ctrl[7:5];
wire       ind_stssaf = ind_ctrl[8];

localparam [3:0] INDOP_PLUS_ALU  = 4'd1;
localparam [3:0] INDOP_ALU2      = 4'd2;
localparam [3:0] INDOP_SRC       = 4'd3;
localparam [3:0] INDOP_PLUS      = 4'd4;
localparam [3:0] INDOP_IN_PLUS_D = 4'd5;
localparam [3:0] INDOP_LAR       = 4'd6;
localparam [3:0] INDOP_LLIM      = 4'd7;
localparam [3:0] INDOP_LBAS      = 4'd8;
localparam [3:0] INDOP_LPCR      = 4'd9;

localparam [2:0] INDDEST_DESSTK = 3'd1;
localparam [2:0] INDDEST_DESCOD = 3'd2;
localparam [2:0] INDDEST_DESSEG = 3'd3;
localparam [2:0] INDDEST_PFERRC = 3'd4;
localparam [2:0] INDDEST_LATTTF = 3'd5;
localparam [2:0] INDDEST_PDBR   = 3'd6;

// Keep D2 and microcode address updates on independent register inputs. This
// prevents D2 admission from selecting through the much wider execution IND
// update mux while preserving issue priority on simultaneous boundaries.
// P2i Lab (indown, timing only, 2026-12-23): which of the two it is has a register of its own for each half of this choice, beside it (preserved,
// not merged); ind_owner_issue_r, read by the segment check too, stood a long way off, on the way from IND through the operands into every
// general register. Check "P2I INDOWN" (simulation). +p2i_indown_break=1, 2 (simulation only, broken versions for it): a word that adds to IND,
// or one that reads a control register into it, leaves them at the issuing instruction's.
(* preserve, dont_merge *) reg [1:0] ind_own_c_r;
assign ind = {ind_own_c_r[1] ? issue_ind_r[31:16] : exec_ind_r[31:16], ind_own_c_r[0] ? issue_ind_r[15:0] : exec_ind_r[15:0]};
assign ind_linear = linear_owner_issue_r ? issue_linear_r : exec_linear_r;
assign ind_iss = issue_ind_r;
assign ind_exe = exec_ind_r;
assign ind_own = ind_owner_issue_r;
assign lin_iss = issue_linear_r;
assign lin_exe = exec_linear_r;
assign lin_own = linear_owner_issue_r;

//=============================================================================
// D2 effective-address formation
//=============================================================================

function automatic logic [2:0] onehot_idx(input logic [7:0] onehot);
    onehot_idx = onehot[1] ? 3'd1 : onehot[2] ? 3'd2 :
                 onehot[3] ? 3'd3 : onehot[4] ? 3'd4 :
                 onehot[5] ? 3'd5 : onehot[6] ? 3'd6 :
                 onehot[7] ? 3'd7 : 3'd0;
endfunction

// A simple EA has at most two live terms. Select them before the adder so the
// split does not leave a base+index+displacement cone in the normal D2 path.
// P2i Lab (eaterm, timing only, 2026-12-17): the base's term only enters the first operand and the index's only the second;
// the displacement takes the place that is free, the first one for an index without a base. The registers' values come last
// (their forwarding) and pass their scale (a 4:1) and one gate; an index used to pass the base's scale select, its own and a
// select of three terms. A register that the address does not have reads as zero (data_unit.sv read_ea_gpr), so its term needs
// no gate of its own. The sum is the same. Check "P2I EATERM" (simulation, below).
// +p2i_eaterm_break=N (simulation only, broken versions for it): 1, an index without a base loses the displacement; 2, the
// carry into bits 16-31 also reaches a stack address; 3, a base that its SIB byte scales is not scaled.
logic [3:0] eaterm_break_sim = 4'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eaterm_break=%d", eaterm_break_sim)) eaterm_break_sim = 4'd0;
// synthesis translate_on
function automatic logic [31:0] ea_scaled(input logic [31:0] v, input logic [1:0] s);
    ea_scaled = s[1] ? (s[0] ? {v[28:0], 3'b000} : {v[29:0], 2'b00}) : (s[0] ? {v[30:0], 1'b0} : v);
endfunction
// P2i Lab (eahit, timing only, 2026-12-17): only the second operand has a scale: a base that a SIB byte without an index scales
// (the 80386's behaviour) is read in the index's place (d2_start, below). The gate of the split's second clock and its partial
// sum stand in front of the registers' forwarding (ea_base_sum, ea_index_sum), so nothing but the displacement is behind it. In
// that clock the two sums are of no use when one of the registers is being written: D2 takes the partial sum again and waits.
wire [31:0] ea_term_a_live = ea_base_value;
wire [31:0] ea_term_b_live = ea_scaled(ea_index_value, ea_scale_b_r);
// P2i Lab (eafold, timing only, 2026-12-17): the displacement stands in front of that forwarding too, in the place of the register
// that the address does not have, so that only the scale is behind it; it passes the index's scale as times one (ea_scale_s).
// The registers' numbers that the pending writes are compared with are copies of their own (ea_base_cmp, ea_index_cmp): they
// also drive the two eight-way register selects. Checks "P2I EATERM", "P2I EAHIT" and "P2I EAFOLD". +p2i_eafold_break=N
// (simulation only, broken versions for them): 1, the index's scale in the split's second clock too; 2, the scale field of a
// SIB byte without registers scales the displacement; 3, copies that a 16-bit address does not load.
logic [1:0] eafold_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eafold_break=%d", eafold_break_sim)) eafold_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (easel, timing only, 2026-12-23): what stands in the two terms is known when the instruction enters D2: it is decoded there, into
// registers that the terms' AND-OR takes as they are (data_unit.sv): a register (one of eight), the displacement in the place of the one
// that is missing, and for a three-term address the partial sum and the displacement at once: such an address only issues in the
// split's second clock, and in its first one the sums are not read (the partial sum has its own way to the registers, ea_base_value).
// The upper halves have selects of their own, none for a 16-bit address. The eight-way selects by the registers' numbers, that choice and
// the gate of the 16-bit form stood in front of the forwarding, one behind the other. The scale has two registers, each for the bits
// that share no neighbour: synthesis shared the first half of the scale between two bits, a gate more. Check "P2I EASEL".
// +p2i_easel_break=N (simulation only, broken versions for it): 1, a three-term address keeps its base register; 2, the kept target's
// scale is lost; 3, a 16-bit address has upper halves; 4, a missing base loses the displacement.
logic [2:0] easel_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_easel_break=%d", easel_break_sim)) easel_break_sim = 3'd0;
// synthesis translate_on
logic eahit1_sim = 1'b0;                    // +p2i_eahit_break=1 (data_unit.sv): the split's second clock adds the index again
// synthesis translate_off
integer p2i_eahb;
initial if ($value$plusargs("p2i_eahit_break=%d", p2i_eahb)) eahit1_sim = (p2i_eahb == 1);
// synthesis translate_on
// {scale; index: displacement, register; base: partial sum, displacement, register}
// (k: the broken versions; as an argument: Quartus 17 stops with an internal error when a function reads such a register itself)
function automatic logic [20:0] ea_sels_of(input logic [7:0] b, input logic [7:0] x, input logic [1:0] sc, input logic s2b, input logic three, input logic [5:0] k);
    logic       b2i;
    logic [7:0] bb, xx;
    begin
        b2i = s2b && (sc != 2'd0) && !k[0];
        bb = b2i ? 8'h00 : b;
        xx = b2i ? b : x;
        ea_sels_of = {(((|xx) || k[2]) && !(three && !k[1])) ? sc : 2'd0,
                      !(|xx) || (three && !k[3]), (three && !k[3]) ? 8'h00 : xx,
                      three && !k[4], !three && !(|bb) && (|xx) && !k[5],
                      (three && !k[4]) ? 8'h00 : bb};
    end
endfunction
// (D1's: whether there is a ModR/M byte comes last, as for the numbers below; without one the second term is the displacement alone)
wire [5:0] eas_k = {(easel_break_sim == 3'd4) || (eaterm_break_sim == 4'd1), easel_break_sim == 3'd1, eahit1_sim, eafold_break_sim == 2'd2, eafold_break_sim == 2'd1,
                    eaterm_break_sim == 4'd3};
`Z486_KEEP_NODE wire [20:0] eas_raw  = ea_sels_of(d2_ea_raw.base_sel, d2_ea_raw.index_sel, d2_ea_raw.scale, d2_ea_raw.s2b, d2_ea3_d1, eas_k);
wire [20:0] eas_d1 = d2_ea_on ? eas_raw : {2'd0, !d2_ea_si, 8'h00, 2'b00, 1'b0, d2_ea_si, 4'd0, d2_ea_cx, 1'b0};
`Z486_KEEP_NODE wire [20:0] eas_kept = ea_sels_of(d2_ea_kept.base_sel, d2_ea_kept.index_sel, d2_ea_kept.scale, d2_ea_kept.s2b, d2_ea3_kept, eas_k) &
                                       {{2{easel_break_sim != 3'd2}}, {19{1'b1}}};
wire [20:0] eas = d2_kept ? eas_kept : eas_d1;
wire        eas_16 = (d2_kept ? d2_ea_kept.is16 : (d2_ea_raw.is16 && (d2_ea_on || d2_ea_si))) && (easel_break_sim != 3'd3);
(* preserve, dont_merge *) reg [19:0] ea_sel_b_r;
(* preserve, dont_merge *) reg [17:0] ea_sel_x_r;
(* preserve, dont_merge *) reg [1:0]  ea_sc0_r, ea_sc1_r;
always_ff @(posedge clk)
    if (d2_start_rst) begin                                                      // (easrst: d2_start or a reset, in one line)
        if (!reset_n) begin
            ea_sel_b_r <= 20'd0;
            ea_sel_x_r <= 18'd0;
            ea_sc0_r <= 2'd0;
            ea_sc1_r <= 2'd0;
        end else begin
            ea_sel_b_r <= {eas[9:0] & {10{!eas_16}}, eas[9:0]};
            ea_sel_x_r <= {eas[18:10] & {9{!eas_16}}, eas[18:10]};
            ea_sc0_r <= eas[20:19];
            ea_sc1_r <= eas[20:19];
        end
    end
// synthesis translate_off
longint p2i_ers_n = 0;
always @(posedge clk) if ((^{reset_n, d2_start}) !== 1'bx) begin
    if (d2_start_rst !== (d2_start || !reset_n))
        $fatal(1, "P2I EASRST MISMATCH: the address's selects load %b, D2 loads %b (reset %b)", d2_start_rst, d2_start, !reset_n);
    if (reset_n && d2_start) p2i_ers_n <= p2i_ers_n + 1;
end
final $display("[address_unit] easrst coverage: loads of the address's selects %0d", p2i_ers_n);
// synthesis translate_on
// synthesis translate_off
// P2i Lab (lods3): LODS alone is an address with neither an index nor a displacement (D1's bytes behind it are the next instruction's)
always @(posedge clk) if (reset_n && instr_issue && (ea_sel_x_r[8:0] == 9'd0) && (instr.has_0f || (instr.opcode[7:1] != 7'b1010110)))
    $fatal(1, "P2I LODS3 MISMATCH: opcode %02x (0F %b) issues without an index and without its displacement", instr.opcode, instr.has_0f);
// synthesis translate_on
assign ea_sel_b = ea_sel_b_r;
assign ea_sel_x = ea_sel_x_r;
// synthesis translate_off
wire [1:0] p2i_scale_old = ((split_ea_use && (eafold_break_sim != 2'd1)) || (!ea_index.valid && (eafold_break_sim != 2'd2))) ? 2'd0 : ea_scale_b_r;
logic      p2i_eas_on = 1'b0;
always @(posedge clk) begin
    if (!reset_n) p2i_eas_on <= 1'b0; else if (d2_start) p2i_eas_on <= 1'b1;
    if (reset_n && p2i_eas_on && !(ea_sel_b_r[9] && !split_ea_use) && !p2i_noea &&
        ((ea_sc0_r !== p2i_scale_old) || (ea_sc1_r !== p2i_scale_old)))
        $fatal(1, "P2I EASEL MISMATCH: the index's scale %0d %0d, before %0d", ea_sc0_r, ea_sc1_r, p2i_scale_old);
end
// synthesis translate_on
wire [31:0] ea_add_a = ea_base_sum;
// P2i Lab (easc, timing only, 2026-12-20): synthesis built the scale of every bit (a 4:1 select) as two 2:1 selects one behind the other,
// to share them between neighbours, with an option for the whole design (MUX_RESTRUCTURE): one more gate in front of every address with
// an index, for no room saved. It is a module of its own now, with that option off. The function is the same.
`Z486_KEEP_NODE wire [31:0] ea_add_b;
ea_scale32 ea_scale_sum (.v(ea_index_sum), .s0(ea_sc0_r), .s1(ea_sc1_r), .y(ea_add_b));
assign ea_partial = ea_partial_r;
wire [31:0] ea_offset_full = ea_add_a + ea_add_b;
// P2i Lab (eahi, timing only, 2026-12-23): in the 16-bit form the two terms come without their bits 31:16 (linsel, below), so that
// nothing stands above the sum's carry, bit 16: only that bit asks the form. It was one gate behind the adder for sixteen bits, on the
// slowest path of a compile (a register just written, the index, its scale, the sum, IND). Check "P2I EAHI" (simulation).
// +p2i_eahi_break (simulation only, a broken version for it): bit 16 does not ask either.
logic eahi_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_eahi_break")) eahi_break_sim = 1'b1;
// synthesis translate_on
wire [31:0] effective_addr = {ea_offset_full[31:17], ea_offset_full[16] && (!ea_is_16bit_r || eahi_break_sim), ea_offset_full[15:0]};
// synthesis translate_off
longint p2i_eahi_n = 0;
always @(posedge clk) if (reset_n && !$isunknown({ea_add_a, ea_add_b, ea_is_16bit_r})) begin
    if (effective_addr !== (ea_is_16bit_r ? {16'd0, ea_offset_full[15:0]} : ea_offset_full))
        $fatal(1, "P2I EAHI MISMATCH: %08x, the sum %08x (16-bit form %b)", effective_addr, ea_offset_full, ea_is_16bit_r);
    if (ea_is_16bit_r && ea_offset_full[16]) p2i_eahi_n <= p2i_eahi_n + 1;
end
final $display("[address_unit] eahi coverage: clocks with a 16-bit sum of 10000h and more %0d", p2i_eahi_n);
// synthesis translate_on
// P2i Lab (lin-fuse, timing study 5 lt5-1): base + a + b in one carry chain, written base first
// so that synthesis does not build it on ea_offset_full (kept for effective_addr):
// (s + a + b) mod 2^32 is the old ea_offset_full + issue_seg_base.
// P2i Lab (linsel, timing only, 2026-12-17): in the 16-bit form the two terms come without their bits 31:16 (data_unit.sv, ea_a16),
// so the same chain gives base + a16 + b16: the address, unless the 16-bit offset wraps (a16 + b16 >= 10000h, as in [bp-2]). Then a
// second chain gives it, from the base less 10000h. The wrap, the carry of the offset's own sum, chooses, and the address of the
// other kinds (stack, moffs) comes ready beside the two: one gate behind the adders for both forms. The 16-bit form's upper half
// came from the carries of two chains, through their gate and two selects. Checks "P2I LINFUSE", "P2I LINSEL", "P2I EATERM".
// +p2i_linsel_break=N (simulation only, broken versions for them): 1, the wrap is not looked at; 2, a register's bits 31:16 reach a
// 16-bit sum when the register is just being written (data_unit.sv); 3, the preread does not look at the wrap (data_access.sv).
logic [1:0] linsel_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_linsel_break=%d", linsel_break_sim)) linsel_break_sim = 2'd0;
// synthesis translate_on
wire [31:0] linear32 = issue_seg_base + ea_add_a + ea_add_b;
// P2i Lab (unkeep, timing only, 2026-12-20): an adder's sum kept as a node gets one more gate per bit behind the adder (seen in the netlist:
// 32 gates of one input for each kept sum). The sums stay adders without it.
// P2i Lab (easel): this second sum only counts for a 16-bit address, whose terms have no bits 31:16 (check "P2I LINSEL"): they are left out,
// so that no 32-bit address goes through it; and the base's own subtraction is a node of its own, so that the three terms are one chain
// (synthesis had made two of the four terms: the way from the base register through them was the core's slowest).
`Z486_KEEP_NODE wire [15:0] lin_hm1 = issue_seg_base[31:16] - 16'd1;
wire [31:0] lin_base_w = {lin_hm1, issue_seg_base[15:0]};
wire [31:0] linear16w = lin_base_w + {16'd0, ea_add_a[15:0]} + {16'd0, ea_add_b[15:0]};
wire [16:0] lin_lo2  = {1'b0, ea_add_a[15:0]} + {1'b0, ea_add_b[15:0]};
wire        lin_wrap = lin_lo2[16] && (linsel_break_sim != 2'd1);
wire [15:0] lin_hi1  = issue_seg_base[31:16] + 16'd1;                         // (a 16-bit stack's upper half, below)
wire [31:0] effective_linear = {(ea_is_16bit_r && lin_wrap) ? linear16w[31:16] : linear32[31:16], linear32[15:0]};
// synthesis translate_off
// P2i Lab (lin-fuse): simulation reference: the old two-adder expressions on ea_offset_full
// (base5 address_unit.sv:132-135), kept here only. Both sides are combinational functions of
// the same current inputs (no state): compared on every cycle with reset_n high, without a
// start-up phase; the X guard matters only in a 4-state simulator (ea_base / ea_index /
// ea_is_16bit_r are not reset and stay X until the first d2_start). The two arithmetic facts
// the carry formula rests on are asserted too. Coverage, printed at the end: ModR/M issues in
// the 16-bit form, with a carry into bits 16-31 (lin_cy16; of them with a16 + b16 >= 10000h),
// and with a16 + b16 >= 10000h but no carry (lin_lo2[16] && !lin_cy16: [bp-2] on a base whose
// low half is small).
wire [31:0] p2i_lin32_ref  = ea_offset_full + issue_seg_base;
wire [31:0] p2i_lin16_ref  = {16'd0, ea_offset_full[15:0]} + issue_seg_base;
wire [31:0] p2i_lineff_ref = ea_is_16bit_r ? p2i_lin16_ref : p2i_lin32_ref;       // (linsel: the mask of the issue is checked below)
wire        lin_cy16 = (effective_linear[31:16] != issue_seg_base[31:16]);        // (for the counters)
always @(posedge clk) if (reset_n) begin
    if (ea_is_16bit_r && ((|ea_add_a[31:16]) || (|ea_add_b[31:16])))
        $fatal(1, "P2I LINSEL MISMATCH: the terms of a 16-bit address %08x %08x", ea_add_a, ea_add_b);
    if (instr_issue && instr.has_modrm && !instr.has_moffs && !instr.stack_op && (ea_is_16bit_r !== !issue_eff_mask))
        $fatal(1, "P2I LINSEL MISMATCH: a 16-bit address %b, the instruction's mask %b", ea_is_16bit_r, issue_eff_mask);
end
always @(posedge clk)
    if (reset_n && !$isunknown({ea_add_a, ea_add_b, issue_seg_base, ea_is_16bit_r, issue_eff_mask})) begin
        if ((linear32 !== p2i_lin32_ref) || (effective_linear !== p2i_lineff_ref))
            $fatal(1, "P2I LINFUSE MISMATCH: a=%08x b=%08x s=%08x l32=%08x ref=%08x eff=%08x ref=%08x form16=%0d",
                   ea_add_a, ea_add_b, issue_seg_base, linear32, p2i_lin32_ref, effective_linear, p2i_lineff_ref, ea_is_16bit_r);
    end
longint p2i_linfuse_n16 = 0, p2i_linfuse_cy_n = 0, p2i_linfuse_cyw_n = 0, p2i_linfuse_wrap_n = 0;
always @(posedge clk)
    if (reset_n && instr_issue && instr.has_modrm && (ea_is_16bit_r || !issue_eff_mask)) begin
        p2i_linfuse_n16 <= p2i_linfuse_n16 + 1;
        if (lin_cy16)
            p2i_linfuse_cy_n <= p2i_linfuse_cy_n + 1;
        if (lin_cy16 && lin_lo2[16])
            p2i_linfuse_cyw_n <= p2i_linfuse_cyw_n + 1;
        if (lin_lo2[16] && !lin_cy16)
            p2i_linfuse_wrap_n <= p2i_linfuse_wrap_n + 1;
    end
final $display("[address_unit] linfuse coverage: 16-bit-form ModR/M issues %0d, carry into bits 16-31 (lin_cy16) %0d (%0d with a16+b16 >= 10000h), a16+b16 >= 10000h without carry (lin_lo2[16] && !lin_cy16) %0d",
               p2i_linfuse_n16, p2i_linfuse_cy_n, p2i_linfuse_cyw_n, p2i_linfuse_wrap_n);
// synthesis translate_on
// Alignment participates in same-cycle VIPT admission. It depends only on the
// low address bits, so keep both full-width EA and relocation adders out of it.
wire [3:0] issue_linear_low_sum = {2'b0, ea_add_a[1:0]} +
                                  {2'b0, ea_add_b[1:0]} +
                                  {2'b0, issue_seg_base[1:0]};
assign issue_ea = effective_addr;
assign issue_linear = effective_linear;
// P2i Lab (linlow, timing only, 2026-12-20): the same two bits as plain gates: the way through an adder's chain, in and out, took as long as
// three gates, in front of the x87's reads at their issue (a double word's address only). Check "P2I LINLOW".
// +p2i_linlow_break (simulation only, a broken version for it): bit 1 without the carry of bit 0.
logic      linlow_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_linlow_break")) linlow_break_sim = 1'b1;
always @(posedge clk)
    if (reset_n && instr_issue && (issue_linear_low !== issue_linear_low_sum[1:0]))
        $fatal(1, "P2I LINLOW MISMATCH: low address bits %b, the sum's %b", issue_linear_low, issue_linear_low_sum[1:0]);
// synthesis translate_on
`Z486_KEEP_NODE wire [1:0] lin_la = ea_add_a[1:0];
`Z486_KEEP_NODE wire [1:0] lin_lb = ea_add_b[1:0];
assign issue_linear_low[0] = lin_la[0] ^ lin_lb[0] ^ issue_seg_base[0];
assign issue_linear_low[1] = lin_la[1] ^ lin_lb[1] ^ issue_seg_base[1] ^
                             (((lin_la[0] & lin_lb[0]) | (issue_seg_base[0] & (lin_la[0] ^ lin_lb[0]))) & !linlow_break_sim);

// P2i Lab (popwrap, both cores, 2026-12-24): POP INTO MEMORY BY ESP, THE 16-BIT STACK GOES ROUND. The address is worked out with the ESP behind the pop: with SS.B = 0 only SP
// counts on, and ESP's upper half stays (SP = FFFEh, POP WORD [ESP+4]: SS:0004, not SS:10004). Test: ms_s30. +p2i_popwrap_off (simulation): as before.
logic popwrap_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_popwrap_off")) popwrap_off_sim = 1'b1;
// synthesis translate_on
wire split_wrap = !ss_stack32 && (split_ea_adjust[2] ? &ea_term_a_live[15:2] : (split_ea_adjust[1] && &ea_term_a_live[15:1])) && !popwrap_off_sim;
always_ff @(posedge clk) begin
    if (!reset_n)
        ea_partial_r <= 32'd0;
    else if (split_ea_prepare)
        ea_partial_r <= ea_term_a_live + ea_term_b_live + {{16{split_wrap}}, 13'd0, split_ea_adjust};
end

// P2i Lab (eaidx, timing only, 2026-12-17): the registers' numbers and what goes with them are decoded for both instructions that D2 can
// take in this clock, D1's and the kept target's (dtc); the flush, the latest signal, chooses last. It stood in front of the decode,
// three levels with the one of the sixteen selects. A select has one bit at most, so a number is an OR of four of them.
// Check "P2I EAIDX" (simulation, below): the former form. +p2i_eaidx_break=N (simulation only, broken versions for it): 1, EDI is
// read as ESI; 2, the kept target's scale is lost.
logic [1:0] eaidx_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_eaidx_break=%d", eaidx_break_sim)) eaidx_break_sim = 2'd0;
// synthesis translate_on
function automatic logic [2:0] sel_idx(input logic [7:0] s, input logic brk);
    sel_idx = {s[4] | s[5] | s[6] | s[7], s[2] | s[3] | s[6] | s[7], s[1] | s[3] | s[5] | (s[7] & !brk)};
endfunction
// {base: in use, number; index: in use, number; scale, 16-bit form}
function automatic logic [10:0] ea_regs_of(input ea_dec_t x, input logic no_b2i, input logic brk);
    logic b2i;
    begin
        b2i = x.s2b && (x.scale != 2'd0) && !no_b2i;                              // (eahit)
        ea_regs_of = {(|x.base_sel) && !b2i, sel_idx(x.base_sel, brk),
                      (|x.index_sel) || ((|x.base_sel) && b2i), b2i ? sel_idx(x.base_sel, brk) : sel_idx(x.index_sel, brk),
                      x.scale, x.is16};
    end
endfunction
// (earraw: D1's instruction names them by its ModR/M and SIB bytes; whether it has one joins in the last gate, decoder.sv)
`Z486_KEEP_NODE wire [10:0] ear_raw = ea_regs_of(d2_ea_raw, eaterm_break_sim == 4'd3, eaidx_break_sim == 2'd1);
wire [10:0] ear_d1 = (ear_raw & {11{d2_ea_on}}) | {d2_ea_cx, 2'b00, d2_ea_cx, 7'd0} | {{3{d2_ea_si}}, 7'd0, d2_ea_si && d2_ea_raw.is16};             // (lods3)
`Z486_KEEP_NODE wire [10:0] ear_kept = ea_regs_of(d2_ea_kept, eaterm_break_sim == 4'd3, eaidx_break_sim == 2'd1);
wire [10:0] ear = d2_kept ? {ear_kept[10:3], ear_kept[2:1] & {2{eaidx_break_sim != 2'd2}}, ear_kept[0]} : ear_d1;
// synthesis translate_off
ea_dec_t d2_ea;
assign d2_ea = d2_kept ? d2_ea_kept : d2_ea_d1;
wire ea_b2i = d2_ea.s2b && (d2_ea.scale != 2'd0) && (eaterm_break_sim != 4'd3);               // P2i Lab (eahit)
wire [10:0] ear_ref = {(|d2_ea.base_sel) && !ea_b2i, onehot_idx(d2_ea.base_sel), (|d2_ea.index_sel) || ((|d2_ea.base_sel) && ea_b2i),
                       ea_b2i ? onehot_idx(d2_ea.base_sel) : onehot_idx(d2_ea.index_sel), d2_ea.scale, d2_ea.is16};
longint p2i_eaidx_n = 0;
// (crmod, decoder.sv: a MOV of CRn, DRn or TRn has no address. When its mod and r/m read as those of an address, the bytes behind it are
// taken here for a SIB byte and a displacement, for nothing. Its opcode is seen in D2, a clock later, and so is the outcome of this compare.)
wire         p2i_noea = instr.has_0f && (instr.opcode[7:3] == 5'b00100);
logic        p2i_eaidx_bad_r = 1'b0;
logic [10:0] p2i_eaidx_new_r, p2i_eaidx_old_r;
always @(posedge clk) begin
    p2i_eaidx_bad_r <= reset_n && d2_start && (ear !== ear_ref);
    p2i_eaidx_new_r <= ear;
    p2i_eaidx_old_r <= ear_ref;
    if (reset_n && p2i_eaidx_bad_r && !p2i_noea)
        $fatal(1, "P2I EAIDX MISMATCH: %b, before %b (in D2: opcode %02x modrm %02x sib %02x)", p2i_eaidx_new_r, p2i_eaidx_old_r,
               instr.opcode, instr.modrm, instr.sib);
    if (reset_n && d2_start && d2_kept && (ear_kept !== ear_d1)) p2i_eaidx_n <= p2i_eaidx_n + 1;
end
final $display("[address_unit] eaidx coverage: addresses of kept targets %0d", p2i_eaidx_n);
// synthesis translate_on
(* preserve, dont_merge *) reg [2:0] ea_base_cmp_r;                                          // P2i Lab (eafold)
(* preserve, dont_merge *) reg [2:0] ea_index_cmp_r;
assign ea_base_cmp = ea_base_cmp_r;
assign ea_index_cmp = ea_index_cmp_r;
always_ff @(posedge clk)
    if (d2_start && ((eafold_break_sim != 2'd3) || !ear[0])) begin
        ea_base_cmp_r <= ear[9:7];
        ea_index_cmp_r <= ear[5:3];
    end
// synthesis translate_off
always @(posedge clk)
    if (reset_n && (instr_issue || split_ea_prepare) &&
        ((ea_base.valid && (ea_base_cmp_r !== ea_base.index)) || (ea_index.valid && (ea_index_cmp_r !== ea_index.index))))
        $fatal(1, "P2I EAFOLD MISMATCH: copies of the register numbers %0d %0d, the numbers %0d %0d", ea_base_cmp_r, ea_index_cmp_r,
               ea_base.index, ea_index.index);
// synthesis translate_on
// P2i Lab (eavld, timing only, both cores, 2026-12-24): WHETHER THE ADDRESS HAS A BASE, OR AN INDEX, once more for the gates that put a write on its way in the
// register's place (data_unit.sv, ea_fwd). The bit also holds back the register's own 32 bits: with 40 readers it stood 2.2 ns from those gates, in front
// of the address's two lowest bits, which an x87 operand's read at the issue waits for (-4.83 ns), and of the data cache's address. Loaded as the first
// one: check "P2I EAVLD". +p2i_eavld_break (simulation only, a broken version for it): the index's copy is the base's.
logic eavld_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_eavld_break")) eavld_break_sim = 1'b1;
// synthesis translate_on
(* preserve, dont_merge *) reg [1:0] ea_vk_r;
always_ff @(posedge clk) if (d2_start) ea_vk_r <= {eavld_break_sim ? ear[10] : ear[6], ear[10]};
assign ea_vk = ea_vk_r;
// synthesis translate_off
logic   p2i_evk_on = 1'b0;                                                                  // (not reset: from the first instruction in D2 on)
longint p2i_evk_n [0:1] = '{default: 0};
always @(posedge clk) begin
    if (!reset_n) p2i_evk_on <= 1'b0; else if (d2_start) p2i_evk_on <= 1'b1;
    if (reset_n && p2i_evk_on && (ea_vk_r !== {ea_index.valid, ea_base.valid}))
        $fatal(1, "P2I EAVLD MISMATCH: the address has {an index, a base} %b, before %b%b", ea_vk_r, ea_index.valid, ea_base.valid);
    if (reset_n && instr_issue) for (int k = 0; k < 2; k++) if (ea_vk_r[k]) p2i_evk_n[k] <= p2i_evk_n[k] + 1;
end
final $display("[address_unit] eavld coverage: issues with a base %0d, with an index %0d", p2i_evk_n[0], p2i_evk_n[1]);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (d2_start) begin
        {ea_base.valid, ea_base.index, ea_index.valid, ea_index.index, ea_scale_b_r, ea_is_16bit_r} <= ear;      // (eahit, eaidx)
    end
end

// synthesis translate_off
// Prove the fused linear adder against the architectural relocate operation.
always @(posedge clk)
    if (reset_n && instr_issue && instr.has_modrm && !instr.stack_op &&
        !instr.has_moffs &&
        (effective_linear !==
         ((issue_eff_mask ? effective_addr :
                               {16'd0, effective_addr[15:0]}) +
          issue_seg_base)))
        $fatal(1,
               "POP-LIN FUSE MISMATCH: fused=%08x ref=%08x ea=%08x seg=%08x",
               effective_linear,
               (issue_eff_mask ? effective_addr :
                                    {16'd0, effective_addr[15:0]}) +
                   issue_seg_base,
               effective_addr, issue_seg_base);
// synthesis translate_on

//=============================================================================
// Relocation helpers and microcode IND updates
//=============================================================================

function automatic logic [31:0] relocate(input logic [31:0] offset);
    relocate = (eff_mask_pending ? offset : {16'd0, offset[15:0]}) +
               seg_base_pending;
endfunction

// Issue-time relocation bypasses the generic SEG_CMD next-state cone. The
// segmentation unit still receives INIT_SEG and commits identical state.
function automatic logic [31:0] relocate_issue(input logic [31:0] offset);
    relocate_issue = (issue_eff_mask ? offset : {16'd0, offset[15:0]}) +
                     issue_seg_base;
endfunction

// Preserve the dedicated microcode relocation cone used before extraction.
`Z486_KEEP wire [31:0] seg_base_pending_exec = seg_base_pending;

function automatic logic [31:0] relocate_exec(input logic [31:0] offset);
    relocate_exec = (eff_mask_pending ? offset : {16'd0, offset[15:0]}) +
                    seg_base_pending_exec;
endfunction

// Keep the IND update and segment relocation in the FPGA's fused adder.
function automatic logic [31:0] relocate_add2(
    input logic [31:0] a,
    input logic [31:0] b,
    input logic        mask16
);
    relocate_add2 = mask16
                  ? ({16'd0, a[15:0] + b[15:0]} + seg_base_pending_exec)
                  : (a + b + seg_base_pending_exec);
endfunction

always_ff @(posedge clk) begin
    if (instr_issue)
        ea <= branch_relative ? branch_target_eip : effective_addr;
end

// P2i Lab (rmss, 2026-12-22): the stack is 32 bits wide when its descriptor says so (B), in real mode too: a real processor keeps SS's
// descriptor when it leaves protected mode, and a load of SS in real mode changes the base alone. The microcode's stack words took 16
// bits in real mode, or 32 with an address-size prefix, which has no say in it, while PUSH and POP went by the B bit.
// P2i Lab (ipdsz, 2026-12-22): IN+D steps through the stack, a table or an x87 image. It cut the next address to 16 bits by the stack's
// B bit whatever it stepped through: with a 16-bit stack and a 32-bit address beyond 64 KB, FNSTENV, FNSAVE, FLDENV and FRSTOR left the
// image after its pointers and went on at the address's low 16 bits. The segment selected last has the size (segmentation_unit.sv
// addr_size). Both found by comparing with a real processor (tests/p2i/p2i_stkrm, p2i_img16). +p2i_rmss_off, +p2i_ipdsz_off
// (simulation): as before.
// P2i Lab: one shared IND adder for the three adding operations (timing study au-fwdmask-3):
// IN=+ (PLUS_ALU), IN+= / WR_PLUS (PLUS) and IN+D / WR_STEP / RD_STEP (IN_PLUS_D). Operands
// and 16-bit mask are selected from the registered microword fields ahead of the adder, and
// the sum enters the register's last level: a 2:1 against every other operation (ind_other,
// which also holds when nothing is written). The same value as the old per-operation case on
// every edge (simulation reference below).
wire        ind_op_pa   = (ind_op == INDOP_PLUS_ALU);
wire        ind_op_plus = (ind_op == INDOP_PLUS);
wire        ind_op_ipd  = (ind_op == INDOP_IN_PLUS_D);
// P2i Lab (indsrc, timing only, 2026-12-18): and IN= (SRC): the word's source, the last of IND's values to be known, went through
// the choice among the other operations, with its 16-bit mask in front of it. It now takes the adder's place for it, plus 0.
// Check: "P2I EXEC_IND_ADD MISMATCH" below. +p2i_indsrc_break (simulation only, a broken version for it): no 16-bit mask.
logic       indsrc_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_indsrc_break")) indsrc_break_sim = 1'b1;
// synthesis translate_on
wire        ind_op_src  = (ind_op == INDOP_SRC);
wire        ind_op_alu2 = (ind_op == INDOP_ALU2);                               // P2i Lab (xlone): and the ALU's value alone, plus 0
wire        ind_add_sel = ind_op_pa || ind_op_plus || ind_op_ipd || ind_op_src || ind_op_alu2;
// P2i Lab (ivsrc, timing only, 2026-12-24): both operands come ready from trees of their own (data_unit.sv); source_value, alu_value and alu_value_hold are
// read by the checks alone. Check "P2I IVSRC MISMATCH" (simulation): the former operands.
wire [31:0] ind_add_a   = iv_a | (((ausp_break_sim == 4'd1) && ind_op_alu2) ? ind : 32'd0);         // (xlone: nothing beside the ALU's value)
wire [31:0] ind_add_b   = iv_b | (((ausp_break_sim == 4'd2) && ind_op_src) ? alu_value : 32'd0);
wire [31:0] ind_add_sum = ind_add_a + ind_add_b;
// P2i Lab: IN=+ masks only for the stack, code and segment destination classes (the old
// eff_mask_pending default was never applied); IN+= in real mode with a 16-bit address; IN+D with the address size of the segment
// that it steps through (ipdsz).
wire        ind_pa_m16   = (ind_dest_class == INDDEST_DESSTK) ? (rm16 || !ss_stack32)
                         : (ind_dest_class == INDDEST_DESCOD) ? !is_dword
                         : (ind_dest_class == INDDEST_DESSEG) ? !exec_addr32
                         : 1'b0;
wire        ind_plus_m16 = !pe && !(rmss_off_sim ? exec_addr32 : cur_addr32);
wire        ind_ipd_m16  = ipdsz_off_sim ? (!pe ? !exec_addr32 : !(descsw_mode ? cs_stack32 : ss_stack32)) : !cur_addr32;
wire        ind_src_c16  = (ind_dest_class == INDDEST_DESSTK) ? (rm16 || !ss_stack32)
                         : (ind_dest_class == INDDEST_DESCOD) ? !is_dword : 1'b0;
wire        ind_src_m16  = ind_src_c16 && !indsrc_break_sim;
wire        ind_add_m16  = ind_op_pa ? ind_pa_m16 : ind_op_plus ? ind_plus_m16 : ind_op_src ? ind_src_m16 : (ind_op_ipd && ind_ipd_m16);

// P2i Lab (exlin, timing only, 2026-12-17): the linear address: base + a + b in one addition for both address sizes. The offset was added
// up and cut, then the base added: two additions one behind the other.
// P2i Lab (xlone, space only, 2026-12-23): ONE ADDITION FOR EVERY LINEAR ADDRESS OF A MICROCODE WORD, on the operands of IND's own adder. Three stood
// here behind terms of their own (base + a + b; the same less 10000h, for an offset that wraps; the base and a single term), and a fourth
// for the wrap. A single term (IN= of the word's source or of the ALU's value, a word that keeps IND) has 0 beside it. The wrap is the carry
// out of the low half of IND's sum. A 16-bit offset's terms come without their bits 31:16, so nothing but the carries of the low halves
// stands above the base's upper half, and the wrap takes one of them away: at most one is left, and that half is the base's or one more.
// Check "P2I EXLIN MISMATCH" (simulation: the former additions). Broken versions for it (simulation only): +p2i_exlin_break=1, the wrap is not
// looked at; 2, the first term keeps its bits 31:16; +p2i_ausp_break=1, IND is added to the ALU's value; 2, the ALU's value to the source's.
logic [1:0] exlin_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_exlin_break=%d", exlin_break_sim)) exlin_break_sim = 2'd0;
// synthesis translate_on
wire        ind_pa_cls = (ind_dest_class == INDDEST_DESSTK) || (ind_dest_class == INDDEST_DESCOD) || (ind_dest_class == INDDEST_DESSEG);
`Z486_KEEP_NODE wire xl_m16 = ind_op_pa ? (ind_pa_cls ? ind_pa_m16 : !eff_mask_pending) : (!eff_mask_pending || (ind_op_src && ind_src_c16));
assign      iv_m16  = xl_m16;                                                  // P2i Lab (ivsrc: the operands' last gate takes it)
wire [31:0] xl_a    = {(exlin_break_sim == 2'd2) ? ind_add_a[31:16] : iv_xa, ind_add_a[15:0]};
wire [31:0] xl_b    = {iv_xb, ind_add_b[15:0]};
wire [31:0] xl_s3   = xl_a + xl_b + seg_base_pending_exec;
// P2i Lab (tim25, timing only, 2026-12-31): the wrap is the carry of the two low halves in an addition of its own; with the sum's bit 16 it enters the register's last gate: two gates less behind the additions.
// What that gate chooses from comes from registers: the base's upper half and that plus one, in the order that the base's bit 16 asks for. Check "P2I EXLIN MISMATCH", as before.
wire [16:0] xl_lo   = {1'b0, ind_add_a[15:0]} + {1'b0, ind_add_b[15:0]};
wire        xl_c1   = xl_lo[16] && (exlin_break_sim != 2'd1);
wire [15:0] xl_hi1  = seg_base_pending_exec[31:16] + 16'd1;
`Z486_KEEP_NODE wire [15:0] xl_v0 = seg_base_pending_exec[16] ? xl_hi1 : seg_base_pending_exec[31:16];
`Z486_KEEP_NODE wire [15:0] xl_v1 = seg_base_pending_exec[16] ? seg_base_pending_exec[31:16] : xl_hi1;
wire [31:0] exec_linear_d = {xl_m16 ? ((xl_s3[16] ^ xl_c1) ? xl_v1 : xl_v0) : xl_s3[31:16], xl_s3[15:0]};
wire        exec_linear_write = ind_add_sel || (seg_cmd == SEG_CMD_DESCSW) || (ind_stssaf && (seg_sel == SEG_SS));
// synthesis translate_off
// P2I IVSRC: the operands as they came before (ivsrc), in every word that adds or that writes the linear address
wire [31:0] p2i_iv_a = ((ind_op_pa && !ind_source_irf2) || ind_op_src) ? source_value : ind_op_alu2 ? 32'd0 : ind;
wire [31:0] p2i_iv_b = ((ind_op_pa && !jcc_word) || ind_op_plus || ind_op_alu2) ? alu_value : ind_op_ipd ? ind_delta : ind_op_pa ? alu_value_hold : 32'd0;
longint     p2i_iv_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n && exec && exec_linear_write) begin
    if ((iv_a !== p2i_iv_a) || (iv_b !== p2i_iv_b) || (iv_xa !== (p2i_iv_a[31:16] & ~{16{xl_m16}})) || (iv_xb !== (p2i_iv_b[31:16] & ~{16{xl_m16}})))
        $fatal(1, "P2I IVSRC MISMATCH: %08x + %08x (upper halves %04x %04x, 16-bit %b), before %08x + %08x (operation %0d, IRF2 %b, Jcc %b, ALU source %02x)",
               iv_a, iv_b, iv_xa, iv_xb, xl_m16, p2i_iv_a, p2i_iv_b, ind_op, ind_source_irf2, jcc_word, alu_source);
    if (ind_op_pa) p2i_iv_n[0] <= p2i_iv_n[0] + 1;
    if (ind_op_src || ind_op_alu2) p2i_iv_n[1] <= p2i_iv_n[1] + 1;
    if (ind_op_plus || ind_op_ipd) p2i_iv_n[2] <= p2i_iv_n[2] + 1;
    if (xl_m16) p2i_iv_n[3] <= p2i_iv_n[3] + 1;
end
final $display("[address_unit] ivsrc coverage: words with two operands %0d, with one %0d, with IND and a step %0d; with a 16-bit offset %0d",
               p2i_iv_n[0], p2i_iv_n[1], p2i_iv_n[2], p2i_iv_n[3]);
// synthesis translate_on
// synthesis translate_off
logic        p2i_xl_w, p2i_xl_3, p2i_xl_m;                                      // the former choice of the terms
logic [31:0] p2i_xl_s, p2i_xl_a, p2i_xl_b;
always_comb begin
    p2i_xl_w = (seg_cmd == SEG_CMD_DESCSW) ||
                        (ind_stssaf && seg_sel == SEG_SS);
    p2i_xl_3 = 1'b0;
    p2i_xl_m = !eff_mask_pending;
    p2i_xl_s = ind;
    p2i_xl_a = ind;
    p2i_xl_b = 32'd0;

    case (ind_op)
        INDOP_PLUS_ALU: begin
            p2i_xl_a = ind_source_irf2 ? ind : source_value;
            p2i_xl_b = jcc_word ? alu_value_hold : alu_value;
            if (ind_dest_class == INDDEST_DESSTK)
                p2i_xl_m = rm16 || !ss_stack32;
            else if (ind_dest_class == INDDEST_DESCOD)
                p2i_xl_m = !is_dword;
            else if (ind_dest_class == INDDEST_DESSEG)
                p2i_xl_m = !exec_addr32;
            p2i_xl_w = 1'b1;
            p2i_xl_3 = 1'b1;
        end
        INDOP_ALU2: begin
            p2i_xl_w = 1'b1;
            p2i_xl_s = alu_value;
        end
        INDOP_SRC: begin
            p2i_xl_w = 1'b1;
            p2i_xl_s = source_value;
            if (ind_dest_class == INDDEST_DESSTK && (rm16 || !ss_stack32))
                p2i_xl_s = {16'd0, source_value[15:0]};
            else if (ind_dest_class == INDDEST_DESCOD && !is_dword)
                p2i_xl_s = {16'd0, source_value[15:0]};
        end
        INDOP_PLUS: begin
            p2i_xl_w = 1'b1;
            p2i_xl_3 = 1'b1;
            p2i_xl_a = ind;
            p2i_xl_b = alu_value;
        end
        INDOP_IN_PLUS_D: begin
            p2i_xl_w = 1'b1;
            p2i_xl_3 = 1'b1;
            p2i_xl_a = ind;
            p2i_xl_b = ind_delta;
        end
        default: ;
    endcase
end
wire [31:0] p2i_xl_ref = p2i_xl_3 ? relocate_add2(p2i_xl_a, p2i_xl_b, p2i_xl_m) : relocate_exec(p2i_xl_s);
longint p2i_xl_n [0:5];
initial for (int k = 0; k < 6; k++) p2i_xl_n[k] = 0;
always @(posedge clk) if (reset_n && exec) begin
    if ((exec_linear_write !== p2i_xl_w) || (exec_linear_write && (exec_linear_d !== p2i_xl_ref)))
        $fatal(1, "P2I EXLIN MISMATCH: %08x (written %b), before %08x (%b) (op %0d a %08x b %08x one term %08x base %08x 16-bit %b, now %b)", exec_linear_d,
               exec_linear_write, p2i_xl_ref, p2i_xl_w, ind_op, p2i_xl_a, p2i_xl_b, p2i_xl_s, seg_base_pending_exec, p2i_xl_m, xl_m16);
    if (exec_linear_write) begin
        if (!p2i_xl_3) p2i_xl_n[ind_op_alu2 ? 0 : ind_op_src ? 1 : 2] <= p2i_xl_n[ind_op_alu2 ? 0 : ind_op_src ? 1 : 2] + 1;
        else if (!xl_m16) p2i_xl_n[3] <= p2i_xl_n[3] + 1;
        else if (xl_c1) p2i_xl_n[4] <= p2i_xl_n[4] + 1;
        else p2i_xl_n[5] <= p2i_xl_n[5] + 1;
    end
end
final $display("[address_unit] xlone coverage: linear addresses of the ALU's value alone %0d, of the source %0d, of a kept IND %0d; of two terms with 32 bits %0d, with 16 bits and a wrap %0d, without %0d",
               p2i_xl_n[0], p2i_xl_n[1], p2i_xl_n[2], p2i_xl_n[3], p2i_xl_n[4], p2i_xl_n[5]);
// synthesis translate_on

// Execution owns a separate relocation register. Updating this shadow in a
// simultaneous issue cycle is harmless because linear_owner_issue_r selects
// the newly issued address; removing issue priority here breaks the D2-to-EX
// control path without adding a pipeline stage.
always_ff @(posedge clk) begin
    if (!reset_n)
        exec_linear_r <= 32'd0;
    else if (exec && exec_linear_write)
        exec_linear_r <= exec_linear_d;                          // (exlin)
end

// P2i Lab: every other operation (the old right-hand sides), and the held value when the
// word writes nothing (LPCR with another class, no IND operation).
logic [31:0] ind_other;
always_comb begin
    ind_other = exec_ind_r;
    case (ind_op)
        // P2i Lab: the microcode word's readbacks (LAR, LLIM, LBAS): rb_val below (rblast)
        INDOP_LPCR: begin
            case (ind_dest_class)
                INDDEST_PFERRC: ind_other = {29'd0, fault_code};
                INDDEST_LATTTF: ind_other = fault_addr;
                INDDEST_PDBR:   ind_other = cr3;
                default: ;
            endcase
        end
        default: ;
    endcase
end

// P2i Lab (rbiss, 2026-12-16): no LAR / LLIM / LBAS word runs in the cycle in which an instruction
// issues: no word that ends an instruction carries one, nor the word that runs after it. The
// readback of the issuing instruction's segment, which such a word would have taken, is gone, and
// with it instr_issue from this cone. sum_take and keep are AND-OR masks from the registered op
// fields. The same value as the old case on every edge that loads it (simulation checks below and
// RBISS in segmentation_unit.sv).
wire [31:0] ind_sum_take = {{16{ind_add_sel && !ind_add_m16}}, {16{ind_add_sel}}};
// P2i Lab (rblast, timing only, 2026-12-17): a readback comes late (the descriptor that the word, or COUNTR, names; a limit is
// spread by its G bit too): it enters at the last gate, beside the sum, not through the choice among the other operations. The
// same value: the reference below. +p2i_rblast_break=1 (simulation only, a broken version for it): no limit comes back.
logic       rblast_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rblast_break=1")) rblast_break_sim = 1'b1;
// synthesis translate_on
wire        rb_take      = (ind_op == INDOP_LAR) || ((ind_op == INDOP_LLIM) && !rblast_break_sim) || (ind_op == INDOP_LBAS);
wire [31:0] ind_keep     = (ind_add_sel || rb_take) ? 32'd0 : ind_other;
// P2i Lab (lbaslast, timing only, both cores, 2026-12-25): A BASE READ BACK IN THE LAST GATE. The segment's base (LBAS), chosen by the word's segment among all of them, is the latest of the
// three readbacks; it went across to the choice among them and back to IND: -5.02 ns at 110 MHz. It enters IND's last gate itself; a limit, the rights and the other operations meet in one
// node in front of that gate (one source at a time: AND-OR). The same value in every clock: check "P2I LBASLAST" (the former gates). +p2i_lbaslast_break (simulation only, a
// broken version for it): no base comes back.
logic lbaslast_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_lbaslast_break")) lbaslast_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] rb_rest = ({32{(ind_op == INDOP_LLIM) && !rblast_break_sim}} & llim_exec) | ({32{ind_op == INDOP_LAR}} & lar_exec) | ind_keep;
wire [31:0] exec_ind_d   = (ind_sum_take & ind_add_sum) | ({32{(ind_op == INDOP_LBAS) && !lbaslast_break_sim}} & lbas_exec) | rb_rest;
// synthesis translate_off
wire [31:0] p2i_lbl_val  = (ind_op == INDOP_LLIM) ? llim_exec : (ind_op == INDOP_LAR) ? lar_exec : lbas_exec;
wire [31:0] p2i_lbl_old  = (ind_sum_take & ind_add_sum) | ({32{rb_take}} & p2i_lbl_val) | ind_keep;
longint     p2i_lbl_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (exec_ind_d !== p2i_lbl_old)
        $fatal(1, "P2I LBASLAST MISMATCH: IND takes %08x, before %08x (op %0d, the word runs %b)", exec_ind_d, p2i_lbl_old, ind_op, exec);
    if (exec && (ind_op == INDOP_LBAS)) p2i_lbl_n[0] <= p2i_lbl_n[0] + 1;
    if (exec && (ind_op == INDOP_LLIM)) p2i_lbl_n[1] <= p2i_lbl_n[1] + 1;
    if (exec && (ind_op == INDOP_LAR))  p2i_lbl_n[2] <= p2i_lbl_n[2] + 1;
end
final $display("[address_unit] lbaslast coverage: bases read back %0d, limits %0d, rights %0d", p2i_lbl_n[0], p2i_lbl_n[1], p2i_lbl_n[2]);
// synthesis translate_on

// The execution IND value is a shadow while a simultaneous D2 issue owns the
// architectural output. Let it update independently so D2 admission and its
// segment-fault qualification do not select through the execution update mux.
// Ownership below still gives the newly issued instruction priority.
always_ff @(posedge clk) begin
    if (!reset_n)
        exec_ind_r <= 32'd0;
    else if (exec)
        exec_ind_r <= exec_ind_d;
end

// synthesis translate_off
// P2i Lab: the premise of rbiss, and no op both adding and reading back.
wire p2i_rb_op = (ind_op == INDOP_LAR) || (ind_op == INDOP_LLIM) || (ind_op == INDOP_LBAS);
always @(posedge clk) begin
    if (reset_n && exec && instr_issue && p2i_rb_op)
        $fatal(1, "P2I RBISS MISMATCH: a LAR / LLIM / LBAS word (op %0d) in an issue cycle", ind_op);
    if (reset_n && ind_add_sel && p2i_rb_op)
        $fatal(1, "P2I RBISS MISMATCH: op %0d both adding and readback", ind_op);
end
// synthesis translate_on

// synthesis translate_off
// P2i Lab: simulation reference of the old exec_ind_r block (verbatim, written to
// exec_ind_ref_r). Each edge it first copies the real register, then applies the old body: the
// old next-state function evaluated on the real current state. From the second clock edge
// after a reset the real register must equal it (nothing is compared before the first reset).
logic [31:0] exec_ind_ref_r;
always_ff @(posedge clk) begin
    exec_ind_ref_r <= exec_ind_r;   // one step: the old body below on the real state
    if (!reset_n) begin
        exec_ind_ref_r <= 32'd0;
    end else if (exec) begin
        automatic logic mask16 = !eff_mask_pending;

        case (ind_op)
            INDOP_PLUS_ALU: begin
                automatic logic [31:0] next_ind;
                automatic logic [31:0] operand1;
                automatic logic [31:0] operand2;
                operand1 = ind_source_irf2 ? ind : source_value;
                operand2 = jcc_word ? alu_value_hold : alu_value;
                if (ind_dest_class == INDDEST_DESSTK)
                    mask16 = rm16 || !ss_stack32;
                else if (ind_dest_class == INDDEST_DESCOD)
                    mask16 = !is_dword;
                else if (ind_dest_class == INDDEST_DESSEG)
                    mask16 = !exec_addr32;
                next_ind = operand1 + operand2;
                if (mask16 && (ind_dest_class == INDDEST_DESSTK ||
                               ind_dest_class == INDDEST_DESCOD ||
                               ind_dest_class == INDDEST_DESSEG))
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_ALU2: exec_ind_ref_r <= alu_value;
            INDOP_SRC: begin
                automatic logic [31:0] next_ind = source_value;
                if (ind_dest_class == INDDEST_DESSTK && (rm16 || !ss_stack32))
                    next_ind = {16'd0, next_ind[15:0]};
                else if (ind_dest_class == INDDEST_DESCOD && !is_dword)
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_PLUS: begin
                automatic logic [31:0] next_ind = ind + alu_value;
                if (ind_plus_m16)
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_IN_PLUS_D: begin
                automatic logic [31:0] next_ind = ind + ind_delta;
                if (ind_ipd_m16)
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_LAR:  exec_ind_ref_r <= lar_exec;
            INDOP_LLIM: exec_ind_ref_r <= llim_exec;
            INDOP_LBAS: exec_ind_ref_r <= lbas_exec;
            INDOP_LPCR: begin
                case (ind_dest_class)
                    INDDEST_PFERRC: exec_ind_ref_r <= {29'd0, fault_code};
                    INDDEST_LATTTF: exec_ind_ref_r <= fault_addr;
                    INDDEST_PDBR:   exec_ind_ref_r <= cr3;
                    default: ;
                endcase
            end
            default: ;
        endcase
    end
end
int         p2i_exec_ind_n = 0;     // 0 before the first reset, 1 reset / first edge after, 2 compare
logic       p2i_exec_ind_exec_d;
logic [8:0] p2i_exec_ind_ctrl_d;
always @(posedge clk) begin
    p2i_exec_ind_exec_d <= exec;
    p2i_exec_ind_ctrl_d <= ind_ctrl;
    if (!reset_n)
        p2i_exec_ind_n <= 1;
    else if (p2i_exec_ind_n == 1)
        p2i_exec_ind_n <= 2;
    if (reset_n && p2i_exec_ind_n == 2 && (exec_ind_r !== exec_ind_ref_r))
        $fatal(1, "P2I EXEC_IND_ADD MISMATCH: exec_ind_r=%08x ref=%08x (last edge: exec=%0d op=%0d irf2=%0d class=%0d)",
               exec_ind_r, exec_ind_ref_r, p2i_exec_ind_exec_d, p2i_exec_ind_ctrl_d[3:0],
               p2i_exec_ind_ctrl_d[4], p2i_exec_ind_ctrl_d[7:5]);
end
// synthesis translate_on

// The address an issuing instruction's first memory access uses: the
// forwarded ESP for a stack operation, the immediate for moffs, else the
// ModR/M effective address. The issue edge captures exactly this value.
// P2i Lab (stkoff, space only, 2026-12-23): a stack operation's offset in one adder: the pointer and the step's complement (0, -2 or -4), as its linear
// address has them (stk3, below); with a 16-bit stack the upper half is 0. Check "P2I STKOFF MISMATCH" (simulation: the former four).
// +p2i_ausp_break=3 (simulation only, a broken version for it): a step of 2 counts as 4.
wire [31:0] iso_sum = forwarded_esp + {{30{!instr.stack_dir}}, !instr.stack_dir && !instr.data32 && (ausp_break_sim != 4'd3), 1'b0};
wire [31:0] issue_stack_offset = {iso_sum[31:16] & {16{ss_stack32}}, iso_sum[15:0]};
// synthesis translate_off
wire [31:0] p2i_iso_old = instr.stack_dir
    ? (ss_stack32 ? forwarded_esp : {16'd0, forwarded_esp[15:0]})
    : (ss_stack32 ? forwarded_esp - (instr.data32 ? 32'd4 : 32'd2)
                  : {16'd0, forwarded_esp[15:0] - (instr.data32 ? 16'd4 : 16'd2)});
always @(posedge clk)
    if (reset_n && instr_issue && instr.stack_op && (issue_stack_offset !== p2i_iso_old))
        $fatal(1, "P2I STKOFF MISMATCH: %08x, before %08x (ESP %08x, pop %b, 32-bit operand %b, 32-bit stack %b)", issue_stack_offset, p2i_iso_old,
               forwarded_esp, instr.stack_dir, instr.data32, ss_stack32);
// synthesis translate_on
// P2i Lab (stkadd, timing only, 2026-12-17): the address of a stack operation in one adder behind the stack pointer's forwarding:
// the segment's base less the step (0, 2 or 4) comes from registers. (Two stood there: the step, then the base.) A 16-bit stack
// has the same low half; its high half is the base's, or that plus one when (SP - step) mod 2^16 + base[15:0] carries, that is:
// the carry out of the adder's low half (its bit 16 without the operands' own), less the borrow of base[15:0] - step, plus the
// pointer's (SP below the step): 0 or 1, so their exclusive or; it is taken where the 16-bit ModR/M forms' carry is. The stack
// is 32 bits wide when its descriptor says so (in real mode, until rmss, the address size too).
// Check "P2I EATERM" (below). +p2i_stkadd_break=N (simulation only, broken versions for it): 1, the pointer's borrow is not
// counted; 2, a step of 2 counts as 4 (stk3); 3 (with +p2i_rmss_off), real mode's address size is not looked at.
logic [1:0] stkadd_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stkadd_break=%d", stkadd_break_sim)) stkadd_break_sim = 2'd0;
// synthesis translate_on
wire [2:0]  stk_step  = instr.stack_dir ? 3'd0 : instr.data32 ? 3'd4 : 3'd2;
wire        stk_32    = instr.stack_op && ss_stack32 && (issue_eff_mask || (stkadd_break_sim == 2'd3));
// P2i Lab (stk3, timing only, 2026-12-20): the base less the step was an adder of its own in front of the pointer's, a long way from D2's
// registers (the slowest paths into issue_linear_r). The step's complement (0, -2 or -4) is the third operand of the pointer's adder
// instead, as the ModR/M addresses have it (linear32): the same cells, one adder less. The sum's bit 16 without the pointer's and the
// base's own is the carry (or the borrow) of the low halves, the same as before.
wire [31:0] stk_neg = {{30{!instr.stack_dir}}, !instr.stack_dir && !instr.data32 && (stkadd_break_sim != 2'd2), 1'b0};
// P2i Lab (stkthr, timing only, 2026-12-17): one sum and one carry for each kind of source of the pointer; the kind chooses in the
// last gate of the address (ih_oth, below).
logic [1:0] stkthr_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_stkthr_break=%d", stkthr_break_sim)) stkthr_break_sim = 2'd0;
// synthesis translate_on
// P2i Lab (stkone, timing only, both cores, 2026-12-24): THE STACK'S ADDRESS IN ONE ADDITION BEHIND THE POINTER. Quartus did not make one addition of the
// three terms but two, one behind the other and the pointer in the first: up to 34 of a compile's slowest registers. The segment of a stack
// operation is SS (decoder.sv, mem_seg), so its base needs no choice: the base and the step are added beside the pointer's forwarding, from
// registers. Check "P2I EATERM", as before. +p2i_stkone_break (simulation only, a broken version for it): the step's bits above bit 15 are lost.
logic stkone_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_stkone_break")) stkone_break_sim = 1'b1;
// synthesis translate_on
`Z486_KEEP_NODE wire [31:0] stk_bs = ss_base + {stk_neg[31:16] & {16{!stkone_break_sim}}, stk_neg[15:0]};
wire [31:0] stk_sum0 = esp_reg + stk_bs;
wire [31:0] stk_sum1 = esp_sig + stk_bs;
wire [31:0] stk_sum2 = esp_new + stk_bs;
function automatic logic stk_borrow(input [15:0] v, input [2:0] step);          // SP below the step
    stk_borrow = (v[15:3] == 13'd0) && (v[2:0] < step);
endfunction
wire        stk_nobw  = (stkadd_break_sim == 2'd1);
wire        stk_cy0   = stk_sum0[16] ^ esp_reg[16] ^ ss_base[16] ^ (stk_borrow(esp_reg[15:0], stk_step) && !stk_nobw);
wire        stk_cy1   = (stk_sum1[16] ^ esp_sig[16] ^ ss_base[16] ^ (stk_borrow(esp_sig[15:0], stk_step) && !stk_nobw)) &&
                        (stkthr_break_sim != 2'd2);
wire        stk_cy2   = stk_sum2[16] ^ esp_new[16] ^ ss_base[16] ^ (stk_borrow(esp_new[15:0], stk_step) && !stk_nobw);
// P2i Lab (eaterm, linsel): the three addresses' select and effective_linear's in one, behind the adders.
wire [31:0] moffs_linear = relocate_issue(moffs_lit);                          // (mofflit)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && instr_issue && instr.has_moffs && (relocate_issue(moffs_lit) !== relocate_issue(instr.immediate)))
        $fatal(1, "P2I MOFFLIT MISMATCH: opcode %02x, the literal %08x, the immediate %08x", instr.opcode, moffs_lit, instr.immediate);
// synthesis translate_on
wire        issue_is_moffs = instr.has_moffs && !instr.stack_op;
// (linsel: the address of a stack operation or a moffs operand, 0 for a ModR/M address. A 16-bit stack's upper half waits for its
// carry, as two values. Check: P2I EATERM, below. +p2i_hisel_break (simulation only, a broken version for it): no stack carry.)
logic hisel_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_hisel_break")) hisel_break_sim = 1'b1;
// synthesis translate_on
wire        ih_eat2 = (eaterm_break_sim == 4'd2);
// P2i Lab (stkthr): the addresses from ESP (or a moffs operand's) and from SIGMA are whole before their kind is known; the one from a
// value about to be written, the latest, has one gate behind its adder: its upper half's two values for a 16-bit stack (the base's
// upper half, or that plus one) wait for its carry already chosen by the kind.
wire [15:0] ih_up0 = (stk_32 && !(ih_eat2 && stk_cy0)) ? stk_sum0[31:16] : (stk_cy0 && !hisel_break_sim) ? lin_hi1 : issue_seg_base[31:16];
wire [15:0] ih_up1 = (stk_32 && !(ih_eat2 && stk_cy1)) ? stk_sum1[31:16] : (stk_cy1 && !hisel_break_sim) ? lin_hi1 : issue_seg_base[31:16];
wire [31:0] ih_m0  = instr.stack_op ? {ih_up0, stk_sum0[15:0]} : moffs_linear;
`Z486_KEEP_NODE wire        ih_g0 = instr.stack_op ? (!esp_is_sig && !esp_is_new) : instr.has_moffs;
`Z486_KEEP_NODE wire        ih_g1 = instr.stack_op && esp_is_sig;
`Z486_KEEP_NODE wire        ih_g2 = instr.stack_op && esp_is_new;
`Z486_KEEP_NODE wire        ih_g2w = instr.stack_op && esp_is_new && stk_32;
`Z486_KEEP_NODE wire [15:0] ih_es = ({16{ih_g0}} & ih_m0[31:16]) | ({16{ih_g1}} & ih_up1);
`Z486_KEEP_NODE wire [15:0] ih_a2 = {16{instr.stack_op && esp_is_new && !stk_32}} & issue_seg_base[31:16];
`Z486_KEEP_NODE wire [15:0] ih_b2 = {16{instr.stack_op && esp_is_new && (!stk_32 || ih_eat2)}} & lin_hi1;
wire        ih_cy2  = stk_cy2 && !hisel_break_sim;
`Z486_KEEP_NODE wire [31:0] ih_oth = {({16{ih_g2w}} & stk_sum2[31:16]) | (ih_cy2 ? ih_b2 : ih_a2) | ih_es,
                                      ({16{ih_g2}} & stk_sum2[15:0]) | ({16{ih_g1}} & stk_sum1[15:0]) | ({16{ih_g0}} & ih_m0[15:0])};
`Z486_KEEP_NODE wire ih_ea   = !instr.stack_op && !instr.has_moffs;
`Z486_KEEP_NODE wire ih_ea16 = !instr.stack_op && !instr.has_moffs && ea_is_16bit_r;
assign lin_m = linear32;
assign lin_w = linear16w[31:16];
assign lin_c = lin_wrap;
assign lin_ea = ih_ea;
assign lin_ea16 = ih_ea16;
assign lin_oth = ih_oth;
assign ea_a16 = ea_is_16bit_r;
assign issue_mem_linear = {({16{ih_ea && !(ih_ea16 && lin_wrap)}} & linear32[31:16]) | ({16{ih_ea16 && lin_wrap}} & linear16w[31:16]) | ih_oth[31:16],
                           ({16{ih_ea}} & linear32[15:0]) | ih_oth[15:0]};
// P2i Lab (lindir, timing only, 2026-12-23): THE REGISTER OF THIS ADDRESS (issue_linear_r) TAKES THE ADDER'S SUM AS IT STANDS. It took the
// gate above, which stands far off for the TLB's sake: with the ways to it and back the longest paths into the addresses. Everything that is not
// the sum of a ModR/M address (another kind's address; the upper half of a 16-bit offset that wraps) is ready before it, and comes in by the
// register's second input (its synchronous load). For a ModR/M address ih_oth is 0, so the value is the same. Check "P2I LINDIR", in every
// clock. +p2i_lindir_break=N (simulation only, broken versions for it): 1, the wrap is not looked at; 2, a stack operation or a moffs
// operand takes the adder's upper half.
logic [1:0] lindir_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_lindir_break=%d", lindir_break_sim)) lindir_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [15:0] il_x  = ih_oth[31:16] | ({16{ih_ea16 && lin_wrap}} & linear16w[31:16]);
`Z486_KEEP_NODE wire        il_sx = (!ih_ea && (lindir_break_sim != 2'd2)) || (ih_ea16 && lin_wrap && (lindir_break_sim != 2'd1));
wire [31:0] il_d = {il_sx ? il_x : linear32[31:16], ih_ea ? linear32[15:0] : ih_oth[15:0]};
// synthesis translate_off
longint p2i_ild_n [0:3] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (il_d !== issue_mem_linear)
        $fatal(1, "P2I LINDIR MISMATCH: %08x, before %08x (ModR/M %b, 16 bits %b, wrap %b)", il_d, issue_mem_linear, ih_ea, ih_ea16, lin_wrap);
    if (instr_issue && (instr.stack_op || instr.has_moffs || instr.has_modrm))
        p2i_ild_n[!ih_ea ? 0 : !ih_ea16 ? 1 : !lin_wrap ? 2 : 3] <= p2i_ild_n[!ih_ea ? 0 : !ih_ea16 ? 1 : !lin_wrap ? 2 : 3] + 1;
end
final $display("[address_unit] lindir coverage: addresses of the stack or a moffs operand %0d, of 32 bits %0d, of 16 bits %0d, of 16 bits with a wrap %0d",
               p2i_ild_n[0], p2i_ild_n[1], p2i_ild_n[2], p2i_ild_n[3]);
// synthesis translate_on

// synthesis translate_off
// P2I EATERM: the former terms and the former select of the address, on the same inputs.
logic [1:0]  p2i_et_scale_r;
logic        p2i_et_s2b_r;
logic        p2i_et_b2i_r;               // (eahit: the base is read in the index's place)
always @(posedge clk) if (d2_start) begin
    p2i_et_scale_r <= d2_ea.scale;
    p2i_et_s2b_r <= d2_ea.s2b;
    p2i_et_b2i_r <= (|d2_ea.base_sel) && ea_b2i;
end
wire         p2i_et_bv = ea_base.valid || p2i_et_b2i_r;
wire         p2i_et_iv = ea_index.valid && !p2i_et_b2i_r;
wire [63:0] p2i_et_terms = ea_scale_operands(p2i_et_b2i_r ? ea_index_value : ea_base_value, p2i_et_b2i_r ? 32'd0 : ea_index_value,
                                             p2i_et_scale_r, p2i_et_s2b_r);
wire [31:0] p2i_et_a = split_ea_use ? ea_partial_r : p2i_et_bv ? p2i_et_terms[63:32] : p2i_et_terms[31:0];
wire [31:0] p2i_et_b = split_ea_use ? displacement :
                       (p2i_et_bv && p2i_et_iv && !p2i_et_s2b_r) ? p2i_et_terms[31:0] : displacement;
wire [31:0] p2i_et_sum = p2i_et_a + p2i_et_b;
wire [31:0] p2i_et_lin = instr.stack_op ? relocate_issue(p2i_iso_old)
                       : instr.has_moffs ? relocate_issue(instr.immediate)
                       : effective_linear;
longint p2i_et_n = 0, p2i_et_x_n = 0, p2i_et_s_n = 0;
always @(posedge clk)
    if (reset_n && !$isunknown({p2i_et_sum, p2i_et_lin, ea_add_a, ea_add_b, issue_mem_linear})) begin
        if (instr_issue && instr.has_modrm && !instr.has_moffs && !p2i_noea &&                            // (eadisp, crmod: where it counts)
            ((p2i_et_sum[15:0] !== ea_offset_full[15:0]) || (!ea_is_16bit_r && (p2i_et_sum !== ea_offset_full))))      // (linsel)
            $fatal(1, "P2I EATERM MISMATCH: offset %08x, before %08x (base %b %08x index %b %08x scale %0d to the base %b disp %08x split %b)",
                   ea_offset_full, p2i_et_sum, ea_base.valid, ea_base_value, ea_index.valid, ea_index_value, p2i_et_scale_r,
                   p2i_et_s2b_r, displacement, split_ea_use);
        if (split_ea_prepare && ((p2i_et_terms[63:32] + p2i_et_terms[31:0]) !== (ea_term_a_live + ea_term_b_live)))
            $fatal(1, "P2I EATERM MISMATCH: base and index %08x, before %08x", ea_term_a_live + ea_term_b_live,
                   p2i_et_terms[63:32] + p2i_et_terms[31:0]);
        if (p2i_et_lin !== issue_mem_linear)
            $fatal(1, "P2I EATERM MISMATCH: linear address %08x, before %08x (stack %b moffs %b 16-bit %b)", issue_mem_linear,
                   p2i_et_lin, instr.stack_op, instr.has_moffs, ea_is_16bit_r || !issue_eff_mask);
        if (instr_issue && instr.has_modrm && !instr.has_moffs && !instr.stack_op) begin
            p2i_et_n <= p2i_et_n + 1;
            if (!p2i_et_bv && p2i_et_iv) p2i_et_x_n <= p2i_et_x_n + 1;
            if (p2i_et_s2b_r && (p2i_et_scale_r != 2'd0)) p2i_et_s_n <= p2i_et_s_n + 1;
        end
    end
final $display("[address_unit] eaterm coverage: ModR/M issues %0d, with an index and no base %0d, with a scaled base %0d",
               p2i_et_n, p2i_et_x_n, p2i_et_s_n);
// synthesis translate_on

// P2i Lab: v is +4 or -4 (0x00000004 or 0xFFFFFFFC).
function automatic logic is_pm4(input logic [31:0] v);
    is_pm4 = (v[1:0] == 2'b00) && v[2] && ((v[31:3] == 29'd0) || (&v[31:3]));
endfunction
// P2i Lab (pm4two, timing only, both cores, 2026-12-25): WHETHER A STEP IS 4 OR -4 IN TWO GATES. The 32 bits of the word's second operand, the latest of the data unit's sums, went through five gates to
// this one register (-4.76 ns at 110 MHz): five groups of five bits like bit 31, a sixth with bits 5 to 1, their conjunction, and bit 0 beside the register's own choice. The same function: checks
// "P2I PM4TWO" and "P2I IND_DELTA_DWORD" (z486.sv). +p2i_pm4two_break=N (simulation only, broken versions for them): 1, the first group is not asked; 2, bit 2 is not asked.
logic [1:0] pm4two_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pm4two_break=%d", pm4two_break_sim)) pm4two_break_sim = 2'd0;
// synthesis translate_on
wire [4:0] pm4_s = {5{ind_add_b[31]}};
`Z486_KEEP_NODE wire [4:0] pm4_e = {ind_add_b[30:26] == pm4_s, ind_add_b[25:21] == pm4_s, ind_add_b[20:16] == pm4_s, ind_add_b[15:11] == pm4_s,
                                    (ind_add_b[10:6] == pm4_s) || (pm4two_break_sim == 2'd1)};
`Z486_KEEP_NODE wire pm4_l = (ind_add_b[5:3] == pm4_s[2:0]) && (ind_add_b[2] || (pm4two_break_sim == 2'd2)) && !ind_add_b[1];
`Z486_KEEP_NODE wire pm4_t = (&pm4_e) && pm4_l;
wire pm4_b    = pm4_t && !ind_add_b[0];                 // P2i Lab (ivsrc: the word's second operand, the same value in the words that load the step)
// synthesis translate_off
longint p2i_pm4_n [0:1] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if (pm4_b !== is_pm4(ind_add_b)) $fatal(1, "P2I PM4TWO MISMATCH: the second operand %08x is 4 or -4: %b", ind_add_b, pm4_b);
    if (exec && ((ind_op == INDOP_PLUS_ALU) || (ind_op == INDOP_PLUS)) && (alu_source != ALUSRC_ZERO)) p2i_pm4_n[!pm4_b] <= p2i_pm4_n[!pm4_b] + 1;
end
final $display("[address_unit] pm4two coverage: steps of 4 or -4 loaded by a word %0d, others %0d", p2i_pm4_n[0], p2i_pm4_n[1]);
// synthesis translate_on

// (indown: the copies are set and cleared as ind_owner_issue_r is, below: by the issue of an instruction with an address, by a word that writes IND)
logic [1:0] indown_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_indown_break=%d", indown_break_sim)) indown_break_sim = 2'd0;
// synthesis translate_on
wire        lods_i  = !instr.has_0f && (instr.opcode[7:1] == 7'b1010110);                    // P2i Lab (lods3): its address is the adder's, too
wire        own_set = instr_issue && (instr.stack_op || instr.has_moffs || instr.has_modrm || lods_i);
wire        own_clr = !instr_issue && exec && ((ind_add_sel && (indown_break_sim != 2'd1)) || (ind_op == INDOP_LAR) || (ind_op == INDOP_LLIM) ||
                      (ind_op == INDOP_LBAS) || ((ind_op == INDOP_LPCR) && (indown_break_sim != 2'd2) &&
                       ((ind_dest_class == INDDEST_PFERRC) || (ind_dest_class == INDDEST_LATTTF) || (ind_dest_class == INDDEST_PDBR))));
always_ff @(posedge clk)
    if (!reset_n)     ind_own_c_r <= 2'b00;
    else if (own_set) ind_own_c_r <= 2'b11;
    else if (own_clr) ind_own_c_r <= 2'b00;
// synthesis translate_off
longint p2i_iow_n [0:1] = '{default: 0};
logic   p2i_iow_on = 1'b0;                                                       // a reset has been seen
always @(posedge clk) begin
    if (!reset_n) p2i_iow_on <= 1'b1;
    if (reset_n && p2i_iow_on && (ind_own_c_r !== {2{ind_owner_issue_r}}))
        $fatal(1, "P2I INDOWN MISMATCH: IND is the issuing instruction's %b, its copies say %b", ind_owner_issue_r, ind_own_c_r);
    if (reset_n && own_set && !ind_owner_issue_r) p2i_iow_n[0] <= p2i_iow_n[0] + 1;
    if (reset_n && own_clr && ind_owner_issue_r)  p2i_iow_n[1] <= p2i_iow_n[1] + 1;
end
final $display("[address_unit] indown coverage: IND taken over by an issue %0d, by a word %0d", p2i_iow_n[0], p2i_iow_n[1]);
// synthesis translate_on
always_ff @(posedge clk) begin
    if (!reset_n) begin
        issue_ind_r <= 32'd0;
        ind_owner_issue_r <= 1'b0;
        ind_delta <= 32'd4;
        ind_delta_dword <= 1'b1;
        issue_linear_r <= 32'd0;
        linear_owner_issue_r <= 1'b0;
        ind_linear_valid <= 1'b0;
    end else if (instr_issue) begin
        linear_owner_issue_r <= 1'b1;
        ind_linear_valid <= 1'b0;
        ind_delta <= !instr.stack_op ? 32'd2 :
                     !instr.stack_dir ? (instr.data32 ? -32'd4 : -32'd2) :
                                        (instr.data32 ? 32'd4 : 32'd2);
        ind_delta_dword <= instr.stack_op && instr.data32;
        if (instr.stack_op) begin
            issue_ind_r <= issue_stack_offset;
            ind_owner_issue_r <= 1'b1;
            issue_linear_r <= il_d;                              // (lindir)
            ind_linear_valid <= 1'b1;
        end else if (instr.has_moffs) begin
            issue_ind_r <= instr.addr32 ? instr.immediate
                                        : {16'd0, instr.immediate[15:0]};
            ind_owner_issue_r <= 1'b1;
            issue_linear_r <= il_d;                              // (lindir)
            ind_linear_valid <= 1'b1;
        end else if (instr.has_modrm || lods_i) begin
            issue_ind_r <= effective_addr;
            ind_owner_issue_r <= 1'b1;
            issue_linear_r <= il_d;                              // (lindir)
            ind_linear_valid <= 1'b1;
        end
    end else if (exec) begin
        case (ind_op)
            INDOP_PLUS_ALU: begin
                if (alu_source != ALUSRC_ZERO) begin
                    ind_delta <= ind_add_b;             // (ivsrc)
                    ind_delta_dword <= pm4_b;
                end
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b1;
            end
            INDOP_ALU2: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b1;
            end
            INDOP_SRC: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b1;
            end
            INDOP_PLUS: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b1;
                if (alu_source != ALUSRC_ZERO) begin
                    ind_delta <= ind_add_b;             // (ivsrc)
                    ind_delta_dword <= pm4_b;
                end
            end
            INDOP_IN_PLUS_D: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b1;
            end
            INDOP_LAR: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b0;
            end
            INDOP_LLIM: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b0;
            end
            INDOP_LBAS: begin
                ind_owner_issue_r <= 1'b0;
                ind_linear_valid <= 1'b0;
            end
            INDOP_LPCR: begin
                case (ind_dest_class)
                    INDDEST_PFERRC: begin
                        ind_owner_issue_r <= 1'b0;
                    end
                    INDDEST_LATTTF: begin
                        ind_owner_issue_r <= 1'b0;
                    end
                    INDDEST_PDBR: begin
                        ind_owner_issue_r <= 1'b0;
                    end
                    default: ;
                endcase
                ind_linear_valid <= 1'b0;
            end
            default: ;
        endcase

        if (exec_linear_write)
            linear_owner_issue_r <= 1'b0;
    end
end

endmodule

// P2i Lab (easc): times 1, 2, 4 or 8, one gate a bit
(* altera_attribute = "-name MUX_RESTRUCTURE OFF" *)
module ea_scale32 (
    input  logic [31:0] v,
    input  logic [1:0]  s0,               // (easel) the scale, for bits 0, 1, 4, 5, 8 ...
    input  logic [1:0]  s1,               //   and for bits 2, 3, 6, 7 ...: two bits that could share a gate have not the same select
    output logic [31:0] y
);
wire [34:0] w = {v, 3'b000};
genvar g;
generate
for (g = 0; g < 32; g = g + 1) begin : gb
    wire [1:0] s = ((g / 2) % 2 == 0) ? s0 : s1;
    assign y[g] = s[1] ? (s[0] ? w[g] : w[g + 1]) : (s[0] ? w[g + 2] : w[g + 3]);
end
endgenerate
endmodule
