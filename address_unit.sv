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
    input  ea_dec_t     d2_ea,               // Predecoded D2 address recipe
    input  logic        split_ea_prepare,     // Capture base + scaled index
    input  logic        split_ea_use,         // Finish a three-term EA in D2b
    input  logic [2:0]  split_ea_adjust,      // Post-POP ESP correction in D2a
    input  logic [31:0] displacement,
    input  logic [31:0] moffs_lit,           // P2i Lab (mofflit): the address of a moffs operand (instr.immediate), not extended
    output gpr_ref_t    ea_base,             // GPR read request to data unit
    output gpr_ref_t    ea_index,            // Second GPR read request to data unit
    input  logic [31:0] ea_base_value,
    input  logic [31:0] ea_index_value,
    input  logic [31:0] ea_base_sum,         // P2i Lab (eahit): the same two as terms of the address (data_unit.sv): the base, or
    input  logic [31:0] ea_index_sum,        //   the partial sum in the split's second clock; the index, or 0 then
    output logic [31:0] ea_partial,          //   that partial sum
    input  logic        branch_relative,     // EA is a relative branch target
    input  logic [31:0] branch_target_eip,   // D2-computed relative target
    input  logic [31:0] forwarded_esp,       // ESP including prior delay-slot write
    input  logic        ss_stack32,
    input  logic [31:0] issue_seg_base,      // D2 segment base, independent of seg command feedback
    input  logic        issue_eff_mask,      // D2 address mask, independent of seg command feedback

    input  logic        exec,                // Execute a microcode IND operation
    input  logic        exec_addr32,
    input  logic [5:0]  alu_source,
    input  logic [8:0]  ind_ctrl,            // Registered compact IND controls
    input  logic [31:0] source_value,
    input  logic [31:0] alu_value,
    input  logic [31:0] alu_value_hold,
    input  logic        jcc_word,            // Executing Jcc's IN=+ word: add the held displacement
    input  logic        pe,
    input  logic        is_dword,
    input  logic        descsw_mode,
    input  logic        cs_stack32,

    input  logic [3:0]  seg_cmd,             // Segment command paired with this cycle
    input  logic [3:0]  seg_sel,             // Segment selected by segmentation unit
    input  logic [31:0] seg_base_pending,    // Base for current relocation
    input  logic        eff_mask_pending,    // 32-bit effective-offset enable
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
    output logic [31:0] ind_linear,          // Registered relocated IND
    output logic        ind_linear_valid,    // Relocation matches current IND
    output logic [31:0] ea,
    output logic [31:0] issue_ea,              // Combinational D2 effective address
    output logic [31:0] issue_linear,          // Combinational D2 relocated address
    output logic [1:0]  issue_linear_low,      // Low address bits without full relocation
    output logic [31:0] issue_mem_linear       // The issuing instruction's memory address (stack, moffs or ModR/M)
);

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
assign ind = ind_owner_issue_r ? issue_ind_r : exec_ind_r;
assign ind_linear = linear_owner_issue_r ? issue_linear_r : exec_linear_r;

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
wire [31:0] ea_late_a = (!split_ea_use && !ea_base.valid && ea_index.valid && (eaterm_break_sim != 4'd1)) ? displacement : 32'd0;
wire [31:0] ea_early_b = (split_ea_use || !ea_index.valid) ? displacement : 32'd0;
wire [31:0] ea_add_a = ea_base_sum | ea_late_a;
wire [31:0] ea_add_b = ea_scaled(ea_index_sum, ea_scale_b_r) | ea_early_b;
assign ea_partial = ea_partial_r;
wire [31:0] ea_offset_full = ea_add_a + ea_add_b;
wire [31:0] effective_addr = ea_is_16bit_r
                           ? {16'd0, ea_offset_full[15:0]} : ea_offset_full;
// P2i Lab (lin-fuse, timing study 5 lt5-1): base + a + b in one carry chain, written base first
// so that synthesis does not build it on ea_offset_full (kept for effective_addr):
// (s + a + b) mod 2^32 is the old ea_offset_full + issue_seg_base. Both address sizes have the
// same low 16 bits, so the 16-bit form takes its low half from the same chain; its high half is
// base[31:16] + cy16, cy16 = the carry of ((a16 + b16) mod 2^16) + base16 = floor(T / 2^16) - c16
// with T = base16 + a16 + b16 (lin_lo3, exact in 18 bits) and c16 = the carry of a16 + b16
// (lin_lo2[16]): lin_lo3[17:16] = 0 -> 0 (c16 = 0), 1 -> !c16, 2 -> 1 (c16 = 1), 3 impossible.
// base[31:16] + 1 comes from registers only.
wire [31:0] linear32 = issue_seg_base + ea_add_a + ea_add_b;
wire [17:0] lin_lo3  = {2'b00, issue_seg_base[15:0]} + {2'b00, ea_add_a[15:0]} + {2'b00, ea_add_b[15:0]};
wire [16:0] lin_lo2  = {1'b0, ea_add_a[15:0]} + {1'b0, ea_add_b[15:0]};
wire        lin_cy16 = lin_lo3[17] | (lin_lo3[16] & !lin_lo2[16]);
wire [15:0] lin_hi1  = issue_seg_base[31:16] + 16'd1;
wire [31:0] linear16 = {lin_cy16 ? lin_hi1 : issue_seg_base[31:16], linear32[15:0]};
wire [31:0] effective_linear = (ea_is_16bit_r || !issue_eff_mask)
                             ? linear16 : linear32;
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
wire [31:0] p2i_lineff_ref = (ea_is_16bit_r || !issue_eff_mask) ? p2i_lin16_ref : p2i_lin32_ref;
always @(posedge clk)
    if (reset_n && !$isunknown({ea_add_a, ea_add_b, issue_seg_base, ea_is_16bit_r, issue_eff_mask})) begin
        if ((linear32 !== p2i_lin32_ref) || (linear16 !== p2i_lin16_ref) ||
            (effective_linear !== p2i_lineff_ref))
            $fatal(1, "P2I LINFUSE MISMATCH: a=%08x b=%08x s=%08x l32=%08x ref=%08x l16=%08x ref=%08x eff=%08x ref=%08x form16=%0d",
                   ea_add_a, ea_add_b, issue_seg_base, linear32, p2i_lin32_ref,
                   linear16, p2i_lin16_ref, effective_linear, p2i_lineff_ref,
                   (ea_is_16bit_r || !issue_eff_mask));
        if ((lin_lo3[17] && !lin_lo2[16]) || (lin_lo3[17:16] == 2'b11))
            $fatal(1, "P2I LINFUSE MISMATCH: carry premise lo3=%05x lo2=%05x (a=%08x b=%08x s=%08x)",
                   lin_lo3, lin_lo2, ea_add_a, ea_add_b, issue_seg_base);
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
assign issue_linear_low = issue_linear_low_sum[1:0];

always_ff @(posedge clk) begin
    if (!reset_n)
        ea_partial_r <= 32'd0;
    else if (split_ea_prepare)
        ea_partial_r <= ea_term_a_live + ea_term_b_live + split_ea_adjust;
end

wire ea_b2i = d2_ea.s2b && (d2_ea.scale != 2'd0) && (eaterm_break_sim != 4'd3);               // P2i Lab (eahit)
always_ff @(posedge clk) begin
    if (d2_start) begin
        ea_base.valid <= (|d2_ea.base_sel) && !ea_b2i;
        ea_base.index <= onehot_idx(d2_ea.base_sel);
        ea_index.valid <= (|d2_ea.index_sel) || ((|d2_ea.base_sel) && ea_b2i);              // P2i Lab (eahit)
        ea_index.index <= ea_b2i ? onehot_idx(d2_ea.base_sel) : onehot_idx(d2_ea.index_sel);
        ea_scale_b_r <= d2_ea.scale;
        ea_is_16bit_r <= d2_ea.is16;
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

logic        exec_linear_write;
logic        exec_linear_three_term;
logic        exec_linear_mask16;
logic [31:0] exec_linear_source;
logic [31:0] exec_linear_a;
logic [31:0] exec_linear_b;
always_comb begin
    exec_linear_write = (seg_cmd == SEG_CMD_DESCSW) ||
                        (ind_stssaf && seg_sel == SEG_SS);
    exec_linear_three_term = 1'b0;
    exec_linear_mask16 = !eff_mask_pending;
    exec_linear_source = ind;
    exec_linear_a = ind;
    exec_linear_b = 32'd0;

    case (ind_op)
        INDOP_PLUS_ALU: begin
            exec_linear_a = ind_source_irf2 ? ind : source_value;
            exec_linear_b = jcc_word ? alu_value_hold : alu_value;
            if (ind_dest_class == INDDEST_DESSTK)
                exec_linear_mask16 = !pe || !ss_stack32;
            else if (ind_dest_class == INDDEST_DESCOD)
                exec_linear_mask16 = !is_dword;
            else if (ind_dest_class == INDDEST_DESSEG)
                exec_linear_mask16 = !exec_addr32;
            exec_linear_write = 1'b1;
            exec_linear_three_term = 1'b1;
        end
        INDOP_ALU2: begin
            exec_linear_write = 1'b1;
            exec_linear_source = alu_value;
        end
        INDOP_SRC: begin
            exec_linear_write = 1'b1;
            exec_linear_source = source_value;
            if (ind_dest_class == INDDEST_DESSTK && (!pe || !ss_stack32))
                exec_linear_source = {16'd0, source_value[15:0]};
            else if (ind_dest_class == INDDEST_DESCOD && !is_dword)
                exec_linear_source = {16'd0, source_value[15:0]};
        end
        INDOP_PLUS: begin
            exec_linear_write = 1'b1;
            exec_linear_three_term = 1'b1;
            exec_linear_a = ind;
            exec_linear_b = alu_value;
        end
        INDOP_IN_PLUS_D: begin
            exec_linear_write = 1'b1;
            exec_linear_three_term = 1'b1;
            exec_linear_a = ind;
            exec_linear_b = ind_delta;
        end
        default: ;
    endcase
end

// Execution owns a separate relocation register. Updating this shadow in a
// simultaneous issue cycle is harmless because linear_owner_issue_r selects
// the newly issued address; removing issue priority here breaks the D2-to-EX
// control path without adding a pipeline stage.
always_ff @(posedge clk) begin
    if (!reset_n)
        exec_linear_r <= 32'd0;
    else if (exec && exec_linear_write) begin
        if (exec_linear_three_term)
            exec_linear_r <= relocate_add2(exec_linear_a, exec_linear_b,
                                            exec_linear_mask16);
        else
            exec_linear_r <= relocate_exec(exec_linear_source);
    end
end

always_ff @(posedge clk) begin
    if (instr_issue)
        ea <= branch_relative ? branch_target_eip : effective_addr;
end

// P2i Lab: one shared IND adder for the three adding operations (timing study au-fwdmask-3):
// IN=+ (PLUS_ALU), IN+= / WR_PLUS (PLUS) and IN+D / WR_STEP / RD_STEP (IN_PLUS_D). Operands
// and 16-bit mask are selected from the registered microword fields ahead of the adder, and
// the sum enters the register's last level: a 2:1 against every other operation (ind_other,
// which also holds when nothing is written). The same value as the old per-operation case on
// every edge (simulation reference below).
wire        ind_op_pa   = (ind_op == INDOP_PLUS_ALU);
wire        ind_op_plus = (ind_op == INDOP_PLUS);
wire        ind_op_ipd  = (ind_op == INDOP_IN_PLUS_D);
wire        ind_add_sel = ind_op_pa || ind_op_plus || ind_op_ipd;
wire [31:0] ind_add_a   = (ind_op_pa && !ind_source_irf2) ? source_value : ind;
// P2i Lab: operand b = IN+D ? ind_delta : (IN=+ && Jcc) ? alu_value_hold : alu_value, with the
// late alu_value at the last 2:1 so each operand bit stays {select, alu_value[k], early[k]}
// (fits the adder's LUT); the selects and the early arm come from registers.
wire        ind_add_b_alu   = !ind_op_ipd && !(ind_op_pa && jcc_word);
wire [31:0] ind_add_b_early = ind_op_ipd ? ind_delta : alu_value_hold;
wire [31:0] ind_add_b       = ind_add_b_alu ? alu_value : ind_add_b_early;
wire [31:0] ind_add_sum = ind_add_a + ind_add_b;
// P2i Lab: IN=+ masks only for the stack, code and segment destination classes (the old
// eff_mask_pending default was never applied); IN+= in real mode with a 16-bit address; IN+D
// in real mode with a 16-bit address, else by the stack's B bit (CS's under DESCSW).
wire        ind_pa_m16   = (ind_dest_class == INDDEST_DESSTK) ? (!pe || !ss_stack32)
                         : (ind_dest_class == INDDEST_DESCOD) ? !is_dword
                         : (ind_dest_class == INDDEST_DESSEG) ? !exec_addr32
                         : 1'b0;
wire        ind_plus_m16 = !pe && !exec_addr32;
wire        ind_ipd_m16  = !pe ? !exec_addr32 : !(descsw_mode ? cs_stack32 : ss_stack32);
wire        ind_add_m16  = ind_op_pa ? ind_pa_m16 : ind_op_plus ? ind_plus_m16 : ind_ipd_m16;

// P2i Lab: every other operation (the old right-hand sides), and the held value when the
// word writes nothing (LPCR with another class, no IND operation).
logic [31:0] ind_other;
always_comb begin
    ind_other = exec_ind_r;
    case (ind_op)
        INDOP_ALU2: ind_other = alu_value;
        INDOP_SRC: begin
            ind_other = source_value;
            if (ind_dest_class == INDDEST_DESSTK && (!pe || !ss_stack32))
                ind_other = {16'd0, source_value[15:0]};
            else if (ind_dest_class == INDDEST_DESCOD && !is_dword)
                ind_other = {16'd0, source_value[15:0]};
        end
        // P2i Lab: the microcode word's readbacks (never in an issue cycle: rbiss below)
        INDOP_LAR:  ind_other = lar_exec;
        INDOP_LLIM: ind_other = llim_exec;
        INDOP_LBAS: ind_other = lbas_exec;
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
wire [31:0] ind_keep     = ind_add_sel ? 32'd0 : ind_other;
wire [31:0] exec_ind_d   = (ind_sum_take & ind_add_sum) | ind_keep;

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
                    mask16 = !pe || !ss_stack32;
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
                if (ind_dest_class == INDDEST_DESSTK && (!pe || !ss_stack32))
                    next_ind = {16'd0, next_ind[15:0]};
                else if (ind_dest_class == INDDEST_DESCOD && !is_dword)
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_PLUS: begin
                automatic logic [31:0] next_ind = ind + alu_value;
                if (!pe && !exec_addr32)
                    next_ind = {16'd0, next_ind[15:0]};
                exec_ind_ref_r <= next_ind;
            end
            INDOP_IN_PLUS_D: begin
                automatic logic [31:0] next_ind = ind + ind_delta;
                if (!pe ? !exec_addr32
                        : !(descsw_mode ? cs_stack32 : ss_stack32))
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
wire [31:0] issue_stack_offset = instr.stack_dir
    ? (ss_stack32 ? forwarded_esp : {16'd0, forwarded_esp[15:0]})
    : (ss_stack32 ? forwarded_esp - (instr.data32 ? 32'd4 : 32'd2)
                  : {16'd0, forwarded_esp[15:0] - (instr.data32 ? 16'd4 : 16'd2)});
// P2i Lab (eaterm): the three addresses' select and effective_linear's in one, behind the adder and its carry: bits 31:16 are
// the 32-bit form's sum, or one of two values that wait for the 16-bit form's carry (the same value twice for the others).
wire [31:0] issue_off_linear = instr.stack_op ? relocate_issue(issue_stack_offset)
                                              : relocate_issue(moffs_lit);      // (mofflit)
// synthesis translate_off
always @(posedge clk)
    if (reset_n && instr_issue && instr.has_moffs && (relocate_issue(moffs_lit) !== relocate_issue(instr.immediate)))
        $fatal(1, "P2I MOFFLIT MISMATCH: opcode %02x, the literal %08x, the immediate %08x", instr.opcode, moffs_lit, instr.immediate);
// synthesis translate_on
wire        issue_is_off  = instr.stack_op || instr.has_moffs;
wire        issue_is_ea32 = !issue_is_off && !ea_is_16bit_r && issue_eff_mask;
wire [15:0] issue_hi_c0 = issue_is_off ? issue_off_linear[31:16] : issue_seg_base[31:16];
wire [15:0] issue_hi_c1 = (issue_is_off && (eaterm_break_sim != 4'd2)) ? issue_off_linear[31:16] : lin_hi1;
assign issue_mem_linear = {issue_is_ea32 ? linear32[31:16] : lin_cy16 ? issue_hi_c1 : issue_hi_c0,
                           issue_is_off ? issue_off_linear[15:0] : linear32[15:0]};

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
wire         p2i_et_wait = split_ea_use && !instr_issue;        // (eahit: the address of this clock is not used)
wire [63:0] p2i_et_terms = ea_scale_operands(p2i_et_b2i_r ? ea_index_value : ea_base_value, p2i_et_b2i_r ? 32'd0 : ea_index_value,
                                             p2i_et_scale_r, p2i_et_s2b_r);
wire [31:0] p2i_et_a = split_ea_use ? ea_partial_r : p2i_et_bv ? p2i_et_terms[63:32] : p2i_et_terms[31:0];
wire [31:0] p2i_et_b = split_ea_use ? displacement :
                       (p2i_et_bv && p2i_et_iv && !p2i_et_s2b_r) ? p2i_et_terms[31:0] : displacement;
wire [31:0] p2i_et_sum = p2i_et_a + p2i_et_b;
wire [31:0] p2i_et_lin = instr.stack_op ? relocate_issue(issue_stack_offset)
                       : instr.has_moffs ? relocate_issue(instr.immediate)
                       : effective_linear;
longint p2i_et_n = 0, p2i_et_x_n = 0, p2i_et_s_n = 0;
always @(posedge clk)
    if (reset_n && !$isunknown({p2i_et_sum, p2i_et_lin, ea_add_a, ea_add_b, issue_mem_linear})) begin
        if (!p2i_et_wait && (p2i_et_sum !== ea_offset_full))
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
wire pm4_alu  = is_pm4(alu_value);
wire pm4_hold = is_pm4(alu_value_hold);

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
            issue_linear_r <= issue_mem_linear;
            ind_linear_valid <= 1'b1;
        end else if (instr.has_moffs) begin
            issue_ind_r <= instr.addr32 ? instr.immediate
                                        : {16'd0, instr.immediate[15:0]};
            ind_owner_issue_r <= 1'b1;
            issue_linear_r <= issue_mem_linear;
            ind_linear_valid <= 1'b1;
        end else if (instr.has_modrm) begin
            issue_ind_r <= effective_addr;
            ind_owner_issue_r <= 1'b1;
            issue_linear_r <= issue_mem_linear;
            ind_linear_valid <= 1'b1;
        end
    end else if (exec) begin
        case (ind_op)
            INDOP_PLUS_ALU: begin
                automatic logic [31:0] operand2;
                operand2 = jcc_word ? alu_value_hold : alu_value;
                if (alu_source != ALUSRC_ZERO) begin
                    ind_delta <= operand2;
                    ind_delta_dword <= jcc_word ? pm4_hold : pm4_alu;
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
                    ind_delta <= alu_value;
                    ind_delta_dword <= pm4_alu;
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
