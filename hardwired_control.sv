//
// Hardwired Control
// Generated one- to three-step recipes that execute common instructions from D2
//
module hardwired_control
    import z486_pkg::*;
(
    input  logic        clk,
    input  logic        reset_n,
    input  dec_entry_t  issue_instr,     // Instruction entering execution
    input  dec_entry_t  exec_instr,      // Instruction currently in execution
    input  ea_dec_t     issue_ea,        // Issuing instruction EA dependencies
    input  logic        decq_empty,
    input  logic        d2_push,
    input  logic [2:0]  d2_kind,
    input  logic        i_issue,
    input  logic        i_first,
    input  logic        uc_active,
    input  logic        uc_exec,
    input  logic        uc_exec_ns,          // P2i Lab (stallast): uc_exec if nothing stalls
    input  logic        uc_slot_ns,          //   the same without a direct load's own hold
    output logic        pb_issue_ns,         //   pb_issue if nothing stalls, faults, jumps or flushes
    output logic        pb_issue_nw,         // P2i Lab (issel, issfold): the same without pb_load_ready and without d2_push
    output logic        branch_redirect_ns,  //   branch_redirect if nothing stalls
    output logic        branch_first,        // P2i Lab (brsel): a branch's first word is in EX
    output logic        branch_redirect_be,  // P2i Lab (flushtwo): the same, for the units behind D2
    output logic        branch_redirect_pf,  // P2i Lab (pqown): the same, for the fetch unit
    output logic        branch_redirect_d2,  // P2i Lab (hubs, z486.sv): for the registers of D2,
    output logic        branch_redirect_dc,  //   for the data cache's address
    input  logic        i_rni,
    input  logic        i_rni_nk,            // P2i Lab (mwnk): the same without the x87's rni_kill
    input  logic        i_rni_delay,
    input  logic        rni_own,             // P2i Lab (rnidk): the executing word's own RNI, without the x87's rni_kill
    input  logic        rmw_fallback_delay,  //   a direct RMW that falls back: the word in execution ends nothing
    input  logic        d2_st,               // P2i Lab (rmw1): D2 holds a read-modify-write that goes as a direct load (data_access.sv)
    output logic        pb_sto_r,            // P2i Lab (rmwh): D2's right to a dead slot holds only if it goes as a direct load
    output logic        rmw2_jok,            //   D2 holds a jump that may go beside the store of a read-modify-write
    input  logic        rmw2_d,              //   the store of a read-modify-write is due or waits
    input  logic        rmw2_probe,          // P2i Lab (rmw2): the first word of a fast read-modify-write is in EX
    input  logic        rmw2_go,             //   its operand is there and its page may be written: the store follows, whole
    input  logic        rmw2_d2ld,           //   D2 holds a direct load (no POP, no RET, not the x87's) of another double word
    input  logic        rmw2_d2no,           //   D2 holds a direct load of any kind, or an instruction that will fault for its length or its place
    input  logic        rmw2_jnear,          //   the target of D2's branch is in the line that the read-modify-write changes, or in the one in front of it
    output logic        rmw2_ok_r,           //   the instruction in D2 may take the clock of the calculation
    output logic        rmw2_rni,            //   that clock, if the store follows
    input  logic        uc_next_rni,
    input  logic        uc_next_rni_a,           // P2i Lab (pbnx): the same for port A's word: the next word when nothing issues
    input  logic [6:0]  uc_aluop,
    input  logic        alu_write_flags,
    input  logic [31:0] flags_live,      // Current-cycle condition flags
    input  logic        exec_condition_true,
    input  logic        exec_condition_be,   // P2i Lab (flushtwo)
    input  logic [1:0]  op_size,
    input  recipe_pending_write_t mem_commit,   // Deferred load GPR write
    input  recipe_pending_write_t shift_commit, // Deferred shift GPR write
    input  logic        q_flush,
    input  logic              bt_v,               // P2i Lab (brt1; z486.sv): D2 holds a branch guessed taken
    input  logic              bt_rdy,             //   its target stands decoded
    input  logic              bt_blk,             //   nothing issues until the front end has started again (for the checks: pb_issue)
    output logic              bt_pokc,            //   the next instruction may issue behind this one, in its slot, if nothing stands in its way (tim25)
    output logic              bt_pokx,            //   it may in any case
    output logic              pb_cf_r,            //   what stood in its way, a clock later
    input  logic        interrupt_entry,
    input  logic        interrupt_pending,
    input  logic        trap_active,
    input  logic        single_step,
    input  logic        any_fault,
    input  logic        any_fault_r,
    input  logic        any_fault_issue,
    input  logic        throttle_hold,
    input  logic        stall,
    input  logic        load_pipe_issue,     // Direct load bypasses its ROM recipe
    input  logic        load_pipe_pop,       //   and it is a POP (writes ESP in its first cycle)
    input  logic        load_pipe_ret,       //   and it is a RET (no fall-through successor)
    input  logic        iss_ns,              // P2i Lab (pbok): i_issue if nothing stalls or faults
    input  logic        d2_direct,           //   D2 holds a direct load that may go (d2_vipt_load), a POP, a RET
    input  logic        d2_pop,
    input  logic        d2_ret,
    input  logic        d2_x87m,             //   an x87 m32 form (dl)
    input  logic        flush_ns,            //   a flush by the executing word or its branch, if nothing stalls
    input  logic        flush_st,            //   a flush that does not ask for the stall
    input  logic        pb_load_ns,          //   pb_load if D2 issues
    input  logic        load_pipe_x87,       // P2i Lab (dl): and it is the operand of an x87 m32 form
    input  logic        issue_dl,            //   D2 holds such a form, which goes as a direct load if it issues
    input  logic        load_wb_retire,      // Registered VIPT hit retires in WB
    input  logic        load_probe_wait,     // D2 direct load is waiting to issue
    input  logic        pb_valid,            // ROM port B holds the skeleton's first word
    input  logic        tf_issue,            // TF of the instruction issuing now (live EFLAGS)
    input  logic        pb_load_ready,       // a load skeleton could issue now (registered terms)
    input  logic        alu_tok_ex,          // P2i Lab (aluslot): a direct ALU load's token is in EX
    input  logic        pb_load,             // the skeleton takes a new instruction this edge
    input  dec_entry_t  pb_next_instr_d,     //   that instruction (D1 handoff)
    input  logic [7:0]  pb_next_modrm,       // P2i Lab (tim23, timing only): the byte behind its opcode, whether that is a ModR/M byte or not
    input  logic [7:0]  pb_next_op,          // P2i Lab (tim24, timing only): its opcode as the queue holds it: 0F for the pair 0F 8x
    input  logic        pb_next_0f,          //   a prefix 0F in front of it (0 for that pair)
    input  ea_dec_t     pb_next_ea,          //   and its EA decode

    output recipe_meta_t issue_recipe,
    output logic        issue_hardwired,
    output logic        x87_direct_candidate,
    input  logic        disabled,           // fast paths off (Dev menu)
    input  logic        x87sl_reg,          // P2i Lab (x87sl): a one-word x87 register overlay (B30) issues, Fast setting
    input  logic        x87sl_mem,          //   a direct m32 load or arithmetic form (9C5) issues, Fast setting
    input  logic        x87_reg_go,         //   the register form in execution is over in this cycle (x87_unit)
    input  logic        x87_mem_go,         //   the m32 form in execution is over in this cycle (x87_unit)
    input  logic        x87_reg_dq,         // P2i Lab (xrr): ...the register form's command goes into x87_control's queue now
    input  logic        x87_reg_iss,        // P2i Lab (rgiss): the register form in D2 gives its command if it issues now
    input  logic        loop_go,          // P2i Lab (loop1): the LOOP / JCXZ in D2 jumps (its count register, z486.sv)
    output logic        pb_issue,         // Issue the skeleton into a dead RNI slot (B1)
    output logic        pb_slot,          // ROM port B supplies the next executing word
    output logic        pb_dead_ok,       // P2i Lab (sgsup): a dead slot that D2's instruction has the right to take
    output logic        recipe_rni,       // Current recipe uStep contains RNI
    output logic        recipe_rni_nk,    // P2i Lab (mwnk): the same without the x87's rni_kill, for a deferred load or shift
    output recipe_state_t recipe_state,  // Latched execution recipe
    output logic        slot_stale,       // Suppress the reclaimed RNI slot
    output logic        fold_active,      // Jcc folded into predecessor delay slot
    output logic        branch_ustep_rni,  // Hardwired branch supplies synthetic RNI
    output logic        branch_ustep_exec, // Execute hardwired branch uStep
    output logic        branch_redirect   // Hardwired branch redirects frontend
);

logic branch_ustep_r;
logic branch_ustep_jcc_r;
logic branch_ustep_go_r;       // P2i Lab (loop1): branch_ustep_r, but not for a LOOP / JCXZ that does not jump
logic jcc_fold_r;
logic jcc_issue_valid_r;

//=============================================================================
// Recipe classification and active execution state
//=============================================================================

// Registered at the D1 handoff from the decode ROMs' recipe ID.
always_comb begin
    issue_recipe = issue_instr.recipe;
    if (d2_st) begin                                                     // P2i Lab (rmw1): as CMP [m],r (035), whose words a direct load never runs
        issue_recipe.hardwired = 1'b1;                                   //   (the other bits are the same already: uses_ea)
        issue_recipe.multi_ustep = 1'b1;
        issue_recipe.writes_flags = 1'b1;
    end
end
assign issue_hardwired = issue_recipe.hardwired && !disabled;
assign x87_direct_candidate =
    issue_recipe.commit_sel == RECIPE_ACTION_X87_DIRECT && !disabled;
wire recipe_active = i_first && recipe_state.hardwired;
assign recipe_rni = recipe_state.hardwired && uc_active && i_rni;
// P2i Lab (mwnk, timing only, both cores, 2026-12-29): A DEFERRED LOAD OR SHIFT WITHOUT THE X87'S VETO. rni_kill voids the end of an x87 overlay's word that falls back; it comes from the x87 unit's state and
// stood in front of every register that asks whether the word in EX leaves a load or a shift behind (the slot registers here, the data unit's). A recipe with such a commit is never an x87 overlay:
// check "P2I MWNK", in every clock. +p2i_mwnk_break (simulation only, a broken version for it): the delay slot counts as an end too.
logic mwnk_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_mwnk_break")) mwnk_break_sim = 1'b1;
// synthesis translate_on
assign recipe_rni_nk = recipe_state.hardwired && uc_active && (i_rni_nk || (mwnk_break_sim && i_rni_delay));
// synthesis translate_off
longint p2i_mwn_k = 0, p2i_mwn_n = 0;
always @(posedge clk) if (reset_n) begin
    if ((recipe_rni_nk !== recipe_rni) && ((recipe_state.commit_sel == RECIPE_COMMIT_MEM) || (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT)))
        $fatal(1, "P2I MWNK MISMATCH: a deferred load or shift (%0d) ends %b, without the x87's veto %b", recipe_state.commit_sel, recipe_rni, recipe_rni_nk);
    if (recipe_rni_nk !== recipe_rni) p2i_mwn_k <= p2i_mwn_k + 1;
    if (recipe_rni && ((recipe_state.commit_sel == RECIPE_COMMIT_MEM) || (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT))) p2i_mwn_n <= p2i_mwn_n + 1;
end
final $display("[hardwired_control] mwnk coverage: ends that the x87 voids %0d, ends of a deferred load or shift %0d", p2i_mwn_k, p2i_mwn_n);
// synthesis translate_on

