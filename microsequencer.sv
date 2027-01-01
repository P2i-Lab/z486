//
// Microsequencer
// Two-port microcode ROM pipeline, micro-address sequencing and redirects
//
`include "z486_platform.svh"
module microsequencer
    import z486_pkg::*;
(
    // Clock and reset
    input  logic        clk,
    input  logic        reset_n,

    // D2 -> EX issue: the first word comes from port B (pb_slot)
    input  logic        i_issue,              // D2 transfers its instruction to EX
    input  logic        pb_slot,              // port B supplies the next executing word
    output logic [11:0] issue_entry,          // entry of the instruction issuing now
    output logic [2:0]  d2_kind,              // recipe kind of the issuing first word

    // ROM port A (EX): the sequencer's address and ROM pipeline
    input  logic        rom_base_ce,          // ROM pipeline clock-enable (not stalled)
    output logic        rom_q_ce,             // ROM output-register clock-enable
    input  logic        q_hold,               // a fault or boundary event holds the ROM output
    input  logic        seq_advance,          // step to the next sequential word
    output logic [11:0] uaddr,                // registered port-A address
    output logic [11:0] uaddr_next,           // arbitrated next port-A address
    output logic [11:0] uc_addr,              // address of the executing micro-op
    output logic [11:0] uc_addr_mem,          // address in the ROM memory stage

    // ROM port B (D2): the skeleton's first word, read when it loads (latches 35)
    input  logic        pb_load,              // the skeleton loads: read its entry word
    input  logic [11:0] pb_load_entry,        //   at this entry point
    input  logic [11:0] pb_load_entry_h,      //   P2i Lab (romhalf): the same, for the other half of the ROM's blocks
    input  logic        pb_ce,                // P2i Lab (dtc): pb_load, or (the Fast core) a flush: the address above counts
    input  logic        pb_dtc,               // P2i Lab (dtc): this flush puts a decoded instruction into D2 (decoder.sv)
    input  logic        pb_kill,              // a boundary event drops the resident word
    output logic        pb_valid,             // port B holds the skeleton's first word

    // Execution control (event control and the execution core)
    input  logic        q_flush,              // front-end redirect
    input  logic        stall,
    input  logic        uc_exec,              // the current micro-op takes effect
    input  logic        uc_exec_ns,           // P2i Lab (seqtgt): the same if nothing stalls
    input  logic        rom_stall,            //   the stalls in which the ROM moves on (the x87's direct port, INVLPG)
    input  logic        fault_slot,           //   a fault's suppressed delay slot: the sequencer steps over it
    input  logic        halted,
    input  logic        rr_fallback,          //   the one redirect without a word that runs (a late RMW fallback)
    input  logic        rr_recipe,            //   the redirects below if the word runs: recipe,
    input  logic        rr_prot,              //     protection test,
    input  logic        rr_div,               //     division,
    input  logic        rr_gate,              //     call gate,
    input  logic        rr_dbl,               //     double fault
    input  logic        repeat_active,        // REP iteration holds the word
    input  logic        macro_active,         // a macro instruction owns EX
    input  logic        instr_eip_written,    // the instruction already wrote EIP
    input  logic        any_fault,
    input  logic        page_fault,

    // Micro-branch conditions and redirect sources
    input  seq_condition_t conditions,       // precomputed micro-branch conditions
    input  logic        pe,
    input  logic        vm,
    input  logic        cpl_nonzero,
    input  logic        prot_redirect_prev,   // protection redirect delay-slot state
    input  logic        prot_redirect_valid,
    input  logic [11:0] prot_redirect_target,
    input  logic        ldf_ret,              // P2i Lab: this protection redirect returns to the caller
    input  logic        ldf_w_ret,            // P2i Lab: this word (5D5) returns to the caller
    input  logic        ldf_end,              // P2i Lab (seg1): this word (A8E) ends the instruction, though it holds no RNI
    input  logic        recipe_redirect_valid,
    input  logic [11:0] recipe_redirect_target,
    input  logic        set_rpl_redirect,
    input  logic        div_redirect_valid,
    input  logic [11:0] div_redirect_target,
    input  logic        gate_redirect,
    input  logic        dbl_redirect,         // P2i Lab: a fault raised by the microcode becomes #DF
    input  logic        fmv_enter,            // P2i Lab (fmv): 203's jump goes to REP MOVS's short loop
    input  logic        fmv_loop,             // P2i Lab (fmv): that loop goes round again (B4B)
    input  logic        fmv_exit,             // P2i Lab (fmv): its last write goes back to the routine (B4E)
    input  logic        scd_enter,            // P2i Lab (scd): 23E's jump goes to REP SCAS's short loop
    input  logic        scd_word,             // P2i Lab (scd): that loop's deciding word (B59) is in EX
    input  logic        scd_go,               // P2i Lab (scd): ...and goes round again
    input  logic        fst_enter,            // P2i Lab (fst): 268's jump goes to REP STOS's short loop
    input  logic        fst_word,             // P2i Lab (fst): that loop's deciding word (B54) is in EX
    input  logic        fst_go,               // P2i Lab (fst): ...and it goes round again
    input  seq_redirect_t fault_redirect,     // highest-priority fault target
    input  seq_redirect_t boundary_redirect,  // interrupt/reset boundary target
    input  seq_redirect_t boundary_nost,      // P2i Lab (bndlast): the same as if nothing stalled

    // End of instruction: RNI, synthetic RNIs and the delay slot
    input  logic        jcc_fold_active,      // a folded Jcc supplies a synthetic RNI
    input  logic        branch_ustep_rni,     // a hardwired branch supplies a synthetic RNI
    input  logic        load_wb_retire,       // a direct-load hit supplies a synthetic RNI
    input  logic        rni_kill,             // P2i Lab (x87rf1): the executing word's RNI is void
    output logic        i_rni,                // the executing word ends the instruction
    output logic        i_rni_nk,             // P2i Lab (rniesp): the same without rni_kill
    output logic        rni_own,              // P2i Lab (rnidk): the resident word's own RNI, without rni_kill
    output logic        i_rni_delay,          // the RNI delay slot is executing
    output logic        i_rni_delay_ea,       // low-fanout copy for the D2 EA bypass
    output logic        jump_taken_prev,      // micro-jump delay-slot state
    output logic        pref_suppress_prev,   // taken conditional PREF suppression

    // Microinstruction to the units: the ROM output register (port A's word, or
    // port B's at issue) and its predecoded fields
    output logic [50:0] uc,
    output logic [50:0] uc_next,              // the word that becomes uc next cycle
    output logic [50:0] uc_next_a,            // P2i Lab: port A's word (uc_next when !pb_slot)
    output logic [50:0] uc_next_b,            // P2i Lab: port B's word (uc_next when pb_slot)
    output logic [5:0]  uc_source_shift,
    output logic [3:0]  uc_shift_source_class,
    output logic [8:0]  uc_shift_src_oh,     // P2i Lab (shsrc): the shifter's source, one bit each
    output logic [1:0]  uc_shift2_source,
    output logic        uc_is_shift2,
    output logic        uc_shift_captured,   // P2i Lab: registered captured-source decode
    output logic [4:0]  uc_shift_pre,        // P2i Lab (shclass): the shifter's operand terms, registered
    output logic        uc_shift_uc_carry,
    output logic [5:0]  uc_alu_src_shift,
    output logic [11:0] uc_shift_alu_oh,     // P2i Lab (shalu): the shifter's ALU operand, one bit each
    output logic [6:0]  uc_aluop_shift,
    output logic [1:0]  uc_shift_sigma_sel,
    output logic [6:0]  uc_alu_op_sel,
    output logic [2:0]  uc_dly_source,
    output logic [8:0]  uc_mem_ctrl,
    output logic [8:0]  uc_ind_ctrl,
    output logic [8:0]  uc_seg_pre,          // P2i Lab (segpre): the word's segment target, predecoded
    output logic [5:0]  uc_seg_wc,           // P2i Lab (segcmd): the word's descriptor write, predecoded
    output logic [2:0]  uc_em_pre,           // P2i Lab (effpre): what the word says of the address size, predecoded
    output logic [5:0]  uc_xd_pre,           // P2i Lab (xdpre): the descriptor register that the word reads, predecoded
    output logic        uc_wr_cr0,           // P2i Lab (dlm): the word writes CR0
    output logic [2:0]  uc_alu_src_pre,      // P2i Lab (alusrc): the word's ALU source is {OPR_R, DSTREG, SRCREG}
    output logic [7:0]  uc_src_pre,          // P2i Lab (srcsel): what the word's source field is
    input  logic [2:0]  irf_ix,              // P2i Lab (irfix): the register that COUNTR names at the next word
    output logic [2:0]  uc_src_ix,           // P2i Lab (srccpy): copies of the source field for the data unit
    output logic [27:0] uc_src_tree,         // P2i Lab (srcoh)
    output logic [2:0]  uc_alu_ix,           // P2i Lab (alucpy): copies of the ALU source's field for the data unit
    output logic [5:0]  uc_alu_tree,
    output logic [1:0]  uc_wr_sel,           // P2i Lab (xraw): the data of a write are {OPR_R, the word's own source}
    output logic [14:0] uc_wdst,             // P2i Lab (segwt, gpdst): what the word writes, predecoded
    output logic [8:0]  uc_xw,               // P2i Lab (xwpre): what the word is to the x87 and to the segment check
    output logic        uc_eip_w,            // P2i Lab (eipword): the word writes EIP by its operand's size
    output logic [31:0] uc_ivs,              // P2i Lab (ivsrc): what the word adds to make an address
    output logic        uc_fpu_f8,
    output logic        uc_force_word,
    output logic        uc_ctl_pref,
    output logic        uc_ctl_pref_opr       // P2i Lab: the current uop is BUSOP_PREF_OPR
);

logic        pb_valid_r;           // port B holds the skeleton's first word
logic [11:0] pb_entry_r;           //   read at this entry point
`Z486_KEEP logic i_rni_delay_ea_r;