function automatic logic [2:0] wide_widx(input logic [2:0] sel,
                                         input logic is_byte);
    wide_widx = is_byte ? {1'b0, sel[1:0]} : sel;
endfunction

function automatic logic gpr_overlap(input logic [2:0] a,
                                     input logic a_byte,
                                     input logic [2:0] b,
                                     input logic b_byte);
    if (!a_byte && !b_byte)      gpr_overlap = (a == b);
    else if (a_byte && b_byte)   gpr_overlap = (a[1:0] == b[1:0]);
    else if (a_byte)             gpr_overlap = !b[2] && (a[1:0] == b[1:0]);
    else                         gpr_overlap = !a[2] && (b[1:0] == a[1:0]);
endfunction

function automatic logic ea_conflict(input logic we,
                                     input logic [2:0] widx,
                                     input ea_dec_t ea,
                                     input dec_entry_t entry,
                                     input logic ignore_esp);
    ea_conflict = we &&
        (ea.base_sel[widx] || ea.index_sel[widx] ||
         (entry.stack_op && (widx == 3'd4) && !ignore_esp));
endfunction

function automatic logic hazard_uses(input ea_dec_t ea,
                                     input dec_entry_t entry,
                                     input logic hazard,
                                     input logic [2:0] widx);
    hazard_uses = hazard &&
        (ea.base_sel[widx] || ea.index_sel[widx] ||
         entry.recipe_gpr_read_mask[widx]);
endfunction

//=============================================================================
// Predecessor/successor dependency checks
//=============================================================================

wire pred1_we = (issue_recipe.commit_sel == RECIPE_COMMIT_ALU) ||
                (issue_recipe.commit_sel == RECIPE_COMMIT_ESP) ||
                issue_recipe.writes_srcreg;
wire [2:0] pred1_widx = (issue_recipe.commit_sel == RECIPE_COMMIT_ESP) ? 3'd4 :
    wide_widx(issue_recipe.writes_srcreg ? issue_instr.src_reg_sel
                                      : issue_instr.dst_reg_sel,
               !issue_recipe.writes_srcreg && issue_recipe.op_byte);

wire pred2_we = recipe_state.commit_sel != RECIPE_COMMIT_NONE;
wire [2:0] pred2_widx = (recipe_state.commit_sel == RECIPE_COMMIT_SIGSRC)
    ? exec_instr.src_reg_sel
    : wide_widx(exec_instr.dst_reg_sel, op_size == 2'd0);
wire ea2_conflict = ea_conflict(pred2_we, pred2_widx, issue_ea, issue_instr, 1'b0);

// P2i Lab (hazns, timing only, 2026-12-23): whether the word in EX starts a deferred load or shift asked uc_exec, so the stall stood four
// gates in front of the slot registers (pb_b1_ok_r and its companions, the slowest path of one compile), which are loaded only when nothing
// stalls: the same question as if nothing stalled (uc_exec_ns). Everything that reads mem_set and shift_set ends in those registers
// (pbn_safe, pbn_safe_m, head_issue_safe, the B1m and x87 rules). Check "P2I HAZNS" (without a stall uc_exec and uc_exec_ns are
// one: it guards the definition, no more). +p2i_hazns_break (simulation only, a broken
// version for it): a word that does not run counts too.
logic hazns_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_hazns_break")) hazns_break_sim = 1'b1;
// synthesis translate_on
wire mem_set = recipe_rni_nk && (uc_exec_ns || hazns_break_sim) &&                          // (mwnk)
               (recipe_state.commit_sel == RECIPE_COMMIT_MEM);
wire mem_hazard = mem_set || mem_commit.valid;
wire [2:0] mem_hreg = mem_set ? exec_instr.dst_reg_sel : mem_commit.dst;
wire [1:0] mem_hsize = mem_set ? op_size : mem_commit.size;
wire [2:0] mem_widx = wide_widx(mem_hreg, mem_hsize == 2'd0);
wire mem_confN = hazard_uses(issue_ea, issue_instr, mem_hazard, mem_widx);

// MOVZX/MOVSX use SRCREG as their architectural destination in the original
// microcode, while ordinary MOV uses DSTREG.  Normalize byte aliases as well
// so a direct AH load blocks a successor that consumes EAX as an EA input.
wire issue_load_is_movx = issue_instr.has_0f &&
    ((issue_instr.opcode == 8'hB6) || (issue_instr.opcode == 8'hB7) ||
     (issue_instr.opcode == 8'hBE) || (issue_instr.opcode == 8'hBF));
wire [2:0] issue_load_dst = issue_load_is_movx
                          ? issue_instr.src_reg_sel
                          : issue_instr.dst_reg_sel;
wire [2:0] issue_load_widx = wide_widx(issue_load_dst,
                                      !issue_load_is_movx &&
                                      (issue_instr.operand_size == 2'd0));

wire shift_set = recipe_rni_nk && (uc_exec_ns || hazns_break_sim) && (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT);   // (hazns, mwnk)
// synthesis translate_off
longint p2i_hzn_n = 0;
always @(posedge clk) if (reset_n) begin
    if (!stall && ((mem_set !== (recipe_rni && uc_exec && (recipe_state.commit_sel == RECIPE_COMMIT_MEM))) ||
                   (shift_set !== (recipe_rni && uc_exec && (recipe_state.commit_sel == RECIPE_COMMIT_SHIFT)))))
        $fatal(1, "P2I HAZNS MISMATCH: a deferred load %b, shift %b, the word runs %b", mem_set, shift_set, uc_exec);
    if (stall && (mem_set || shift_set)) p2i_hzn_n <= p2i_hzn_n + 1;
end
final $display("[hardwired_control] hazns coverage: stalled clocks with a deferred load or shift in EX %0d", p2i_hzn_n);
// synthesis translate_on
wire shift_hazard = shift_set || shift_commit.valid;
wire [2:0] shift_hreg = shift_set ? exec_instr.dst_reg_sel : shift_commit.dst;
wire [1:0] shift_hsize = shift_set ? op_size : shift_commit.size;
wire [2:0] shift_widx = wide_widx(shift_hreg, shift_hsize == 2'd0);
// A shift captured on this edge is not architectural until the following WB
// edge, so its dependent D2 head must wait.  An already-pending shift commits
// on the current issue edge; the new instruction reads its operands one cycle
// later and therefore needs no additional register dependency bubble.  D2 EA
// reads already have the pending-shift bypass in the Data Unit.
wire shift_confN = hazard_uses(
    issue_ea, issue_instr, shift_set,
    wide_widx(exec_instr.dst_reg_sel, op_size == 2'd0));

wire loaduse_conflict =
    (issue_recipe.reads_dst && gpr_overlap(exec_instr.dst_reg_sel,
        op_size == 2'd0, issue_instr.dst_reg_sel, issue_recipe.op_byte)) ||
    (issue_recipe.reads_src && gpr_overlap(exec_instr.dst_reg_sel,
        op_size == 2'd0, issue_instr.src_reg_sel, issue_recipe.op_byte)) ||
    (issue_recipe.reads_ecx && gpr_overlap(exec_instr.dst_reg_sel,
        op_size == 2'd0, 3'd1, 1'b0));
// P2i Lab (oprsh, the Fast core, 2026-12-20): a load that goes through its routine (one that the direct loads cannot take) leaves its
// data in OPR_R, and the next instruction, issued in the routine's last word, read them from there. For a shift that was one of the
// longest ways of the core: OPR_R, the byte's place, the register's halves, the packing, the barrel, SIGMA. Such a shift now
// waits for the delay slot, one clock later, and finds its register written: four of the shifter's inputs lose a gate each. Direct
// loads, nearly all of them, have their own way. Check "P2I SHVW" (data_unit.sv): a shift reads what the former selection gave.
// +p2i_oprsh_break (simulation only, a broken version for it): the shift takes the slot.
`ifdef P2I_CORE_FAST
logic oprsh_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_oprsh_break")) oprsh_break_sim = 1'b1;
// synthesis translate_on
wire oprsh_wait = (recipe_state.commit_sel == RECIPE_COMMIT_MEM) && (issue_recipe.commit_sel == RECIPE_COMMIT_SHIFT) && loaduse_conflict &&
                  !oprsh_break_sim;
`else
wire oprsh_wait = 1'b0;
`endif
wire head_issue_safe = !decq_empty && d2_push && issue_recipe.hardwired && !oprsh_wait &&
    (!issue_recipe.reads_flags || !recipe_state.writes_flags || issue_recipe.jcc) &&
    (!issue_recipe.uses_ea || !ea2_conflict) &&
    // Loads forward their deferred OPR_R value to all GPR data readers.  EA
    // base/index dependencies remain covered by ea2_conflict and therefore
    // retain the i486 one-cycle pointer-load interlock.
    !((recipe_state.commit_sel == RECIPE_COMMIT_SHIFT) &&
      loaduse_conflict) && !mem_confN && !shift_confN;

//=============================================================================
// Jcc folding and hardwired successor issue
//=============================================================================

`ifdef P2I_CORE_FAST
// P2i Lab (fmul, the Fast core, 2026-12-05): the fast IMUL r,r/m(,imm) routines (0F AF, 69, 6B)
// set CF / OF in their RNI delay slot (USTEP_IMUL_FLAGS, outside alu_write_flags' list), the
// cycle in which the successor issues: a Jcc issued there neither folds nor takes its branch
// uStep or B1 slot on the old flags; it is evaluated when it executes, after EFLAGS has them
// (as behind SHIFT2 and SEZF). +p2i_fmul_race (simulation, a broken version for the check):
// no such term.
logic fmul_race_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_fmul_race")) fmul_race_sim = 1'b1;
// synthesis translate_on
// P2i Lab (shj, the Fast core, 2026-12-20): a Jcc that issues in the word of a shift (SHIFT2) ran its microcode: 3 clocks, 5 when it
// jumps, against 1 and 2 behind an ADD. The shift's flags come one clock behind that word (sh_flags_commit), in the very clock of
// the branch's own step, whose condition already takes them (branch_condition_true, data_unit.sv: the microcode's jump used it in
// that clock). In Quake 12000 of 160000 conditional jumps stand there (SHR / SAR, then JZ or JNC).
// +p2i_shj_off (simulation): as before; +p2i_shj_break=1 (simulation, a broken version for the checks): the flags before the shift
// decide, at the issue.
logic shj_off_sim = 1'b0;
logic shj_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_shj_off")) shj_off_sim = 1'b1;
initial if ($test$plusargs("p2i_shj_break=1")) shj_break_sim = 1'b1;
// synthesis translate_on
wire jcc_shift  = uc_exec && (uc_aluop == ALUJMP_SHIFT2);
wire jcc_unsafe = (jcc_shift && shj_off_sim) ||
                  (uc_exec && ((uc_aluop == ALUJMP_SEZF) ||
                               ((uc_aluop == ALUJMP_USTEP_IMUL_FLAGS) && !fmul_race_sim)));
// synthesis translate_off
longint p2i_shj_n = 0, p2i_shj_t = 0;
logic   p2i_shj_r = 1'b0;
always @(posedge clk) if (reset_n) begin
    p2i_shj_r <= i_issue && issue_hardwired && issue_recipe.jcc && !issue_instr.loop1 && jcc_shift && !jcc_unsafe;
    if (p2i_shj_r) p2i_shj_n <= p2i_shj_n + 1;
    if (p2i_shj_r && branch_redirect) p2i_shj_t <= p2i_shj_t + 1;
end
final $display("[hardwired] shj coverage: conditional jumps in a shift's word %0d, jumps taken in the first clock of their step %0d", p2i_shj_n, p2i_shj_t);
// synthesis translate_on
`else
wire jcc_unsafe = uc_exec && ((uc_aluop == ALUJMP_SHIFT2) ||
                              (uc_aluop == ALUJMP_SEZF));
`endif
// P2i Lab (loop1): a broken version for the checks: +p2i_loop1_break=2 (a LOOP always jumps)
logic [3:0] loop1_break_sim = 4'd0;
logic       loop2_break_sim = 1'b0;            // (loop2, decoder.sv)
// synthesis translate_off
initial if (!$value$plusargs("p2i_loop1_break=%d", loop1_break_sim)) loop1_break_sim = 4'd0;
initial if ($test$plusargs("p2i_loop2_break")) loop2_break_sim = 1'b1;
// synthesis translate_on
wire fold_old = i_issue && issue_hardwired && issue_recipe.jcc &&
                !issue_instr.loop1 &&                  // (P2i Lab, loop1: no flag)
                !(alu_write_flags || jcc_unsafe) &&
                !condition_true(issue_instr.branch_condition, flags_live);
`ifdef P2I_CORE_FAST
// P2i Lab (nofold, timing only, 2026-12-20): every Jcc that folded (its condition false on the flags at its issue) has its own branch
// uStep too (branch_ustep_d), which ends it in the same clock: the fold gave the same RNI a second time, for the sixteen conditions on
// the forwarded flags in the clock of the issue. Check "P2I NOFOLD" (simulation): a Jcc that would fold has its step.
wire fold_now = 1'b0;
`else
wire fold_now = fold_old;
`endif
assign fold_active = jcc_fold_r && i_first;
// A non-folded Jcc already owns a branch uStep. Evaluate it there, after the
// predecessor's flags have reached the registered flag-forwarding boundary,
// rather than carrying the predecessor's live ALU result into an issue FF.
wire jcc_exec_taken = exec_condition_true;
// synthesis translate_off
always_ff @(posedge clk)
    if (reset_n && (exec_condition_true !==
                    condition_true(exec_instr.branch_condition, flags_live)))
        $fatal(1, "FORWARDED JCC CONDITION MISMATCH");
// synthesis translate_on

//-----------------------------------------------------------------------------
// Dead-slot issue from ROM port B (B1): US5293592 latches 35 hold the first
// microinstruction, so a successor needs no ROM launch to take a dead RNI
// slot. Whether it may take the next one is decided a cycle early and
// registered:
//   - at a single-uStep predecessor's issue, for the instruction entering the
//     skeleton from D1, against that predecessor;
//   - one word before a multi-uStep predecessor's RNI, for the resident
//     skeleton.
// Every hardwired recipe qualifies. Microcode instructions (x87 included)
// issue from port B at the RNI delay slot or into an idle sequencer.
//-----------------------------------------------------------------------------
// P2i Lab (tim23, timing only, both cores, 2026-12-30): the instruction from D1 with the byte behind its opcode as the register holds it. The decoder clears its ModR/M byte when the opcode has none, and that
// question comes late; the questions below that look at the byte ask for opcodes that have one, and the class table does not look at it for the others: check "P2I PBNMODRM".
// P2i Lab (tim24): an instruction that works on the stack, from its bytes: the tables' bit (entry_final[13]) in every case of size, mode and ModR/M; it came behind « has a ModR/M byte », the group's table and
// the entry's (8 of 14.7 ns, fast363c105q-s1). An instruction with LOCK or REP has no right to a slot: not looked at.
function automatic logic pbn_stack(input logic f, input logic [7:0] o, input logic [7:0] m);
    pbn_stack = f ? ((o[7:4] == 4'hA) && (o[2:1] == 2'b00)) :                                          // 0F A0 A1 A8 A9
        ((o[7:4] == 4'h5) || ((o[7:5] == 3'b000) && (o[2:1] == 2'b11) && (o[4:0] != 5'h0F)) ||         // 50-5F; 06 07 0E 16 17 1E 1F
         (o == 8'h61) || (o == 8'h68) || (o == 8'h6A) || ((o == 8'h8F) && (m[5:3] == 3'd0)) || (o == 8'h9A) || (o[7:1] == 7'b1001110) ||
         (o[7:1] == 7'b1100001) || (o == 8'hC8) || (o[7:1] == 7'b1100101) || (o == 8'hCF) || (o == 8'hE8) ||
         ((o == 8'hFF) && (m[7:6] == 2'b11) && (m[4:3] == 2'b10)));                                    // FF /2 /6 of a register
endfunction
dec_entry_t pb_next_instr;
always_comb begin
    pb_next_instr = pb_next_instr_d;
    pb_next_instr.modrm = pb_next_modrm;
    pb_next_instr.opcode = pb_next_op;                                             // (tim24, below)
    pb_next_instr.has_0f = pb_next_0f;
    pb_next_instr.stack_op = pbn_stack(pb_next_0f, pb_next_op, pb_next_modrm);
end
// P2i Lab (tim24, timing only, both cores, 2026-12-31): ITS OPCODE AS THE QUEUE HOLDS IT. In the Fast core D1 takes the pair 0F 8x (a near Jcc) in one clock and names it by its second byte; that choice, behind the compare
// of the first byte with 0F, stood in front of every question about the opcode (2.6 ns of 14.4: the slowest path of fast369c105q-s1). 0F without a prefix 0F comes to D2 as that pair only: it has the class of a near Jcc, and
// to every other question asked of it here it gives the answer that the pair gives (no). Check "P2I PBNOP". +p2i_tim24_break=1 (simulation only, a broken version): the pair has no class.
logic tim24_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_tim24_break")) tim24_break_sim = 1'b1;
// synthesis translate_on
wire pbn_pair = !pb_next_0f && (pb_next_op == 8'h0F) && !tim24_break_sim;
function automatic logic pb_b1_type(input dec_entry_t e, input recipe_meta_t r);
    logic [2:0] k;
    begin
        k = e.recipe_early;
        pb_b1_type = r.hardwired &&
                     ((k == RECIPE_EARLY_BRANCH) ||
                      (e.rel_branch_kind == REL_BRANCH_CALL) ||
                      (!r.jcc && !r.br_rel && (e.rel_branch_kind == REL_BRANCH_NONE) &&
                       ((k == RECIPE_EARLY_NONE) || (k == RECIPE_EARLY_EA) ||
                        (k == RECIPE_EARLY_LOAD) || (k == RECIPE_EARLY_STORE) ||
                        (k == RECIPE_EARLY_RMW) || (k == RECIPE_EARLY_STACK))));
    end
endfunction

// The successor's GPR reads for the dead-slot decision, from its opcode and
// register fields alone, so it does not wait for the D1 entry point (the
// group entry table would otherwise set the cycle). A superset of
// recipe_gpr_read_mask for every hardwired recipe (checked in simulation):
//   source field      two-operand ALU/CMP/TEST (not r,m), MOV r,r and stores, SHLD/SHRD
//   destination field all but the MOV family (88-8B, A0-A3, B0-BF, C6/C7),
//                     LEA, POP, RET and relative branches
//   ECX               shifts and SHLD/SHRD by CL; ESP for a stack operation.
function automatic logic [3:0] pb_read_kind(input dec_entry_t e);                  // P2i Lab (pbncmp): {byte registers, reads the destination, the source, ECX}
    logic op_byte, src_read, dst_read, ecx_read;
    logic [7:0] o;
    begin
        o = e.opcode;
        // P2i Lab (shxr, a repair, 2026-12-31): SHLD and SHRD by an immediate (0F A4, 0F AC) have no byte registers, though their opcode is even (nor has any other of the row 0F Ax): ESP .. EDI were
        // taken for EAX .. EBX, and SHLD ESI,.. directly behind a shift or an ALU load of ESI could take the old ESI (shift_alu_r, captured a clock ahead since regop). decoder.sv and the tables likewise.
        if (o[7:4] == 4'h4 || o[7:4] == 4'h5 || (e.has_0f && (o[7:4] == 4'hA)))
            op_byte = 1'b0;
        else if (o[7:4] == 4'hB && !e.has_0f)
            op_byte = !o[3];
        else
            op_byte = !o[0];
        src_read = e.has_0f
            ? ((o == 8'hA4) || (o == 8'hA5) || (o == 8'hAC) || (o == 8'hAD) ||
               // P2i Lab: UMOV (0F 10-13) reads its source as the MOV family: 0F 10 / 11
               // always (the reg field), 0F 12 / 13 when mod = 11 (the r/m register)
               ((o[7:2] == 6'b000100) && (!o[1] || (e.modrm[7:6] == 2'b11))))
            : (((o[7:6] == 2'b00) && !o[2] && !(o[1] && (e.modrm[7:6] != 2'b11))) ||
               (o == 8'h84) || (o == 8'h85) ||
               (o == 8'h88) || (o == 8'h89) || (o == 8'hA2) || (o == 8'hA3) ||
               (((o == 8'h8A) || (o == 8'h8B)) && (e.modrm[7:6] == 2'b11)));
        dst_read = (e.rel_branch_kind == REL_BRANCH_NONE) &&
            (e.has_0f ||
             !(((o >= 8'h88) && (o <= 8'h8B)) || (o == 8'h8D) || (o[7:4] == 4'hB) ||
               ((o >= 8'hA0) && (o <= 8'hA3)) || (o == 8'hC2) || (o == 8'hC3) ||
               (o == 8'hC6) || (o == 8'hC7) || (o[7:3] == 5'b01011) || (o == 8'hF5) || (o[7:1] == 7'b1111100)));      // (flg1: CMC, CLC, STC)
        ecx_read = e.has_0f ? ((o == 8'hA5) || (o == 8'hAD))
                            : ((o == 8'hD2) || (o == 8'hD3) || e.loop1);      // (P2i Lab, loop1)
        pb_read_kind = {op_byte, dst_read, src_read, ecx_read};
    end
endfunction
function automatic logic [7:0] pb_read_mask(input dec_entry_t e);
    logic [7:0] mask;
    logic op_byte, src_read, dst_read, ecx_read;
    begin
        {op_byte, dst_read, src_read, ecx_read} = pb_read_kind(e);
        mask = e.stack_op ? 8'h10 : 8'h00;
        if (dst_read) mask[op_byte ? {1'b0, e.dst_reg_sel[1:0]} : e.dst_reg_sel] = 1'b1;
        if (src_read) mask[op_byte ? {1'b0, e.src_reg_sel[1:0]} : e.src_reg_sel] = 1'b1;
        if (ecx_read) mask[3'd1] = 1'b1;
        pb_read_mask = mask;
    end
endfunction
wire [7:0] pbn_read_mask = pb_read_mask(pb_next_instr);

// A byte or word load into a register (MOV, MOVZX/MOVSX, POP) merges into its
// destination's prior value, captured from the forwarded register view. An
// ALU load's M3 result is not in that view.
function automatic logic pb_merge_kind(input dec_entry_t e);                       // P2i Lab (pbncmp)
    logic [7:0] o;
    begin
        o = e.opcode;
        pb_merge_kind = (e.operand_size != 2'd2) &&
            (e.has_0f ? ((o == 8'hB6) || (o == 8'hB7) || (o == 8'hBE) || (o == 8'hBF))
                      : ((o == 8'h8A) || (o == 8'h8B) || (o == 8'hA0) || (o == 8'hA1) ||
                         (o[7:3] == 5'b01011)));
    end
endfunction
function automatic logic [7:0] pb_merge_mask(input dec_entry_t e);
    begin
        pb_merge_mask = 8'h00;
        // MOVZX/MOVSX name their destination in the ModRM reg field.
        if (pb_merge_kind(e))
            pb_merge_mask[e.has_0f ? e.src_reg_sel :
                          (e.operand_size == 2'd0) ? {1'b0, e.dst_reg_sel[1:0]} :
                                                     e.dst_reg_sel] = 1'b1;
    end
endfunction
wire [7:0] pbn_merge_mask = pb_merge_mask(pb_next_instr);
// P2i Lab (pbncmp, timing only, both cores, 2026-12-24): DOES THE NEXT INSTRUCTION READ THAT REGISTER? The numbers of its registers come late out of D1's decoder. Each
// was spread into eight lines, and the line of the load's or the shift's register was picked out of them: four gates behind the decoder, three more to the
// right to the slot (-4.69 ns at 110 MHz). The numbers are compared now, and the two masks are left for the checks. The same function: check "P2I PBNCMP".
// +p2i_pbncmp_break (simulation only, a broken version for it): bit 2 of the source register's number is not looked at.
logic pbncmp_break_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_pbncmp_break")) pbncmp_break_sim = 1'b1;
// synthesis translate_on
function automatic logic pb_reads(input dec_entry_t e, input logic [2:0] ix, input logic brk);           // pb_read_mask(e)[ix]
    logic op_byte, src_read, dst_read, ecx_read;
    begin
        {op_byte, dst_read, src_read, ecx_read} = pb_read_kind(e);
        pb_reads = (e.stack_op && (ix == 3'd4)) || (ecx_read && (ix == 3'd1)) ||
                   (dst_read && (e.dst_reg_sel[1:0] == ix[1:0]) && (op_byte ? !ix[2] : (e.dst_reg_sel[2] == ix[2]))) ||
                   (src_read && (e.src_reg_sel[1:0] == ix[1:0]) && (op_byte ? !ix[2] : ((e.src_reg_sel[2] == ix[2]) || brk)));
    end
endfunction
function automatic logic pb_merges(input dec_entry_t e, input logic [2:0] ix);                           // pb_merge_mask(e)[ix]
    pb_merges = pb_merge_kind(e) &&
                (e.has_0f ? (e.src_reg_sel == ix)
                          : ((e.dst_reg_sel[1:0] == ix[1:0]) && ((e.operand_size == 2'd0) ? !ix[2] : (e.dst_reg_sel[2] == ix[2]))));
endfunction

// The slot is the predecessor's RNI word, a clock after this decision. A shift
// older than the predecessor has committed by then (D2 EA reads forward it),
// so only a shifting predecessor's own result conflicts.
// P2i Lab (sh1c, the Fast core, 2026-12-05): a one-word shift (decoder.sv instr_sh1w) is the first
// single-uStep recipe with the SHIFT commit, so this term is live behind it: the successor takes
// the B1 slot unless it reads the shifted register as data or as a D2 base / index (its first word
// would read the register in the clock that ends with the deferred commit's write).
// +p2i_sh1c_brkdep (simulation, a broken version for the check) drops the term behind a one-word
// shift. The other cores have no such predecessor.
`ifdef P2I_CORE_FAST
logic sh1c_brkdep_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sh1c_brkdep")) sh1c_brkdep_sim = 1'b1;
// synthesis translate_on
wire sh1c_brkdep = sh1c_brkdep_sim && issue_instr.sh1w;
`else
wire sh1c_brkdep = 1'b0;
`endif
wire [2:0] pred_shift_widx = wide_widx(issue_instr.dst_reg_sel, issue_instr.operand_size == 2'd0);
wire pbn_shift_conf = (issue_recipe.commit_sel == RECIPE_COMMIT_SHIFT) && !sh1c_brkdep &&
    (pb_next_ea.base_sel[pred_shift_widx] || pb_next_ea.index_sel[pred_shift_widx] ||
     pb_reads(pb_next_instr, pred_shift_widx, pbncmp_break_sim));                  // (pbncmp)
// The successor's recipe class, from its opcode and ModR/M fields alone
// (pb_b1_class.svh, generated from the recipe table and checked against it in
// simulation). Taken from the D1 entry point, the entry ROMs and the recipe
// table would set the cycle.
`include "pb_b1_class.svh"
wire [3:0] pbn_class = pb_b1_class(pb_next_instr.has_0f, pb_next_instr.opcode,
                                   pb_next_instr.modrm) | (pbn_pair ? 4'b1101 : 4'b0000);               // (tim24)
// synthesis translate_off
longint p2i_pmr_n = 0, p2i_pop_n = 0;
wire p2i_plk = pbn_pair && (pb_next_instr_d.rel_branch_kind == REL_BRANCH_NONE);  // (tim24b) LOCK 0F 8x: #UD, no branch for the decoder; it reads no register
function automatic logic [3:0] p2i_rk(input logic [3:0] k);                       // (tim24) {byte registers, the destination, the source, ECX}: the size only of what is read
    p2i_rk = {k[3] && (k[2:1] != 2'b00) && !p2i_plk, k[2:0]};
endfunction
always @(posedge clk) if (reset_n && pb_load) begin
    if (pb_next_instr.modrm !== pb_next_instr_d.modrm) p2i_pmr_n <= p2i_pmr_n + 1;
    if (pb_next_instr.opcode !== pb_next_instr_d.opcode) p2i_pop_n <= p2i_pop_n + 1;
    // (tim24) the pair by the queue's byte and by the decoder: the same class, the same answers (a register's size counts only when one is read, the flags only for a microcode instruction)
    if (({pb_next_instr.opcode, pb_next_instr.has_0f} !== {pb_next_instr_d.opcode, pb_next_instr_d.has_0f}) &&
        !((pb_next_op == 8'h0F) && !pb_next_0f && pb_next_instr_d.has_0f && (pb_next_instr_d.opcode[7:4] == 4'h8)))
        $fatal(1, "P2I PBNOP MISMATCH: the queue's opcode %02x (0F %b), by the decoder %02x (0F %b)", pb_next_instr.opcode, pb_next_instr.has_0f, pb_next_instr_d.opcode, pb_next_instr_d.has_0f);
    if ((pb_next_instr.stack_op !== pb_next_instr_d.stack_op) && (pb_next_instr_d.rep_lock == PREFIX_NOREPLOCK) && !pb_next_instr_d.length[4])
        $fatal(1, "P2I PBNOP MISMATCH: opcode %02x (0F %b) %02x works on the stack %b, by the decoder %b", pb_next_instr_d.opcode, pb_next_instr_d.has_0f, pb_next_modrm, pb_next_instr.stack_op, pb_next_instr_d.stack_op);
    if (p2i_plk && (pb_next_instr_d.rep_lock == PREFIX_NOREPLOCK) && !pb_next_instr_d.length[4])                                     // (tim24b)
        $fatal(1, "P2I PBNOP MISMATCH: the pair 0F %02x is no branch for the decoder, and it has no LOCK prefix", pb_next_instr_d.opcode);
    if ({pbn_class, pb_rmw_opcode(pb_next_instr), p2i_rk(pb_read_kind(pb_next_instr)), pb_merge_kind(pb_next_instr), pb_b1m_opcode(pb_next_instr), pb_b1m_opcode(pb_next_instr) && pb_b1m_noflag(pb_next_instr)} !==
        {pb_b1_class(pb_next_instr_d.has_0f, pb_next_instr_d.opcode, pb_next_instr_d.modrm), pb_rmw_opcode(pb_next_instr_d), p2i_rk(pb_read_kind(pb_next_instr_d)), pb_merge_kind(pb_next_instr_d), pb_b1m_opcode(pb_next_instr_d),
         pb_b1m_opcode(pb_next_instr_d) && pb_b1m_noflag(pb_next_instr_d)} || (pb_next_instr_d.has_modrm && (pb_next_instr.modrm !== pb_next_instr_d.modrm)))
        $fatal(1, "P2I PBNMODRM MISMATCH: opcode %02x (0F %b), the byte behind it %02x, by the decoder %02x (has one %b)", pb_next_instr_d.opcode, pb_next_instr_d.has_0f, pb_next_instr.modrm, pb_next_instr_d.modrm, pb_next_instr_d.has_modrm);
end
final if (p2i_pmr_n != 0) $display("[hardwired_control] tim23 coverage: instructions whose next byte is no ModR/M byte and not 0: %0d", p2i_pmr_n);
final if (p2i_pop_n != 0) $display("[hardwired_control] tim24 coverage: near Jcc that enter D2 as the pair 0F 8x: %0d", p2i_pop_n);
// synthesis translate_on
// P2i Lab (loop1): LOOP and JCXZ on one word are not in the generated table; the decoder names them (loop1, from
// the opcode, the sizes and the prefixes). Always 0 in the other cores.
wire pbn_loop1 = pb_next_instr.loop1;
// P2i Lab (shl1): nor is RCL r,1 as ADC r,r: it reads the carry. (SHL r,1 has the class of the shift that it was.) Always 0 in the other cores.
wire pbn_rcl1 = pb_next_instr.shl1 && !pb_next_instr.modrm[5];
// P2i Lab (flg1; decoder.sv instr_flg1): nor are CLC, STC and CMC on one word: a hardwired recipe that reads the flags as an ADC does. Always 0 in the other cores.
logic flg1_off_sim = 1'b0;
logic [1:0] flg1_break_sim = 2'd0;            // +p2i_flg1_break=N (simulation only, broken versions for it): 1, CMC turns the registered carry (data_unit.sv); 2, one takes the first word of an ALU load
// synthesis translate_off
initial if ($test$plusargs("p2i_flg1_off")) flg1_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_flg1_break=%d", flg1_break_sim)) flg1_break_sim = 2'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire pbn_flg1 = !pb_next_instr.has_0f && ((pb_next_instr.opcode == 8'hF5) || (pb_next_instr.opcode[7:1] == 7'b1111100)) && !flg1_off_sim;
`else
wire pbn_flg1 = 1'b0;
`endif
wire pbn_type = (pbn_class[3] || pbn_loop1 || pbn_rcl1 || pbn_flg1) && (pb_next_instr.rep_lock == PREFIX_NOREPLOCK);
wire pbn_reads_flags = pbn_class[2] || pbn_rcl1 || pbn_flg1;
wire pbn_uses_ea = pbn_class[1] || pbn_loop1;
wire pbn_jcc = pbn_class[0] || pbn_loop1;
// P2i Lab (flagfwd, the Fast core): an ADC or SBB (10-15, 18-1D, 80 / 81 / 83 /2 /3) may follow a
// flag writer without the dead clock of the flag rule. CF is its only flag input, and its hardwired
// ALU takes it from the forwarded flags (eflags_fwd: the writer's flag2 registers, in the clock after
// the writer's ALU word, before EFLAGS has them), as a Jcc takes its condition. Behind a single-uStep
// hardwired writer it takes the B1 slot. Behind a direct ALU load that writes flags it counts as a
// reader of that load (pbn_load_alu_conf): it takes the load's retire word (B1a), whose ending edge
// loads flag2, never the load's first word. ADD EBX,EBP then ADC, ADD EDX,[m] then SBB ECX,ECX: one
// dead clock less each. +p2i_flagfwd_off (simulation) keeps the rule; the other cores keep it.
logic flagfwd_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_flagfwd_off")) flagfwd_off_sim = 1'b1;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire pbn_cfrd = !flagfwd_off_sim && !pb_next_instr.has_0f &&
    (pbn_rcl1 || pbn_flg1 ||                                                           // (shl1, flg1)
     ((pb_next_instr.opcode[7:4] == 4'h1) && (pb_next_instr.opcode[2:1] != 2'b11)) ||
     (((pb_next_instr.opcode == 8'h80) || (pb_next_instr.opcode == 8'h81) ||
       (pb_next_instr.opcode == 8'h83)) && (pb_next_instr.modrm[5:4] == 2'b01)));
// P2i Lab (sbbs, the Fast core, 2026-12-16): SBB r,r of one register (18-1B, mod = 11, reg = r/m) gives its
// register and its flags from CF alone: r - r - CF. Behind a direct ALU load it need not wait for the
// load's flags: it may take the load's first word, and executes in the cycle in which the load's result
// and carry are made, which data_unit gives it directly (sbbs_now). ADD EDX,[m] then SBB ECX,ECX, the
// step of the texture's fraction in Quake's span loop: no dead clock. Not behind a load of the same
// register (pbn_read_mask, as before). +p2i_sbbs_off (simulation): the retire word, as every reader of
// CF. +p2i_sbbs_break=N (broken versions for the checks): 1 and 2, see data_unit; 3, any SBB r1,r2.
logic       sbbs_off_sim = 1'b0;
logic [3:0] sbbs_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_sbbs_off")) sbbs_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_sbbs_break=%d", sbbs_break_sim)) sbbs_break_sim = 4'd0;
// synthesis translate_on
wire pbn_sbbs = !sbbs_off_sim && !pb_next_instr.has_0f && (pb_next_instr.opcode[7:2] == 6'b000110) &&
                (pb_next_instr.modrm[7:6] == 2'b11) &&
                ((pb_next_instr.modrm[5:3] == pb_next_instr.modrm[2:0]) || (sbbs_break_sim == 4'd3));
`else
wire pbn_cfrd = 1'b0;
wire pbn_sbbs = 1'b0;
`endif
// P2i Lab (aluslot, the Fast core): an instruction issuing beside a direct ALU load's token
// (alu_tok_ex: it took the load's first word, z486.sv) executes in the load's write-back cycle,
// whose ending edge loads the load's flags into flag2; EFLAGS has them an edge later. For the
// instruction after it, it is a flag writer: no flag reader but a Jcc or an ADC / SBB (which take
// the forwarded flags) in its slot, and only a microcode instruction whose first word neither reads
// nor writes EFLAGS (B1m). Always 0 in the other cores.
wire pred_writes_flags = issue_recipe.writes_flags || alu_tok_ex;
wire pbn_safe = (!pbn_reads_flags || !pred_writes_flags || pbn_jcc || pbn_cfrd) &&
    (!pbn_uses_ea ||
     !ea_conflict(pred1_we, pred1_widx, pb_next_ea, pb_next_instr,
                  issue_recipe.commit_sel == RECIPE_COMMIT_ESP)) &&
    !(mem_hazard && (pb_next_ea.base_sel[mem_widx] || pb_next_ea.index_sel[mem_widx] ||
                     pb_reads(pb_next_instr, mem_widx, pbncmp_break_sim))) &&      // (pbncmp)
    !pbn_shift_conf;
wire skel_type = pb_b1_type(issue_instr, issue_recipe);
// A decision taken at an instruction's issue must use that instruction's TF:
// trap_active (tf_active_r) still describes its predecessor on this edge.
// A Jcc's slot (folded, or its branch uStep) is dead when the branch falls
// through; a taken branch blocks the issue and its flush drops the word.
// P2i Lab: a microcode successor in the dead slot of a register-only predecessor (B1m).
// A microcode instruction issued only at the RNI delay slot (B2): one dead cycle behind
// every hardwired instruction. Its first word reads what the microcode says, not a recipe's
// known registers, so it may take the slot only when nothing is in flight:
//   - the predecessor (issuing now) is a single-uStep recipe that writes a register and
//     flags by the edge that ends its word (early kind NONE or EA, commit ALU or none), or
//     a Jcc that falls through (a taken one blocks the issue, as for B1);
//   - no deferred load or shift commit is pending;
//   - the successor's D2 address does not use the register the predecessor writes (the
//     interlock of a hardwired successor; a stack instruction waits for a named ESP).
// The successor: a one-byte opcode that is not a hardwired recipe, without REP or LOCK;
// not x87 (its command goes to the FPU at issue), WAIT, HLT, BOUND, ARPL, undefined ones.
logic b1m_off_sim = 1'b0;
logic b1m_ld_off_sim = 1'b0;          // +p2i_b1m_ld_off: not behind loads (stage 2a)
// Stage 2b (behind stores and pushes) is OFF in the core: with it, Windows 95 stopped at
// "Invalid VxD dynamic link call to device number 3, service B" (whole-system simulation of
// a full Windows 95 disk; on the MiSTer from z486fpu4a on); +p2i_b1m_st_off alone made it boot.
// +p2i_b1m_st_on (simulation) turns it back on, to find the failing pair before a fix.
logic b1m_st_off_sim = 1'b1;
logic b1a_off_sim = 1'b0;             // +p2i_b1a_off: B1a off (the reader of an ALU load waits a clock more)
logic b1a_break_sim = 1'b0;           // +p2i_b1a_break (a broken version for the check): the reader takes the first word
// synthesis translate_off
initial if ($test$plusargs("p2i_b1m_off")) b1m_off_sim = 1'b1;
initial if ($test$plusargs("p2i_b1m_ld_off")) b1m_ld_off_sim = 1'b1;
initial if ($test$plusargs("p2i_b1m_st_on")) b1m_st_off_sim = 1'b0;
initial if ($test$plusargs("p2i_b1a_off")) b1a_off_sim = 1'b1;
initial if ($test$plusargs("p2i_b1a_break")) b1a_break_sim = 1'b1;
// synthesis translate_on
// P2i Lab (x87ds, the Fast core): a direct x87 instruction (its D1 recipe is a direct overlay,
// RECIPE_ACTION_X87_DIRECT) is a B1m successor too: behind a register-only predecessor or a Jcc
// that falls through, and at a plain direct load's retire word (stage 2a). Its overlay's first
// word (a 20E / 20F / BITS32 copy) neither reads nor writes EFLAGS. Its command reaches the bridge
// in that word whatever the stall or a later cancel (x87_unit: a register form is over once the
// bridge has it), so nothing older may still fault: never behind a store or push (a write through
// paging faults after the slot, wr_restart_eip), never at a load's first word (the load can still
// miss and fault, vipt_load_slow_r.restart_eip). WAIT and the ESC forms of the 80386 routines keep
// the RNI delay slot.
// +p2i_x87ds_off (simulation only): the former rule (z486.sv reads it too, for pb_load_ready).
// +p2i_x87ds_break=N (simulation only, broken versions for the tests store_pf_x87_successor,
// push_pf_x87_successor and load_pf_x87_successor): 1, behind a store or push too; 2, at a direct
// load's first word too. Both run a register form twice when the older access faults.
logic       x87ds_off_sim = 1'b0;
logic [3:0] x87ds_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87ds_off")) x87ds_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_x87ds_break=%d", x87ds_break_sim)) x87ds_break_sim = 4'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire x87ds_on = !x87ds_off_sim;
`else
wire x87ds_on = 1'b0;
`endif
// The instruction entering D2 is a direct x87 overlay (x87_direct_candidate's test, on D1's recipe).
wire pbn_x87d = x87ds_on && (pb_next_instr.recipe.commit_sel == RECIPE_ACTION_X87_DIRECT);
function automatic logic pb_b1m_opcode(input dec_entry_t e);
    logic [7:0] o;
    begin
        o = e.opcode;
        pb_b1m_opcode = !e.has_0f && (o[7:3] != 5'b11011) &&
                        (o != 8'h9B) && (o != 8'hF4) && (o != 8'h62) && (o != 8'h63) &&
                        (o != 8'hF1) && (o != 8'hD6) && (o != 8'h0F);
    end
endfunction
wire pbn_type_m = !b1m_off_sim && !pbn_class[3] && !pbn_loop1 && !pbn_rcl1 && !pbn_flg1 && (pb_b1m_opcode(pb_next_instr) || pbn_x87d) &&
                  (pb_next_instr.rep_lock == PREFIX_NOREPLOCK);
wire pred_regonly = issue_recipe.jcc ||
    (((issue_instr.recipe_early == RECIPE_EARLY_NONE) ||
      (issue_instr.recipe_early == RECIPE_EARLY_EA)) &&
     ((issue_recipe.commit_sel == RECIPE_COMMIT_ALU) ||
      (issue_recipe.commit_sel == RECIPE_COMMIT_NONE)) &&
     !issue_recipe.writes_srcreg);
// The predecessor's flags reach EFLAGS one edge after its registers (the registered
// flag-forwarding boundary): in the slot they are still the old ones. Behind a predecessor
// that writes flags, only an instruction whose first word neither reads nor writes EFLAGS:
// 06-1F segment pushes and pops, 60/61, 69/6B, 6C-6F, 86/87, 8C, 8E, 8F, 91-99, 9A, 9C/9D
// (PUSHF reads EFLAGS in a later word), A4-AF, C4/C5, C8-CB, CF, D4/D5, D7, E0-E7, EA,
// EC-EF, F6/F7, FA/FB (their flag operation is a later word), FF. Not LAHF, SAHF, CLC,
// STC, CMC, CLD, STD, INT n, INTO, the decimal adjusts, rotates through carry.
function automatic logic pb_b1m_noflag(input dec_entry_t e);
    logic [7:0] o;
    begin
        o = e.opcode;
        pb_b1m_noflag =
            ((o[7:5] == 3'b000) && (o[2:1] == 2'b11)) ||          // 06 07 0E 16 17 1E 1F
            (o == 8'h60) || (o == 8'h61) || (o == 8'h69) || (o == 8'h6B) ||
            (o[7:2] == 6'b011011) ||                              // 6C-6F
            (o == 8'h86) || (o == 8'h87) || (o == 8'h8C) || (o == 8'h8E) || (o == 8'h8F) ||
            ((o >= 8'h91) && (o <= 8'h9A)) || (o == 8'h9C) || (o == 8'h9D) ||
            ((o >= 8'hA4) && (o <= 8'hAF)) ||
            (o == 8'hC4) || (o == 8'hC5) || ((o >= 8'hC8) && (o <= 8'hCB)) || (o == 8'hCF) ||
            (o == 8'hD4) || (o == 8'hD5) || (o == 8'hD7) ||
            ((o >= 8'hE0) && (o <= 8'hE7)) || (o == 8'hEA) || ((o >= 8'hEC) && (o <= 8'hEF)) ||
            (o == 8'hF6) || (o == 8'hF7) || (o == 8'hFA) || (o == 8'hFB) || (o == 8'hFF);
    end
endfunction
// Stage 2b: the predecessor is a single-uStep store (early kind STORE, no commit) or a push
// of a register or an immediate (early kind STACK, commit ESP; a direct POP or RET is a
// load). Its ESP is committed by the edge that ends its word; a stack successor's D2
// address takes the forwarded ESP, as a hardwired one does.
// P2i Lab (pbok, timing only, 2026-12-20): the registers below load only when nothing stalls and nothing faults, but their data went
// through the issue itself, with the stall and the faults in it: 15 ns, the slowest path of three compiles of five. The data now
// ask for the issue as if nothing stalled (iss_ns, which is the issue in every clock that loads them), for the instruction that
// enters D2 as if D2 issued (pb_load_ns), and the stall is their enable alone. A flush by the word or its branch, which waits for the
// stall too, is in the data (iss_ns has it already); the other flushes and the faults clear them, as before.
// Check "P2I PBOK" (simulation): the former registers, every clock. +p2i_pbok_break=N (simulation only, broken versions for it): 1, a
// flush by the word is not looked at; 2, a taken branch does not hold the issue; 3, any issue counts as a direct load's.
logic [1:0] pbok_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pbok_break=%d", pbok_break_sim)) pbok_break_sim = 2'd0;
// synthesis translate_on
wire iss_b  = iss_ns;
wire ld_iss = iss_ns && (d2_direct || (pbok_break_sim == 2'd3));
// P2i Lab (pbhit, timing only, both cores, 2026-12-24): THE ISSUE LAST. It stood in front of each reason for the successor's right to the slot: the data cache's hit went
// through the issue, a reason, their OR and the register's own gate, across the chip (-4.34 ns). The reasons are worked out for the case that the
// instruction in D2 issues (pbh_*1) and for the case that none does (pbh_*0), and the issue chooses in the registers' own gate. The same function: check
// "P2I PBOK" as before. +p2i_pbhit_break=N (simulation only, broken versions for it): 1, a right that waits for its load outlives an issue; 2, the right
// behind the last word of a recipe is lost when nothing issues.
logic [1:0] pbhit_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_pbhit_break=%d", pbhit_break_sim)) pbhit_break_sim = 2'd0;
// synthesis translate_on
wire ldi_ns = d2_direct || (pbok_break_sim == 2'd3);                              // the instruction in D2 issues as a direct load, if it issues
wire pred_store = !b1m_st_off_sim && !d2_direct &&
    !issue_recipe.writes_flags && !issue_recipe.writes_srcreg &&
    (((issue_instr.recipe_early == RECIPE_EARLY_STORE) &&
      (issue_recipe.commit_sel == RECIPE_COMMIT_NONE)) ||
     ((issue_instr.recipe_early == RECIPE_EARLY_STACK) &&
      (issue_recipe.commit_sel == RECIPE_COMMIT_ESP)));
// x87ds: a direct x87 successor never behind a store or push (pred_store, +p2i_b1m_st_on), except
// in the broken version 1 (x87ds_brk_st); behind a flag writer it may (its first word leaves
// EFLAGS alone).
wire x87ds_brk_st = pbn_x87d && (x87ds_break_sim == 4'd1) && !d2_direct &&
    ((issue_instr.recipe_early == RECIPE_EARLY_STORE) ||
     (issue_instr.recipe_early == RECIPE_EARLY_STACK));
wire pbn_safe_m = (pred_regonly || (pred_store && !pbn_x87d) || x87ds_brk_st) &&
    !mem_hazard && !shift_hazard &&
    !ea_conflict(pred1_we, pred1_widx, pb_next_ea, pb_next_instr,
                 issue_recipe.commit_sel == RECIPE_COMMIT_ESP) &&
    (!pred_writes_flags || pb_b1m_noflag(pb_next_instr) || pbn_x87d);
wire pb_b1_from_issue = issue_hardwired &&                                         // (pbhit: these if the instruction in D2 issues)
    ((!issue_recipe.multi_ustep && !issue_recipe.jcc) || (issue_recipe.jcc && !jcc_unsafe) || bt_v) &&
    !tf_issue &&
    (bt_v ? bt_rdy : pb_load_ns) && ((pbn_type && pbn_safe) || (pbn_type_m && pbn_safe_m));
wire pb_b1_from_multi = recipe_state.hardwired && recipe_state.multi_ustep &&
    uc_exec_ns && uc_next_rni_a && !i_rni_delay && (pbhit_break_sim != 2'd2) &&    // (pbok: the flush is in the register's data; pbnx; pbhit: if none issues)
    pb_valid && skel_type && head_issue_safe;
// P2i Lab (rmw2, the Fast core, 2026-12-30): THE NEXT INSTRUCTION TAKES THE CLOCK OF A FAST READ-MODIFY-WRITE'S CALCULATION. INC/DEC [m], ADD [m],r and their like
// take three clocks: the operand comes (rmw2_probe), the calculation (their last word), and a delay slot in which the store goes from SIGMA. Nothing of the
// instruction runs in the delay slot, but the next instruction issued only there. Now it issues beside the calculation, as behind every other
// instruction of several words, and its first word runs beside the store. The right to do so is decided a clock before, while the operand
// comes, and holds only if that operand was there (rmw2_go: registers): else the routine follows and nothing issues.
// Who may: an instruction that runs in one of the core's own words, and only in registers (the operand's page and right are known, the flags are in EFLAGS when
// its word runs; ADC, SBB and SETcc wait, as behind a load), a jump, and a direct load of another double word (rmw2_d2ld; data_access.sv). Not: what writes to
// memory or reads it by microcode (the store has the port), nor what moves ESP (SIGMA takes the new ESP when such an instruction issues, and
// the calculation's result is in SIGMA). +p2i_rmw2_off (simulation): as before. +p2i_rmw2_break=N (simulation only): 1, a load of the same double word keeps
// what it read before the store (broken); 2, such a load issues all the same and has to read again (slower, right); 3, a load whose probe has
// to be repeated does not wait for the store (broken); 4, a load beside a store that has to wait goes on (broken); 5, ADC, SBB, SETcc go too.
logic       rmw2_off_sim = 1'b0;
logic [3:0] rmw2_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmw2_off")) rmw2_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_rmw2_break=%d", rmw2_break_sim)) rmw2_break_sim = 4'd0;
// synthesis translate_on
logic [3:0] tim25_brk_sim = 4'd0;                                                // (tim25) the broken versions for the checks below
// synthesis translate_off
initial if (!$value$plusargs("p2i_tim25_break=%d", tim25_brk_sim)) tim25_brk_sim = 4'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire rmw2_reg  = ((issue_instr.recipe_early == RECIPE_EARLY_NONE) || (issue_instr.recipe_early == RECIPE_EARLY_EA)) && !issue_recipe.jcc && !issue_recipe.br_rel &&
                 (issue_instr.rel_branch_kind == REL_BRANCH_NONE);
wire rmw2_jmp0 = (issue_instr.recipe_early == RECIPE_EARLY_BRANCH) && (issue_instr.rel_branch_kind != REL_BRANCH_CALL);
wire rmw2_jmp  = rmw2_jmp0 && (!rmw2_jnear || (rmw2_break_sim == 4'd6));
wire rmw2_type = !issue_instr.stack_op && (rmw2_d2ld || ((rmw2_reg || rmw2_jmp) && !rmw2_d2no)) &&
                 (!issue_recipe.reads_flags || issue_recipe.jcc || (rmw2_break_sim == 4'd5));
wire rmw2_type0 = !issue_instr.stack_op && (rmw2_d2ld || ((rmw2_reg || rmw2_jmp0) && !rmw2_d2no)) &&
                  (!issue_recipe.reads_flags || issue_recipe.jcc || (rmw2_break_sim == 4'd5));
wire pb_b1_from_rmw = rmw2_probe && uc_exec_ns && uc_next_rni_a && !i_rni_delay && pb_valid && head_issue_safe && rmw2_type && !rmw2_off_sim;
// P2i Lab (tim25, timing only, 2026-12-31): whether the jump's target is near the changed line, an addition and a compare behind the instruction in D2, has a register of its own (rmw2_nr_r), read with the right.
wire pb_b1_from_rmw0 = rmw2_probe && uc_exec_ns && uc_next_rni_a && !i_rni_delay && pb_valid && head_issue_safe && rmw2_type0 && !rmw2_off_sim;
wire rmw2_nr = rmw2_jmp0 && rmw2_jnear && (rmw2_break_sim != 4'd6) && (tim25_brk_sim != 4'd2);
// synthesis translate_off
always @(posedge clk) if (reset_n && rmw2_jmp0 && rmw2_d2ld) $fatal(1, "P2I TIM25 MISMATCH: a jump in D2 (opcode %02x) that is a direct load", issue_instr.opcode);
// synthesis translate_on
assign rmw2_jok = pb_valid && rmw2_jmp && !issue_instr.stack_op && !rmw2_d2no && (!issue_recipe.reads_flags || issue_recipe.jcc);           // P2i Lab (rmw1)
`else
wire pb_b1_from_rmw = 1'b0;
wire pb_b1_from_rmw0 = 1'b0;
wire rmw2_nr = 1'b0;
assign rmw2_jok = 1'b0;
`endif
reg rmw2_ok0_r, rmw2_nr_r;                                                       // (tim25)
always_ff @(posedge clk) begin
    if (!reset_n || flush_st || any_fault_issue)
        rmw2_ok0_r <= 1'b0;
    else if (!stall)
        rmw2_ok0_r <= !iss_ns && pb_b1_from_rmw0 && !flush_ns;
    if (!stall) rmw2_nr_r <= rmw2_nr;
end
assign rmw2_ok_r = rmw2_ok0_r && !rmw2_nr_r;
// synthesis translate_off
logic p2i_rm2_old;                                                               // "P2I TIM25": the former register
always_ff @(posedge clk) begin
    if (!reset_n || flush_st || any_fault_issue) p2i_rm2_old <= 1'b0;
    else if (!stall)                             p2i_rm2_old <= !iss_ns && pb_b1_from_rmw && !flush_ns;
    if (reset_n && (p2i_rm2_old !== rmw2_ok_r)) $fatal(1, "P2I TIM25 MISMATCH: the clock behind a read-modify-write's operand is the next instruction's %b, before %b (near %b)", rmw2_ok_r, p2i_rm2_old, rmw2_nr_r);
end
// synthesis translate_on
// A direct load completes in the data pipeline, so its first word is already
// a dead slot. Its successor may not read the load's M3 ALU result (no WB
// forwarding) or, after a flag-writing load, the flags (the Fast core's ADC /
// SBB, pbn_cfrd, counts as a reader of the load: it takes the retire word).
wire pbn_load_alu_conf = issue_recipe.writes_flags &&
    (pb_reads(pb_next_instr, issue_load_widx, pbncmp_break_sim) || pb_merges(pb_next_instr, issue_load_widx) || (pbn_cfrd && !pbn_sbbs && !(pbn_flg1 && (flg1_break_sim == 2'd2))));       // (pbncmp)
// synthesis translate_off
longint p2i_pnc_n [0:2] = '{default: 0};
always @(posedge clk) if (reset_n) begin
    if ({pb_reads(pb_next_instr, issue_load_widx, pbncmp_break_sim), pb_merges(pb_next_instr, issue_load_widx), pb_reads(pb_next_instr, pred_shift_widx, pbncmp_break_sim),
         pb_reads(pb_next_instr, mem_widx, pbncmp_break_sim)} !==
        {pbn_read_mask[issue_load_widx], pbn_merge_mask[issue_load_widx], pbn_read_mask[pred_shift_widx], pbn_read_mask[mem_widx]})
        $fatal(1, "P2I PBNCMP MISMATCH: the next instruction (opcode %02x, registers %0d %0d) reads %b, writes a part of %b; the load's register %0d, the shift's %0d, the memory's %0d",
               pb_next_instr.opcode, pb_next_instr.dst_reg_sel, pb_next_instr.src_reg_sel, pbn_read_mask, pbn_merge_mask, issue_load_widx, pred_shift_widx, mem_widx);
    if (iss_ns && pb_load_ns) begin
        if (issue_recipe.writes_flags && pbn_read_mask[issue_load_widx]) p2i_pnc_n[0] <= p2i_pnc_n[0] + 1;
        if (issue_recipe.writes_flags && pbn_merge_mask[issue_load_widx]) p2i_pnc_n[1] <= p2i_pnc_n[1] + 1;
        if ((issue_recipe.commit_sel == RECIPE_COMMIT_SHIFT) && pbn_read_mask[pred_shift_widx]) p2i_pnc_n[2] <= p2i_pnc_n[2] + 1;
    end
end
final $display("[hardwired_control] pbncmp coverage: successors that read a flag writer's register %0d, write a part of it %0d, read a shift's %0d", p2i_pnc_n[0],
               p2i_pnc_n[1], p2i_pnc_n[2]);
// synthesis translate_on
// A direct POP writes ESP in its first cycle; a stack successor takes the
// forwarded value, but an ESP base or index waits for the register.
wire pb_b1_from_load = ldi_ns && !tf_issue &&
    pb_load_ns && pbn_type && pbn_safe && !(pbn_load_alu_conf && !b1a_break_sim) &&
    !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4])) &&
    !d2_ret;
// P2i Lab (B1m, stage 2a): a microcode successor behind a plain direct load or POP. It
// issued at the load's delay slot, two dead cycles after the load. It may issue at the
// retire word, like a hardwired successor that waited out its EA interlock: the load's
// register is written by the edge that ends the retire word, before the successor's first
// word. Never at the load's first word: a microcode word's reads and writes are not known.
wire pb_b1m_from_load = ldi_ns && !tf_issue && pb_load_ns && pbn_type_m &&
    !b1m_ld_off_sim &&
    ((issue_recipe.commit_sel == RECIPE_COMMIT_MEM) || d2_x87m) && !issue_recipe.writes_flags &&      // (dl: an x87 form)
    !mem_hazard && !shift_hazard && !d2_ret &&
    !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]));
// P2i Lab (rmwsl, the Fast core, 2026-12-29): A FAST READ-MODIFY-WRITE TAKES THE FIRST WORD OF THE DIRECT LOAD IN FRONT OF IT, as a hardwired successor does. It
// is a microcode recipe for the rule above and waited for the load's retire word: a dead clock in MOV BL,[m] / DEC dword [m]. But its words are known.
// Its preread goes out at its issue, as a load's does; its first word waits for the operand and keeps EFLAGS for a restart; its second one works, a clock
// after the edge that writes the load's register. So: behind a plain load (no flags, no x87 operand), with no flags of a direct ALU load
// still on their way (pred_writes_flags: the first word reads EFLAGS), no deferred load or shift. Beside a load that misses nothing issues (z486.sv iss_h).
// +p2i_rmwsl_off (simulation): as before. +p2i_rmw3_break=N (simulation only, a broken version): 3, behind POP
// also with ESP in its address. Check "P2I RMWSL" (z486.sv): the flags kept are the flags that the second word finds.
logic       rmwsl_off_sim = 1'b0;
logic [3:0] rmwsl_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwsl_off")) rmwsl_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_rmw3_break=%d", rmwsl_break_sim)) rmwsl_break_sim = 4'd0;
// synthesis translate_on
function automatic logic pb_rmw_opcode(input dec_entry_t e);          // the overlays 04A, 039 (rmwi) and 04E: op [m],r; op [m],imm; NOT NEG INC DEC [m]
    pb_rmw_opcode = !e.has_0f && (e.modrm[7:6] != 2'b11) &&
        (((e.opcode[7:6] == 2'b00) && (e.opcode[2:1] == 2'b00) && (e.opcode[5:3] != 3'b111)) ||
         ((e.opcode[7:2] == 6'b100000) && (e.modrm[5:3] != 3'b111)) ||                                                       // (rmwi)
         ((e.opcode[7:1] == 7'b1111011) && (e.modrm[5:4] == 2'b01)) || ((e.opcode[7:1] == 7'b1111111) && (e.modrm[5:4] == 2'b00)));
endfunction
`ifdef P2I_CORE_FAST
wire pbn_rmw = pbn_type_m && pb_rmw_opcode(pb_next_instr) && !rmwsl_off_sim;
`else
wire pbn_rmw = 1'b0;
`endif
wire pbn_rmw_ld = pbn_rmw && !tf_issue && (issue_recipe.commit_sel == RECIPE_COMMIT_MEM) && !d2_x87m && !issue_recipe.writes_flags &&
    !alu_tok_ex && !mem_hazard && !shift_hazard && !d2_ret &&
    !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]) && (rmwsl_break_sim != 4'd3));
wire pb_b1_from_ldrmw = ldi_ns && pb_load_ns && pbn_rmw_ld;
// P2i Lab (rmw2b, 2026-12-30): A READ-MODIFY-WRITE BEHIND ONE THAT GOES AS A DIRECT LOAD (d2_st) MAY TAKE THAT ONE'S LAST CLOCK. For the rules above the first one is a load that writes
// the flags, and the second one a recipe of the microcode: it waited for the RNI delay slot, the clock of the first one's store. The right is held for the load's end like B1a's and B1m's
// (b1m_ld_r, ldh_ok_r); whether the second one goes as a direct load too is asked in that clock (z486.sv rmw1_ngc, rmw1_oko): only then does it issue, and its flags are read two clocks later.
// +p2i_rmw2b_off (simulation): as before.
logic rmw2b_off3_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmw2b_off")) rmw2b_off3_sim = 1'b1;
// synthesis translate_on
wire pb_b1r_from_st = ldi_ns && d2_st && !tf_issue && pb_load_ns && pbn_rmw && !mem_hazard && !shift_hazard && !rmw2b_off3_sim;
// P2i Lab (rmwh, 2026-12-30): A READ-MODIFY-WRITE THAT GOES AS A DIRECT LOAD FOLLOWS LIKE CMP [m],r. The rules above take it for a recipe of the microcode, whose first word reads the flags and may
// read any register; but the token (d2_cls.st: ADD OR AND SUB XOR INC DEC [m]) reads its register in EX, forwarded, and the flags (the carry that INC and DEC keep) in its write-back, two clocks
// after its issue, from the forwarded flags. So it has more rights than its routine: the first word of any direct load that is not a read-modify-write itself, also one that writes flags or follows
// one (pb_b1s_ld), the retire word of an ALU load whose register it reads (pb_b1s_lc, as B1a), and the word of any
// other single instruction (pb_b1s_ws: a store, a push, a register instruction that writes flags) by the rule of an ordinary load (pbn_safe). Whether it goes as
// a token is known in D2 only: pb_sto_r says that the right holds for a token alone (z486.sv: pb_lr_none, iss_sln, iss_sen); else it waits for the RNI delay slot, as before.
// +p2i_rmwh_off (simulation): as before. +p2i_rmwh_break=N (simulation only, broken versions): 1, the right holds for its routine too; 2, the register that an ALU load writes is not asked for;
// 3, nor the one that an older load of the microcode still writes.
logic       rmwh_off_sim = 1'b0;
logic [1:0] rmwh_brk_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_rmwh_off")) rmwh_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_rmwh_break=%d", rmwh_brk_sim)) rmwh_brk_sim = 2'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire pbn_st = pbn_rmw && !rmwh_off_sim && ((pb_next_instr.opcode[7:6] == 2'b00) ? (pb_next_instr.opcode[5:4] != 2'b01) :          // not ADC, SBB
                                           (pb_next_instr.opcode[7:2] == 6'b100000) ? (pb_next_instr.modrm[5:4] != 2'b01) :
                                           (pb_next_instr.opcode[7:1] == 7'b1111111));                                                // not NOT, NEG
`else
wire pbn_st = 1'b0;
`endif
wire pbs_ld    = pbn_st && !tf_issue && !d2_st && !d2_x87m && !d2_ret && !mem_hazard && !shift_hazard && !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]));
wire pbs_conf  = issue_recipe.writes_flags && pb_reads(pb_next_instr, issue_load_widx, 1'b0) && (rmwh_brk_sim != 2'd2);
wire pbs_ws    = pbn_st && !tf_issue && !d2_direct && !pbn_shift_conf &&
                 !ea_conflict(pred1_we, pred1_widx, pb_next_ea, pb_next_instr, issue_recipe.commit_sel == RECIPE_COMMIT_ESP) &&
                 !(mem_hazard && (pb_next_ea.base_sel[mem_widx] || pb_next_ea.index_sel[mem_widx] || pb_reads(pb_next_instr, mem_widx, 1'b0)) && (rmwh_brk_sim != 2'd3));
wire pb_b1s_ld = ldi_ns && pb_load_ns && pbs_ld && !pbs_conf;
wire pb_b1s_lc = ldi_ns && pb_load_ns && pbs_ld && pbs_conf;
wire pb_b1s_ws = issue_hardwired && !issue_recipe.multi_ustep && !issue_recipe.jcc && pb_load_ns && pbs_ws;
// P2i Lab (dl, the Fast core): behind an x87 m32 form that goes as a direct load (data_access.sv "P2i Lab (dl"), a direct x87 instruction
// may take the load's first word: the load names no register, and nothing issues behind it before it hits; its limit's fault
// comes in the clock after, in which the successor's word does not run and gives no command (x87_unit.sv dl_flt).
wire pb_b1_from_dl = ldi_ns && d2_x87m && !tf_issue && pb_load_ns && pbn_type_m && pbn_x87d && !mem_hazard && !shift_hazard;
// P2i Lab (B1a): a hardwired successor that reads the destination of a direct ALU load (ADD
// r,[m] and the like: pbn_load_alu_conf) may not take the load's first word, whose slot would
// read the register a clock before the M3 result is written; it waited for the clock after the
// load's retire word, so ADD EDX,[ESI] feeding the next instruction took 3 clocks where an i486
// takes 2. It may take the retire word: the M3 result is written by the edge that ends that
// word (load_wb_valid in data_unit), before the successor's first word reads the register file
// or its direct-load capture takes the destination. The same eligibility as B1 behind a load
// (pbn_safe: no flag reader but a Jcc or the Fast core's ADC / SBB, no EA conflict; a D2 address on the ALU load's
// destination is held by d2_vipt_ea_hazard), carried to the retire word by b1m_ld_r as for B1m.
wire pb_b1a_from_load = ldi_ns && !tf_issue && !b1a_off_sim &&
    pb_load_ns && pbn_type && pbn_safe && pbn_load_alu_conf &&
    !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4])) &&
    !d2_ret;
// x87ds, broken version 2 (+p2i_x87ds_break=2, simulation only): a direct x87 instruction takes a
// direct load's first word, where the load may still miss and fault.
wire x87ds_brk_ld = pbn_x87d && (x87ds_break_sim == 4'd2) && ldi_ns && !tf_issue &&
    pb_load_ns && !d2_ret &&
    !(d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]));
// P2i Lab (x87sl, the Fast core, the Fast setting only): the successor of a one-word x87 register overlay (B30) or of a
// direct m32 load or arithmetic form (9C5, 9C6) takes the last word's cycle instead of the RNI delay slot behind it, a
// word that writes nothing. Neither overlay writes a GPR, a flag or ESP, so a hardwired successor follows the B1 rules
// (pbn_safe) and a microcode one, a direct x87 one included, the B1m rules (no deferred load or shift commit; behind an
// older flag writer, alu_tok_ex, only a first word that leaves EFLAGS alone). The eligibility is taken at the issue, with
// the successor entering D2, and held with the instruction; the slot is taken only in the cycle in which the x87 one is
// over: it went direct and its command is in the bridge or goes there (x87_reg_go), or its operand goes to x87_control
// (x87_mem_go: read, checked, every exception masked). So nothing older can fault any more, a form that falls back to the
// 80386 routine keeps its delay slot, and the pointers are written in that cycle from registers.
// Not a register form behind a register form whose command goes through the bridge: the bridge takes one command in two
// cycles, and BUSY# does not show the first one's command yet (under an unmasked exception the second would go before its
// #MF). WAIT is no such successor.
// P2i Lab (xrr, 2026-12-16): but behind one whose command goes into x87_control's queue in this very cycle (x87_reg_dq: xq2;
// every exception is masked then, and the queue takes a command in every cycle): 55 % of the cycles that Quake still
// waited behind x87 register forms, FXCH beside FADDP above all. x87sl_rr_r: that pair. +p2i_xrr_off (simulation): not.
// P2i Lab (rgiss): and behind one whose command went there at its issue (x87_reg_iss): that one is a plain predecessor.
// +p2i_x87sl_off (simulation): off; +p2i_x87sl_break=N (broken versions for the checks): 1, a register form behind a
// register form too; 2, the slot without the test that the instruction is over; 3 (x87_control),
// an m32 form's slot under unmasked exceptions too.
logic       x87sl_off_sim = 1'b0;
logic [3:0] x87sl_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_x87sl_off")) x87sl_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_x87sl_break=%d", x87sl_break_sim)) x87sl_break_sim = 4'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire x87sl_on = !x87sl_off_sim;
`else
wire x87sl_on = 1'b0;
`endif
wire pbn_x87r = !pb_next_instr.has_0f && (pb_next_instr.opcode[7:3] == 5'b11011) &&
                (pb_next_instr.modrm[7:6] == 2'b11) && (x87sl_break_sim != 4'd1);
logic       xrr_off_sim = 1'b0;
// synthesis translate_off
initial if ($test$plusargs("p2i_xrr_off")) xrr_off_sim = 1'b1;
// synthesis translate_on
wire x87sl_elig = x87sl_on && !issue_dl && (x87sl_mem || (x87sl_reg && (!pbn_x87r || !xrr_off_sim))) && !tf_issue && pb_load_ns &&
    ((pbn_type && pbn_safe) ||
     (pbn_type_m && !mem_hazard && !shift_hazard &&
      (!pred_writes_flags || pb_b1m_noflag(pb_next_instr) || pbn_x87d)));
wire pb_b1_from_x87 = x87sl_elig;
// P2i Lab (tim25, timing only, 2026-12-31): WHAT STANDS IN THE WAY HAS A REGISTER OF ITS OWN. Each reason for the next instruction's right asks whether that instruction reads what the instruction in D2 writes: its address
// (ea_conflict), a deferred load's register, a shift's, ESP behind a POP. The next instruction comes from D1's decoder, the last signal of its clock, and the compares stood in front of every reason, their OR and the
// issue: the slowest ways of seven compiles in nine (14.7 ns). Now the reasons without their compares (pbe_*) go into one register, all the compares into another (pb_cf_r), and one gate behind them joins them: nothing slow
// begins at these registers. One conflict bit serves all reasons: what it asks beyond a reason's own compares cannot be true beside that reason (a deferred load or shift: such a reason asks for none; a shift in D2 is
// neither a register instruction without a commit nor a load; ESP: only a direct POP; an address behind a direct load: its successors by the microcode's rule are not asked, as before).
// Checks "P2I PBOK" and "P2I TIM25" (simulation): all these registers against the former ones, every clock. +p2i_tim25_break=N (simulation only, broken versions for them): 3, an address conflict is not seen; 4, a shift's
// is not; 5, a deferred load's is not; 6, ESP behind a POP is not; 7, the kept right of a token alone (pb_sto_r) forgets what stood in its way.
wire pbc_ea  = ea_conflict(pred1_we, pred1_widx, pb_next_ea, pb_next_instr, issue_recipe.commit_sel == RECIPE_COMMIT_ESP) && (tim25_brk_sim != 4'd3);
wire pbc_mem = mem_hazard && (pb_next_ea.base_sel[mem_widx] || pb_next_ea.index_sel[mem_widx] || pb_reads(pb_next_instr, mem_widx, pbncmp_break_sim)) &&
               !((rmwh_brk_sim == 2'd3) && pbn_st) && (tim25_brk_sim != 4'd5);
wire pbc_pop = d2_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]) && !((rmwsl_break_sim == 4'd3) && pbn_rmw) && (tim25_brk_sim != 4'd6);
`Z486_KEEP_NODE wire pbh_cf = (pbc_ea && ((pbn_type && pbn_uses_ea) || (pbn_type_m && !ldi_ns))) || pbc_mem || (pbn_shift_conf && (tim25_brk_sim != 4'd4)) || pbc_pop;
wire pbn_fl_t = !pbn_reads_flags || !pred_writes_flags || pbn_jcc || pbn_cfrd;                       // the flags' part of pbn_safe, of pbn_safe_m
wire pbn_fl_m = !pred_writes_flags || pb_b1m_noflag(pb_next_instr) || pbn_x87d;
wire pbe_iss = issue_hardwired && ((!issue_recipe.multi_ustep && !issue_recipe.jcc) || (issue_recipe.jcc && !jcc_unsafe) || bt_v) && !tf_issue && (bt_v ? bt_rdy : pb_load_ns);
wire pbe_1   = pbe_iss && ((pbn_type && pbn_fl_t) ||
                           (pbn_type_m && (pred_regonly || (pred_store && !pbn_x87d) || x87ds_brk_st) && !mem_hazard && !shift_hazard && pbn_fl_m));                          // pb_b1_from_issue
wire pbe_2   = ldi_ns && !tf_issue && pb_load_ns && pbn_type && pbn_fl_t && !(pbn_load_alu_conf && !b1a_break_sim) && !d2_ret;                                             // pb_b1_from_load
wire pbe_x87 = x87sl_on && !issue_dl && (x87sl_mem || (x87sl_reg && (!pbn_x87r || !xrr_off_sim))) && !tf_issue && pb_load_ns;                                              // x87sl_elig
wire pbe_4   = pbe_x87 && pbn_type && pbn_fl_t;
wire pbx_4   = pbe_x87 && pbn_type_m && !mem_hazard && !shift_hazard && pbn_fl_m;
wire pbe_6   = ldi_ns && pb_load_ns && pbn_rmw && !tf_issue && (issue_recipe.commit_sel == RECIPE_COMMIT_MEM) && !d2_x87m && !issue_recipe.writes_flags && !alu_tok_ex &&
               !mem_hazard && !shift_hazard && !d2_ret;                                                                                                                  // pb_b1_from_ldrmw
wire pbe_sl  = ldi_ns && pb_load_ns && pbn_st && !tf_issue && !d2_st && !d2_x87m && !d2_ret && !mem_hazard && !shift_hazard;                                               // pb_b1s_ld, pb_b1s_lc (pbs_conf)
wire pbe_sw  = issue_hardwired && !issue_recipe.multi_ustep && !issue_recipe.jcc && pb_load_ns && pbn_st && !tf_issue && !d2_direct;                                       // pb_b1s_ws
wire pbe_lm  = ldi_ns && !tf_issue && pb_load_ns && pbn_type_m && !b1m_ld_off_sim && ((issue_recipe.commit_sel == RECIPE_COMMIT_MEM) || d2_x87m) &&
               !issue_recipe.writes_flags && !mem_hazard && !shift_hazard && !d2_ret;                                                                                    // pb_b1m_from_load
wire pbe_la  = ldi_ns && !tf_issue && !b1a_off_sim && pb_load_ns && pbn_type && pbn_fl_t && pbn_load_alu_conf && !d2_ret;                                                   // pb_b1a_from_load
reg  pb_okx_r, pb_okc_r, pb_okr_r;                                               // the right without a compare, with one, behind a read-modify-write's operand
reg  bmx_r, bmc_r, xsx_r, xsc_r, sto_x_r, sto_c_r;                               // the same for b1m_ld_r, x87sl_ok_r, pb_sto_r
wire  x87sl_ok_r = xsx_r || (xsc_r && !pb_cf_r);       // the x87 instruction in execution may give its last cycle to the skeleton (tim25)
logic x87sl_rr_r;       // ...and both are register forms (xrr)
wire  x87sl_slot = x87sl_ok_r && ((x87_reg_go && (!x87sl_rr_r || x87_reg_dq)) || x87_mem_go ||
                                  (x87sl_break_sim == 4'd2)) && i_rni;
wire  pb_b1_ok_r = pb_okx_r || (pb_okc_r && !pb_cf_r) || (pb_okr_r && !rmw2_nr_r);       // (tim25)
logic pb_load_slot_r;   // the executing word is a direct load's first word
// P2i Lab (ldslot, the Fast core only, 2026-12-23): the next instruction issues beside a direct load that hits, in the clock of the hit.
// The right to that slot (pb_b1_ok_r with pb_load_slot_r) used to last one clock, the load's first: beside a load whose tags are read
// a clock or more later (the cache served a store or another load) no instruction ever issued, its successor waited for the retire
// word. The right now stays while the load waits: nothing runs meanwhile (vipt_load_exec_block) and nothing issues without the hit
// (z486.sv iss_h), which asks the very same things in a late clock as in the first. It ends with the retire word, which has its own
// right (ldh_ok_r); should that word ever fall in a stalled clock (by reading it cannot), with the delay slot. A microcode successor and a reader of the loaded
// register (b1m_ld_r) wait for the retire word as before: they have no pb_b1_ok_r.
// +p2i_ldslot_off (simulation): one clock, as before. +p2i_ldslot_break=N (simulation only, broken versions for the checks): 1, the
// slot stays for b1m_ld_r's successors too; 2, it stays in the delay slot.
logic       ldslot_off_sim = 1'b0;
logic [1:0] ldslot_break_sim = 2'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ldslot_off")) ldslot_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_ldslot_break=%d", ldslot_break_sim)) ldslot_break_sim = 2'd0;
// synthesis translate_on
`ifdef P2I_CORE_FAST
wire ldslot_on = !ldslot_off_sim;
`else
wire ldslot_on = 1'b0;
`endif
wire  b1m_ld_r = bmx_r || (bmc_r && !pb_cf_r);         //   and a microcode successor (B1m) or an ALU load's reader (B1a) waits for its retire word (tim25)
// (pbok) the next states of the first two in the clocks that load them
wire ldslot_open = pb_load_slot_r && ((!load_wb_retire && (!i_rni_delay || (ldslot_break_sim == 2'd2))) || !ldslot_on);      // (ldslot)
// The slot's own rule (pb_issue_ns) does not know whether the load hits: it says yes in every clock of the wait. The right ends with an issue.
wire ldslot_taken = !ldslot_on && pb_issue_ns && !branch_redirect_ns;             // (pbhit: and with an issue)
wire pbok_kept = (pb_b1_ok_r || b1m_ld_r) && ldslot_open && !ldslot_taken;
wire pbok_keep = pbok_kept || pb_b1_from_multi || pb_b1_from_rmw;                 //   if nothing issues (rmw2)
wire pbok_fl   = flush_ns && (pbok_break_sim != 2'd1);
// synthesis translate_off
// the former forms, for the checks (tim25)
wire                 pbh_ok1 = pb_b1_from_issue || pb_b1_from_load || x87ds_brk_ld || pb_b1_from_x87 || pb_b1_from_dl || pb_b1_from_ldrmw || pb_b1s_ld || pb_b1s_ws ||      // (rmwh)
                               (pbok_kept && !pbok_fl && (!ldslot_on || (pbhit_break_sim == 2'd1)));
always @(posedge clk) if (reset_n && bt_v && i_issue && (!issue_hardwired || (issue_recipe.jcc && jcc_unsafe && !issue_instr.loop1)))
    $fatal(1, "P2I BRT1 MISMATCH: a guessed branch issues without a word of its own (hardwired %b, flags unsafe %b)", issue_hardwired, jcc_unsafe);
// synthesis translate_on
// synthesis translate_off
wire                 pbh_ok0 = pbok_keep && !pbok_fl;
// synthesis translate_on
`Z486_KEEP_NODE wire pbh_c1 = pbe_1 || pbe_2 || pbe_4 || pbe_6 || (pbe_sl && !pbs_conf) || pbe_sw;                                           // (tim25) if D2 issues: rights that a conflict takes away
`Z486_KEEP_NODE wire pbh_x1 = x87ds_brk_ld || pbx_4 || pb_b1_from_dl || (pbok_kept && !pbok_fl && (!ldslot_on || (pbhit_break_sim == 2'd1)));  //   the others
`Z486_KEEP_NODE wire pbh_x0 = (pbok_kept || pb_b1_from_multi) && !pbok_fl;                                                                    //   if nothing issues
`Z486_KEEP_NODE wire pbh_r0 = pb_b1_from_rmw0 && !pbok_fl;                                                                                    //   the same, behind a read-modify-write's operand (rmw2_nr_r)
assign bt_pokc = pbh_c1;
assign bt_pokx = pbh_x1;
`Z486_KEEP_NODE wire pbh_ld0 = ldslot_on && ldslot_open && (pb_b1_ok_r || (b1m_ld_r && (ldslot_break_sim == 2'd1)));      // (ldslot)
`Z486_KEEP_NODE wire pbh_bc1 = pbe_lm || pbe_la || (pbe_sl && pbs_conf);                                                                      // (rmw2b; tim25)
`Z486_KEEP_NODE wire pbh_st1 = (pbe_sl || pbe_sw) && !pbe_1 && !pbe_6 && (rmwh_brk_sim != 2'd1);
assign pb_sto_r = sto_x_r || (sto_c_r && !pb_cf_r);
always_ff @(posedge clk)                                                                       // P2i Lab (rmwh): set and cleared by an issue alone; it counts only beside a right
    if (!reset_n) begin
        sto_x_r <= 1'b0;
        sto_c_r <= 1'b0;
    end else if (!stall) begin                                                                 // (tim25: a clock without an issue keeps the answer, with what stood in its way)
        sto_x_r <= !iss_ns && ((tim25_brk_sim == 4'd7) ? (sto_x_r || sto_c_r) : pb_sto_r);
        sto_c_r <= iss_ns && pbh_st1;
    end
always_ff @(posedge clk) if (!stall) pb_cf_r <= pbh_cf;                                          // (tim25) for all of these registers; it means nothing beside a 0
always_ff @(posedge clk) begin
    if (!reset_n || flush_st || any_fault_issue || rmw_fallback_delay) begin   // (rmw1: a read-modify-write that takes its routine holds no slot open) P2i Lab (divlate, timing only): without a division's overflow: nothing issues in its clock, the first four are 0 and the fifth is read with the fourth
        pb_okx_r <= 1'b0;
        pb_okc_r <= 1'b0;
        pb_okr_r <= 1'b0;
        pb_load_slot_r <= 1'b0;
        bmx_r <= 1'b0;
        bmc_r <= 1'b0;
        xsx_r <= 1'b0;
        xsc_r <= 1'b0;
        x87sl_rr_r <= 1'b0;
    end else if (!stall) begin
        // A successor that waits out its EA interlock on the load's first
        // word stays eligible for the load's retire word.
        pb_okx_r <= iss_ns ? pbh_x1 : pbh_x0;                                             // (pbhit; tim25)
        pb_okc_r <= iss_ns && pbh_c1;
        pb_okr_r <= !iss_ns && pbh_r0;
        pb_load_slot_r <= iss_ns ? ldi_ns : pbh_ld0;
        bmx_r <= iss_ns && pb_b1r_from_st;
        bmc_r <= iss_ns && pbh_bc1;
        xsx_r <= iss_ns && pbx_4;
        xsc_r <= iss_ns && pbe_4;
        x87sl_rr_r <= x87sl_reg && pbn_x87r && !x87_reg_iss && !flush_ns;                 // (rgiss)
    end else if (rmw2_d && load_wb_retire) begin                         // P2i Lab (rmw1): the load behind a read-modify-write ends while that one's store waits, so in a clock that stalls:
        pb_okx_r <= 1'b0;                                                //   its slot is gone, and the word that is there belongs to nobody (slot_stale, below)
        pb_okc_r <= 1'b0;
        pb_okr_r <= 1'b0;
        pb_load_slot_r <= 1'b0;
        bmx_r <= 1'b0;
        bmc_r <= 1'b0;
    end
end
// synthesis translate_off
logic   p2i_sto_old = 1'b0;                                                      // "P2I TIM25": the former pb_sto_r
longint p2i_t25_n [0:4] = '{default: 0};
always_ff @(posedge clk) begin
    if (!reset_n) p2i_sto_old <= 1'b0;
    else if (!stall && iss_ns) p2i_sto_old <= (pb_b1s_ld || pb_b1s_lc || pb_b1s_ws) && !pb_b1_from_issue && !pb_b1_from_ldrmw && (rmwh_brk_sim != 2'd1);
    if (reset_n && (p2i_sto_old !== pb_sto_r)) $fatal(1, "P2I TIM25 MISMATCH: a token alone has the right %b, before %b (%b %b, conflict %b)", pb_sto_r, p2i_sto_old, sto_x_r, sto_c_r, pb_cf_r);
    if (reset_n && (pb_okc_r || bmc_r || xsc_r)) p2i_t25_n[pb_cf_r ? 1 : 0] <= p2i_t25_n[pb_cf_r ? 1 : 0] + 1;
    if (reset_n && sto_c_r && pb_cf_r) p2i_t25_n[2] <= p2i_t25_n[2] + 1;
    if (reset_n && rmw2_ok0_r) p2i_t25_n[rmw2_nr_r ? 4 : 3] <= p2i_t25_n[rmw2_nr_r ? 4 : 3] + 1;
end
final $display("[hardwired_control] tim25 coverage: clocks with a right that nothing takes away %0d, that a conflict takes away %0d (a token's %0d); behind a read-modify-write's operand %0d, too near %0d", p2i_t25_n[0],
               p2i_t25_n[1], p2i_t25_n[2], p2i_t25_n[3], p2i_t25_n[4]);
// "P2I PBOK": the registers as they were written before, beside the new ones
wire p2i_pbk_sm  = (pred_regonly || (!b1m_st_off_sim && !load_pipe_issue && !issue_recipe.writes_flags && !issue_recipe.writes_srcreg &&
                                     (((issue_instr.recipe_early == RECIPE_EARLY_STORE) && (issue_recipe.commit_sel == RECIPE_COMMIT_NONE)) ||
                                      ((issue_instr.recipe_early == RECIPE_EARLY_STACK) && (issue_recipe.commit_sel == RECIPE_COMMIT_ESP))) && !pbn_x87d) ||
                    (pbn_x87d && (x87ds_break_sim == 4'd1) && !load_pipe_issue &&
                     ((issue_instr.recipe_early == RECIPE_EARLY_STORE) || (issue_instr.recipe_early == RECIPE_EARLY_STACK)))) &&
    !mem_hazard && !shift_hazard &&
    !ea_conflict(pred1_we, pred1_widx, pb_next_ea, pb_next_instr, issue_recipe.commit_sel == RECIPE_COMMIT_ESP) &&
    (!pred_writes_flags || pb_b1m_noflag(pb_next_instr) || pbn_x87d);
wire p2i_pbk_pop = load_pipe_pop && (pb_next_ea.base_sel[4] || pb_next_ea.index_sel[4]);
wire p2i_pbk_i   = i_issue && issue_hardwired && ((!issue_recipe.multi_ustep && !issue_recipe.jcc) || (issue_recipe.jcc && !jcc_unsafe) || bt_v) &&
                   !tf_issue && (bt_v ? bt_rdy : pb_load) && ((pbn_type && pbn_safe) || (pbn_type_m && p2i_pbk_sm));
wire p2i_pbk_m   = recipe_state.hardwired && recipe_state.multi_ustep && uc_exec && uc_next_rni_a && !i_issue && !i_rni_delay && !q_flush &&      // (pbnx)
                   pb_valid && skel_type && head_issue_safe;
wire p2i_pbk_l   = load_pipe_issue && !tf_issue && pb_load && pbn_type && pbn_safe && !(pbn_load_alu_conf && !b1a_break_sim) && !p2i_pbk_pop &&
                   !load_pipe_ret;
wire p2i_pbk_bl  = pbn_x87d && (x87ds_break_sim == 4'd2) && load_pipe_issue && !tf_issue && pb_load && !load_pipe_ret && !p2i_pbk_pop;
wire p2i_pbk_dl  = load_pipe_x87 && !tf_issue && pb_load && pbn_type_m && pbn_x87d && !mem_hazard && !shift_hazard;
wire p2i_pbk_lm  = load_pipe_issue && !tf_issue && pb_load && pbn_type_m && !b1m_ld_off_sim &&
                   ((issue_recipe.commit_sel == RECIPE_COMMIT_MEM) || load_pipe_x87) &&
                   !issue_recipe.writes_flags && !mem_hazard && !shift_hazard && !load_pipe_ret && !p2i_pbk_pop;
wire p2i_pbk_la  = load_pipe_issue && !tf_issue && !b1a_off_sim && pb_load && pbn_type && pbn_safe && pbn_load_alu_conf && !p2i_pbk_pop &&
                   !load_pipe_ret;
wire p2i_pbk_x   = i_issue && x87sl_on && !issue_dl && (x87sl_mem || (x87sl_reg && (!pbn_x87r || !xrr_off_sim))) && !tf_issue && pb_load &&
                   ((pbn_type && pbn_safe) || (pbn_type_m && !mem_hazard && !shift_hazard &&
                                               (!pred_writes_flags || pb_b1m_noflag(pb_next_instr) || pbn_x87d)));
wire p2i_pbk_sl  = load_pipe_issue && pb_load && pbs_ld;                                                                    // (rmwh)
wire p2i_pbk_sw  = i_issue && issue_hardwired && !issue_recipe.multi_ustep && !issue_recipe.jcc && pb_load && pbs_ws;
wire p2i_pbk_ls  = load_pipe_issue && d2_st && !tf_issue && pb_load && pbn_rmw && !mem_hazard && !shift_hazard && !rmw2b_off3_sim;          // (rmw2b)
logic [4:0] p2i_pbk_r;                  // {pb_b1_ok_r, pb_load_slot_r, b1m_ld_r, x87sl_ok_r, x87sl_rr_r}
wire        p2i_pbk_open = p2i_pbk_r[3] && (!ldslot_on || (!load_wb_retire && (!i_rni_delay || (ldslot_break_sim == 2'd2))));      // (ldslot)
longint     p2i_pbk_n[3];
initial for (int k = 0; k < 3; k++) p2i_pbk_n[k] = 0;
longint p2i_rsl_n = 0;
longint p2i_rwh_n [0:3];                                                                        // (rmwh)
initial for (int k = 0; k < 4; k++) p2i_rwh_n[k] = 0;
always @(posedge clk) if (reset_n && !stall && !any_fault && !flush_st) begin
    if (iss_ns && pb_b1s_ld && !pb_b1_from_ldrmw) p2i_rwh_n[0] <= p2i_rwh_n[0] + 1;
    if (iss_ns && pb_b1s_lc) p2i_rwh_n[1] <= p2i_rwh_n[1] + 1;
    if (iss_ns && pb_b1s_ws && !pb_b1_from_issue) p2i_rwh_n[2] <= p2i_rwh_n[2] + 1;
    if (iss_ns && d2_st && pb_sto_r) p2i_rwh_n[3] <= p2i_rwh_n[3] + 1;
end
final if (p2i_rwh_n[0] + p2i_rwh_n[1] + p2i_rwh_n[2] != 0)
    $display("[hardwired_control] rmwh coverage: rights for a token alone: a load's first word %0d, an ALU load's retire word %0d, another instruction's word %0d; such tokens that issued %0d", p2i_rwh_n[0], p2i_rwh_n[1],
             p2i_rwh_n[2], p2i_rwh_n[3]);
always @(posedge clk) if (reset_n && !stall && iss_ns && pb_b1_from_ldrmw) p2i_rsl_n <= p2i_rsl_n + 1;
final $display("[hardwired_control] rmwsl coverage: read-modify-writes with the right to a load's first word %0d", p2i_rsl_n);
always_ff @(posedge clk) begin
    if (!reset_n || q_flush || any_fault || rmw_fallback_delay) p2i_pbk_r <= 5'd0;                    // (rmw1)
    else if (stall && rmw2_d && load_wb_retire) p2i_pbk_r[4:2] <= 3'd0;                               // (rmw1: the end of a load in a clock that stalls)
    else if (!stall)
        p2i_pbk_r <= {(p2i_pbk_sl && !pbs_conf) || p2i_pbk_sw || p2i_pbk_i || p2i_pbk_m || p2i_pbk_l || p2i_pbk_bl || p2i_pbk_x || p2i_pbk_dl || (load_pipe_issue && pb_load && pbn_rmw_ld) || (!i_issue && pb_b1_from_rmw) || ((p2i_pbk_r[4] || p2i_pbk_r[2]) && p2i_pbk_open && !(ldslot_on ? i_issue : pb_issue)),
                      load_pipe_issue || (ldslot_on && p2i_pbk_open && (p2i_pbk_r[4] || (p2i_pbk_r[2] && (ldslot_break_sim == 2'd1))) && !i_issue),
                      p2i_pbk_lm || p2i_pbk_la || p2i_pbk_ls || (p2i_pbk_sl && pbs_conf), p2i_pbk_x, x87sl_reg && pbn_x87r && !x87_reg_iss};      // (rgiss)
    if (reset_n && ((p2i_pbk_r[4:1] !== {pb_b1_ok_r, pb_load_slot_r, b1m_ld_r, x87sl_ok_r}) || (x87sl_ok_r && (p2i_pbk_r[0] !== x87sl_rr_r))))      // (x87sl_rr_r is read with x87sl_ok_r)
        $fatal(1, "P2I PBOK MISMATCH: slot registers %b, before %b", {pb_b1_ok_r, pb_load_slot_r, b1m_ld_r, x87sl_ok_r, x87sl_rr_r}, p2i_pbk_r);
    if (reset_n && !stall && !any_fault && !flush_st && (iss_ns !== i_issue))
        $fatal(1, "P2I PBOK MISMATCH: the issue as if nothing stalled %b, the issue %b", iss_ns, i_issue);
    if (reset_n && stall && iss_ns) p2i_pbk_n[0] <= p2i_pbk_n[0] + 1;
    if (reset_n && !stall && flush_ns && pbok_keep) p2i_pbk_n[1] <= p2i_pbk_n[1] + 1;
    if (reset_n && !stall && any_fault && iss_ns) p2i_pbk_n[2] <= p2i_pbk_n[2] + 1;
end
longint p2i_pbh_n [0:3] = '{default: 0};                                          // P2i Lab (pbhit)
always @(posedge clk) if (reset_n && !stall && !any_fault && !flush_st) begin
    if (iss_ns && pbh_ok1) p2i_pbh_n[0] <= p2i_pbh_n[0] + 1;
    if (!iss_ns && pbh_ok0) p2i_pbh_n[1] <= p2i_pbh_n[1] + 1;
    if (iss_ns && pbh_ok0 && !pbh_ok1) p2i_pbh_n[2] <= p2i_pbh_n[2] + 1;
    if (!iss_ns && pb_b1_from_multi && !pbok_fl) p2i_pbh_n[3] <= p2i_pbh_n[3] + 1;
end
final $display("[hardwired_control] pbhit coverage: rights given by an issue %0d, without one %0d (a recipe's last word %0d), ended by an issue %0d", p2i_pbh_n[0],
               p2i_pbh_n[1], p2i_pbh_n[3], p2i_pbh_n[2]);
final $display("[hardwired_control] pbok coverage: stalled issues %0d, flushes beside a slot to keep %0d, faults beside an issue %0d",
               p2i_pbk_n[0], p2i_pbk_n[1], p2i_pbk_n[2]);
// "P2I PBNX": port A's and port B's words give different answers only when port B's is taken without an issue (a direct POP's first
// word, a RET waits in D2). In the next clock the right to the slot then changes nothing: the load retires and the kept right
// (ldh_ok_r) says yes, or the word that holds the place does not run
logic   p2i_pbnx_r = 1'b0;
longint p2i_pbnx_n = 0;
always_ff @(posedge clk) begin
    if (!reset_n || flush_st || any_fault) p2i_pbnx_r <= 1'b0;
    else if (!stall)
        p2i_pbnx_r <= recipe_state.hardwired && recipe_state.multi_ustep && uc_exec_ns && (uc_next_rni !== uc_next_rni_a) && !iss_b &&
                      !i_rni_delay && pb_valid && skel_type && head_issue_safe && !pbok_fl;
    if (reset_n && p2i_pbnx_r) begin
        p2i_pbnx_n <= p2i_pbnx_n + 1;
        if (!(i_rni_delay || (load_wb_retire ? ldh_ok_r : !uc_exec_ns)))
            $fatal(1, "P2I PBNX MISMATCH: the right to the slot differs and matters (retire %b kept %b word %b)", load_wb_retire, ldh_ok_r, uc_exec_ns);
    end
end
final $display("[hardwired_control] pbnx coverage: clocks in which the two ports' answers differed %0d", p2i_pbnx_n);
// synthesis translate_on

// P2i Lab (ldhold, the Fast core only, 2026-12-15): the eligibility for a direct load's retire word
// used to last one clock, the retire word of a hit. A load that misses (or waits in the replay slot)
// retires later: its successor then waited for the RNI delay slot, a clock more. ldh_ok_r keeps it
// until the load's retire word, the only cycle in which it counts: the hazards tested at the load's
// issue are between these two instructions (D2 keeps the successor), and a pending deferred commit
// can only end meanwhile. Every condition of that word (interrupt, trap, throttle, EA interlock,
// payload) is tested there, as for a hit. Any issue clears it.
// +p2i_ldhold_off (simulation only): as before. +p2i_ldhold_break=1 (simulation only, a broken
// version for the check): any instruction in D2 may take the retire word of a load that missed.
`ifdef P2I_CORE_FAST
localparam bit LDHOLD = 1'b1;
`else
localparam bit LDHOLD = 1'b0;
`endif
logic       ldhold_off_sim = 1'b0;
logic [3:0] ldhold_break_sim = 4'd0;
// synthesis translate_off
initial if ($test$plusargs("p2i_ldhold_off")) ldhold_off_sim = 1'b1;
initial if (!$value$plusargs("p2i_ldhold_break=%d", ldhold_break_sim)) ldhold_break_sim = 4'd0;
// synthesis translate_on
logic ldh_ok_r;
always_ff @(posedge clk) begin                                  // (pbok: the stall is the enable alone here too)
    if (!reset_n || flush_st || any_fault || load_wb_retire || rmw_fallback_delay)               // (rmw1)
        ldh_ok_r <= 1'b0;
    else if (!stall && (iss_ns || flush_ns || (pb_load_slot_r && (pb_b1_ok_r || b1m_ld_r || (ldhold_break_sim != 4'd0)))))
        ldh_ok_r <= LDHOLD && !ldhold_off_sim && !iss_ns && !flush_ns;
end
// synthesis translate_off
logic p2i_ldh_r;
always_ff @(posedge clk) begin
    if (!reset_n || q_flush || any_fault || i_issue || load_wb_retire || rmw_fallback_delay) p2i_ldh_r <= 1'b0;             // (rmw1)
    else if (!stall && pb_load_slot_r && (pb_b1_ok_r || b1m_ld_r || (ldhold_break_sim != 4'd0))) p2i_ldh_r <= LDHOLD && !ldhold_off_sim;
    if (reset_n && (p2i_ldh_r !== ldh_ok_r)) $fatal(1, "P2I PBOK MISMATCH: the kept eligibility %b, before %b", ldh_ok_r, p2i_ldh_r);
end
// synthesis translate_on
wire pb_b1_ok = pb_b1_ok_r || (ldh_ok_r && load_wb_retire);

// A dead slot: the instruction's work is done, so its successor may take the
// slot from port B (B1). A hardwired recipe's RNI word qualifies (a store or
// push slot's work is done by the hardwired commit), as does a Jcc that falls
// through (folded, or in its branch uStep) and a direct load's first word.
// Legality (predecessor shape, hazards) is the registered pb_b1_ok_r. With
// the RNI delay slot (B2) and an idle sequencer (B3) these decide, from
// registered terms only, when the ROM output and port A switch to port B.
// P2i Lab (rnidk, timing only, 2026-12-18): written flat, from registers. It took the end of the instruction (i_rni) with every way
// to void or to add one behind it: an x87 word that falls back (rni_kill, from x87_unit's direct path) stood six gates in front of
// the issue, but such a word is never a hardwired recipe's, nor one of the two x87 words that give their last clock. The folded Jcc
// and the branch's own step are excluded here, so what ends is the word's own RNI or a direct load's retire word.
// Check "P2I RNIDK MISMATCH". +p2i_rnidk_break=N (simulation only, broken versions for it): 1, a branch's own step counts as an end;
// 2, the x87 word's slot without its end.
logic [1:0] rnidk_break_sim = 2'd0;
// synthesis translate_off
initial if (!$value$plusargs("p2i_rnidk_break=%d", rnidk_break_sim)) rnidk_break_sim = 2'd0;
// synthesis translate_on
`Z486_KEEP_NODE wire dsl_rni = rni_own && !rmw_fallback_delay;
`Z486_KEEP_NODE wire dsl_own = recipe_state.hardwired && uc_active && !recipe_state.jcc && !jcc_fold_r &&
                               (!(i_first && branch_ustep_r) || (rnidk_break_sim == 2'd1));
`Z486_KEEP_NODE wire dsl_jcc = recipe_state.jcc && jcc_issue_valid_r && i_first && (jcc_fold_r || branch_ustep_r);
`Z486_KEEP_NODE wire dsl_x87 = x87sl_ok_r && ((x87_reg_go && (!x87sl_rr_r || x87_reg_dq)) || x87_mem_go || (x87sl_break_sim == 4'd2));
wire dsl_rmw = rmw2_ok_r && rmw2_go;                                                // P2i Lab (rmw2)
assign rmw2_rni = dsl_rni && dsl_rmw;
wire pb_dead_slot = (dsl_rni && (dsl_own || dsl_x87 || dsl_rmw)) || (load_wb_retire && dsl_own) || dsl_jcc || pb_load_slot_r ||
                    (dsl_x87 && (rnidk_break_sim == 2'd2));
// synthesis translate_off
wire p2i_dead_old = (recipe_rni && !recipe_state.jcc && !branch_ustep_rni &&
                     !jcc_fold_r) ||
                    (recipe_state.jcc && jcc_issue_valid_r && i_first &&
                     (jcc_fold_r || branch_ustep_rni) && (rnidk_break_sim != 2'd3)) ||
                    pb_load_slot_r || x87sl_slot || (i_rni && dsl_rmw);        // P2i Lab (x87sl; rmw2)
// P2i Lab (brkcov, simulation only, 2026-12-18): +p2i_rnidk_break=3 is a broken version on the reference's side (the folded Jcc's end
// left out of it; the circuit is untouched). Coverage of what versions 1 and 2 change: a branch's own step with an end or a retire
// word in a clock without a dead slot (1); an x87 slot in a clock without one (2).
wire    p2i_dsl_own1 = recipe_state.hardwired && uc_active && !recipe_state.jcc && !jcc_fold_r;
longint p2i_rnidk_c1 = 0, p2i_rnidk_c2 = 0, p2i_rnidk_c3 = 0;
always @(posedge clk) if (reset_n) begin
    if (p2i_dsl_own1 && i_first && branch_ustep_r && (dsl_rni || load_wb_retire) && !pb_dead_slot) p2i_rnidk_c1 <= p2i_rnidk_c1 + 1;
    if (dsl_x87 && !pb_dead_slot) p2i_rnidk_c2 <= p2i_rnidk_c2 + 1;
    if (dsl_jcc) p2i_rnidk_c3 <= p2i_rnidk_c3 + 1;
end
final $display("[hardwired_control] rnidk coverage: cases of version 1 %0d, of version 2 %0d, folded Jcc ends %0d", p2i_rnidk_c1,
               p2i_rnidk_c2, p2i_rnidk_c3);
always @(posedge clk)
    if (reset_n && (pb_dead_slot !== p2i_dead_old))
        $fatal(1, "P2I RNIDK MISMATCH: dead slot %b, by the instruction's end %b (own %b %b x87 %b retire %b jcc %b)", pb_dead_slot, p2i_dead_old,
               dsl_rni, dsl_own, dsl_x87, load_wb_retire, dsl_jcc);
// synthesis translate_on
// The dead slot takes port B's word only when the issue is already known: the
// registered eligibility, a complete payload, and no pending interrupt, trap
// or throttle. A stall freezes the ROM output; a fault suppresses the slot.
// So a word that is loaded but not issued never runs its bus operation.
logic sgx87_brk_sim = 1'b0;                                                          // (sgx87)
// synthesis translate_off
initial if ($test$plusargs("p2i_sgsup_break=3")) sgx87_brk_sim = 1'b1;
// synthesis translate_on
wire pb_b1_ready = pb_b1_ok && d2_push && pb_load_ready && !throttle_hold &&
                   !interrupt_pending && !trap_active && !single_step && !disabled;
// P2i Lab (sgsup; sgx87, timing only, 2026-12-23): this answer only chooses SIGMA's value (z486.sv iss_sup). Whether an x87 instruction
// gives its last clock in this one came five gates behind the x87's own state, and nine more follow: the slowest path of a compile.
// The register that allows it (x87sl_ok_r) is enough here: it stands from the issue of an x87 instruction of the two entries B30 (registers)
// and 9C5 (m32), direct or not, to its end, waits included, and none of their words (B30, 9C5, 9C6) writes SIGMA. Checks: P2I SGSUP (also
// this very statement), P2I SIGMA5. +p2i_sgsup_break=3 (simulation only, a broken version): the x87's slot is not seen.
assign pb_dead_ok = pb_b1_ok && ((dsl_rni && (dsl_own || (x87sl_ok_r && !sgx87_brk_sim) || dsl_rmw)) ||
                                 (load_wb_retire && dsl_own) || dsl_jcc || pb_load_slot_r || (x87sl_ok_r && (rnidk_break_sim == 2'd2)));
assign pb_slot = pb_valid && !rmw_fallback_delay &&                                              // (rmw1: the ROM goes to the routine)
                 ((pb_dead_slot && pb_b1_ready) || i_rni_delay || !uc_active);

// (stallast: the stall, a fault, the flush and the branch join behind it, in z486.sv's issue)
assign pb_issue_nw = pb_dead_slot && pb_b1_ok && !throttle_hold && !interrupt_pending && !trap_active && !single_step && !disabled &&
                     (pb_load_slot_r || load_wb_retire ? uc_slot_ns : uc_exec_ns) && pb_valid;      // P2i Lab (issel, issfold)
assign pb_issue_ns = pb_issue_nw && d2_push && pb_load_ready;
assign pb_issue = pb_issue_ns && !branch_redirect && !any_fault_issue && !q_flush && !stall && !bt_blk;


//=============================================================================
// Bounded branch uStep and recipe state
//=============================================================================

// RNI describes the resident uStep and, like a ROM RNI bit, remains visible
// while execution is stalled.  Keeping uc_exec out of this qualifier breaks
// the D2-stall -> uc_exec -> synthetic-RNI -> D2-stall feedback cone.  The
// redirect itself remains execution-qualified below.
assign branch_ustep_rni = i_first && branch_ustep_r;
assign branch_ustep_exec = branch_ustep_rni && uc_exec;
// P2i Lab (loop1): the branch uStep of a LOOP or JCXZ jumps or not by what D2 found in the count register (loop_go, in
// branch_ustep_go_r), not by a flag.
assign branch_redirect_ns = i_first && branch_ustep_go_r && uc_exec_ns && (!branch_ustep_jcc_r || jcc_exec_taken);     // (stallast)
assign branch_redirect_be = i_first && branch_ustep_go_r && uc_exec_ns && (!branch_ustep_jcc_r || exec_condition_be);      // (flushtwo)
logic pqown_brk3_sim = 1'b0;                                    // (pqown: prefetch.sv)
// synthesis translate_off
int p2i_pqown_b;
initial begin
    if (!$value$plusargs("p2i_pqown_break=%d", p2i_pqown_b)) p2i_pqown_b = 0;
    pqown_brk3_sim = (p2i_pqown_b == 3);
end
// synthesis translate_on
assign branch_redirect_pf = i_first && branch_ustep_go_r && (uc_exec_ns || pqown_brk3_sim) && (!branch_ustep_jcc_r || jcc_exec_taken);      // (pqown)
assign branch_redirect_d2 = i_first && branch_ustep_go_r && uc_exec_ns && (!branch_ustep_jcc_r || jcc_exec_taken);     // (hubs)
assign branch_redirect_dc = i_first && branch_ustep_go_r && uc_exec_ns && (!branch_ustep_jcc_r || jcc_exec_taken);
assign branch_redirect = branch_redirect_ns && !stall;
assign branch_first = i_first && branch_ustep_go_r;             // P2i Lab (brsel)

wire branch_ustep_d = issue_hardwired &&
                ((d2_kind == RECIPE_EARLY_BRANCH) ||
                 (issue_instr.rel_branch_kind == REL_BRANCH_CALL)) &&
                // P2i Lab: a 16-bit CALL too (it ran five microcode words): the store of
                // its first word has the operand's size, the recipe commits the D2 stack
                // value as for PUSH r16, and EIP takes the target kept at issue, truncated
                // there for a 16-bit operand.
                (!issue_instr.stack_op ||
                 (issue_instr.rel_branch_kind == REL_BRANCH_CALL)) &&
                (!issue_recipe.jcc || !jcc_unsafe || issue_instr.loop1);       // (P2i Lab, loop1: no flag)

`ifdef P2I_CORE_FAST
// synthesis translate_off
always @(posedge clk)
    if (reset_n && fold_old && !branch_ustep_d)
        $fatal(1, "P2I NOFOLD MISMATCH: a conditional jump would fold without its own step (opcode %02x)", issue_instr.opcode);
// synthesis translate_on
`endif
always_ff @(posedge clk) begin
    if (!reset_n) begin
        recipe_state <= '0;
        branch_ustep_r <= 1'b0;
        branch_ustep_jcc_r <= 1'b0;
        branch_ustep_go_r <= 1'b0;
        jcc_fold_r <= 1'b0;
        jcc_issue_valid_r <= 1'b0;
    end else begin
        if (q_flush || interrupt_entry || any_fault) begin
            jcc_fold_r <= 1'b0;
            jcc_issue_valid_r <= 1'b0;
        end else if (i_issue) begin
            jcc_fold_r <= fold_now;
            jcc_issue_valid_r <= (issue_recipe.jcc && !jcc_unsafe) || bt_v;      // (brt1: a guessed JMP too)
        end else if (!stall) begin
            jcc_fold_r <= 1'b0;
        end

        if (i_issue) begin
            recipe_state.hardwired <= issue_hardwired || issue_dl;                                        // (dl) as MOV r,m
            recipe_state.multi_ustep <= issue_hardwired && issue_recipe.multi_ustep;
            recipe_state.jcc <= issue_hardwired && (issue_recipe.jcc || bt_v);
            recipe_state.writes_flags <= issue_recipe.writes_flags;
            recipe_state.commit_sel <= issue_dl ? RECIPE_COMMIT_NONE : issue_recipe.commit_sel;            // (dl)
            recipe_state.slot_has_work <= issue_recipe.slot_has_work;
            branch_ustep_r <= branch_ustep_d;
            // P2i Lab (loop1): +p2i_loop1_break=2 (a broken version for the checks): it always jumps
            branch_ustep_go_r <= branch_ustep_d && !(bt_v && !issue_recipe.jcc) && (!issue_instr.loop1 || (loop_go ^ (bt_v && !loop2_break_sim)) || (loop1_break_sim == 4'd2))      // (loop2)
                                
`ifdef P2I_CORE_FAST
                                 && !(shj_break_sim && jcc_shift && !condition_true(issue_instr.branch_condition, flags_live))      // (shj)
`endif
                                 ;
            branch_ustep_jcc_r <= (issue_instr.rel_branch_kind == REL_BRANCH_JCC) && !issue_instr.loop1;
        end
        if (load_wb_retire && !i_issue) begin
            recipe_state.commit_sel <= RECIPE_COMMIT_NONE;
            recipe_state.slot_has_work <= 1'b0;
        end
        if (any_fault || any_fault_r || interrupt_entry || rmw_fallback_delay) begin          // (rmw1: its routine is an ordinary one)
            recipe_state.hardwired <= 1'b0;
            recipe_state.multi_ustep <= 1'b0;
            recipe_state.jcc <= 1'b0;
            recipe_state.commit_sel <= RECIPE_COMMIT_NONE;
            branch_ustep_r <= 1'b0;
            branch_ustep_go_r <= 1'b0;
        end
    end
end

// The original RNI slot is dead only for recipes that moved all architectural
// work into their bounded uSteps. Memory/store recipes use slot_has_work instead.
always_ff @(posedge clk) begin
    if (!reset_n)
        slot_stale <= 1'b0;
    else if (!stall || (rmw2_d && load_wb_retire)) begin                 // (rmw1: see the slot's rights, above)
        // A VIPT probe wait can outlive the stale-slot pulse. Keep ownership
        // only while the same hardwired recipe remains at its RNI word;
        // otherwise a stale state from an older recipe could suppress useful
        // work after the sequencer has moved on.
        if (slot_stale && recipe_rni && load_probe_wait && !i_issue)
            slot_stale <= 1'b1;
        else
            slot_stale <= recipe_rni && (uc_exec || load_wb_retire) && !i_issue &&
                          (!recipe_state.slot_has_work || load_wb_retire);
    end
end

//=============================================================================
// Simulation checks
//=============================================================================

// synthesis translate_off
// P2i Lab (sh1c): a one-word shift is specified as 0F9 / 105 with multi_ustep clear (z486_pkg.sv).
recipe_meta_t pbn_recipe;
assign pbn_recipe = sh1c_spec_recipe(pb_next_instr_d);                                // (tim24: the decoder's own form)
wire pbn_type_exact = pb_b1_type(pb_next_instr_d, pbn_recipe);
always @(posedge clk)
    if (reset_n && pb_load && !pb_next_instr.length[4] &&          // (len15: more than 15 bytes: a fault at its first word, its entry not used)
        ((pbn_type != pbn_type_exact) ||
         (pbn_type && ({pbn_reads_flags, pbn_uses_ea, pbn_jcc} !=
                       {pbn_recipe.reads_flags, pbn_recipe.uses_ea, pbn_recipe.jcc}))))
        $fatal(1, "pb_b1_class disagrees with the recipe table: entry %03x opcode %02x modrm %02x class %b type %b",
               pb_next_instr.entry_point, pb_next_instr.opcode, pb_next_instr.modrm,
               pbn_class, pbn_type_exact);
always @(posedge clk)
    if (reset_n && pb_load && pbn_type && !pb_next_instr.length[4] &&
        |((recipe_gpr_read_mask(sh1c_spec_entry(pb_next_instr_d)) | loop1_spec_mask(pb_next_instr_d)) & ~pbn_read_mask))
        $fatal(1, "pb_read_mask misses a GPR read: entry %03x opcode %02x mask %02x exact %02x",
               pb_next_instr.entry_point, pb_next_instr.opcode, pbn_read_mask,
               recipe_gpr_read_mask(sh1c_spec_entry(pb_next_instr)));

// P2i Lab (ldslot) "P2I LDSLOT": a slot open for more than its first clock belongs to a load that waits: it is a hardwired recipe's, no
// delay slot, never stale, and no flush comes meanwhile. (That an instruction takes it only beside a hit, or a load behind a probed one:
// "VIPT ISSUE READY" in z486.sv.) Coverage: clocks in which the slot waited, instructions that issued there.
logic   p2i_lds_late_r = 1'b0;                                      // the slot is not in its first clock any more
longint p2i_lds_n = 0, p2i_lds_i = 0, p2i_lds_s = 0;                // the third: a retire word in a stalled clock with the slot open (broken version 2)
always @(posedge clk) begin
    if (!reset_n || flush_st || any_fault) p2i_lds_late_r <= 1'b0;
    else if (!stall) p2i_lds_late_r <= ldslot_on && pb_load_slot_r && !ld_iss;
    if (reset_n && pb_load_slot_r && load_wb_retire && stall) p2i_lds_s <= p2i_lds_s + 1;
    if (reset_n && p2i_lds_late_r && pb_load_slot_r && !load_wb_retire) begin
        p2i_lds_n <= p2i_lds_n + 1;
        if (i_issue) p2i_lds_i <= p2i_lds_i + 1;
        if (i_rni_delay || !recipe_state.hardwired || !uc_active || slot_stale || (uc_exec_ns && !stall) || flush_ns)
            $fatal(1, "P2I LDSLOT MISMATCH: the slot is open and no load waits (delay slot %b, recipe %b, active %b, stale %b, word runs %b, flush %b)",
                   i_rni_delay, recipe_state.hardwired, uc_active, slot_stale, uc_exec_ns, flush_ns);
    end
end
final $display("[hardwired] ldslot coverage: clocks in which the slot waited %0d, successors issued there %0d; retire words in a stalled clock %0d", p2i_lds_n, p2i_lds_i, p2i_lds_s);
// P2i Lab (ldhold) coverage: retire words taken with the kept eligibility alone.
int unsigned ldh_set_n = 0, ldh_issue_n = 0;
always @(posedge clk)
    if (reset_n) begin
        if (ldh_ok_r && load_wb_retire && !pb_b1_ok_r) ldh_set_n <= ldh_set_n + 1;
        if (ldh_ok_r && load_wb_retire && !pb_b1_ok_r && pb_issue) ldh_issue_n <= ldh_issue_n + 1;
    end
final $display("[hardwired] ldhold coverage: retire words with the kept eligibility alone %0d, successors issued there %0d",
               ldh_set_n, ldh_issue_n);

// A dead slot that took port B's word without an issue must not execute it:
// the word belongs to an instruction still in D2.
logic pb_unissued_r;
always_ff @(posedge clk)
    if (!reset_n || q_flush || any_fault) pb_unissued_r <= 1'b0;
    else if (!stall) pb_unissued_r <= pb_slot && pb_dead_slot && !i_issue;
longint pb_unissued_n = 0, pb_unissued_exec_n = 0;
always @(posedge clk)
    if (reset_n && pb_unissued_r && !stall) begin
        pb_unissued_n <= pb_unissued_n + 1;
        if (uc_exec && uc_active && !i_first) begin
            pb_unissued_exec_n <= pb_unissued_exec_n + 1;
            $error("port-B word executes without issue");
        end
    end
final $display("PB_UNISSUED dead-slot selections %0d, executed %0d",
               pb_unissued_n, pb_unissued_exec_n);

always @(posedge clk)
    if (reset_n && fold_active && uc_exec &&
        condition_true(exec_instr.branch_condition, flags_live))
        $display("%0t JCC-FOLD MISMATCH: opcode=%02x flags=%08x",
                 $time, exec_instr.opcode, flags_live);

int unsigned ds_total, ds_empty, ds_seq, ds_flags, ds_ea, ds_memc;
int unsigned ds_intr, ds_other, ds_other_1w, ds_keepslot;
always @(posedge clk) begin
    if (reset_n && !stall && recipe_rni && uc_exec && !i_issue && recipe_state.slot_has_work)
        ds_keepslot++;
    if (reset_n && !stall && recipe_rni && uc_exec && !i_issue && !recipe_state.slot_has_work) begin
        ds_total++;
        if (decq_empty)                                      ds_empty++;
        else if (!issue_recipe.hardwired || disabled)                     ds_seq++;
        else if (interrupt_pending || single_step)           ds_intr++;
        else if (issue_recipe.reads_flags && recipe_state.writes_flags &&
                 !issue_recipe.jcc)                             ds_flags++;
        else if (issue_recipe.uses_ea && ea2_conflict)          ds_ea++;
        else if (mem_confN)                                  ds_memc++;
        else if (!recipe_state.multi_ustep)                          ds_other_1w++;
        else                                                 ds_other++;
    end
end
final if (ds_total > 0)
    $display("z486 dead-slot breakdown: total=%0d empty=%0d seq=%0d flags=%0d ea=%0d memc=%0d intr=%0d other1w=%0d other=%0d keepslot=%0d",
             ds_total, ds_empty, ds_seq, ds_flags, ds_ea, ds_memc, ds_intr,
             ds_other_1w, ds_other, ds_keepslot);
`ifdef P2I_CORE_FAST
// P2i Lab (x87ds): an ESC that takes a dead slot is a direct candidate in D2 (D1's recipe test
// agrees with D2's), and outside the broken versions it is never at a load's first word nor
// behind a store or push; the count shows the rule is used (0 with +p2i_x87ds_off).
longint x87ds_n = 0;
longint p2i_dl_sx = 0, p2i_dl_sh = 0, p2i_dl_sr = 0;
logic   p2i_dl_slot_r = 1'b0, p2i_dl_tok_r = 1'b0;      // (dl) the executing word is the first one of an x87 m32 form gone as a direct load; one was the last to issue
always_ff @(posedge clk) begin
    if (!reset_n || q_flush || any_fault) p2i_dl_slot_r <= 1'b0;
    else if (!stall) p2i_dl_slot_r <= load_pipe_x87 || (ldslot_on && p2i_dl_slot_r && ldslot_open && pb_b1_ok_r && !iss_ns);      // (ldslot)
    if (reset_n && i_issue) begin
        p2i_dl_tok_r <= load_pipe_x87;
        if (pb_issue && p2i_dl_slot_r) begin
            if (pbn_is_x87_iss) p2i_dl_sx <= p2i_dl_sx + 1;
            else p2i_dl_sh <= p2i_dl_sh + 1;
        end else if (pb_issue && p2i_dl_tok_r && load_wb_retire) p2i_dl_sr <= p2i_dl_sr + 1;
    end
end
wire    pbn_is_x87_iss = !issue_instr.has_0f && (issue_instr.opcode[7:3] == 5'b11011);
final $display("[hardwired] dl coverage: successors in the first word of an x87 operand's load %0d x87, %0d others; in its retire word %0d",
               p2i_dl_sx, p2i_dl_sh, p2i_dl_sr);
always @(posedge clk)
    if (reset_n && pb_issue && !issue_instr.has_0f && (issue_instr.opcode[7:3] == 5'b11011)) begin
        x87ds_n <= x87ds_n + 1;
        if (!x87_direct_candidate)
            $fatal(1, "P2I X87DS: dead-slot issue of an ESC without a direct overlay: opcode %02x modrm %02x",
                   issue_instr.opcode, issue_instr.modrm);
        if ((x87ds_break_sim == 4'd0) &&
            ((pb_load_slot_r && !p2i_dl_slot_r) ||                            // (dl)
             (!load_wb_retire && ((exec_instr.recipe_early == RECIPE_EARLY_STORE) ||
                                  (exec_instr.recipe_early == RECIPE_EARLY_STACK)))))
            $fatal(1, "P2I X87DS: a direct x87 instruction took a load's first word or a store's slot: opcode %02x after %02x",
                   issue_instr.opcode, exec_instr.opcode);
    end
final $display("X87DS dead-slot x87 issues %0d", x87ds_n);
// P2i Lab (x87sl): a successor in the last word of an x87 register form or m32 form ("P2I X87SL"): that one is over. The
// counts show the rule is used, and how often an m32 form or a register form ended with no eligible successor.
longint x87sl_rn = 0, x87sl_mn = 0, x87sl_mo = 0, x87sl_rr = 0;
always @(posedge clk)
    if (reset_n) begin
        if (pb_issue && x87sl_ok_r && x87_reg_go) x87sl_rn <= x87sl_rn + 1;
        if (pb_issue && x87sl_ok_r && x87_mem_go) x87sl_mn <= x87sl_mn + 1;
        if (pb_issue && x87sl_ok_r && x87sl_rr_r && x87_reg_go) x87sl_rr <= x87sl_rr + 1;
        if (pb_issue && x87sl_ok_r && x87sl_rr_r && !x87_reg_dq && (x87sl_break_sim == 4'd0))
            $fatal(1, "P2I XRR: a register form behind one whose command did not go into the queue: opcode %02x", issue_instr.opcode);
        if (x87_mem_go && uc_exec && !pb_issue) x87sl_mo <= x87sl_mo + 1;
        if (pb_issue && x87sl_ok_r && !x87_reg_go && !x87_mem_go && (x87sl_break_sim == 4'd0))
            $fatal(1, "P2I X87SL: a successor took the slot of an x87 instruction that is not over: opcode %02x", issue_instr.opcode);
    end
final $display("[z486] x87sl coverage: %0d successors in a register form's word (%0d register forms), %0d in an m32 form's, %0d m32 forms ended without",
               x87sl_rn, x87sl_rr, x87sl_mn, x87sl_mo);
`endif
// synthesis translate_on

endmodule