assign i_rni_delay_ea = i_rni_delay_ea_r;
logic [11:0] return_stack [0:3];
logic [1:0]  return_sp;

wire [5:0] uc_alu_src = uc[36:31];
wire [5:0] uc_source = uc[23:18];
wire [6:0] uc_aluop = uc[17:11];
wire [2:0] uc_opcode = uc[10:8];
wire [11:0] uc_ljump_target = {uc_source, uc_alu_src};
wire [11:0] return_target = return_stack[return_sp - 2'd1];
wire reljump_taken = uc_exec && !repeat_active &&
                     reljump_condition(uc_aluop, conditions) &&
                     !prot_redirect_prev &&
                     !jcc_fold_active && !branch_ustep_rni;
// P2i Lab (dbglast, timing only, both cores, 2026-12-24): A DATA BREAKPOINT'S ANSWER LAST. A REP string stops behind the element whose access meets a
// breakpoint: its words (JNOINT, JCNZNI, JREPNI) look at the compare of the access registered in the clock before, four gates behind DR7. The
// answer went with the interrupt's through the table of the jumps' conditions and the choice of the word's target, eleven gates to the
// ROM's address, although it can only take such a jump away: it now stands beside everything else (rj_stop) and joins in the gate before that
// address. REP MOVS's short loop (fmv_exit) never runs with a breakpoint armed (z486.sv: fmv_on_r asks for !hardwired_off, which an
// armed breakpoint sets): its target does not ask any more. Checks "P2I SEQTGT", as before, and "P2I DBGLAST". +p2i_dbglast_break=N (simulation only, broken versions for
// them): 1, no jump asks for the breakpoint; 2, every relative jump does.
logic [1:0] dbglast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_dbglast_break=%d", dbglast_break_sim)) dbglast_break_sim = 2'd0;
// synthesis translate_on
seq_condition_t cnd_a;                                                     // the conditions as if no breakpoint were met
always_comb begin
    cnd_a = conditions;
    cnd_a.no_interrupt = conditions.no_int_ndb;
end
wire rj_ni = (uc_aluop == ALUJMP_JNOINT) || (uc_aluop == ALUJMP_JCNZNI) || (uc_aluop == ALUJMP_JREPNI) || (dbglast_break_sim == 2'd2);
`Z486_KEEP_NODE wire rj_a    = !repeat_active && reljump_condition(uc_aluop, cnd_a) && !prot_redirect_prev && !jcc_fold_active && !branch_ustep_rni;
`Z486_KEEP_NODE wire rj_stop = rj_ni && conditions.dbg_now && (dbglast_break_sim != 2'd1);
// (seqtgt: the two registers below load only when the word runs, so what they load need not ask it again)
wire reljump_ns = rj_a && !rj_stop;                                                                              // (dbglast)
wire pref_suppress_ns = reljump_ns && ((uc_aluop == ALUJMP_JNcond) || (uc_aluop == ALUJMP_JCNTNZ) || (uc_aluop == ALUJMP_JCNT1) ||
                                       (uc_aluop == ALUJMP_LOOPnE));
wire normal_jump_ns = reljump_ns || rr_prot || rr_recipe || rr_fallback || ((uc_aluop == ALUJMP_LJMPP) && pe && !vm) ||
                      ((uc_aluop == ALUJMP_LJMPNP) && pe && cpl_nonzero) || ((uc_aluop == ALUJMP_LJMP86) && vm) ||
                      (uc_aluop == ALUJMP_LCALL) || ((uc_aluop == ALUJMP_LJUMP) && !prot_redirect_prev);
wire pref_suppress_taken = reljump_taken &&
    (uc_aluop == ALUJMP_JNcond || uc_aluop == ALUJMP_JCNTNZ ||
     uc_aluop == ALUJMP_JCNT1 || uc_aluop == ALUJMP_LOOPnE);
wire normal_jump_taken = reljump_taken || prot_redirect_valid ||
    recipe_redirect_valid || (uc_exec && (
    (uc_aluop == ALUJMP_LJMPP && pe && !vm) ||
    (uc_aluop == ALUJMP_LJMPNP && pe && cpl_nonzero) ||
    (uc_aluop == ALUJMP_LJMP86 && vm) ||
    (uc_aluop == ALUJMP_LCALL) ||
    ((uc_aluop == ALUJMP_LJUMP) && !prot_redirect_prev)));
wire flow_call = uc_exec && (uc_aluop == ALUJMP_LCALL);
wire flow_return = uc_exec && (uc_aluop == ALUJMP_RETURN);
// P2i Lab (x87rf1): rni_kill voids the RNI of a one-word x87 overlay that falls back (z486.sv)
wire rni_base_nk = (((uc_opcode == 3'b000) || (uc_opcode == 3'b010)) &&
                    !jump_taken_prev) ||
                   ((uc_opcode == 3'b001) && jump_taken_prev) || ldf_end;      // (seg1)
wire rni_base = rni_base_nk && !rni_kill;
assign i_rni = rni_base || jcc_fold_active || branch_ustep_rni ||
               load_wb_retire;
assign i_rni_nk = rni_base_nk || jcc_fold_active || branch_ustep_rni || load_wb_retire;    // P2i Lab (rniesp)
assign rni_own  = rni_base_nk;                                                              // P2i Lab (rnidk)

seq_redirect_t exec_redirect;

wire rom_addr_ce = rom_base_ce;
assign rom_q_ce = rom_base_ce && !q_hold;

always_comb begin
    exec_redirect = '0;

    if (uc_exec) begin
        if (reljump_taken) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = fmv_enter ? UADDR_FMV :      // P2i Lab (fmv)
                                   scd_enter ? UADDR_SCD :      // P2i Lab (scd)
                                   fst_enter ? UADDR_FST :      // P2i Lab (fst)
                                   uc_addr + 12'd1 +
                                   {{6{uc_alu_src[5]}}, uc_alu_src};
        end
        // P2i Lab (fmv): the jumps of REP MOVS's short loop, whose words hold an addition (no jump of their own)
        if (fmv_loop) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = UADDR_FMV_LOOP;
        end
        // P2i Lab (scd): REP SCAS's short loop goes round again or back to the routine
        if (scd_word) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = scd_go ? UADDR_SCD_LOOP : UADDR_SCD_END;
        end
        // P2i Lab (fst): REP STOS's short loop does the same
        if (fst_word) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = fst_go ? UADDR_FST_LOOP : UADDR_REP_STOS_END;
        end
        if (fmv_exit) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = (conditions.count_nonzero && conditions.no_interrupt) ? UADDR_REP_MOVS_LOOP
                                                                                         : UADDR_REP_MOVS_END;
        end

        case (uc_aluop)
            ALUJMP_LJMP86: if (vm) begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = uc_ljump_target;
            end
            ALUJMP_LJMPP: if (pe && !vm) begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = uc_ljump_target;
            end
            ALUJMP_LJMPNP: if (pe && cpl_nonzero) begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = uc_ljump_target;
            end
            ALUJMP_LCALL: begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = uc_ljump_target;
            end
            ALUJMP_LJUMP: if (!prot_redirect_prev) begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = uc_ljump_target;
            end
            ALUJMP_RETURN: begin
                exec_redirect.valid = 1'b1;
                exec_redirect.target = return_target;
            end
            default: ;
        endcase

        // P2i Lab: a descriptor load that needs no Accessed write returns from 5D5 (z486.sv).
        if (ldf_w_ret) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = return_target;
        end
        if (prot_redirect_valid) begin
            exec_redirect.valid = 1'b1;
            // P2i Lab: a descriptor load that needs no Accessed write ends here (z486.sv).
            exec_redirect.target = ldf_ret ? return_target : prot_redirect_target;
        end
        if (recipe_redirect_valid) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = recipe_redirect_target;
        end
        if (set_rpl_redirect) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = UADDR_MORE_PRIVILEGE;
        end
        if (div_redirect_valid) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = div_redirect_target;
        end
        if (gate_redirect) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = UADDR_CALL_GATE_386;
        end
        // P2i Lab: at 874 during a delivery (event_control.sv, deliv_class_r); 875 is the delay slot
        if (dbl_redirect) begin
            exec_redirect.valid = 1'b1;
            exec_redirect.target = UADDR_DOUBLE_FAULT;
        end
    end

    // Recipe rejection may be registered after its speculative overlay word
    // has executed. It owns no architectural micro-op in that cycle, so let
    // it redirect the ROM while uc_exec remains suppressed. This keeps the
    // VIPT/TLB result out of the same-cycle ROM-address cone.
    if (recipe_redirect_valid && !uc_exec) begin
        exec_redirect.valid = 1'b1;
        exec_redirect.target = recipe_redirect_target;
    end
end

always_comb begin
    uaddr_next = uaddr;
    if (seq_advance)
        uaddr_next = uaddr + 12'd1;
    if (exec_redirect.valid)
        uaddr_next = exec_redirect.target;
    // An instruction issuing from port B continues at its next word.
    if (pb_slot)
        uaddr_next = pb_entry_r + 12'd1;
    if (fault_redirect.valid)
        uaddr_next = fault_redirect.target;
    if (boundary_redirect.valid)
        uaddr_next = boundary_redirect.target;
    if (!reset_n)
        uaddr_next = 12'h000;
end

// P2i Lab (seqtgt, timing only, 2026-12-17): THE NEXT MICROCODE ADDRESS, the stall last. uaddr_next above (kept as the checks'
// reference) asks first whether the word runs, the latest signal, then walks through every redirect. Here the target is chosen
// as if the word ran (rt_tgt, the same priorities) and so is whether there is one (rt_any). The ROM's address register loads only
// when the ROM moves (rom_addr_ce): the word runs then unless the x87's direct port or INVLPG holds it (rom_stall), so the stall
// itself does not enter the address. The sequencer's own register (uaddr) has no enable: the stall picks, in its last gate,
// between the address if the word runs and the one if it waits. Check "P2I SEQTGT" (simulation): uaddr_next.
// +p2i_seqtgt_break=N (simulation only, broken versions for it): 1, a protection redirect is not seen; 2, a fault's slot is not
// stepped over; 3, a relative jump goes one word too far.
logic [1:0] seqtgt_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_seqtgt_break=%d", seqtgt_break_sim)) seqtgt_break_sim = 2'd0;
// synthesis translate_on
wire rt_rel  = rj_a && !rj_stop;                                                                                 // (dbglast)
wire rt_lj   = ((uc_aluop == ALUJMP_LJMP86) && vm) || ((uc_aluop == ALUJMP_LJMPP) && pe && !vm) ||
               ((uc_aluop == ALUJMP_LJMPNP) && pe && cpl_nonzero) || (uc_aluop == ALUJMP_LCALL) ||
               ((uc_aluop == ALUJMP_LJUMP) && !prot_redirect_prev);
wire rt_ret  = (uc_aluop == ALUJMP_RETURN);
wire rt_prot = rr_prot && (seqtgt_break_sim != 2'd1);
// the word's own targets, then the units'
`Z486_KEEP_NODE wire [11:0] rt_own = (rt_ret || ldf_w_ret) ? return_target :
                                     rt_lj    ? uc_ljump_target :
                                     fmv_exit ? ((conditions.count_nonzero && conditions.no_int_ndb) ? UADDR_REP_MOVS_LOOP : UADDR_REP_MOVS_END) :   // (dbglast)
                                     scd_word ? (scd_go ? UADDR_SCD_LOOP : UADDR_SCD_END) :
                                     fst_word ? (fst_go ? UADDR_FST_LOOP : UADDR_REP_STOS_END) :                          // (fst)
                                     fmv_loop ? UADDR_FMV_LOOP :
                                     fmv_enter ? UADDR_FMV : scd_enter ? UADDR_SCD : fst_enter ? UADDR_FST :
                                     uc_addr + 12'd1 + {{6{uc_alu_src[5]}}, uc_alu_src} + {11'd0, seqtgt_break_sim == 2'd3};
// P2i Lab (divlast, timing only, 2026-12-23): A DIVIDE'S OVERFLOW LAST. It is a compare of 32 bits, and went on through five gates to the ROM's address
// as one of the word's redirects: the slowest path of a compile. It now joins in the last gate (dv_sel): everything that goes before it (a double
// fault, a call gate, a late fallback) or holds the word comes from registers or early, and its target stands in rt_tpt where no instruction issues.
// Checks "P2I SEQTGT", as before. +p2i_divlast_break=N (simulation only, broken versions for it): 1, the overflow is not seen; 2, its target stands
// there although an instruction issues.
logic [1:0] divlast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_divlast_break=%d", divlast_break_sim)) divlast_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire        dv_ok  = uc_exec_ns && !rr_dbl && !rr_gate && !rr_fallback && (divlast_break_sim != 2'd1);
`Z486_KEEP_NODE wire        dv_k   = rr_div && dv_ok;                                                            // the ROM's address: the overflow's target, unless its stall holds the word (pblast)
// synthesis translate_off
wire                        dv_sel = dv_k && !rom_stall;                                                         // (the former gate, for the check below)
// synthesis translate_on
`Z486_KEEP_NODE wire        dv_ux  = rr_div && !rr_dbl && !rr_gate && !rr_fallback && uc_exec_ns;                 // the sequencer's register, if the word runs
`Z486_KEEP_NODE wire        rt_hi  = rr_dbl || rr_gate || set_rpl_redirect;
`Z486_KEEP_NODE wire [11:0] rt_hit = rr_dbl ? UADDR_DOUBLE_FAULT : rr_gate ? UADDR_CALL_GATE_386 : UADDR_MORE_PRIVILEGE;
`Z486_KEEP_NODE wire [11:0] rt_tgt = rr_fallback ? recipe_redirect_target : rt_hi ? rt_hit : rr_recipe ? recipe_redirect_target :
                                     rt_prot ? (ldf_ret ? return_target : prot_redirect_target) : rt_own;
`Z486_KEEP_NODE wire        rt_oth = rt_lj || rt_ret || ldf_w_ret || fmv_exit || scd_word || fst_word || fmv_loop || rt_hi || rr_recipe || rt_prot;           // (dbglast)
wire                        rt_any = rt_rel || rt_oth;
wire        rt_step = !halted && !repeat_active;
wire [11:0] rt_inc  = uaddr + 12'd1;
wire        rt_slot = fault_slot && (seqtgt_break_sim != 2'd2);
// what stands above the word: a boundary, a fault, the instruction issuing from port B
// P2i Lab (bndlast, timing only, both cores, 2026-12-24): THE STALL LAST AT A BOUNDARY TOO. An interrupt, a trap or a breakpoint is taken at the end of
// an instruction if nothing stalls. The stall (for the x87's, seven gates behind its bus) went through that decision, then through both gates of the
// address that stands above the word: up to 180 paths of a compile, and all of them for the ROM's address, which most stalls do not even let load. The
// boundary comes now as if nothing stalled (boundary_nost), and the three targets above the word stand side by side (tb_bnd, tb_iss, tb_oth).
// For the ROM's address the one stall that matters (rom_stall: the ROM moves although the word waits) joins in the gate before the last,
// for the sequencer's own register the stall in the last one. Checks "P2I SEQTGT", as before, and "P2I BNDLAST". +p2i_bndlast_break=N (simulation
// only, broken versions for them): 1, the boundary does not ask for the ROM's stall; 2, the sequencer's register takes it although the word waits;
// 3, a fault goes before it; 4, a word that the x87 holds goes on in the ROM.
logic [2:0] bndlast_break_sim = 3'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_bndlast_break=%d", bndlast_break_sim)) bndlast_break_sim = 3'd0;
// synthesis translate_on
wire                        tb_flt = fault_redirect.valid;
wire                        tb_pb  = pb_slot || (divlast_break_sim == 2'd2);
`Z486_KEEP_NODE wire        tb_v   = boundary_nost.valid && !((bndlast_break_sim == 3'd3) && tb_flt);
`Z486_KEEP_NODE wire [11:0] tb_bnd = !reset_n ? 12'h000 : boundary_nost.target;
`Z486_KEEP_NODE wire [11:0] tb_iss = !reset_n ? 12'h000 : tb_flt ? fault_redirect.target : pb_entry_r + 12'd1;
`Z486_KEEP_NODE wire [11:0] tb_oth = !reset_n ? 12'h000 : tb_flt ? fault_redirect.target : div_redirect_target;                      // (divlast)
wire                        tb_hld = rom_stall && (bndlast_break_sim != 3'd1);
// P2i Lab (pblast, timing only, both cores, 2026-12-25): PORT B'S WORD AND THE ROM'S STALL ONE GATE IN FRONT OF ITS ADDRESS. Whether the next instruction's first word takes the ROM's place
// (pb_slot: it waits for the loads in front, for the registers of its address, for the x87) went through both choices of the target above the word, then across to the ROM's address, 24 gates
// and 230 address registers: -5.02 ns at 110 MHz. Four targets stand ready now: beside port B's word (rt_ab), above the word without it (rt_ao), where the word itself goes (rt_tgt), the next
// word or the same (rt_rl; a late fallback's target too). The address is one choice of the four, and its two selects (rs_1, rs_0) take what comes last themselves: port B's word, the stall that
// the ROM does not wait for (rom_stall), a data breakpoint's answer (rj_stop); a divide's overflow stands in one gate in front of them (dv_k), as before. The same address in every clock: checks
// "P2I PBLAST" (the former gates) and "P2I SEQTGT". +p2i_pblast_break=N (simulation only, broken versions for them): 1, a boundary does not go before port B's word; 2, a fault without it is not seen.
logic [1:0] pblast_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pblast_break=%d", pblast_break_sim)) pblast_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire [11:0] rt_ab  = (tb_v && !tb_hld && (pblast_break_sim != 2'd1)) ? tb_bnd : tb_iss;
`Z486_KEEP_NODE wire [11:0] rt_ao  = (tb_v && !tb_hld) ? tb_bnd : (divlast_break_sim == 2'd2) ? tb_iss : tb_oth;
// the ROM's address
wire                        rs_hld = rom_stall && (bndlast_break_sim != 3'd4);
`Z486_KEEP_NODE wire        rk_a   = reset_n && !tb_flt && !tb_v && uc_exec_ns && rt_oth;                        // (pblast) nothing above the word: it goes elsewhere,
`Z486_KEEP_NODE wire        rk_b   = reset_n && !tb_flt && !tb_v && uc_exec_ns && rj_a;                          //   or does if no breakpoint takes its jump away (dbglast)
`Z486_KEEP_NODE wire        rt_ag  = (uc_exec_ns || rt_slot || load_wb_retire) && rt_step;                       // (bndlast) one word on
`Z486_KEEP_NODE wire        rt_as  = load_wb_retire && rt_step;                                                  //   although the ROM's stall holds the word
`Z486_KEEP_NODE wire        rt_go  = rs_hld ? rt_as : rt_ag;
`Z486_KEEP_NODE wire [11:0] rt_rl  = rr_fallback ? recipe_redirect_target : rt_go ? rt_inc : uaddr;
`Z486_KEEP_NODE wire        rs_1   = pb_slot || !reset_n || (tb_flt && (pblast_break_sim != 2'd2)) || (tb_v && !tb_hld) || (dv_k && !rom_stall);       // (pblast) something above the word
`Z486_KEEP_NODE wire        rs_0   = pb_slot || (!rs_hld && !(dv_k && !rom_stall) && (rk_a || (rk_b && !rj_stop)));                                    //   port B's word, or the word's jump
`Z486_KEEP_NODE wire [11:0] rom_addr   = rs_1 ? (rs_0 ? rt_ab : rt_ao) : (rs_0 ? rt_tgt : rt_rl);                // (divlast, pblast)
`Z486_KEEP_NODE wire [11:0] rom_addr_h = rs_1 ? (rs_0 ? rt_ab : rt_ao) : (rs_0 ? rt_tgt : rt_rl);                // (romhalf) for the word's bits 39:18
// synthesis translate_off
wire        p2i_pbl_rj  = (uc_exec_ns && !rs_hld && (rt_oth || (rj_a && !rj_stop))) || rr_fallback;              // (pblast) the former gates
wire [11:0] p2i_pbl_tpt = (tb_v && !tb_hld) ? tb_bnd : tb_pb ? tb_iss : tb_oth;
wire [11:0] p2i_pbl_old = (!reset_n || (tb_v && !tb_hld) || tb_flt || pb_slot || dv_sel) ? p2i_pbl_tpt : p2i_pbl_rj ? rt_tgt : (rs_hld ? rt_as : rt_ag) ? rt_inc : uaddr;
longint     p2i_pbl_n [0:5] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ((rom_addr !== p2i_pbl_old) || (rom_addr_h !== p2i_pbl_old))
        $fatal(1, "P2I PBLAST MISMATCH: the ROM's address %03x %03x, before %03x (port B's word %b, boundary %b, fault %b, overflow %b, jump %b, stall %b)", rom_addr, rom_addr_h, p2i_pbl_old,
               pb_slot, tb_v && !tb_hld, tb_flt, dv_sel, p2i_pbl_rj, rom_stall);
    if (pb_slot && tb_v && !tb_hld)  p2i_pbl_n[0] <= p2i_pbl_n[0] + 1;
    if (pb_slot && tb_flt)           p2i_pbl_n[1] <= p2i_pbl_n[1] + 1;
    if (!pb_slot && tb_flt)          p2i_pbl_n[2] <= p2i_pbl_n[2] + 1;
    if (!pb_slot && dv_sel)          p2i_pbl_n[3] <= p2i_pbl_n[3] + 1;
    if (!rs_1 && rom_stall && (rk_a || rk_b)) p2i_pbl_n[4] <= p2i_pbl_n[4] + 1;
    if (!rs_1 && rr_fallback)        p2i_pbl_n[5] <= p2i_pbl_n[5] + 1;
end
final $display("[microsequencer] pblast coverage: a boundary beside port B's word %0d, a fault beside it %0d, without it %0d, a divide's overflow %0d, a jump that the ROM's stall holds %0d, a late fallback %0d",
               p2i_pbl_n[0], p2i_pbl_n[1], p2i_pbl_n[2], p2i_pbl_n[3], p2i_pbl_n[4], p2i_pbl_n[5]);
// synthesis translate_on
// the sequencer's register: if the word runs (or a fault's slot is stepped over), and if it waits
// synthesis translate_off
always @(posedge clk) if (reset_n && uc_exec && fst_enter && rt_rel && (uc_addr != 12'h268))                     // P2i Lab (fst)
    $fatal(1, "P2I FST MISMATCH: the jump of word %03x taken for REP STOS's", uc_addr);
// synthesis translate_on
`Z486_KEEP_NODE wire        rt_uj  = (uc_exec_ns && (rt_oth || (rj_a && !rj_stop))) || rr_fallback;
`Z486_KEEP_NODE wire [11:0] rt_us  = rt_step ? rt_inc : uaddr;
`Z486_KEEP_NODE wire [11:0] rt_ux  = dv_ux ? div_redirect_target : rt_uj ? rt_tgt : rt_us;                       // (divlast)
`Z486_KEEP_NODE wire [11:0] rt_uw  = rr_fallback ? recipe_redirect_target : (load_wb_retire && rt_step) ? rt_inc : uaddr;
`Z486_KEEP_NODE wire        rt_run = uc_exec_ns || rt_slot;
wire                        rt_hrd = !reset_n || tb_flt;                                                         // (bndlast)
wire [11:0]                 rt_abv = tb_pb ? tb_iss : tb_oth;
`Z486_KEEP_NODE wire [11:0] ud_st  = (rt_hrd || pb_slot) ? rt_abv : rt_uw;                                       //   if the word waits
`Z486_KEEP_NODE wire [11:0] ud_go  = tb_v ? tb_bnd : (rt_hrd || pb_slot) ? rt_abv : rt_run ? rt_ux : rt_uw;      //   if nothing stalls
wire [11:0] uaddr_d  = (stall && (bndlast_break_sim != 3'd2)) ? ud_st : ud_go;
// synthesis translate_off
longint p2i_rt_n[3];
longint p2i_rt_db = 0;
longint p2i_bl_n[3] = '{default: 0};
final if (p2i_bl_n[0] != 0) $display("[microsequencer] bndlast coverage: boundaries that a stall holds %0d, with the ROM moving %0d, beside a fault %0d", p2i_bl_n[0],
                                     p2i_bl_n[1], p2i_bl_n[2]);
final if (p2i_rt_db != 0) $display("[microsequencer] dbglast coverage: jumps of a string that a data breakpoint takes away %0d", p2i_rt_db);
initial for (int k = 0; k < 3; k++) p2i_rt_n[k] = 0;
always @(posedge clk) if (reset_n) begin
    if (uaddr_d !== uaddr_next)
        $fatal(1, "P2I SEQTGT MISMATCH: next %03x, before %03x (word %03x runs %b %b, redirect %b step %b)", uaddr_d, uaddr_next, uc_addr,
               uc_exec, uc_exec_ns, exec_redirect.valid, seq_advance);
    if (rom_addr_ce && (rom_addr !== uaddr_next))
        $fatal(1, "P2I SEQTGT MISMATCH: the ROM's address %03x, before %03x (word %03x runs %b %b, held %b, redirect %b step %b)", rom_addr,
               uaddr_next, uc_addr, uc_exec, uc_exec_ns, rom_stall, exec_redirect.valid, seq_advance);
    if ((boundary_redirect.valid !== (boundary_nost.valid && !stall)) || (boundary_redirect.valid && (boundary_redirect.target !== boundary_nost.target)))
        $fatal(1, "P2I BNDLAST MISMATCH: the boundary %b to %03x, as if nothing stalled %b to %03x (stall %b)", boundary_redirect.valid,
               boundary_redirect.target, boundary_nost.valid, boundary_nost.target, stall);
    if (rom_addr_ce && (rom_stall !== stall))
        $fatal(1, "P2I BNDLAST MISMATCH: the ROM moves, its stall %b, the word's %b (word %03x)", rom_stall, stall, uc_addr);
    if (boundary_nost.valid && stall) p2i_bl_n[0] <= p2i_bl_n[0] + 1;
    if (boundary_nost.valid && rom_addr_ce && rom_stall) p2i_bl_n[1] <= p2i_bl_n[1] + 1;
    if (boundary_nost.valid && fault_redirect.valid) p2i_bl_n[2] <= p2i_bl_n[2] + 1;
    if (uc_exec_ns && stall && rt_any) p2i_rt_n[0] <= p2i_rt_n[0] + 1;
    if (rom_addr_ce && rom_stall && rt_any) p2i_rt_n[1] <= p2i_rt_n[1] + 1;
    if (uc_exec && ({normal_jump_ns, pref_suppress_ns} !== {normal_jump_taken, pref_suppress_taken}))
        $fatal(1, "P2I SEQTGT MISMATCH: the word %03x jumps %b, before %b (PREF %b %b)", uc_addr, normal_jump_ns, normal_jump_taken,
               pref_suppress_ns, pref_suppress_taken);
    if (rr_fallback) p2i_rt_n[2] <= p2i_rt_n[2] + 1;
    if (uc_exec_ns && fmv_exit && conditions.dbg_now)
        $fatal(1, "P2I DBGLAST MISMATCH: a data breakpoint is met in the short loop of REP MOVS (word %03x)", uc_addr);
    if (uc_exec && rj_a && rj_stop) p2i_rt_db <= p2i_rt_db + 1;
end
final $display("[microsequencer] seqtgt coverage: jumps that wait %0d, with the ROM moving %0d, late fallbacks %0d", p2i_rt_n[0], p2i_rt_n[1],
               p2i_rt_n[2]);
// synthesis translate_on
wire [50:0] rom_q;
wire [50:0] rom_q_early;
wire [2:0]  rom_kind_early;
wire [2:0]  rom_kind_b;

// Port B tracks the skeleton: its address register loads with the skeleton,
// so the word is resident while the instruction waits in D2. An issue from
// port B (US5293592 latches 35: the decoder supplies the first line) needs
// no port-A launch; port A continues at the following word. Every issue
// takes port B's word (pb_slot).
always_ff @(posedge clk) begin
    if (!reset_n || pb_kill)
        pb_valid_r <= 1'b0;
    else if (q_flush)
        pb_valid_r <= pb_dtc;                 // (P2i Lab, dtc: 0 in the other cores)
    else if (pb_load)
        pb_valid_r <= 1'b1;
    else if (i_issue)
        pb_valid_r <= 1'b0;
    if (pb_ce)
        pb_entry_r <= pb_load_entry;
end
assign pb_valid = pb_valid_r;
assign issue_entry = pb_entry_r;

ucode_rom microcode_rom_inst (
    // Clock
    .clk(clk),
    // Port A (EX): the sequencer's address; its word feeds the output register
    .addr_ce(rom_addr_ce),
    .addr(rom_addr),
    .addr_h(rom_addr_h),                                 // P2i Lab (romhalf)
    .q_kind_early(rom_kind_early),
    // Port B (D2): the D2 skeleton's first word, read when the skeleton loads
    .addr_b_ce(pb_ce),
    .addr_b(pb_load_entry),
    .addr_bh(pb_load_entry_h),                           // P2i Lab (romhalf)
    .q_kind_b(rom_kind_b),
    // Output register: loads port A's word, or port B's at issue (q_sel_b), with predecode
    .q_ce(rom_q_ce),
    .q_sel_b(pb_slot),
    .q_early(rom_q_early),
    .q_early_a(uc_next_a),
    .q_early_b(uc_next_b),
    .q(rom_q),
    .q_shift_source(uc_source_shift),
    .q_shift_source_class(uc_shift_source_class),
    .q_shift_src_oh(uc_shift_src_oh),
    .q_shift2_source(uc_shift2_source),
    .q_is_shift2(uc_is_shift2),
    .q_shift_captured(uc_shift_captured),
    .q_shift_pre(uc_shift_pre),
    .q_shift_uc_carry(uc_shift_uc_carry),
    .q_shift_alu_src(uc_alu_src_shift),
    .q_shift_alu_oh(uc_shift_alu_oh),
    .q_shift_aluop(uc_aluop_shift),
    .q_shift_sigma_sel(uc_shift_sigma_sel),
    .q_alu_op_sel(uc_alu_op_sel),
    .q_dly_source(uc_dly_source),
    .q_mem_ctrl(uc_mem_ctrl),
    .q_ind_ctrl(uc_ind_ctrl),
    .q_seg_pre(uc_seg_pre),
    .q_seg_wc(uc_seg_wc),
    .q_em_pre(uc_em_pre),
    .q_xd_pre(uc_xd_pre),
    .q_wr_cr0(uc_wr_cr0),
    .q_alu_src_pre(uc_alu_src_pre),
    .q_src_pre(uc_src_pre),
    .irf_ix(irf_ix),
    .q_src_ix(uc_src_ix),
    .q_src_tree(uc_src_tree),
    .q_alu_ix(uc_alu_ix),                    // P2i Lab (alucpy)
    .q_alu_tree(uc_alu_tree),
    .q_wr_sel(uc_wr_sel),
    .q_wdst(uc_wdst),                        // P2i Lab (segwt, gpdst)
    .q_xw(uc_xw),                            // P2i Lab (xwpre)
    .q_eip_w(uc_eip_w),                      // P2i Lab (eipword)
    .q_ivs(uc_ivs),                          // P2i Lab (ivsrc)
    .q_fpu_f8(uc_fpu_f8)
);

assign uc = rom_q;
assign uc_next = rom_q_early;
assign d2_kind = rom_kind_b;

// synthesis translate_off
// P2i Lab: check of fe5-seqadv (event_control.sv: seq_advance without its i_issue term),
// "P2I SEQADV MISMATCH". The uaddr_next chain above, copied here only, is evaluated with the
// sequential step forced on and forced off. Every cycle the copy taken with the real step must
// be uaddr_next; every issue must have pb_slot (the premise); in an issue cycle both copies must
// be uaddr_next (an issue cycle never uses the sequential step, so the old step, which could be
// 1 there, gives the same ROM address). Outside an issue cycle event_control.sv checks that the
// step is the old one. All of it reads the current state only (no registered copy). The copy
// with the real step is chosen by an "if", as the chain above takes the step: a 4-state
// simulator (XSim) sees seq_advance = X at the first edge after reset (fault_suppress_delay_slot
// has no reset), where both take the "off" branch.
logic [11:0] p2i_seqadv_on;          // uaddr_next with the sequential step forced on
logic [11:0] p2i_seqadv_off;         // uaddr_next with the sequential step forced off
logic [11:0] p2i_seqadv_cur;         // uaddr_next with the real step (the copy of the chain)
always_comb begin
    p2i_seqadv_on  = uaddr + 12'd1;
    p2i_seqadv_off = uaddr;
    if (exec_redirect.valid) begin
        p2i_seqadv_on  = exec_redirect.target;
        p2i_seqadv_off = exec_redirect.target;
    end
    if (pb_slot) begin
        p2i_seqadv_on  = pb_entry_r + 12'd1;
        p2i_seqadv_off = pb_entry_r + 12'd1;
    end
    if (fault_redirect.valid) begin
        p2i_seqadv_on  = fault_redirect.target;
        p2i_seqadv_off = fault_redirect.target;
    end
    if (boundary_redirect.valid) begin
        p2i_seqadv_on  = boundary_redirect.target;
        p2i_seqadv_off = boundary_redirect.target;
    end
    if (!reset_n) begin
        p2i_seqadv_on  = 12'h000;
        p2i_seqadv_off = 12'h000;
    end
    p2i_seqadv_cur = p2i_seqadv_off;
    if (seq_advance)
        p2i_seqadv_cur = p2i_seqadv_on;
end
always @(posedge clk)
    if (reset_n) begin
        if (uaddr_next !== p2i_seqadv_cur)
            $fatal(1, "P2I SEQADV MISMATCH: uaddr_next %03x, copy %03x (step %b on %03x off %03x pb_slot %b issue %b uc_addr %03x)",
                   uaddr_next, p2i_seqadv_cur, seq_advance,
                   p2i_seqadv_on, p2i_seqadv_off, pb_slot, i_issue, uc_addr);
        if (i_issue && !pb_slot)
            $fatal(1, "P2I SEQADV MISMATCH: an issue cycle without pb_slot (pb_valid %b i_rni_delay %b macro_active %b uc_addr %03x)",
                   pb_valid_r, i_rni_delay, macro_active, uc_addr);
        if (i_issue && ((p2i_seqadv_on !== uaddr_next) || (p2i_seqadv_off !== uaddr_next)))
            $fatal(1, "P2I SEQADV MISMATCH: an issue cycle uses the sequential step: uaddr_next %03x, step on %03x, off %03x (pb_slot %b uc_addr %03x)",
                   uaddr_next, p2i_seqadv_on, p2i_seqadv_off, pb_slot, uc_addr);
    end
// synthesis translate_on

// synthesis translate_off
always @(posedge clk)
    if (reset_n && i_issue && !pb_slot)
        $fatal(1, "an issue without port B's first word");
// synthesis translate_on

// P2i Lab (rnislot, both cores, 2026-12-16): the RNI of the word in the delay slot does not act: the
// instruction has ended. The last word of a direct x87 load is its own delay slot when the load waited
// for its operand (the ROM moves during that wait, so port A holds the same word behind it): its second
// RNI made a second delay slot. With nothing to issue that was an idle cycle like another. Behind a
// trap taken in the first one it ended the trap's delivery: the sequencer stopped for ever on any x87
// load from the L1 run with TF set (the check p2i_x87tf). An external interrupt, still pending, was
// taken a second time in the second slot, a cycle later. +p2i_rnislot_off (simulation): as before.
logic rnislot_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rnislot_off")) rnislot_off_sim = 1'b1;
// synthesis translate_on
wire  rni_in_slot = i_rni_delay && !rnislot_off_sim;

logic selw_off_sim = 1'b0;             // P2i Lab (selw, z486.sv)
// synthesis translate_off
initial if ($test$plusargs("p2i_selw_off")) selw_off_sim = 1'b1;
// synthesis translate_on

// P2i Lab (x80, z486.sv): so does the last word of the short m80 store (D43), behind two double words
logic x80w_break_sim = 1'b0;           // +p2i_x80w_break (simulation only, a broken version): it is written as a double word
// synthesis translate_off
initial if ($test$plusargs("p2i_x80w_break")) x80w_break_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire  ucfw_st10 = (uc_addr_mem == UADDR_X87_ST10 + 12'd3) && !x80w_break_sim;
`else
wire  ucfw_st10 = 1'b0;
`endif

// Sequencer state updates retain the original in-block priority. RNI delay
// cancellation is last so a page fault cannot expose a stale delay slot.
always_ff @(posedge clk) begin
    if (!reset_n) begin
        uaddr <= 12'h000;
        uc_addr_mem <= 12'h000;
        uc_addr <= 12'h000;
        return_sp <= 2'd0;
        i_rni_delay <= 1'b0;
        i_rni_delay_ea_r <= 1'b0;
        jump_taken_prev <= 1'b0;
        pref_suppress_prev <= 1'b0;
        uc_ctl_pref <= 1'b0;
        uc_ctl_pref_opr <= 1'b0;
        uc_force_word <= 1'b0;
    end else begin
        uaddr <= uaddr_d;                                          // (seqtgt)

        if (rom_addr_ce)
            uc_addr_mem <= rom_addr;
        if (rom_q_ce) begin
            uc_addr <= pb_slot ? pb_entry_r : uc_addr_mem;
            // The m80 store tail executes after a dword-stride loop, but its
            // immutable `wr W` word writes only the final two bytes.
            // P2i Lab (selw, z486.sv): so does PUSH of a segment register, whose only word is its first one (09B).
            uc_force_word <= (uc_addr_mem == UADDR_FPU_STORE_TAIL) || (pb_slot && (pb_entry_r == 12'h09B) && !selw_off_sim) || ucfw_st10;
            // P2i Lab: PREF_OPR (CALL / JMP r/m) flushes as PREF does; its own bit selects
            // the restart address CS:OPR_R (z486.sv pf_other_addr).
            uc_ctl_pref <= (rom_q_early[5:0] == BUSOP_PREF) ||
                           (rom_q_early[5:0] == BUSOP_PREF_OPR);
            uc_ctl_pref_opr <= (rom_q_early[5:0] == BUSOP_PREF_OPR);
        end

        if (i_rni_delay && !stall && !page_fault)
            i_rni_delay <= 1'b0;
        if (i_rni_delay_ea_r && !stall && !page_fault)
            i_rni_delay_ea_r <= 1'b0;
        if (((uc_exec && !rni_in_slot) || load_wb_retire) && i_rni && macro_active &&
            (!instr_eip_written || (uc_addr == UADDR_RPTI_RNI)) &&
            !any_fault && !i_issue) begin
            i_rni_delay <= 1'b1;
            i_rni_delay_ea_r <= 1'b1;
        end
        if (page_fault) begin
            i_rni_delay <= 1'b0;
            i_rni_delay_ea_r <= 1'b0;
        end

        if (uc_exec) begin
            jump_taken_prev <= normal_jump_ns;                     // (seqtgt)
            pref_suppress_prev <= pref_suppress_ns;
        end

        if (flow_call) begin
            return_stack[return_sp] <= uaddr + 12'd1;
            return_sp <= return_sp + 2'd1;
        end else if (flow_return || (prot_redirect_valid && ldf_ret) ||
                     (uc_exec && ldf_w_ret)) begin
            return_sp <= return_sp - 2'd1;
        end
        if (gate_redirect) begin
            return_stack[return_sp] <= uc_addr;
            return_sp <= return_sp + 2'd1;
        end
    end
end

function automatic logic reljump_condition(
    input logic [6:0] aluop,
    input seq_condition_t c
);
    case (aluop)
        ALUJMP_JNcond: reljump_condition = c.jncond;
        ALUJMP_JCNTZ: reljump_condition = c.count_zero;
        ALUJMP_JCNTNZ: reljump_condition = c.count_nonzero;
        ALUJMP_JCNZNI: reljump_condition = c.count_nonzero && c.no_interrupt;
        ALUJMP_JCT4N1: reljump_condition = c.count_low_not_one;
        ALUJMP_JCNTN1: reljump_condition = c.count_not_one;
        ALUJMP_JCNT1: reljump_condition = c.count_one;
        ALUJMP_LOOPnE: reljump_condition = c.loopne;
        // P2i Lab: REP SCAS (23E): the old loop's LOOPnE and JNOINT in one word
        ALUJMP_JREPNI: reljump_condition = !c.loopne && c.no_interrupt;
        ALUJMP_JG: reljump_condition = c.greater;
        ALUJMP_JNC: reljump_condition = c.no_carry;
        ALUJMP_JNO: reljump_condition = c.no_overflow;
        ALUJMP_JPEREQ: reljump_condition = c.pereq_inactive;
        ALUJMP_JNFLGB: reljump_condition = c.flags_backup_inactive;
        ALUJMP_JTSSAF: reljump_condition = c.tss_access;
        ALUJMP_JINTSW: reljump_condition = !c.interrupt_hw;
        ALUJMP_JMISC1: reljump_condition = c.misc1;
        ALUJMP_JEXTFT: reljump_condition = c.interrupt_hw;
        ALUJMP_JSTSKL: reljump_condition = !c.misc1 && !c.interrupt_hw && !c.call_sys;                                          // (callext)
        ALUJMP_JNTSKS: reljump_condition = c.task_unsaved;
        ALUJMP_JMISC2: reljump_condition = c.misc2;
        ALUJMP_JNERRC: reljump_condition = c.no_error_code;
        ALUJMP_JNOFLT: reljump_condition = c.no_fault;
        ALUJMP_JREP: reljump_condition = c.rep_fault;
        ALUJMP_JNT: reljump_condition = c.nested_task;
        ALUJMP_JIO_OK: reljump_condition = c.io_ok;
        ALUJMP_JMP: reljump_condition = 1'b1;
        ALUJMP_JNOINT: reljump_condition = c.no_interrupt;
        ALUJMP_JNBUSY: reljump_condition = c.x87_not_busy;
        ALUJMP_JBUSY: reljump_condition = c.x87_error;
        ALUJMP_JSEGOK: reljump_condition = c.segs_ok;            // (far2)
        ALUJMP_J16BIT: reljump_condition = c.task_16bit;
        ALUJMP_JDESCA: reljump_condition = c.desc_accessed;
        default: reljump_condition = 1'b0;
    endcase
endfunction

endmodule
